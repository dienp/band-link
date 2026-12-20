import 'package:flutter/widgets.dart';

/// Keep touch and trackpad physics native. Interpolate discrete wheel ticks
/// and accumulate their destinations so fast wheel turns don't lose distance.
class CompanionScrollController extends ScrollController {
  bool reduceMotion = false;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _WheelPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    controller: this,
  );

  void returnToTop() {
    if (!hasClients) return;
    if (reduceMotion) {
      jumpTo(0);
    } else {
      animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }
}

class _WheelPosition extends ScrollPositionWithSingleContext {
  final CompanionScrollController controller;
  _WheelPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.controller,
  });

  double? _target;
  int _generation = 0;

  @override
  void pointerScroll(double delta) {
    final ticket = ++_generation;
    if (controller.reduceMotion || delta.abs() < 18) {
      _target = null;
      super.pointerScroll(delta);
      return;
    }
    var base = _target ?? pixels;
    if ((base - pixels) * delta < 0) base = pixels;
    final end = (base + delta)
        .clamp(minScrollExtent, maxScrollExtent)
        .toDouble();
    _target = end;
    animateTo(
      end,
      duration: const Duration(milliseconds: 165),
      curve: Curves.easeOutCubic,
    ).whenComplete(() {
      if (_generation == ticket) _target = null;
    });
  }
}
