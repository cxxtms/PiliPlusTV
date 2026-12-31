import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Lets a remote select what upstream made for touch only.
///
/// Many of its avatars, names and buttons are a plain [GestureDetector], which
/// never takes the focus. Instead of changing each of them, this gives every
/// one on the page a focus node of its own.
class TvTapNode extends FocusNode {
  TvTapNode._(this._element) : super(debugLabel: 'TvTapNode') {
    _attachment = attach(_element);
  }

  final Element _element;
  late final FocusAttachment _attachment;

  static final Map<Element, TvTapNode> _nodes = {};

  GestureDetector? get _detector {
    if (!_element.mounted) return null;
    final widget = _element.widget;
    return widget is GestureDetector ? widget : null;
  }

  void tap() {
    final detector = _detector;
    if (detector?.onTap case final onTap?) {
      onTap();
    } else if (detector?.onTapUp case final onTapUp?) {
      final box = _element.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final local = box.size.center(Offset.zero);
      onTapUp(
        TapUpDetails(
          kind: PointerDeviceKind.touch,
          globalPosition: box.localToGlobal(local),
          localPosition: local,
        ),
      );
    }
  }

  /// Whether there was something to do.
  bool longPress() {
    final onLongPress = _detector?.onLongPress;
    onLongPress?.call();
    return onLongPress != null;
  }

  static bool _isTap(GestureDetector detector) =>
      detector.onTap != null || detector.onTapUp != null;

  /// Drops the nodes of widgets that are gone. Must run before a key reaches
  /// the focus tree: a node there may not belong to a removed widget.
  static void prune() {
    if (_nodes.isEmpty) return;
    final gone = _nodes.values.where((node) {
      final detector = node._detector;
      return detector == null || !_isTap(detector);
    }).toList();
    for (final node in gone) {
      _nodes.remove(node._element);
      node.dispose();
    }
  }

  /// Finds the touch-only widgets below [root].
  static void update(BuildContext root) {
    prune();
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      // Its gestures are the player's; the remote has keys for them.
      if (widget is PLVideoPlayer) return;
      if (widget is GestureDetector && _isTap(widget)) _add(element);
      element.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
  }

  static void _add(Element element) {
    final box = element.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final parent = Focus.maybeOf(
      element,
      scopeOk: true,
      createDependency: false,
    );
    if (parent == null) return;
    if (parent is! FocusScopeNode && parent.canRequestFocus) {
      final outer = parent.context?.findRenderObject();
      // The detector inside a button is the button.
      if (outer is RenderBox &&
          outer.attached &&
          outer.hasSize &&
          !parent.skipTraversal &&
          _area(box) > _area(outer) * 0.6) {
        return;
      }
    }
    final node = _nodes[element] ??= TvTapNode._(element);
    if (node.parent != parent) node._attachment.reparent(parent: parent);
  }

  static double _area(RenderBox box) => box.size.width * box.size.height;

  @override
  void dispose() {
    _attachment.detach();
    super.dispose();
  }
}
