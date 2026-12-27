import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// A single tappable choice: a warm fill and a tick when picked, nothing
/// louder.
class ChoiceOption extends StatelessWidget {
  const ChoiceOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.note,
    this.fontSize = 20,
  });

  final String label;
  final String? note;
  final bool selected;
  final VoidCallback onTap;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            constraints: const BoxConstraints(minHeight: 60),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? theme.accentWash.withValues(alpha: 0.55) : null,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: selected ? primary : theme.hairline,
                width: selected ? 1.6 : 1.2,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: fontSize,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (note case final note?)
                  Expanded(
                    child: Text(
                      note,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: selected ? primary : theme.mutedText,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                SizedBox(width: selected ? 12 : 0),
                if (selected) _Tick(color: primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(
        Icons.check,
        size: 15,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
    );
  }
}
