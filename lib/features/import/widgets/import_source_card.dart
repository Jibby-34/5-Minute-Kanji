import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

/// One import source on the import screen.
///
/// [onTap] is null when the source is not available yet, so the card can
/// stay in the list without acting as a button.
class ImportSourceCard extends StatelessWidget {
  const ImportSourceCard({
    super.key,
    required this.title,
    required this.status,
    required this.instructions,
    required this.available,
    this.onTap,
  });

  final String title;
  final String status;
  final String instructions;
  final bool available;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = available && onTap != null;

    return Semantics(
      button: enabled,
      enabled: enabled,
      label: '$title, $status',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
              border: Border.all(color: theme.hairline, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    Text(
                      status,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: enabled
                            ? theme.colorScheme.primary
                            : theme.mutedText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  instructions,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.mutedText,
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
