import 'dart:async';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trideta_v2/theme/t.dart';

/// The admin dashboard's slide strip: a swipeable row of cards that moves on
/// by itself every few seconds, with pill dots under it. Shared by the setup
/// guide carousel and the ads carousel so both look and behave the same.
class AutoSlideCarousel extends StatefulWidget {
  final List<Widget> children;

  /// The least height of the strip. It grows to fit its tallest card (a long
  /// announcement, or large text set on the phone), so nothing spills out.
  final double height;
  final Duration interval;
  final bool autoSlide;
  final ValueChanged<int>? onPageChanged;

  const AutoSlideCarousel({
    super.key,
    required this.children,
    this.height = 112,
    this.interval = const Duration(seconds: 6),
    this.autoSlide = true,
    this.onPageChanged,
  });

  @override
  State<AutoSlideCarousel> createState() => _AutoSlideCarouselState();
}

class _AutoSlideCarouselState extends State<AutoSlideCarousel> {
  final _controller = PageController();
  int _page = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(covariant AutoSlideCarousel old) {
    super.didUpdateWidget(old);
    if (_page >= widget.children.length && widget.children.isNotEmpty) {
      _page = widget.children.length - 1;
    }
    if (old.autoSlide != widget.autoSlide || old.interval != widget.interval) _restart();
  }

  void _restart() {
    _timer?.cancel();
    if (!widget.autoSlide) return;
    _timer = Timer.periodic(widget.interval, (_) {
      if (!_controller.hasClients || widget.children.length < 2) return;
      final next = (_page + 1) % widget.children.length;
      _controller.animateToPage(next, duration: const Duration(milliseconds: 600), curve: Curves.fastOutSlowIn);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();
    final d = TD.dark(context);
    return Column(
      children: [
        _TallestStrip(
          minHeight: widget.height,
          children: [
            NotificationListener<ScrollStartNotification>(
            // A swipe by the user restarts the countdown so the strip does
            // not jump away right after they move it.
            onNotification: (n) {
              if (n.dragDetails != null) _restart();
              return false;
            },
            child: PageView.builder(
              controller: _controller,
              onPageChanged: (i) {
                setState(() => _page = i);
                widget.onPageChanged?.call(i);
              },
              itemCount: widget.children.length,
              itemBuilder: (context, i) => widget.children[i],
            ),
          ),
            // Unseen copies, only measured: they set the strip's height and
            // take no taps, focus, paint or animation time.
            for (final c in widget.children)
              TickerMode(enabled: false, child: ExcludeFocus(child: c)),
          ],
        ),
        if (widget.children.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(widget.children.length, (i) {
              final on = _page == i;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                height: 6,
                width: on ? 22 : 6,
                decoration: BoxDecoration(
                  color: on ? TD.ink(d) : (d ? const Color(0xFF3A3B40) : const Color(0xFFD7D9DE)),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }
}

/// Shows its first child (the strip), as tall as the tallest of the others
/// (unseen copies of the cards) and at least [minHeight]. The copies are laid
/// out to be measured but never painted, tapped, read out or found by tests.
class _TallestStrip extends MultiChildRenderObjectWidget {
  final double minHeight;
  const _TallestStrip({required this.minHeight, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTallestStrip(minHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderTallestStrip renderObject) {
    renderObject.minHeight = minHeight;
  }

  @override
  MultiChildRenderObjectElement createElement() => _TallestStripElement(this);
}

class _TallestStripElement extends MultiChildRenderObjectElement {
  _TallestStripElement(super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    if (children.isNotEmpty) visitor(children.first);
  }
}

class _StripParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderTallestStrip extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StripParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StripParentData> {
  _RenderTallestStrip(this._minHeight);

  double _minHeight;
  set minHeight(double v) {
    if (v == _minHeight) return;
    _minHeight = v;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StripParentData) child.parentData = _StripParentData();
  }

  @override
  void performLayout() {
    final strip = firstChild;
    final bounded = constraints.hasBoundedWidth;
    double w = bounded ? constraints.maxWidth : 0;
    double h = _minHeight;
    final measure = bounded
        ? BoxConstraints(minWidth: w, maxWidth: w)
        : const BoxConstraints();
    var c = strip == null ? null : childAfter(strip);
    while (c != null) {
      c.layout(measure, parentUsesSize: true);
      if (c.size.height > h) h = c.size.height;
      if (!bounded && c.size.width > w) w = c.size.width;
      c = childAfter(c);
    }
    final s = constraints.constrain(Size(w, h));
    strip?.layout(BoxConstraints.tight(s));
    size = s;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final strip = firstChild;
    if (strip != null) context.paintChild(strip, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final strip = firstChild;
    return strip != null && strip.hitTest(result, position: position);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final strip = firstChild;
    if (strip != null) visitor(strip);
  }
}
