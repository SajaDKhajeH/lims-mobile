import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// An endless animation of 1.5 s, the time of the portal's loading animations.
/// It stands still at its start while [animate] is false and when the phone is
/// set to reduce motion.
mixin LoopingAnimation<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  static const period = Duration(milliseconds: 1500);

  /// On iOS the animation moves 15 times a second instead of with every frame.
  /// Over a WebView each frame is work for the main thread and the system. On a
  /// busy phone that left no time for WebKit's low-priority threads, and the
  /// portal did not open at all (simulator and emulated iPhone, 2026-12-31).
  static const iosStep = Duration(milliseconds: 65);
  Timer? _steps;

  late final AnimationController loop = AnimationController(vsync: this, duration: period);

  bool get animate => true;

  bool get isMoving => _steps != null || loop.isAnimating;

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
      _steps?.cancel();
      _steps = null;
      loop.value = 0;
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      _steps ??= Timer.periodic(iosStep, (_) {
        loop.value = (loop.value + iosStep.inMicroseconds / period.inMicroseconds) % 1;
      });
    } else if (!loop.isAnimating) {
      loop.repeat();
    }
  }

  @override
  void dispose() {
    _steps?.cancel();
    loop.dispose();
    super.dispose();
  }
}
