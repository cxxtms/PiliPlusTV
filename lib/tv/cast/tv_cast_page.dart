import 'dart:async';

import 'package:PiliPlus/http/browser_ua.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/simple_video_texture.dart';
import 'package:PiliPlus/tv/cast/cast_resolver.dart';
import 'package:PiliPlus/tv/cast/cast_server.dart';
import 'package:PiliPlus/tv/cast/tv_cast_service.dart';
import 'package:PiliPlus/tv/focus/tv_key_owner.dart';
import 'package:PiliPlus/tv/focus/tv_shell.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart'
    show VideoController, VideoControllerConfiguration;
import 'package:wakelock_plus/wakelock_plus.dart';

/// Plays a cast that is not a bilibili video this app can open itself: the
/// bare stream, with play, pause and seek on the remote.
class TvCastPage extends StatefulWidget {
  const TvCastPage({super.key, required this.media});

  final CastMedia media;

  static const routeName = '/tvCast';

  static void open(CastMedia media, {required bool replace}) {
    Widget page() => TvCastPage(key: UniqueKey(), media: media);
    if (replace) {
      Get.off<void>(page, routeName: routeName, preventDuplicates: false);
    } else {
      Get.to<void>(page, routeName: routeName, preventDuplicates: false);
    }
  }

  @override
  State<TvCastPage> createState() => TvCastPageState();
}

class TvCastPageState extends State<TvCastPage> implements TvKeyOwner {
  static const _seekStep = Duration(seconds: 10);
  static const _hudStays = Duration(seconds: 3);

  Player? _player;
  VideoController? _controller;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  late final AppLifecycleListener _lifecycle;
  ModalRoute<Object?>? _route;
  Duration? _seekTarget;
  Timer? _seekTimer;
  Timer? _hudTimer;
  bool _hudVisible = true;
  String? _error;

  PlayerState? get _state {
    final player = _player;
    return player == null || player.disposed ? null : player.state;
  }

  /// A live stream has no length, but it gets on.
  bool get isReady => duration > Duration.zero || position > Duration.zero;
  bool get isPlaying => _state?.playing ?? false;
  bool get isCompleted => _state?.completed ?? false;
  Duration get position => _state?.position ?? Duration.zero;
  Duration get duration => _state?.duration ?? Duration.zero;

