import 'dart:math' as math;

import 'package:PiliPlus/tv/focus/tv_geometry.dart';
import 'package:PiliPlus/tv/focus/tv_tap_targets.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show DefaultTabController, TabBar;

typedef TvTarget = ({FocusNode node, Rect rect});

/// Moves the focus with the direction keys of a remote.
///
/// Flutter's own policy also considers widgets nobody can see: pages kept
/// alive in other tabs, rows scrolled out of other lists, controls that slid
/// off the screen. This one only goes to what is on the screen, or is next in
/// the list the focus is already in.
class TvTraversalPolicy extends ReadingOrderTraversalPolicy {
  TvTraversalPolicy();

  /// What had the focus when a list was scrolled without moving it.
  static FocusNode? _readFrom;

  static const _cardArea = 4000;

  /// Less is only the padding at the end of a list.
  static const _worthScrolling = 32;
  static const _scrollDuration = Duration(milliseconds: 180);

  /// The inherited rules are what this one replaces, history included.
  @override
  // ignore: must_call_super
  bool inDirection(FocusNode currentNode, TraversalDirection direction) {
    final scope = currentNode.nearestScope;
    if (scope == null) return false;
    final current = currentNode is FocusScopeNode ? null : currentNode;
    final source = current == null ? null : rectOf(current);
    if (current == null || source == null || source.isEmpty) {
      return focusFirst(scope);
    }

    final lists = _scrollablesOf(current);
    if (identical(_readFrom, current)) {
      // Back through a text that was scrolled past it, not over all of it.
      for (final list in lists) {
        if (_isAhead(list, source, direction)) {
          return _scroll(current, {list}, direction);
        }
      }
    }
    final all = targetsIn(
      scope,
      from: lists,
    ).where((target) => target.node != current).toList();

    // A wide row can hold buttons of its own: Right goes into the row. So it
    // does with a tall one, such as a comment, that has nothing beside it.
    if (direction == .right &&
        (source.width > source.height * 3 ||
            !all.any(
              (target) =>
                  source.right <= target.rect.left &&
                  TvGeometry.overlapsBeam(direction, source, target.rect),
            ))) {
      final inside =
          all
              .where((target) => TvGeometry.isOnTopOf(target.rect, source))
              .toList()
            ..sort((a, b) => a.rect.left.compareTo(b.rect.left));
      if (inside.isNotEmpty) {
        focus(inside.first.node);
        return true;
      }
    }

    // And Left comes back out of it.
    if (direction == .left) {
      TvTarget? row;
      for (final target in all) {
        if (!TvGeometry.isOnTopOf(source, target.rect)) continue;
        // The innermost, if they are nested.
        if (row == null || TvGeometry.isOnTopOf(target.rect, row.rect)) {
          row = target;
        }
      }
      if (row != null) {
        final sibling = TvGeometry.findNext(
          source,
          all.where((target) => TvGeometry.isOnTopOf(target.rect, row!.rect)),
          (target) => target.rect,
          direction,
        );
        focus((sibling ?? row).node);
        return true;
      }
    }

    final reachable = _withoutOverlaid(
      _notPassed(all, lists, source, direction),
      source,
    ).toList();
    final isVertical = direction == .up || direction == .down;
    final along = lists.where(
      (list) =>
          axisDirectionToAxis(list.axisDirection) ==
          (isVertical ? Axis.vertical : Axis.horizontal),
    );
    bool isIn(ScrollableState list, TvTarget target) =>
        _scrollablesOf(target.node).contains(list);
    TvTarget? findIn(Iterable<TvTarget> targets) => TvGeometry.findNext(
      source,
      targets,
      (target) => target.rect,
      direction,
    );

    var next = findIn(reachable);
    if (!isVertical && along.isNotEmpty) {
      // A row to go through: what is in it comes first, and at its end only
      // what is right beside it.
      final row = along.first;
      final inRow = findIn(reachable.where((target) => isIn(row, target)));
      if (inRow != null) {
        next = inRow;
      } else if (next != null &&
          !TvGeometry.overlapsBeam(direction, source, next.rect)) {
        next = null;
      }
    }
    // The next one may not be there yet, while the list still catches up with
    // a key that is held down. That is no reason to leave the list.
    for (final list in along) {
      if (next != null && isIn(list, next)) break;
      if (_distanceLeft(list, direction) < _worthScrolling) continue;
      return _catchUp(current, list, direction);
    }
    if (next != null && isVertical) {
      if (!TvGeometry.overlapsBeam(direction, source, next.rect)) {
        next = _closestRelative(current, source, reachable, direction);
      }
      if (next != null) next = _openTab(current, next, all) ?? next;
    }
    if (next != null) {
      focus(next.node);
      return true;
    }
    return _scroll(current, lists, direction);
  }

