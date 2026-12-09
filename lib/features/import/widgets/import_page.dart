import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';

/// A step lighter than the paper scaffold. Same lift as the welcome card.
Color importCardFill(ThemeData theme) {
  if (theme.brightness == Brightness.dark) return theme.cardWash;
  return const Color(0xFFFBF9F5);
}

/// Import screen frame: step indicator, title, scrolling body, optional actions.
class ImportPage extends StatelessWidget {
  const ImportPage({
    super.key,
    required this.step,
    required this.title,
    required this.onBack,
    required this.child,
    this.subtitle,
    this.footer,
    this.onStepSelected,
  });

  /// 1 Source, 2 Details, 3 Review.
  final int step;
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget child;
  final Widget? footer;
  final ValueChanged<int>? onStepSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottom = footer;

    return Scaffold(
      body: SafeArea(
        bottom: bottom == null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: ImportStepIndicator(
                step: step,
                onSelected: onStepSelected,
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(4, step == 1 ? 28 : 12, 24, 0),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: onBack,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left, size: 28),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (subtitle != null)
              Padding(
                padding: EdgeInsets.fromLTRB(56, step == 1 ? 36 : 4, 24, 0),
                child: Text(
                  subtitle!,
                  style: step == 1
                      ? theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.82,
                          ),
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        )
                      : theme.textTheme.bodyLarge?.copyWith(
                          color: theme.mutedText,
                          height: 1.4,
                        ),
                ),
              ),
            SizedBox(height: step == 1 ? 32 : 16),
            Expanded(child: child),
            if (bottom != null) _ImportFooter(child: bottom),
          ],
        ),
      ),
    );
  }
}

class _ImportFooter extends StatelessWidget {
  const _ImportFooter({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 4, 24, 12 + bottom),
      child: child,
    );
  }
}

/// Source, Details, Review. Completed steps can be tapped to go back.
class ImportStepIndicator extends StatelessWidget {
  const ImportStepIndicator({super.key, required this.step, this.onSelected});

  final int step;
  final ValueChanged<int>? onSelected;

  static const _labels = ['Source', 'Details', 'Review'];

  @override
  Widget build(BuildContext context) {
    Widget chip(int index) {
      return _StepChip(
        number: index + 1,
        label: _labels[index],
        active: step == index + 1,
        enabled: onSelected != null && index + 1 < step,
        onTap: onSelected == null || index + 1 >= step
            ? null
            : () => onSelected!(index + 1),
      );
    }

    return Row(
      children: [
        Expanded(child: chip(0)),
        const SizedBox(width: 4),
        Expanded(child: chip(1)),
        const SizedBox(width: 4),
        Expanded(child: chip(2)),
      ],
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.number,
    required this.label,
    required this.active,
    required this.enabled,
    this.onTap,
  });

  final int number;
  final String label;
  final bool active;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final labelStyle = theme.textTheme.labelLarge?.copyWith(
      color: active ? primary : theme.mutedText,
      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
      fontSize: 16,
    );

    final chip = Padding(
      padding: active
          ? const EdgeInsets.fromLTRB(8, 8, 12, 8)
          : const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            _StepNumber(number: number, active: active),
            const SizedBox(width: 8),
            Text(label, style: labelStyle),
          ],
        ),
      ),
    );

    return Semantics(
      button: enabled,
      selected: active,
      label: 'Step $number of 3, $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: active
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.brightness == Brightness.dark
                        ? theme.cardWash
                        : Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: theme.hairline),
                  ),
                  child: chip,
                )
              : chip,
        ),
      ),
    );
  }
}

class _StepNumber extends StatelessWidget {
  const _StepNumber({required this.number, required this.active});

  final int number;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? theme.colorScheme.primary : Colors.transparent,
        border: active ? null : Border.all(color: theme.hairline, width: 1.2),
      ),
      child: Text(
        '$number',
        style: theme.textTheme.labelSmall?.copyWith(
          color: active ? theme.colorScheme.onPrimary : theme.mutedText,
          fontWeight: FontWeight.w700,
          fontSize: 14,
          height: 1,
        ),
      ),
    );
  }
}

/// Full-width import action. Disabled stays a solid button, matching the
/// rest of the flow instead of fading out.
class ImportPrimaryButton extends StatelessWidget {
  const ImportPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final disabled = theme.brightness == Brightness.dark
        ? AppColors.darkIndigo.withValues(alpha: 0.45)
        : const Color(0xFFA7A6B8);

    return SizedBox(
      width: double.infinity,
      height: AppTheme.buttonHeight,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          disabledBackgroundColor: disabled,
          disabledForegroundColor: Colors.white,
        ),
        child: Text(label),
      ),
    );
  }
}
