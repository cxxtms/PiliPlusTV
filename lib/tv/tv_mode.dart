import 'dart:io' show Platform;

import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/video_decode_type.dart';
import 'package:PiliPlus/plugin/pl_player/models/bottom_progress_behavior.dart';
import 'package:PiliPlus/plugin/pl_player/models/fullscreen_mode.dart';
import 'package:PiliPlus/plugin/pl_player/models/play_repeat.dart';
import 'package:PiliPlus/tv/tv_bridge.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

/// Whether the app runs on a TV, and the settings it starts with there.
abstract final class TvMode {
  static bool _enabled = false;

  /// True on Android TV and Google TV. On phones the app is the upstream one.
  static bool get enabled => _enabled;

  @visibleForTesting
  static set enabled(bool value) => _enabled = value;

  static const _defaultsKey = 'tvDefaultsVersion';
  static const _defaultsVersion = 1;

  /// Call once after the storage is open and before any setting is read.
  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      _enabled = TvBridge.isTv;
      if (_enabled) await _applyDefaults();
    } catch (e) {
      debugPrint('TvMode init error: $e');
    }
  }

  /// Upstream's defaults suit a phone. These are stored once, so whatever the
  /// owner changes afterwards in the settings stays.
  static Future<void> _applyDefaults() async {
    final setting = GStorage.setting;
    if (setting.get(_defaultsKey, defaultValue: 0) >= _defaultsVersion) return;

    final codecs = <VideoDecodeFormatType>[
      if (TvBridge.hasHardwareDecoder('video/av01')) .AV1,
      if (TvBridge.hasHardwareDecoder('video/hevc')) .HEVC,
      .AVC,
    ].map((codec) => codec.name).toList();

    final defaults = <String, Object>{
      // layout: navigation on the left, bars that stay
      SettingBoxKey.horizontalScreen: true,
      SettingBoxKey.useSideBar: true,
      SettingBoxKey.hideTopBar: false,
      SettingBoxKey.hideBottomBar: false,
      SettingBoxKey.removeSafeArea: true,
      SettingBoxKey.themeMode: 1,
      SettingBoxKey.dynamicColor: false,
      // player: starts at once and fills the screen, no touch gestures
      SettingBoxKey.autoPlayEnable: true,
      SettingBoxKey.enableAutoEnter: true,
      SettingBoxKey.enableAutoExit: false,
      SettingBoxKey.fullScreenMode: FullScreenMode.none.index,
      SettingBoxKey.btmProgressBehavior: BtmProgressBehavior.alwaysHide.index,
      SettingBoxKey.autoPiP: false,
      SettingBoxKey.enableTapDm: false,
      SettingBoxKey.enableTwoFingerDoubleTapDm: false,
      SettingBoxKey.enableSlideVolumeBrightness: false,
      // quality: the interface of these TVs is 1080p, and so is the picture;
      // only formats the TV decodes in hardware
      SettingBoxKey.defaultVideoQa: VideoQuality.high1080.code,
      SettingBoxKey.defaultVideoQaCellular: VideoQuality.high1080.code,
      SettingBoxKey.preferCodecs: codecs,
      SettingBoxKey.preferCodecsCellular: codecs,
    };
    if (!GStorage.video.containsKey(VideoBoxKey.playRepeat)) {
      await GStorage.video.put(
        VideoBoxKey.playRepeat,
        PlayRepeat.listOrder.index,
      );
    }
    await setting.putAll({
      for (final entry in defaults.entries)
        if (!setting.containsKey(entry.key)) entry.key: entry.value,
      _defaultsKey: _defaultsVersion,
    });
  }
}