  /// With nothing straight above or below, the same part of the page wins over
  /// what is merely near: the tabs above a grid, not the bar on its left.
  static TvTarget? _closestRelative(
    FocusNode current,
    Rect source,
    List<TvTarget> targets,
    TraversalDirection direction,
  ) {
    final ancestors = <Element>{};
    current.context?.visitAncestorElements((element) {
      ancestors.add(element);
      return true;
    });
    var deepest = -1;
    final relatives = <TvTarget>[];
    for (final target in targets) {
      // Something beside it that merely sticks out a little does not count.
      final middle = target.rect.center.dy;
      if (direction == .up ? middle >= source.top : middle <= source.bottom) {
        continue;
      }
      var depth = -1;
      target.node.context?.visitAncestorElements((element) {
        if (!ancestors.contains(element)) return true;
        depth = element.depth;
        return false;
      });
      if (depth < deepest) continue;
      if (depth > deepest) relatives.clear();
      deepest = depth;
      relatives.add(target);
    }
    return TvGeometry.findNext(
      source,
      relatives,
      (target) => target.rect,
      direction,
    );
  }

  /// Coming to a tab bar from above or below, the open tab is the place to be.
  static TvTarget? _openTab(
    FocusNode current,
    TvTarget next,
    List<TvTarget> targets,
  ) {
    final bar = _tabBarOf(next.node);
    if (bar == null || _tabBarOf(current) == bar) return null;
    final controller =
        (bar.widget as TabBar).controller ?? DefaultTabController.maybeOf(bar);
    final tabs =
        targets.where((target) => _tabBarOf(target.node) == bar).toList()
          ..sort((a, b) => a.rect.left.compareTo(b.rect.left));
    // Some may be scrolled away: then there is no telling which is which.
    if (controller == null || tabs.length != controller.length) return null;
    return tabs[controller.index];
  }

  static Element? _tabBarOf(FocusNode node) {
    Element? bar;
    node.context?.visitAncestorElements((element) {
      if (element.widget is! TabBar) return true;
      bar = element;
      return false;
    });
    return bar;
  }

  /// Controls on top of others are left out: they are reached through the
  /// widget they sit on (Right in a row, a long press of OK on a card).
  static Iterable<TvTarget> _withoutOverlaid(
    List<TvTarget> targets,
    Rect source,
  ) => targets.where((target) {
    // Already on such a control: its neighbours on the same widget count.
    for (final other in targets) {
      if (identical(other, target)) continue;
      if (TvGeometry.isOnTopOf(target.rect, other.rect) &&
          !TvGeometry.isOnTopOf(source, other.rect)) {
        return false;
      }
    }
    return !TvGeometry.isOnTopOf(target.rect, source);
  });

  /// Everything in [scope] the remote can go to right now.
  static List<TvTarget> targetsIn(
    FocusScopeNode scope, {
    Set<ScrollableState> from = const {},
  }) {
    final context = scope.context;
    if (context == null) return const [];
    final screen = Offset.zero & screenSize(context);
    final viewports = {for (final list in from) ?_viewportOf(list)};
    // Dialogs that lie over the navigator share the outermost scope with the
    // whole app: there, only what is in the scope itself counts.
    final outermost =
        context.findAncestorWidgetOfExactType<Navigator>() == null;
    TvTapNode.update(context);
    final targets = <TvTarget>[];
    for (final node in scope.traversalDescendants) {
      if (node is FocusScopeNode || !node.canRequestFocus) continue;
      if (outermost && node.nearestScope != scope) continue;
      final rect = rectOf(node);
      if (rect == null || rect.isEmpty || coversScreen(rect, screen)) continue;
      // Large areas that take a tap only close or dismiss something.
      if (node is TvTapNode &&
          rect.width * rect.height > screen.width * screen.height * 0.45) {
        continue;
      }
      final box = node.context!.findRenderObject()! as RenderBox;
      final visible = _visibleRect(box, viewports)?.intersect(screen);
      if (visible == null || visible.width < 2 || visible.height < 2) continue;
      targets.add((node: node, rect: rect));
    }
    return targets;
  }

