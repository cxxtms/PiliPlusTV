import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/pages/common/common_intro_controller.dart';
import 'package:PiliPlus/pages/live_room/controller.dart';
import 'package:PiliPlus/pages/video/widgets/player_focus.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_status.dart';
import 'package:PiliPlus/tv/focus/tv_key_owner.dart';
import 'package:PiliPlus/tv/focus/tv_shell.dart';
import 'package:PiliPlus/tv/player/tv_player_panel.dart';
import 'package:PiliPlus/tv/player/tv_player_region.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// Remote control of the video and live pages, in place of upstream's
/// `PlayerFocus`, which is made for a keyboard next to a touch screen.
///
/// Full screen:
/// - OK: play or pause, or skip the segment SponsorBlock offers to skip;
///   held down: fast playback until released
/// - Left, Right: seek; keep pressing to go further
/// - Up, Down, Menu: [TvPlayerPanel]
/// - Back: closes the panel, then leaves
///
/// Not full screen, the page is used like any other, and the video on it is
/// one of the things to select.
class TvPlayerFocus extends StatefulWidget {
  const TvPlayerFocus({
    super.key,
    required this.player,
    required this.child,
    this.introController,
    this.liveController,
    this.canPlay,
    this.onSkipSegment,
  });

  /// The same page as upstream's widget is made for.
  TvPlayerFocus.of(PlayerFocus focus, {super.key})
    : player = focus.plPlayerController,
      introController = focus.introController,
      liveController = focus.liveController,
      canPlay = focus.canPlay,
      onSkipSegment = focus.onSkipSegment,
      child = focus.child;

  final PlPlayerController player;
  final CommonIntroController? introController;
  final LiveRoomController? liveController;
  final ValueGetter<bool>? canPlay;
  final ValueGetter<bool>? onSkipSegment;
  final Widget child;

  @override
  State<TvPlayerFocus> createState() => TvPlayerFocusState();
}

class TvPlayerFocusState extends State<TvPlayerFocus> implements TvKeyOwner {
  static const _commitSeekAfter = Duration(milliseconds: 600);
  static const _seekRepeatEvery = Duration(milliseconds: 100);
  static const _hudStays = Duration(seconds: 3);
  static const _panelStays = Duration(seconds: 12);

  /// How long going through the whole video takes with the key held down.
  static const _seekThroughSteps = 150;

  final _regionKey = GlobalKey<TvPlayerRegionState>();
  late final List<StreamSubscription<Object?>> _subscriptions;
  ModalRoute<Object?>? _route;

  bool _panelOpen = false;
  Timer? _panelTimer;

  int? _seekTarget;
  Timer? _seekTimer;
  DateTime _lastSeek = DateTime(0);

  bool _hudVisible = false;
  Timer? _hudTimer;

  bool _okDown = false;
  bool _fast = false;
  Timer? _okTimer;

  /// The owner went to the page from the full-screen video: Back in full
  /// screen then returns to the page.
  bool _usesPage = false;

  PlPlayerController get player => widget.player;
  VideoStateSource get _state => VideoStateSource(player);
  bool get _isLive => widget.liveController != null;
  bool get _isOnTop => mounted && (_route?.isCurrent ?? false);
  bool get _isFullScreen => player.isFullScreen.value;

  /// The choices an interactive video ends with are widgets to select.
  bool get _hasChoices =>
      widget.introController?.videoDetailCtr.showSteinEdgeInfo.value ?? false;

  @override
  bool get isOnTop => _isOnTop && _isFullScreen;

  @override
  bool get ownsKeys => !_panelOpen && !_hasChoices;

