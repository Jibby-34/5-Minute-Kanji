import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import 'import_page.dart';

/// One import source. Tapping it chooses that source.
class ImportSourceCard extends StatelessWidget {
  const ImportSourceCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    final body = theme.textTheme.bodyMedium?.copyWith(
      color: theme.mutedText,
      fontSize: 15,
      height: 1.4,
    );

    return Semantics(
      button: enabled,
      enabled: enabled,
      label: '$title. $subtitle',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: importCardFill(theme),
              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
              border: Border.all(color: theme.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(children: _subtitleSpans(subtitle, body)),
                  style: body,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

List<InlineSpan> _subtitleSpans(String text, TextStyle? style) {
  final emphasis = style?.copyWith(
    color: style.color,
    fontWeight: FontWeight.w700,
  );
  final pattern = RegExp(r'\.apkg|\.colpkg');
  final spans = <InlineSpan>[];
  var start = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > start) {
      spans.add(TextSpan(text: text.substring(start, match.start)));
    }
    spans.add(TextSpan(text: match.group(0), style: emphasis));
    start = match.end;
  }
  if (start < text.length) {
    spans.add(TextSpan(text: text.substring(start)));
  }
  return spans;
}