  static Size screenSize(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MediaQuery>()?.data.size ??
      const Size(960, 540);

  /// Wrappers that only listen for keys cover the whole page; they are no
  /// place to go to.
  static bool coversScreen(Rect rect, Rect screen) =>
      rect.width >= screen.width * 0.85 && rect.height >= screen.height * 0.75;

  /// The part of [box] that can be seen, or null if it is hidden, scrolled
  /// away or can't be used now. All of a list in [viewports] counts as
  /// visible, because the focus can scroll it.
  static Rect? _visibleRect(RenderBox box, Set<RenderObject> viewports) {
    var rect = Offset.zero & box.size;
    RenderObject child = box;
    var parent = child.parent;
    while (parent != null && parent is! RenderView) {
      if (!parent.paintsChild(child)) return null;
      // A list ignores touches while it scrolls. Keys go on.
      if (parent is RenderIgnorePointer &&
          parent.ignoring &&
          child is! RenderAbstractViewport) {
        return null;
      }
      if (parent is RenderAbsorbPointer && parent.absorbing) return null;
      if (viewports.contains(parent)) {
        rect = Offset.zero & (parent as RenderBox).size;
      } else {
        final transform = Matrix4.identity();
        parent.applyPaintTransform(child, transform);
        rect = MatrixUtils.transformRect(transform, rect);
        final clip = parent.describeApproximatePaintClip(child);
        if (clip != null) rect = rect.intersect(clip);
        if (rect.width <= 0 || rect.height <= 0) return null;
      }
      child = parent;
      parent = child.parent;
    }
    return rect;
  }

  static RenderObject? _viewportOf(ScrollableState list) {
    RenderObject? viewport;
    void visit(RenderObject object) {
      if (viewport != null) return;
      if (object is RenderAbstractViewport) {
        viewport = object;
      } else {
        object.visitChildren(visit);
      }
    }

    list.context.findRenderObject()?.visitChildren(visit);
    return viewport;
  }

  static Set<ScrollableState> _scrollablesOf(FocusNode node) {
    final lists = <ScrollableState>{};
    var list = node.context?.findAncestorStateOfType<ScrollableState>();
    while (list != null) {
      // The pages beside this one belong to other tabs.
      final isPages = list.position.hasPixels && list.position is PageMetrics;
      if (!isPages) lists.add(list);
      list = list.context.findAncestorStateOfType<ScrollableState>();
    }
    return lists;
  }

  static Rect? rectOf(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    return rect.isFinite ? rect : null;
  }

  /// Focuses the first thing worth going to in [scope]: the content of the
  /// page rather than its title bar, or what is nearest to [near].
  static bool focusFirst(
    FocusScopeNode scope, {
    Rect? near,
    bool contentOnly = false,
  }) {
    final targets = targetsIn(scope);
    if (targets.isEmpty) return false;
    if (near != null) {
      targets.sort(
        (a, b) => (a.rect.center - near.center).distanceSquared.compareTo(
          (b.rect.center - near.center).distanceSquared,
        ),
      );
      focus(targets.first.node, scroll: false);
      return true;
    }
    final content = targets.where((target) {
      // While more may come: a card or a row, not an icon above them.
      if (contentOnly && target.rect.width * target.rect.height < _cardArea) {
        return false;
      }
      final list = target.node.context
          ?.findAncestorStateOfType<ScrollableState>();
      return list != null &&
          axisDirectionToAxis(list.axisDirection) == .vertical;
    }).toList();
    if (content.isEmpty && contentOnly) return false;
    final pool = content.isEmpty ? targets : content;
    final top = pool.map((target) => target.rect.top).reduce(math.min);
    // The leftmost of the first row, give or take uneven padding.
    final first = pool
        .where((target) => target.rect.top - top <= 8)
        .reduce((a, b) => a.rect.left <= b.rect.left ? a : b);
    focus(first.node, scroll: false);
    return true;
  }

  static void focus(FocusNode node, {bool scroll = true}) {
    _readFrom = null;
    node.requestFocus();
    final context = node.context;
    if (!scroll || context == null) return;
    // Keep the focused row in the middle, so the next one is visible too.
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: _scrollDuration,
      curve: Curves.easeOut,
    );
  }

