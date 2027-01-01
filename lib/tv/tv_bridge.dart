import 'dart:ui' show PlatformDispatcher;

import 'package:jni/jni.dart';

/// Calls into `android/app/src/tv/java/.../TvBridge.java`.
abstract final class TvBridge {
  static final _class = JClass.forName(r'com/cxxtms/piliplustv/TvBridge');

  static final _isTv = _class.staticMethodId('isTv', '()Z');
  static final _deviceName = _class.staticMethodId(
    'deviceName',
    '()Ljava/lang/String;',
  );
  static final _acquireMulticastLock = _class.staticMethodId(
    'acquireMulticastLock',
    '()V',
  );
  static final _releaseMulticastLock = _class.staticMethodId(
    'releaseMulticastLock',
    '()V',
  );
  static final _connectKeyboard = _class.staticMethodId(
    'connectKeyboard',
    '(J)V',
  );
  static final _hasHardwareDecoder = _class.staticMethodId(
    'hasHardwareDecoder',
    '(Ljava/lang/String;)Z',
  );

  static bool get isTv => _isTv(_class, jboolean.type, const []);

  static String get deviceName => _deviceName(
    _class,
    JString.type,
    const [],
  ).toDartString(releaseOriginal: true);

  static void acquireMulticastLock() =>
      _acquireMulticastLock(_class, jvoid.type, const []);

  static void releaseMulticastLock() =>
      _releaseMulticastLock(_class, jvoid.type, const []);

  /// Call when a text field opens the keyboard: without it the remote's keys do
  /// not reach the keyboard on some TVs.
  static void connectKeyboard() {
    if (PlatformDispatcher.instance.engineId case final engineId?) {
      _connectKeyboard(_class, jvoid.type, [engineId]);
    }
  }

  static bool hasHardwareDecoder(String mimeType) {
    final jMimeType = mimeType.toJString();
    try {
      return _hasHardwareDecoder(_class, jboolean.type, [jMimeType]);
    } finally {
      jMimeType.release();
    }
  }
}
