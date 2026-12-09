import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_format.dart';
import '../../../widgets/primary_button.dart';
import '../models/import_result.dart';
import '../models/imported_kanji.dart';
import '../services/import_service.dart';
import '../widgets/import_page.dart';

/// Shows what an import would change, then writes it after confirmation.
class ImportPreviewScreen extends StatefulWidget {
  const ImportPreviewScreen({super.key, required this.preview});

  final ImportPreview preview;

  @override
  State<ImportPreviewScreen> createState() => _ImportPreviewScreenState();
}

class _ImportPreviewScreenState extends State<ImportPreviewScreen> {
  ImportApplyResult? _result;
  String? _error;
  bool _applying = false;
  bool _allowPop = false;
  bool _closing = false;

  Future<void> _confirm() async {
    if (_applying || _result != null) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final result = await context.read<ImportService>().apply(widget.preview);
      if (!mounted) return;
      setState(() {
        _applying = false;
        _result = result;
      });
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = "Couldn't save this import.";
      });
    }
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    final advance = _result?.advance ?? false;
    // PopScope blocks a pop while canPop is false, including one started
    // from this method. Allow the route to leave, then pop on the next frame.
    setState(() => _allowPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pop(advance);
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _close();
      },
      child: ImportPage(
        title: 'Review import',
        onBack: _close,
        action: _action(result),
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          children: [
            if (result != null)
              _Done(result: result)
            else
              _Body(preview: widget.preview, applying: _applying),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                _error!,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget? _action(ImportApplyResult? result) {
    if (result != null) {
      return PrimaryButton(
        label: result.advance ? 'Continue' : 'Back',
        onPressed: _close,
      );
    }
    if (_applying) {
      return const PrimaryButton(label: 'Importing…', onPressed: null);
    }
    final ready = widget.preview.readyToImport;
    if (ready == 0) return null;
    final label = ready == 1 ? 'Import 1 Kanji' : 'Import $ready Kanji';
    return PrimaryButton(label: label, onPressed: _confirm);
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.preview, required this.applying});

  final ImportPreview preview;
  final bool applying;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'This import is for individual kanji study progress, not vocabulary or sentence study.',
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
        ),
        const SizedBox(height: 20),
        if (preview.detailLines.isEmpty) ...[
          _Stat(label: 'Kanji found', value: preview.kanjiSubjectsFound),
          _Stat(label: 'In 5-Minute Kanji', value: preview.matchedCount),
          _Stat(
            label: 'Vocabulary and radicals ignored',
            value: preview.ignoredVocabularyAndRadicals,
          ),
          _Stat(
            label: 'Outside this curriculum',
            value: preview.ignoredOutsideCurriculum,
          ),
          _Stat(label: 'Scheduling extracted', value: preview.withScheduling),
        ] else
          for (final line in preview.detailLines)
            _Stat(label: line.label, value: line.value),
        if (preview.malformedCount > 0) ...[
          const SizedBox(height: 12),
          Text(
            preview.malformedCount == 1
                ? 'Skipped 1 unreadable record.'
                : 'Skipped ${preview.malformedCount} unreadable records.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              height: 1.4,
            ),
          ),
        ],
        if (preview.examples.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text(
            'Examples',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          for (final example in preview.examples) ...[
            _Example(example: example, now: now),
            const SizedBox(height: 10),
          ],
        ],
        if (preview.readyToImport == 0) ...[
          const SizedBox(height: 24),
          Text(
            _emptyMessage(preview),
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
          ),
        ],
        if (applying) ...[
          const SizedBox(height: 16),
          Text(
            'Saving…',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.mutedText),
          ),
        ],
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.result});

  final ImportApplyResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imported = result.imported == 1
        ? 'Imported 1 kanji.'
        : 'Imported ${result.imported} kanji.';
    final skipped = result.skipped == 1
        ? 'Skipped 1.'
        : 'Skipped ${result.skipped}.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          imported,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(skipped, style: theme.textTheme.bodyLarge?.copyWith(height: 1.4)),
        const SizedBox(height: 12),
        Text(
          '5-Minute Kanji will schedule these kanji from here.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.mutedText,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final Object value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.3),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$value',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _Example extends StatelessWidget {
  const _Example({required this.example, required this.now});

  final ImportExample example;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          example.character,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${example.keyword} · ${_exampleDetail(example.imported, now)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

String _exampleDetail(ImportedKanji item, DateTime now) {
  final held = item.metadata['held'];
  final stage = held != null
      ? null
      : item.metadata['stage_label'] ??
            (item.srsStage == null ? null : 'Stage ${item.srsStage}');
  final interval = _intervalLabel(item.interval);
  final timing = held == 'suspended'
      ? 'Suspended'
      : held == 'buried'
      ? 'Buried'
      : item.isBurned
      ? 'Burned'
      : item.dueAt == null
      ? 'No due date'
      : 'Due ${formatNextReview(item.dueAt, now)}';
  return [stage, interval, timing].whereType<String>().join(' · ');
}

String? _intervalLabel(Duration? interval) {
  if (interval == null || interval <= Duration.zero) return null;
  if (interval.inDays >= 1) {
    final days = interval.inDays;
    return days == 1 ? '1 day' : '$days days';
  }
  if (interval.inHours >= 1) {
    final hours = interval.inHours;
    return hours == 1 ? '1 hour' : '$hours hours';
  }
  if (interval.inMinutes >= 1) return '${interval.inMinutes} min';
  return '${interval.inSeconds} sec';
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
