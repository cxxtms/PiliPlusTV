import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/widgets.dart' show TraversalDirection;

/// Which of several rectangles a direction key should move to.
///
/// The rules of Android's own `FocusFinder`, which every TV app and launcher
/// follows, so the remote behaves here as it does everywhere else on the TV.
abstract final class TvGeometry {
  /// The best of [candidates] when moving from [source] in [direction].
  static T? findNext<T>(
    Rect source,
    Iterable<T> candidates,
    Rect Function(T) rectOf,
    TraversalDirection direction,
  ) {
    T? best;
    Rect? bestRect;
    for (final candidate in candidates) {
      final rect = rectOf(candidate);
      if (!isCandidate(source, rect, direction)) continue;
      if (bestRect == null || _isBetter(direction, source, rect, bestRect)) {
        best = candidate;
        bestRect = rect;
      }
    }
    return best;
  }

  /// Whether [dest] lies at least partly beyond [source] in [direction].
  static bool isCandidate(
    Rect source,
    Rect dest,
    TraversalDirection direction,
  ) => switch (direction) {
    .left =>
      (source.right > dest.right || source.left >= dest.right) &&
          source.left > dest.left,
    .right =>
      (source.left < dest.left || source.right <= dest.left) &&
          source.right < dest.right,
    .up =>
      (source.bottom > dest.bottom || source.top >= dest.bottom) &&
          source.top > dest.top,
    .down =>
      (source.top < dest.top || source.bottom <= dest.top) &&
          source.bottom < dest.bottom,
  };

  static bool _isBetter(
    TraversalDirection direction,
    Rect source,
    Rect rect,
    Rect best,
  ) {
    if (_beamBeats(direction, source, rect, best)) return true;
    if (_beamBeats(direction, source, best, rect)) return false;
    return _weightedDistance(direction, source, rect) <
        _weightedDistance(direction, source, best);
  }

  /// Whether [rect1] wins over [rect2] because only it lies straight ahead.
  static bool _beamBeats(
    TraversalDirection direction,
    Rect source,
    Rect rect1,
    Rect rect2,
  ) {
    if (overlapsBeam(direction, source, rect2) ||
        !overlapsBeam(direction, source, rect1)) {
      return false;
    }
    if (!_isFullyBeyond(direction, source, rect2)) return true;
    // Sideways, staying in the row always wins.
    if (direction == .left || direction == .right) return true;
    return _majorDistance(direction, source, rect1) <
        math.max(1, _majorDistanceToFarEdge(direction, source, rect2));
  }

  /// Whether [rect] lies straight ahead of [source].
  static bool overlapsBeam(
    TraversalDirection direction,
    Rect source,
    Rect rect,
  ) => switch (direction) {
    .left || .right => rect.bottom > source.top && rect.top < source.bottom,
    .up || .down => rect.right > source.left && rect.left < source.right,
  };

  static bool _isFullyBeyond(
    TraversalDirection direction,
    Rect source,
    Rect rect,
  ) => switch (direction) {
    .left => source.left >= rect.right,
    .right => source.right <= rect.left,
    .up => source.top >= rect.bottom,
    .down => source.bottom <= rect.top,
  };

  static double _majorDistance(
    TraversalDirection direction,
    Rect source,
    Rect dest,
  ) => math.max(0, switch (direction) {
    .left => source.left - dest.right,
    .right => dest.left - source.right,
    .up => source.top - dest.bottom,
    .down => dest.top - source.bottom,
  });

  static double _majorDistanceToFarEdge(
    TraversalDirection direction,
    Rect source,
    Rect dest,
  ) => switch (direction) {
    .left => source.left - dest.left,
    .right => dest.right - source.right,
    .up => source.top - dest.top,
    .down => dest.bottom - source.bottom,
  };

  static double _weightedDistance(
    TraversalDirection direction,
    Rect source,
    Rect dest,
  ) {
    final major = _majorDistance(direction, source, dest);
    final minor = direction == .left || direction == .right
        ? (source.center.dy - dest.center.dy).abs()
        : (source.center.dx - dest.center.dx).abs();
    return 13 * major * major + minor * minor;
  }

  /// Whether [inner] is a small control on top of [outer], such as the menu
  /// button in the corner of a video card.
  static bool isOnTopOf(Rect inner, Rect outer) {
    final innerArea = inner.width * inner.height;
    if (innerArea <= 0 || innerArea >= outer.width * outer.height * 0.6) {
      return false;
    }
    final overlap = inner.intersect(outer);
    if (overlap.width <= 0 || overlap.height <= 0) return false;
    return overlap.width * overlap.height >= innerArea * 0.6;
  }
}
