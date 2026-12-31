import 'dart:async';
import 'dart:math' as math;

import 'package:PiliPlus/build_config.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/tv/cast/cast_resolver.dart';
import 'package:PiliPlus/tv/cast/cast_server.dart';
import 'package:PiliPlus/tv/cast/ssdp_responder.dart';
import 'package:PiliPlus/tv/cast/tv_cast_page.dart';
import 'package:PiliPlus/tv/tv_bridge.dart';
import 'package:PiliPlus/tv/tv_route.dart';
import 'package:PiliPlus/utils/device_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:PiliPlus/utils/permission_handler.dart';

/// A cast that was opened, the page it opened, and the video there if it is
/// one of bilibili.
typedef _Shown = ({
  CastMedia media,
  ModalRoute<Object?> route,
  int? cid,
  DateTime since,
});

/// Makes the TV a target in the 投屏 list of the phone app.
///
/// The phone app casts with DLNA, as to any TV, so it needs no change. While
/// this app is on the screen the TV answers its search, takes the address the
/// phone sends and plays it.
class TvCastService implements CastTarget {
  TvCastService._();

  static final instance = TvCastService._();

  static const _enabledKey = 'tvCastEnabled';

  /// Once is enough, not each time the app comes back.
  bool _hasAsked = false;
  static const _uuidKey = 'tvCastUuid';

  static bool get isEnabled =>
      GStorage.setting.get(_enabledKey, defaultValue: true);

  /// False if it was to start and could not.
  Future<bool> setEnabled(bool enabled) async {
    await GStorage.setting.put(_enabledKey, enabled);
    _hasAsked = false;
    await _update();
    return !enabled || _server != null;
  }

  /// The name phones show.
  static String get name {
    try {
      final device = TvBridge.deviceName;
      return device.isEmpty ? 'PiliPlus TV' : '$device (PiliPlus)';
    } catch (_) {
      return 'PiliPlus TV';
    }
  }

  CastServer? _server;
  SsdpResponder? _responder;
  AppLifecycleListener? _lifecycle;
  bool _visible = true;
  Future<void> _updating = Future.value();
  Timer? _stateTimer;
  (CastState, Uri?, int)? _lastChange;

  /// Call once the app is on the screen.
  void init() {
    if (_lifecycle != null) return;
    // In the background Android would not let the app show a video anyway.
    _lifecycle = AppLifecycleListener(
      onShow: () {
        _visible = true;
        _update();
      },
      onHide: () {
        _visible = false;
        _update();
      },
    );
    _update();
  }

  /// One start or stop after the other, however fast they are asked for.
  Future<void> _update() => _updating = _updating.then((_) async {
    final wanted = _visible && isEnabled;
    if (wanted == (_server != null)) return;
    try {
      if (wanted) return await _startServer();
    } catch (e) {
      debugPrint('Cast receiver not started: $e');
    }
    try {
      await _stop();
    } catch (e) {
      debugPrint('Cast receiver not stopped: $e');
    }
  });

