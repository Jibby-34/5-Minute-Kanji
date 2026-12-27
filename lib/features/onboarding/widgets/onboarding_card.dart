import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// The raised card that holds a plan during onboarding.
class OnboardingCard extends StatelessWidget {
  const OnboardingCard({super.key, required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  /// A step lighter than the paper scaffold. No theme token for that.
  static const _fill = Color(0xFFFBF9F5);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: _fill,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: theme.hairline, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            offset: const Offset(0, 2),
            blurRadius: 10,
          ),
        ],
      ),
      child: child,
    );
  }
}
