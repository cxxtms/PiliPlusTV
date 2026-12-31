import 'dart:async';

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/tv/cast/tv_cast_service.dart';
import 'package:PiliPlus/tv/focus/tv_focus_ring.dart';
import 'package:PiliPlus/tv/focus/tv_geometry.dart';
import 'package:PiliPlus/tv/focus/tv_key_owner.dart';
import 'package:PiliPlus/tv/focus/tv_tap_targets.dart';
import 'package:PiliPlus/tv/focus/tv_traversal.dart';
import 'package:PiliPlus/tv/tv_mode.dart';
import 'package:PiliPlus/tv/tv_route.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Makes the whole app usable with a remote. Wraps the navigator and the
/// dialogs that lie over it.
///
/// - direction keys: [TvTraversalPolicy]
/// - OK: activates the focused widget; held down, opens its menu
/// - there is always a focused widget, also on a page that just opened or
///   whose list was reloaded
class TvShell extends StatefulWidget {
  const TvShell({super.key, required this.child});

  final Widget child;

  static final okKeys = {
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.gameButtonA,
  };

  static const longPress = Duration(milliseconds: 500);

  @override
  State<TvShell> createState() => _TvShellState();
}

extension TvShellBuilder on TransitionBuilder {
  /// As it is on phones, inside a [TvShell] on a TV.
  TransitionBuilder get inTvShell => !TvMode.enabled
      ? this
      : (_, child) => TvShell(
          child: Builder(builder: (context) => this(context, child)),
        );
}

class _TvShellState extends State<TvShell> {
  static const _contentWait = Duration(seconds: 3);