  @override
  void initState() {
    super.initState();
    TvKeyOwner.add(this);
    TvCastService.instance.page = this;
    // Nobody could stop it from here while something else is on the screen.
    _lifecycle = AppLifecycleListener(onHide: pause);
    _open();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    TvKeyOwner.remove(this);
    _lifecycle.dispose();
    final isLast = TvCastService.instance.onPageClosed(this);
    _seekTimer?.cancel();
    _hudTimer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    // The page of the next cast is there before this one is gone.
    if (isLast) WakelockPlus.disable();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    Player? player;
    try {
      player = await Player.create(
        configuration: PlayerConfiguration(
          options: {'ao': Pref.audioOutput},
        ),
      );
      final controller = await VideoController.create(
        player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: Pref.enableHA,
          androidAttachSurfaceAfterVideoParameters: false,
          hwdec: Pref.enableHA ? Pref.hardwareDecoding : null,
        ),
      );
      if (!mounted) {
        player.dispose();
        return;
      }
      setState(() {
        _player = player;
        _controller = controller;
      });
      await _load(player);
    } catch (error) {
      debugPrint('Cast not opened: $error');
      if (_player == null) player?.dispose();
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _load(Player player) async {
    // bilibili's servers refuse a player that does not say where it is from.
    // Nobody else gets told.
    if (CastResolver.isBilibili(widget.media.uri)) {
      player.setMediaHeader(
        userAgent: BrowserUa.pc,
        referer: HttpString.baseUrl,
      );
    }
    var hasStarted = false;
    _subscriptions.addAll([
      player.stream.playing.listen((_) => _showHud()),
      player.stream.duration.listen((_) => _showHud()),
      // The only sign of life of a live stream.
      player.stream.position.listen((position) {
        if (hasStarted || position <= Duration.zero) return;
        hasStarted = true;
        _showHud();
      }),
      player.stream.error.listen((message) {
        if (mounted && !isReady) setState(() => _error = message);
      }),
    ]);
    WakelockPlus.enable();
    player.setVolume(TvCastService.instance.playerVolume);
    await player.open(Media('${widget.media.uri}'), play: true);
  }

  void play() => isPlaying && !isCompleted ? null : togglePlay();

  void pause() => isPlaying ? _player!.pause() : null;

  void togglePlay() {
    if (_state == null) return;
    if (isCompleted) {
      _player!
        ..seek(Duration.zero)
        ..play();
    } else if (isPlaying) {
      _player!.pause();
    } else {
      _player!.play();
    }
  }

  void seekTo(Duration position) {
    if (duration > Duration.zero) _player!.seek(position);
  }

  void setVolume(double volume) => _player?.setVolume(volume);

  void _showHud() {
    if (!mounted) return;
    _hudTimer?.cancel();
    setState(() => _hudVisible = true);
    _hudTimer = Timer(_hudStays, () {
      if (!mounted || !isPlaying) return;
      setState(() => _hudVisible = false);
      // The page before this one lets the screen go dark when it closes.
      WakelockPlus.enable();
    });
  }

  void _seekBy(Duration step) {
    if (duration <= Duration.zero) return;
    final target = (_seekTarget ?? position) + step;
    setState(() {
      _seekTarget = target < Duration.zero
          ? Duration.zero
          : target > duration
          ? duration
          : target;
    });
    _seekTimer?.cancel();
    _seekTimer = Timer(const Duration(milliseconds: 600), () {
      if (_seekTarget case final target?) seekTo(target);
      if (mounted) setState(() => _seekTarget = null);
      _showHud();
    });
  }

  @override
  bool get isOnTop => mounted && (_route?.isCurrent ?? false);

  @override
  bool get ownsKeys => true;

  bool _backDown = false;

  @override
  KeyEventResult onTvKey(KeyEvent event) {
    final key = event.logicalKey;
    final isDown = event is KeyDownEvent;
    if (TvKeyOwner.backKeys.contains(key) || key == .mediaStop) {
      // Only a press that began here, not one that closed something above.
      if (isDown) _backDown = true;
      if (event is KeyUpEvent && _backDown) Get.back<void>();
      return .handled;
    }
    if (TvShell.okKeys.contains(key) || key == .mediaPlayPause) {
      if (isDown) togglePlay();
      return .handled;
    }
    switch (key) {
      case .mediaPlay:
        if (isDown && !isPlaying) togglePlay();
      case .mediaPause:
        if (isDown && isPlaying) togglePlay();
      case .arrowLeft || .mediaRewind:
        if (event is! KeyUpEvent) _seekBy(-_seekStep);
      case .arrowRight || .mediaFastForward:
        if (event is! KeyUpEvent) _seekBy(_seekStep);
      case .arrowUp || .arrowDown || .contextMenu:
        if (isDown) _showHud();
      default:
        return .ignored;
    }
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: .expand,
        children: [
          if (controller != null)
            FittedBox(child: SimpleVideo(controller: controller)),
          // A player that plays has got over it.
          if (_error case final error? when !isReady)
            Center(
              child: Text(
                '无法播放这个投屏\n$error',
                textAlign: .center,
                style: const TextStyle(color: Colors.white70, fontSize: 18),
              ),
            )
          else if (!isReady)
            const Center(child: CircularProgressIndicator()),
          if (controller != null)
            AnimatedOpacity(
              opacity: _hudVisible || _seekTarget != null ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: _buildHud(context),
            ),
        ],
      ),
    );
  }

  Widget _buildHud(BuildContext context) => Align(
    alignment: .bottomCenter,
    child: Container(
      width: .infinity,
      padding: const .fromLTRB(48, 40, 48, 28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: .topCenter,
          end: .bottomCenter,
          colors: [Colors.transparent, Color(0xCC000000)],
        ),
      ),
      child: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Text(
            widget.media.title ?? '投屏',
            maxLines: 1,
            overflow: .ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 20),
          ),
          StreamBuilder<Duration>(
            stream: _player?.stream.position,
            builder: (context, _) {
              final position = _seekTarget ?? this.position;
              final total = duration.inMilliseconds;
              return Row(
                spacing: 14,
                children: [
                  Text(
                    DurationUtils.formatDuration(position.inSeconds),
                    style: const TextStyle(color: Colors.white),
                  ),
                  Expanded(
                    child: LinearProgressIndicator(
                      value: total == 0
                          ? 0
                          : (position.inMilliseconds / total).clamp(0.0, 1.0),
                      minHeight: 5,
                      borderRadius: .circular(3),
                    ),
                  ),
                  Text(
                    DurationUtils.formatDuration(duration.inSeconds),
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ),
  );
}
