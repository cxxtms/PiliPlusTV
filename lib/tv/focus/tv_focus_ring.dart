import 'package:PiliPlus/tv/focus/tv_key_owner.dart';
import 'package:PiliPlus/tv/focus/tv_tap_targets.dart';
import 'package:PiliPlus/tv/focus/tv_traversal.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A frame around whatever has the focus, on every page.
///
/// Upstream's widgets show the focus as a faint tint, or not at all behind a
/// picture. Drawing the frame on top of everything instead needs no change to
/// any of them.
class TvFocusRing extends StatefulWidget {
  const TvFocusRing({super.key, required this.color});

  final Color color;

  @override
  State<TvFocusRing> createState() => _TvFocusRingState();
}

class _TvFocusRingState extends State<TvFocusRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
  );
  final ValueNotifier<Rect?> _rect = ValueNotifier(null);
  FocusNode? _node;
  Rect? _from;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChange);
    // After every frame: the focused widget also moves when its list scrolls.
    // Costs nothing while nothing is drawn.
    SchedulerBinding.instance.addPersistentFrameCallback(_onFrame);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChange);
    _move.dispose();
    _rect.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    final node = FocusManager.instance.primaryFocus;
    if (node == _node) return;
    _node = node;
    _from = _rect.value;
    if (_from != null) _move.forward(from: 0);
    SchedulerBinding.instance.scheduleFrame();
  }

  void _onFrame(Duration _) {
    if (!mounted) return;
    // This frame may have removed widgets that had a node.
    TvTapNode.prune();
    var rect = _targetRect();
    final from = _from;
    if (rect != null && from != null && _move.isAnimating) {
      rect = Rect.lerp(from, rect, Curves.easeOut.transform(_move.value));
    }
    if (rect == _rect.value) return;
    // The frame is being finished: draw the new place in the next one.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rect.value = rect;
    });
  }

  Rect? _targetRect() {
    final node = _node;
    if (node == null || node is FocusScopeNode || !node.hasPrimaryFocus) {
      return null;
    }
    // A full-screen video uses the keys itself: nothing is selected.
    if (TvKeyOwner.isInCharge) return null;
    final rect = TvTraversalPolicy.rectOf(node);
    if (rect == null || rect.isEmpty) return null;
    final screen = Offset.zero & TvTraversalPolicy.screenSize(context);
    if (TvTraversalPolicy.coversScreen(rect, screen)) return null;
    return rect.overlaps(screen) ? rect : null;
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _RingPainter(_rect, widget.color),
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.rect, this.color) : super(repaint: rect);

  final ValueNotifier<Rect?> rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = this.rect.value;
    if (rect == null) return;
    // Stay on the screen when the widget touches its edge.
    final ring = rect.inflate(2).intersect((Offset.zero & size).deflate(2));
    if (ring.width <= 0 || ring.height <= 0) return;
    final radius = Radius.circular(
      ring.shortestSide <= 56 && ring.longestSide <= 64
          ? ring.shortestSide / 2
          : 12,
    );
    final shape = RRect.fromRectAndRadius(ring, radius);
    canvas
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..color = const Color(0x99000000),
      )
      ..drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = color,
      );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) => oldDelegate.color != color;
}
