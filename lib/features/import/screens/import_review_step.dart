import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../widgets/section_label.dart';
import '../models/import_result.dart';
import '../models/imported_kanji.dart';
import '../widgets/import_page.dart';

/// Step 3. Counts come from the preview the importer already built.
class ImportReviewStep extends StatelessWidget {
  const ImportReviewStep({
    super.key,
    required this.preview,
    this.fileName,
    this.error,
  });

  final ImportPreview preview;
  final String? fileName;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final ready = preview.readyToImport;
    final heroes = _heroes(preview);
    final now = DateTime.now();

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      children: [
        if (ready > 0) ...[const _ReadyBanner(), const SizedBox(height: 14)],
        _SourceChip(preview: preview, fileName: fileName),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _HeroStat(
                label: heroes.leftLabel,
                value: heroes.leftValue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _HeroStat(
                label: heroes.rightLabel,
                value: heroes.rightValue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _ReadyRow(count: ready),
        if (preview.malformedCount > 0) ...[
          const SizedBox(height: 12),
          Text(
            preview.malformedCount == 1
                ? 'Skipped 1 unreadable record.'
                : 'Skipped ${_count(preview.malformedCount)} unreadable records.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).mutedText,
              height: 1.4,
            ),
          ),
        ],
        if (ready == 0) ...[
          const SizedBox(height: 16),
          Text(
            _emptyMessage(preview),
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.4),
          ),
        ],
        if (preview.examples.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Divider(height: 1),
          const SizedBox(height: 18),
          const SectionLabel('Examples'),
          const SizedBox(height: 12),
          for (final example in preview.examples) ...[
            _ExampleCard(example: example, now: now),
            const SizedBox(height: 10),
          ],
        ],
        if (error != null) ...[
          const SizedBox(height: 16),
          Text(
            error!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.error,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

class _Heroes {
  const _Heroes({
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
  });

  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;
}

_Heroes _heroes(ImportPreview preview) {
  final scanned = _line(preview, 'Cards examined');
  if (scanned != null) {
    return _Heroes(
      leftLabel: 'Cards scanned',
      leftValue: _pretty(scanned),
      rightLabel: 'Kanji found',
      rightValue: _count(preview.kanjiSubjectsFound),
    );
  }
  return _Heroes(
    leftLabel: 'Kanji found',
    leftValue: _count(preview.kanjiSubjectsFound),
    rightLabel: 'In your curriculum',
    rightValue: _count(preview.matchedCount),
  );
}

String? _line(ImportPreview preview, String label) {
  for (final line in preview.detailLines) {
    if (line.label == label) return line.value;
  }
  return null;
}

String _pretty(String raw) {
  final value = int.tryParse(raw);
  if (value == null) return raw;
  return _count(value);
}

String _count(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
    buffer.write(digits[index]);
  }
  return negative ? '-$buffer' : buffer.toString();
}

class _ReadyBanner extends StatelessWidget {
  const _ReadyBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.sageWash,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.check, size: 18, color: theme.sageInk),
          const SizedBox(width: 8),
          Text(
            'Ready to import',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.sageInk,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.preview, required this.fileName});

  final ImportPreview preview;
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = (fileName == null || fileName!.trim().isEmpty)
        ? null
        : fileName!.trim();
    final source = preview.source.label;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: importCardFill(theme),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.hairline),
      ),
      child: Row(
        children: [
          Icon(
            name == null ? Icons.vpn_key_outlined : Icons.description_outlined,
            size: 18,
            color: theme.mutedText,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.3),
                children: [
                  if (name != null) ...[
                    TextSpan(
                      text: name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: ' · $source',
                      style: TextStyle(color: theme.mutedText),
                    ),
                  ] else
                    TextSpan(
                      text: source,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: importCardFill(theme),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadyRow extends StatelessWidget {
  const _ReadyRow({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = count > 0;
    final label = count == 1 ? '1 kanji' : '${_count(count)} kanji';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: importCardFill(theme),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Ready to import',
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Text(
            label,
            style: theme.textTheme.titleMedium?.copyWith(
              color: ready ? theme.sageInk : theme.mutedText,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExampleCard extends StatelessWidget {
  const _ExampleCard({required this.example, required this.now});

  final ImportExample example;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = example.imported;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: importCardFill(theme),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.hairline),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              example.character,
              textAlign: TextAlign.center,
              style: AppTypography.kanji(
                color: theme.colorScheme.onSurface,
                size: 32,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  example.keyword,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _progressLine(item),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.mutedText,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _dueLabel(item, now),
            textAlign: TextAlign.right,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

String _progressLine(ImportedKanji item) {
  final held = item.metadata['held'];
  final stage = held == null ? item.metadata['stage_label'] : null;
  final interval = _compactInterval(item.interval);
  final parts = <String>[
    if (stage != null && stage.isNotEmpty) stage,
    ?interval,
  ];
  if (parts.isNotEmpty) return parts.join(' · ');
  if (held == 'suspended') return 'Suspended';
  if (held == 'buried') return 'Buried';
  if (item.isBurned) return 'Burned';
  if (item.isLearning) return 'Learning';
  return 'Imported';
}

String? _compactInterval(Duration? interval) {
  if (interval == null || interval <= Duration.zero) return null;
  if (interval.inDays >= 1) return '${interval.inDays}d interval';
  if (interval.inHours >= 1) return '${interval.inHours}h interval';
  if (interval.inMinutes >= 1) return '${interval.inMinutes}m interval';
  return '${interval.inSeconds}s interval';
}

String _dueLabel(ImportedKanji item, DateTime now) {
  final held = item.metadata['held'];
  if (held == 'suspended') return 'Suspended';
  if (held == 'buried') return 'Buried';
  if (item.isBurned) return 'Burned';
  final due = item.dueAt;
  if (due == null) return 'No due date';
  return _duePhrase(due, now);
}

String _duePhrase(DateTime due, DateTime now) {
  final local = due.toLocal();
  if (!local.isAfter(now)) return 'Due now';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = day.difference(today).inDays;
  if (diff <= 0) return 'Due later today';
  if (diff == 1) return 'Due tomorrow';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return 'Due ${months[local.month - 1]} ${local.day}';
}

String _emptyMessage(ImportPreview preview) {
  if (preview.kanjiSubjectsFound == 0) {
    return 'No kanji were found.';
  }
  if (preview.matchedCount == 0) {
    return 'None of these kanji are in 5-Minute Kanji.';
  }
  if (preview.keptExisting > 0) {
    return 'Nothing new to import. Existing progress was kept.';
  }
  if (preview.withScheduling == 0) {
    return 'These kanji have no review schedule to import.';
  }
  return 'Nothing new to import. Existing progress was kept.';
}