  final _policy = TvTraversalPolicy();
  late final Map<Type, Action<Intent>> _actions = {
    DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
      onInvoke: (intent) => _move(intent.direction),
    ),
  };

  Timer? _focusTimer;
  FocusScopeNode? _lastScope;
  Rect? _lastRect;
  DateTime _scopeSince = DateTime.now();

  bool _isHeld = false;
  bool _okDown = false;
  Timer? _okTimer;

  @override
  void initState() {
    super.initState();
    FocusManager.instance
      ..highlightStrategy = FocusHighlightStrategy.alwaysTraditional
      ..addEarlyKeyEventHandler(_onKey);
    if (TvMode.enabled) TvCastService.instance.init();
    _focusTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _ensureFocus(),
    );
  }

  @override
  void dispose() {
    _focusTimer?.cancel();
    _okTimer?.cancel();
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  // ---- focus ---- //

  FocusNode? get _focused {
    final node = FocusManager.instance.primaryFocus;
    if (node == null || node is FocusScopeNode) return null;
    // A dialog that is fading away is no place to be.
    if (!hasSmartDialog && !_isInPage(node)) return null;
    final rect = TvTraversalPolicy.rectOf(node);
    if (rect == null || rect.isEmpty) return null;
    final screen = Offset.zero & TvTraversalPolicy.screenSize(node.context!);
    return TvTraversalPolicy.coversScreen(rect, screen) ? null : node;
  }

  static bool _isInPage(FocusNode? node) =>
      node?.context?.findAncestorStateOfType<NavigatorState>() != null;

  FocusScopeNode? get _outerScope => FocusScope.of(context);

  /// Where the focus belongs. What was open above the pages, such as a dialog
  /// of SmartDialog, leaves it up there when it closes.
  FocusScopeNode? _scopeOf(FocusNode? primary) {
    final scope = primary is FocusScopeNode ? primary : primary?.nearestScope;
    if (hasSmartDialog || _isInPage(scope)) return scope;
    final page = topRoute?.subtreeContext;
    return page == null ? scope : FocusScope.of(page, createDependency: false);
  }

  void _ensureFocus() {
    if (!mounted) return;
    TvTapNode.prune();
    final focused = _focused;

    if (hasSmartDialog) {
      final outer = _outerScope;
      if (outer != null && (focused == null || _isInPage(focused))) {
        TvTraversalPolicy.focusFirst(outer);
      }
      return;
    }

    if (TvKeyOwner.isInCharge) return;

    if (focused != null) {
      _lastScope = focused.nearestScope;
      _lastRect = TvTraversalPolicy.rectOf(focused);
      return;
    }

    final scope = _scopeOf(FocusManager.instance.primaryFocus);
    if (scope == null) return;
    if (scope == _lastScope && _lastRect != null) {
      // What had the focus is gone, e.g. the list was reloaded.
      TvTraversalPolicy.focusFirst(scope, near: _lastRect);
      return;
    }
    if (scope != _lastScope) {
      _lastScope = scope;
      _lastRect = null;
      _scopeSince = DateTime.now();
    }
    // A page that is still loading: wait for its content for a while, rather
    // than going to its title bar.
    TvTraversalPolicy.focusFirst(
      scope,
      contentOnly: DateTime.now().difference(_scopeSince) < _contentWait,
    );
  }

  static const _repeatEvery = Duration(milliseconds: 80);
  DateTime _lastMove = DateTime(0);

  void _move(TraversalDirection direction) {
    // A held key repeats faster than a slow TV can scroll.
    final now = DateTime.now();
    if (_isHeld && now.difference(_lastMove) < _repeatEvery) return;
    _lastMove = now;
    final focused = _focused;
    if (focused == null) {
      final scope = _scopeOf(FocusManager.instance.primaryFocus);
      if (scope != null) {
        TvTraversalPolicy.focusFirst(
          scope,
          near: scope == _lastScope ? _lastRect : null,
        );
      }
      return;
    }
    _policy.inDirection(focused, direction);
  }

  // ---- keys ---- //

  KeyEventResult _onKey(KeyEvent event) {
    TvTapNode.prune();
    _isHeld = event is KeyRepeatEvent;
    // A full-screen video has its own use for every key.
    final owner = TvKeyOwner.current;
    if (owner != null && !hasSmartDialog && owner.onTvKey(event) == .handled) {
      return .handled;
    }
    final key = event.logicalKey;
    final primary = FocusManager.instance.primaryFocus;
    final editable = primary?.context
        ?.findAncestorStateOfType<EditableTextState>();

    if (editable != null) {
      // Up and Down leave the text field; the rest is for typing.
      if (event is! KeyUpEvent &&
          (key == .arrowUp || key == .arrowDown) &&
          editable.widget.maxLines == 1) {
        _move(key == .arrowUp ? .up : .down);
        return .handled;
      }
      if (key == .select) {
        if (event is KeyDownEvent) editable.requestKeyboard();
        return .handled;
      }
      return .ignored;
    }

    if (TvShell.okKeys.contains(key)) {
      _onOk(event);
      return .handled;
    }
    if (event is KeyDownEvent) {
      switch (key) {
        case .contextMenu:
          _openMenu();
          return .handled;
        case .mediaPlayPause || .mediaPlay || .mediaPause:
          final player = PlPlayerController.instance;
          final video = player?.videoPlayerController;
          if (video == null || video.disposed) return .ignored;
          // Play and Pause are two keys on some remotes: neither toggles.
          if (key == .mediaPlayPause ||
              video.state.playing == (key == .mediaPause)) {
            player!.onDoubleTapCenter();
          }
          return .handled;
      }
    }
    return .ignored;
  }

  void _onOk(KeyEvent event) {
    switch (event) {
      case KeyDownEvent():
        _okDown = true;
        _okTimer?.cancel();
        _okTimer = Timer(TvShell.longPress, () {
          _okDown = false;
          if (!mounted || TvKeyOwner.isInCharge) return;
          _openMenu();
        });
      case KeyUpEvent():
        _okTimer?.cancel();
        if (!_okDown) return;
        _okDown = false;
        final node = _focused;
        if (node == null) {
          _ensureFocus();
        } else {
          _activate(node);
        }
      case _:
    }
  }

  void _activate(FocusNode node) {
    if (node is TvTapNode) {
      node.tap();
      return;
    }
    final context = node.context;
    if (context == null) return;
    if (Actions.maybeFind<ActivateIntent>(context) != null) {
      Actions.maybeInvoke(context, const ActivateIntent());
    } else {
      _touch(node);
    }
  }

  /// The menu button on the focused widget if it has one, else a long touch.
  void _openMenu() {
    final node = _focused;
    if (node == null) return;
    final scope = node.nearestScope;
    final rect = TvTraversalPolicy.rectOf(node);
    if (scope == null || rect == null) return;
    if (node is TvTapNode && node.longPress()) return;
    for (final target in TvTraversalPolicy.targetsIn(scope).reversed) {
      // A name or an avatar on the card is not its menu.
      if (target.node != node &&
          target.node is! TvTapNode &&
          TvGeometry.isOnTopOf(target.rect, rect)) {
        _activate(target.node);
        return;
      }
    }
    _touch(node, hold: kLongPressTimeout + const Duration(milliseconds: 100));
  }

  static int _pointer = 0x7f000000;

  /// For widgets that only know touch.
  void _touch(FocusNode node, {Duration? hold}) {
    final position = TvTraversalPolicy.rectOf(node)?.center;
    if (position == null) return;
    final pointer = _pointer++;
    final viewId = View.of(context).viewId;
    GestureBinding.instance.handlePointerEvent(
      PointerDownEvent(viewId: viewId, pointer: pointer, position: position),
    );
    void up() => GestureBinding.instance.handlePointerEvent(
      PointerUpEvent(viewId: viewId, pointer: pointer, position: position),
    );
    if (hold == null) {
      up();
    } else {
      Timer(hold, up);
    }
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
    // Sliders then use only Left and Right, so Up and Down can leave them.
    data: MediaQuery.of(context).copyWith(navigationMode: .directional),
    child: FocusTraversalGroup(
      policy: _policy,
      child: Actions(
        actions: _actions,
        child: Stack(
          fit: .expand,
          children: [
            widget.child,
            TvFocusRing(color: ColorScheme.of(context).primary),
          ],
        ),
      ),
    ),
  );
}
