import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'looping_animation.dart';

/// The portal's primary button with its loading state: the color stays, the
/// label gives way to four blinking dots and taps do nothing.
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.onPressed, this.isBusy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    if (!isBusy) return FilledButton(onPressed: onPressed, child: Text(label));
    return FilledButton(
      onPressed: null,
      style: FilledButton.styleFrom(disabledBackgroundColor: Theme.of(context).colorScheme.primary),
      child: Semantics(label: label, child: const LoadingDots()),
    );
  }
}

class LoadingDots extends StatefulWidget {
  const LoadingDots({super.key});

  @override
  State<LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<LoadingDots> with SingleTickerProviderStateMixin, LoopingAnimation {
  static const _size = 4.0;

  /// Each dot starts 0.2 s after the one before.
  static const _delay = 0.2 / 1.5;

  static final _opacity = TweenSequence<double>([
    for (final (from, to) in [(1.0, 0.5), (0.5, 0.2), (0.2, 0.5), (0.5, 1.0)])
      TweenSequenceItem(
        tween: Tween(begin: from, end: to).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 1,
      ),
  ]);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: loop,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr, // the lightest dot is on the left in the portal
        spacing: _size,
        children: [
          for (final (i, color) in AppColors.loadingDots.indexed)
            Opacity(
              opacity: loop.isAnimating ? _opacity.transform((loop.value - i * _delay) % 1) : 1,
              child: SizedBox.square(
                dimension: _size,
                child: DecoratedBox(decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              ),
            ),
        ],
      ),
    );
  }
}
