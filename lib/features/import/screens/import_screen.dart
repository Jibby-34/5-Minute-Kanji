import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../importers/base_importer.dart';
import '../models/import_source.dart';
import '../services/import_service.dart';
import '../widgets/import_page.dart';
import '../widgets/import_source_card.dart';
import 'api_token_screen.dart';
import 'package_import_screen.dart';

/// Chooses an import source.
///
/// Pops `true` when the learner confirmed an import and should leave the
/// experience step. Pops without a value when they only looked.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  static const title = 'Import your progress';
  static const description =
      'Already studied kanji somewhere else? Bring your progress into 5-Minute Kanji.';

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _opening = false;

  Future<void> _open(ProgressImporter importer) async {
    if (_opening || !importer.isAvailable) return;
    final api = importer.methods.contains(ImportMethod.api);
    final archive = importer.methods.contains(ImportMethod.archiveFile);
    if (!api && !archive) return;
    setState(() => _opening = true);
    final confirmed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => api
            ? ApiTokenScreen(source: importer.source)
            : PackageImportScreen(source: importer.source),
      ),
    );
    if (!mounted) return;
    if (confirmed == true) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final service = context.watch<ImportService>();

    return ImportPage(
      title: ImportScreen.title,
      onBack: () => Navigator.of(context).maybePop(),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        children: [
          Text(
            ImportScreen.description,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 8),
          Text(
            'This is for individual kanji, not vocabulary or sentence study.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 24),
          for (final importer in service.importers) ...[
            ImportSourceCard(
              title: importer.title,
              status: importer.statusLabel,
              instructions: importer.instructions,
              available: importer.isAvailable && !_opening,
              onTap: importer.isAvailable ? () => _open(importer) : null,
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}
