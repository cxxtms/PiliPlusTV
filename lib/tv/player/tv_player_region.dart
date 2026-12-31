import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/view/view.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Makes the small video on its page selectable: OK shows it full screen.
class TvPlayerRegion extends StatefulWidget {
  const TvPlayerRegion({super.key, required this.player, this.videoKey});

  final PlPlayerController player;

  /// On the video widget; without it the widget is looked for on the page.
  final GlobalKey? videoKey;

  @override
  State<TvPlayerRegion> createState() => TvPlayerRegionState();
}

class TvPlayerRegionState extends State<TvPlayerRegion> {
  final _node = FocusNode(debugLabel: 'TvPlayerRegion');
  Rect? _rect;

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback(_follow);
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  void focus() => _node.requestFocus();

  /// Stays on the video when the page is laid out anew.
  void _follow(Duration _) {
    if (!mounted) return;
    final rect = _videoRect();
    if (rect != _rect) setState(() => _rect = rect);
    SchedulerBinding.instance.addPostFrameCallback(_follow);
  }

  Rect? _videoRect() {
    final video =
        widget.videoKey?.currentContext?.findRenderObject() ??
        _findVideo()?.findRenderObject();
    final own = context.findRenderObject();
    if (video is! RenderBox ||
        !video.attached ||
        !video.hasSize ||
        video.size.isEmpty) {
      return null;
    }
    if (own is! RenderBox || !own.attached || !own.hasSize) return null;
    return MatrixUtils.transformRect(
      video.getTransformTo(null)
        ..leftMultiply(Matrix4.inverted(own.getTransformTo(null))),
      Offset.zero & video.size,
    );
  }

  Element? _video;

  Element? _findVideo() {
    if (_video?.mounted ?? false) return _video;
    Element? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget is PLVideoPlayer) {
        found = element;
      } else {
        element.visitChildren(visit);
      }
    }

    (context as Element).visitAncestorElements((ancestor) {
      if (ancestor.widget is Stack) {
        ancestor.visitChildren(visit);
        return false;
      }
      return true;
    });
    return _video = found;
  }

  @override
  Widget build(BuildContext context) {
    final rect = _rect;
    return Stack(
      children: [
        if (rect != null)
          Positioned.fromRect(
            rect: rect,
            // Nothing here takes a touch: that is still for the video below.
            child: Actions(
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.player.triggerFullScreen();
                    return null;
                  },
                ),
              },
              child: Focus(focusNode: _node, child: const SizedBox.expand()),
            ),
          ),
      ],
    );
  }
}
