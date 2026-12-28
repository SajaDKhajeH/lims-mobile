import 'package:flutter/widgets.dart';

/// An endless animation of 1.5 s, the time of the portal's loading animations.
/// It stands still at its start while [animate] is false and when the phone is
/// set to reduce motion.
mixin LoopingAnimation<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  static const period = Duration(milliseconds: 1500);

  late final AnimationController loop = AnimationController(vsync: this, duration: period);

  bool get animate => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      loop.value = 0;
    } else if (!loop.isAnimating) {
      loop.repeat();
    }
  }

  @override
  void dispose() {
    loop.dispose();
    super.dispose();
  }
}
