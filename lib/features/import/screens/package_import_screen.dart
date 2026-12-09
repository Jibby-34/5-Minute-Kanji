import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/primary_button.dart';
import '../models/import_deck.dart';
import '../models/import_result.dart';
import '../models/import_source.dart';
import '../services/import_package_reader.dart';
import '../services/import_service.dart';
import '../widgets/import_page.dart';
import 'import_preview_screen.dart';

/// Picks an Anki package, asks which decks are kanji writing, then previews.
///
/// Pops `true` when the learner confirmed the import.
class PackageImportScreen extends StatefulWidget {
  const PackageImportScreen({super.key, required this.source});

  final ImportSource source;

  static const deckQuestion = 'What kind of deck are you importing?';
  static const deckExplanation =
      '5-Minute Kanji imports individual kanji-writing progress. Vocabulary and sentence cards will be ignored, even if they contain kanji.';

  @override
  State<PackageImportScreen> createState() => _PackageImportScreenState();
}

class _PackageImportScreenState extends State<PackageImportScreen> {
  Uint8List? _bytes;
  String? _fileName;
  List<ImportDeck>? _decks;
  final Set<String> _selected = {};
  String? _error;
  bool _busy = false;
  String _busyLabel = 'Reading decks…';

  @override
  void dispose() {
    _bytes = null;
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Reading decks…';
      _error = null;
    });
    try {
      final picked = await context
          .read<ImportPackageReader>()
          .pickAnkiPackage();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _busy = false);
        return;
      }
      if (!isAnkiPackageName(picked.name)) {
        setState(() {
          _busy = false;
          _error = 'Choose an Anki .apkg or .colpkg file.';
        });
        return;
      }
      final decks = await context.read<ImportService>().listDecks(
        source: widget.source,
        bytes: picked.bytes,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _bytes = picked.bytes;
        _fileName = picked.name;
        _decks = decks;
        _selected.clear();
        _error = decks.isEmpty
            ? "This package doesn't contain any decks."
            : null;
      });
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = "Couldn't read that Anki package.";
      });
    }
  }

  Future<void> _continue() async {
    final bytes = _bytes;
    final decks = _decks;
    if (_busy || bytes == null || decks == null || _selected.isEmpty) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Reading cards…';
      _error = null;
    });
    try {
      final names = [
        for (final deck in decks)
          if (_selected.contains(deck.id)) deck.name,
      ];
      final preview = await context.read<ImportService>().previewPackage(
        source: widget.source,
        bytes: bytes,
        deckIds: Set<String>.of(_selected),
        fileName: _fileName,
        deckNames: names,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      final confirmed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => ImportPreviewScreen(preview: preview),
        ),
      );
      if (!mounted) return;
      if (confirmed == true) Navigator.of(context).pop(true);
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = "Couldn't read that Anki package.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final decks = _decks;
    final choosing = decks == null;

    return ImportPage(
      title: choosing ? 'Anki' : PackageImportScreen.deckQuestion,
      onBack: () => Navigator.of(context).maybePop(),
      action: choosing
          ? PrimaryButton(
              label: _busy ? _busyLabel : 'Choose file',
              onPressed: _busy ? null : _pick,
            )
          : PrimaryButton(
              label: _busy ? _busyLabel : 'Continue',
              onPressed: _busy || _selected.isEmpty ? null : _continue,
            ),
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        children: [
          Text(
            PackageImportScreen.deckExplanation,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
          ),
          if (!choosing) ...[
            const SizedBox(height: 8),
            Text(
              _fileName ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.mutedText,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy ? null : _pick,
                child: const Text('Choose a different file'),
              ),
            ),
            for (final deck in decks)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _selected.contains(deck.id),
                onChanged: _busy
                    ? null
                    : (checked) {
                        setState(() {
                          if (checked ?? false) {
                            _selected.add(deck.id);
                          } else {
                            _selected.remove(deck.id);
                          }
                        });
                      },
                title: Text(deck.name),
                subtitle: Text(
                  deck.cardCount == 1
                      ? 'Kanji writing practice · 1 card'
                      : 'Kanji writing practice · ${deck.cardCount} cards',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