  @override
  void initState() {
    super.initState();
    TvKeyOwner.add(this);
    _subscriptions = [
      player.isFullScreen.listen((_) => _onFullScreenChange()),
      // Upstream's controls are for touch; the panel does their job.
      player.showControls.listen((visible) {
        if (visible && _isOnTop && _isFullScreen) player.controls = false;
      }),
      if (widget.introController case final intro?)
        intro.cid.listen((_) => _onVideoChange()),
    ];
    player.addStatusLister(_onStatus);
    _showHud();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  /// Upstream fills the screen by itself for videos, but not for live rooms.
  void _start() {
    if (!mounted || _isFullScreen) return;
    if (_isLive && player.autoEnterFullScreen) {
      player.triggerFullScreen();
    } else {
      _regionKey.currentState?.focus();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    TvKeyOwner.remove(this);
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    player.removeStatusLister(_onStatus);
    _panelTimer?.cancel();
    _seekTimer?.cancel();
    _hudTimer?.cancel();
    _okTimer?.cancel();
    _releaseOk();
    super.dispose();
  }

  void _onFullScreenChange() {
    if (!mounted) return;
    _releaseOk();
    _panelTimer?.cancel();
    setState(() => _panelOpen = false);
    if (_isFullScreen) {
      _showHud();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isOnTop) _regionKey.currentState?.focus();
      });
    }
  }

  void _onVideoChange() {
    if (!mounted) return;
    _releaseOk();
    _cancelSeek();
    _showHud();
  }

  void _onStatus(PlayerStatus status) {
    if (!mounted) return;
    _showHud();
    if (!status.isCompleted || _isLive) return;
    // Nothing plays next: offer what to watch instead of a still picture.
    Timer(const Duration(seconds: 1), () {
      if (_isOnTop &&
          _isFullScreen &&
          !_panelOpen &&
          !_hasChoices &&
          player.isCompleted) {
        openPanel(atShelf: true);
      }
    });
  }

  // ---- panel ---- //

  bool _atShelf = false;

  void openPanel({bool atShelf = false}) {
    _releaseOk();
    _cancelSeek();
    _hudTimer?.cancel();
    setState(() {
      _hudVisible = false;
      _atShelf = atShelf;
      _panelOpen = true;
    });
    _keepPanel();
  }

  void closePanel() {
    if (!mounted || !_panelOpen) return;
    _panelTimer?.cancel();
    setState(() => _panelOpen = false);
    _showHud();
  }

  /// The panel goes away by itself while the video plays.
  void _keepPanel() {
    _panelTimer?.cancel();
    _panelTimer = Timer(_panelStays, () {
      if (_isOnTop && _state.isPlaying) {
        closePanel();
      } else if (_panelOpen) {
        _keepPanel();
      }
    });
  }

  /// Leaves full screen for the page with the description and comments.
  void showPage() {
    _usesPage = true;
    closePanel();
    player.triggerFullScreen(status: false);
  }

  void _leave() {
    if (_usesPage) {
      player.triggerFullScreen(status: false);
    } else {
      Get.back<void>();
    }
  }

  // ---- seek ---- //

  void _seek(int direction, {required bool held}) {
    final duration = player.duration.value;
    if (_isLive || !_state.isReady || duration <= 0) return;
    final now = DateTime.now();
    if (held && now.difference(_lastSeek) < _seekRepeatEvery) return;
    _lastSeek = now;
    final tap = player.fastForBackwardInSeconds;
    final step = held ? math.max(tap, duration ~/ _seekThroughSteps) : tap;
    setState(() {
      _seekTarget = ((_seekTarget ?? player.position.value) + direction * step)
          .clamp(
            0,
            duration,
          );
    });
    _seekTimer?.cancel();
    _seekTimer = Timer(_commitSeekAfter, _commitSeek);
  }

  int? get seekTarget => _seekTarget;

  void seekFromPanel(int direction, {required bool held}) =>
      _seek(direction, held: held);

  void _commitSeek() {
    _seekTimer?.cancel();
    final target = _seekTarget;
    if (target == null || !mounted) return;
    if (_state.isReady) {
      player.onForwardBackward(Duration(seconds: target));
    }
    setState(() => _seekTarget = null);
    _showHud();
  }

  void _cancelSeek() {
    _seekTimer?.cancel();
    if (_seekTarget != null && mounted) setState(() => _seekTarget = null);
  }

  void _showHud() {
    if (!mounted) return;
    _hudTimer?.cancel();
    setState(() => _hudVisible = true);
    _hudTimer = Timer(_hudStays, () {
      if (!mounted) return;
      // Paused: the bar stays, so it is clear the video did not get stuck.
      if (_state.isReady && !_state.isPlaying && !_isLive) return;
      setState(() => _hudVisible = false);
    });
  }

  // ---- keys ---- //

  /// OK on the position bar: goes where it points, else plays or pauses.
  void confirmSeek() => _seekTarget != null ? _commitSeek() : togglePlay();

  void togglePlay() {
    if (!_isLive && !(widget.canPlay?.call() ?? true)) return;
    if (!_state.isReady) return;
    player.onDoubleTapCenter().whenComplete(_showHud);
  }

  void playNext() {
    if (widget.introController?.nextPlay() != true) {
      SmartDialog.showToast('没有下一个了');
    }
  }

  void playPrevious() {
    if (widget.introController?.prevPlay() != true) {
      SmartDialog.showToast('没有上一个了');
    }
  }

  @override
  KeyEventResult onTvKey(KeyEvent event) {
    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;

    if (TvKeyOwner.backKeys.contains(key)) {
      // On release: the page below must not get the rest of the key press.
      // And only of a press that began here, not one that closed a dialog.
      if (isDown) _backDown = true;
      if (event is KeyUpEvent && _backDown) {
        _backDown = false;
        _panelOpen ? closePanel() : _leave();
      }
      return .handled;
    }
    if (_onMediaKey(key, event)) return .handled;
    // Whatever opened in the meantime, letting go of OK ends what it began.
    if (_okDown && event is KeyUpEvent && TvShell.okKeys.contains(key)) {
      _onOk(event);
      return .handled;
    }
    // Still held from opening the panel: not a move inside it.
    if (key == _panelKey) {
      if (event is KeyRepeatEvent) return .handled;
      _panelKey = null;
    }

    if (_panelOpen) {
      _keepPanel();
      if (key == .contextMenu) {
        if (isDown) closePanel();
        return .handled;
      }
      return .ignored;
    }
    if (_hasChoices) return .ignored;

    if (TvShell.okKeys.contains(key)) {
      _onOk(event);
      return .handled;
    }
    switch (key) {
      case .arrowLeft || .arrowRight:
        if (event is! KeyUpEvent) {
          _seek(key == .arrowRight ? 1 : -1, held: event is KeyRepeatEvent);
        }
        return .handled;
      case .arrowUp || .arrowDown || .contextMenu || .info:
        if (isDown) {
          openPanel();
          _panelKey = key;
        }
        return .handled;
    }
    return .ignored;
  }

  bool _backDown = false;
  LogicalKeyboardKey? _panelKey;

  bool _onMediaKey(LogicalKeyboardKey key, KeyEvent event) {
    final isHeld = event is KeyRepeatEvent;
    final VoidCallback action;
    switch (key) {
      case .mediaPlayPause:
        action = togglePlay;
      case .mediaPlay:
        action = _state.isPlaying ? () {} : togglePlay;
      case .mediaPause:
        action = _state.isPlaying ? togglePlay : () {};
      case .mediaStop:
        action = _leave;
      case .mediaFastForward:
        action = () => _seek(isHeld ? 1 : 3, held: isHeld);
      case .mediaRewind:
        action = () => _seek(isHeld ? -1 : -3, held: isHeld);
      case .mediaTrackNext:
        action = playNext;
      case .mediaTrackPrevious:
        action = playPrevious;
      default:
        return false;
    }
    final repeats = key == .mediaFastForward || key == .mediaRewind;
    if (event is KeyDownEvent || (isHeld && repeats)) action();
    return true;
  }

  /// Ends what holding OK began, when something else happens meanwhile.
  void _releaseOk() {
    _okTimer?.cancel();
    _okDown = false;
    if (!_fast) return;
    _fast = false;
    player.setLongPressStatus(false);
  }

  void _onOk(KeyEvent event) {
    switch (event) {
      case KeyDownEvent():
        if (_seekTarget != null) {
          _commitSeek();
          return;
        }
        if (widget.onSkipSegment?.call() ?? false) return;
        _okDown = true;
        _okTimer?.cancel();
        _okTimer = Timer(TvShell.longPress, () {
          if (!isOnTop || !ownsKeys || !_state.isPlaying || _isLive) return;
          player.setLongPressStatus(true);
          _fast = player.longPressStatus.value;
        });
      case KeyUpEvent():
        _okTimer?.cancel();
        if (!_okDown) return;
        _okDown = false;
        if (_fast) {
          _fast = false;
          player.setLongPressStatus(false);
        } else {
          togglePlay();
        }
      case _:
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: .expand,
    children: [
      widget.child,
      Obx(() {
        if (!player.isFullScreen.value) {
          return TvPlayerRegion(
            key: _regionKey,
            player: player,
            videoKey: widget.introController?.videoDetailCtr.videoPlayerKey,
          );
        }
        return Theme(
          data: ThemeUtils.darkTheme,
          child: _panelOpen
              ? TvPlayerPanel(page: this, atShelf: _atShelf)
              : TvPlayerHud(
                  page: this,
                  visible: _hudVisible || _seekTarget != null,
                  seekTarget: _seekTarget,
                ),
        );
      }),
    ],
  );
}

/// What the player is doing right now, straight from the player: upstream's
/// `playerStatus` lags behind while a video loads.
extension type VideoStateSource(PlPlayerController player) {
  bool get isReady {
    final video = player.videoPlayerController;
    return video != null && !video.disposed;
  }

  bool get isPlaying => isReady && player.videoPlayerController!.state.playing;
}