  Future<void> _startServer() async {
    // Upstream asks for the same before it searches for TVs.
    if (DeviceUtils.sdkInt >= 37 &&
        !await (_hasAsked
                ? Permission.accessLocalNetwork.status
                : Permission.accessLocalNetwork.request())
            .isGranted) {
      _hasAsked = true;
      return;
    }
    final uuid = _uuid();
    final server = _server = CastServer(
      target: this,
      friendlyName: name,
      uuid: uuid,
      version: BuildConfig.versionName,
    );
    await server.start();
    try {
      TvBridge.acquireMulticastLock();
    } catch (e) {
      // A TV on a cable does without.
      debugPrint('No multicast lock: $e');
    }
    final responder = _responder = SsdpResponder(
      uuid: uuid,
      httpPort: server.port,
    );
    await responder.start();
    _stateTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = (state, _media?.uri, duration.inSeconds);
      if (now == _lastChange) return;
      if (now.$1 == .playing && _lastChange?.$1 != .playing) _applyVolume();
      _lastChange = now;
      _server?.notifyChange();
    });
  }

  Future<void> _stop() async {
    _stateTimer?.cancel();
    _responder?.stop();
    _responder = null;
    final server = _server;
    _server = null;
    await server?.stop();
    try {
      TvBridge.releaseMulticastLock();
    } catch (_) {}
  }

  /// The same one for good, so that phones recognise the TV again.
  static String _uuid() {
    final saved = GStorage.setting.get(_uuidKey);
    if (saved is String) return saved;
    final random = math.Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final uuid =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
    GStorage.setting.put(_uuidKey, uuid);
    return uuid;
  }

  // ---- what plays ---- //

  /// What the phone sent last.
  CastMedia? _media;

  /// The one a page is being looked for.
  CastMedia? _opening;

  /// The one that was opened last.
  _Shown? _shown;

  /// The page that plays an address as it is, when it is on the screen.
  TvCastPageState? page;

  static const _loadingTime = Duration(seconds: 20);

  static bool _isNew(_Shown shown) =>
      DateTime.now().difference(shown.since) < _loadingTime;

  /// The cast whose page is still there.
  _Shown? get _open {
    final shown = _shown;
    if (shown == null || !shown.route.isActive) return null;
    // The owner may have gone on to another video on the same page.
    if (shown.cid != null &&
        PlPlayerController.instance?.cid != shown.cid &&
        !_isNew(shown)) {
      return null;
    }
    return shown;
  }

  /// The same, if it is what the phone sent last.
  _Shown? get _current {
    final open = _opening == null ? _open : null;
    return open != null && identical(open.media, _media) ? open : null;
  }

  TvCastPageState? _pageOf(_Shown? shown) =>
      shown != null && identical(page?.widget.media, shown.media) ? page : null;

  /// The app's own player, while it plays the video that was cast.
  static PlPlayerController? _playerOf(_Shown? shown) {
    final player = PlPlayerController.instance;
    final video = player?.videoPlayerController;
    if (video == null || video.disposed) return null;
    return shown?.cid != null && player!.cid == shown!.cid ? player : null;
  }

  /// Whether nothing else that keeps the screen on took its place.
  bool onPageClosed(TvCastPageState closed) {
    if (identical(page, closed)) page = null;
    final video = PlPlayerController.instance?.videoPlayerController;
    return page == null &&
        (video == null || video.disposed || !video.state.playing);
  }

  @override
  CastMedia? get media => _media;

  @override
  CastState get state {
    final media = _media;
    if (media == null) return .noMedia;
    if (identical(_opening, media)) return .loading;
    final shown = _current;
    if (shown == null) return .stopped;
    final page = _pageOf(shown);
    final player = _playerOf(shown);
    if (page?.isCompleted ?? player?.isCompleted ?? false) return .stopped;
    final isPlaying = page != null
        ? page.isReady
              ? page.isPlaying
              : null
        : player?.videoPlayerController!.state.playing;
    return switch (isPlaying) {
      true => .playing,
      false => .paused,
      null => _isNew(shown) ? .loading : .stopped,
    };
  }

  @override
  Duration get position {
    final shown = _current;
    return _pageOf(shown)?.position ??
        _playerOf(shown)?.videoPlayerController?.state.position ??
        Duration.zero;
  }

  @override
  Duration get duration {
    final shown = _current;
    return _pageOf(shown)?.duration ??
        _playerOf(shown)?.videoPlayerController?.state.duration ??
        Duration.zero;
  }

  @override
  void setMedia(CastMedia? media) {
    final isPlaying = state == .playing || state == .loading;
    if (media == null) stop();
    _media = media;
    // Some phones expect the new video to follow without another command.
    if (media != null && isPlaying) play();
  }

  @override
  void play() {
    final media = _media;
    if (media == null || identical(_opening, media)) return;
    if (_current case final shown?) {
      final page = _pageOf(shown);
      final player = _playerOf(shown);
      if (page?.isCompleted ?? player?.isCompleted ?? false) {
        // Starts it again.
        return page != null ? page.play() : player!.onDoubleTapCenter();
      }
      final now = state;
      if (now == .paused) page != null ? page.play() : player?.play();
      if (now != .stopped) return;
    }
    _start(media);
  }

  Future<void> _start(CastMedia media) async {
    _opening = media;
    final title = media.title ?? media.uri.host;
    SmartDialog.showToast(
      '收到投屏：${title.length > 40 ? '${title.characters.take(40)}…' : title}',
    );
    bool isStillWanted() => identical(_opening, media);
    // One cast takes the place of the one before, and Back leads to where the
    // owner was. Asked at the last moment: Back may have been pressed since.
    bool replace() => _open?.route.isCurrent ?? false;
    try {
      final found = await CastResolver.open(
        media.uri,
        media.title,
        replace: replace,
        isStillWanted: isStillWanted,
      );
      if (!isStillWanted()) return;
      if (!found) TvCastPage.open(media, replace: replace());
      _shown = (
        media: media,
        route: topRoute!,
        cid: found ? CastResolver.cidOf(media.uri) : null,
        since: DateTime.now(),
      );
    } finally {
      if (isStillWanted()) _opening = null;
    }
  }

  @override
  void pause() {
    if (state != .playing) return;
    _pause(_current);
  }

  void _pause(_Shown? shown) {
    final page = _pageOf(shown);
    page != null ? page.pause() : _playerOf(shown)?.pause();
  }

  @override
  void stop() {
    _opening = null;
    final shown = _open;
    if (shown == null) return;
    // Gone at once, not when it has slid away: the next cast may come first.
    _shown = null;
    if (shown.route.isCurrent) {
      Get.back<void>();
    } else {
      // The owner has something else open over it, which is none of ours.
      _pause(shown);
    }
  }

  @override
  void seek(Duration position) {
    final shown = _current;
    final page = _pageOf(shown);
    page != null ? page.seekTo(position) : _playerOf(shown)?.seekTo(position);
  }

  @override
  void next() {}

  @override
  void previous() {}

  // The TV's own volume belongs to its remote; this is the player's.
  int _volume = 100;
  bool _muted = false;

  @override
  int get volume => _volume;

  @override
  bool get muted => _muted;

  @override
  void setVolume(int percent) {
    _volume = percent;
    _applyVolume();
  }

  @override
  void setMuted(bool muted) {
    _muted = muted;
    _applyVolume();
  }

  double get playerVolume => _muted ? 0 : _volume.toDouble();

  void _applyVolume() {
    final shown = _current;
    final page = _pageOf(shown);
    page != null
        ? page.setVolume(playerVolume)
        : _playerOf(shown)?.videoPlayerController?.setVolume(playerVolume);
    _server?.notifyChange();
  }
}
