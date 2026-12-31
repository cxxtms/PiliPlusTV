import 'package:PiliPlus/tv/focus/tv_geometry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Rect? next(Rect source, List<Rect> others, TraversalDirection direction) =>
    TvGeometry.findNext(source, others, (rect) => rect, direction);

void main() {
  const card = Size(200, 120);
  Rect at(double left, double top) => Offset(left, top) & card;

  group('grid of cards', () {
    final grid = [
      for (var row = 0; row < 3; row++)
        for (var column = 0; column < 4; column++) at(column * 220, row * 140),
    ];

    test('each key goes to the neighbour', () {
      final center = grid[5];
      expect(next(center, grid, TraversalDirection.left), grid[4]);
      expect(next(center, grid, TraversalDirection.right), grid[6]);
      expect(next(center, grid, TraversalDirection.up), grid[1]);
      expect(next(center, grid, TraversalDirection.down), grid[9]);
    });

    test('nothing past the edge', () {
      expect(next(grid[3], grid, TraversalDirection.right), isNull);
      expect(next(grid[0], grid, TraversalDirection.up), isNull);
    });
  });

  test('sideways stays in the row, however far the next one is', () {
    final source = at(0, 200);
    final sameRow = at(700, 210);
    final nearerButLower = at(210, 340);
    expect(
      next(source, [nearerButLower, sameRow], TraversalDirection.right),
      sameRow,
    );
  });

  test('down from a wide row finds a small button that is not centred', () {
    const row = Rect.fromLTWH(0, 0, 900, 60);
    const button = Rect.fromLTWH(20, 80, 80, 40);
    expect(next(row, [button], TraversalDirection.down), button);
  });

  test('a menu button in the corner lies on its card', () {
    const video = Rect.fromLTWH(0, 0, 200, 180);
    const menu = Rect.fromLTWH(165, 145, 32, 32);
    expect(TvGeometry.isOnTopOf(menu, video), isTrue);
    expect(TvGeometry.isOnTopOf(video, menu), isFalse);
    expect(TvGeometry.isOnTopOf(at(220, 0), video), isFalse);
  });
}