  /// The focus may have been scrolled out of its list, such as when reading a
  /// text. Seen from there, what is above the list is below: leave that out.
  static List<TvTarget> _notPassed(
    List<TvTarget> targets,
    Set<ScrollableState> lists,
    Rect source,
    TraversalDirection direction,
  ) {
    var left = targets;
    for (final list in lists) {
      final area = _areaOf(list);
      if (area == null || area.overlaps(source)) continue;
      left = left
          .where(
            (target) =>
                _scrollablesOf(target.node).contains(list) ||
                TvGeometry.isCandidate(area, target.rect, direction),
          )
          .toList();
    }
    return left;
  }

  static Rect? _areaOf(ScrollableState list) {
    final box = list.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  /// Whether [source] is out of sight where [list] scrolls to in [direction].
  static bool _isAhead(
    ScrollableState list,
    Rect source,
    TraversalDirection direction,
  ) {
    final area = _areaOf(list);
    if (area == null) return false;
    return switch (direction) {
      .up => source.bottom <= area.top,
      .down => source.top >= area.bottom,
      .left => source.right <= area.left,
      .right => source.left >= area.right,
    };
  }

  /// How far [list] can still scroll in [direction].
  static double _distanceLeft(
    ScrollableState list,
    TraversalDirection direction,
  ) {
    final position = list.position;
    if (!position.hasContentDimensions || !position.hasPixels) return 0;
    final forward = direction == .down || direction == .right;
    return forward != axisDirectionIsReversed(list.axisDirection)
        ? position.maxScrollExtent - position.pixels
        : position.pixels - position.minScrollExtent;
  }

  /// Brings [list] to where the focus already is, then goes on from there. If
  /// it is there, or has been scrolled further, it scrolls on.
  bool _catchUp(
    FocusNode current,
    ScrollableState list,
    TraversalDirection direction,
  ) {
    final position = list.position;
    final box = current.context?.findRenderObject();
    final viewport = _viewportOf(list);
    if (box == null || viewport is! RenderAbstractViewport) {
      return _scroll(current, {list}, direction);
    }
    final target = viewport
        .getOffsetToReveal(box, 0.5)
        .offset
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    final forward =
        (direction == .down || direction == .right) !=
        axisDirectionIsReversed(list.axisDirection);
    final behind = forward
        ? target - position.pixels
        : position.pixels - target;
    if (behind < 1) return _scroll(current, {list}, direction);
    position.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current.hasPrimaryFocus) inDirection(current, direction);
    });
    return true;
  }

  /// Nothing to go to: scroll on, e.g. through a long text.
  static bool _scroll(
    FocusNode current,
    Set<ScrollableState> lists,
    TraversalDirection direction,
  ) {
    final axis = direction == .up || direction == .down
        ? Axis.vertical
        : Axis.horizontal;
    final forward = direction == .down || direction == .right;
    for (final list in lists) {
      if (axisDirectionToAxis(list.axisDirection) != axis) continue;
      final position = list.position;
      if (!position.hasContentDimensions) continue;
      final reversed = axisDirectionIsReversed(list.axisDirection);
      final step = position.viewportDimension * 0.5;
      final target = (position.pixels + (forward != reversed ? step : -step))
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((target - position.pixels).abs() < 1) continue;
      _readFrom = current;
      position.animateTo(
        target,
        duration: _scrollDuration,
        curve: Curves.easeOut,
      );
      return true;
    }
    return false;
  }
}
