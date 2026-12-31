import 'package:PiliPlus/tv/tv_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;

/// A page that uses the keys of the remote itself instead of moving a focus,
/// such as a full-screen video.
abstract interface class TvKeyOwner {
  /// Whether its page is the one on the screen.
  bool get isOnTop;

  /// Whether it wants the keys at the moment.
  bool get ownsKeys;

  /// Every key while [isOnTop], before any widget sees it.
  KeyEventResult onTvKey(KeyEvent event);

  static final List<TvKeyOwner> _owners = [];

  static void add(TvKeyOwner owner) => _owners.add(owner);

  static void remove(TvKeyOwner owner) => _owners.remove(owner);

  static TvKeyOwner? get current {
    for (final owner in _owners.reversed) {
      if (owner.isOnTop) return owner;
    }
    return null;
  }

  /// Whether the keys move no focus at the moment.
  static bool get isInCharge => !hasSmartDialog && (current?.ownsKeys ?? false);

  /// Not Escape: upstream goes back with it before anyone else sees it.
  static final backKeys = {
    LogicalKeyboardKey.goBack,
    LogicalKeyboardKey.browserBack,
  };
}
