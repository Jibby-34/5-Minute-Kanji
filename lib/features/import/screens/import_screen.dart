import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../widgets/primary_button.dart';
import '../importers/base_importer.dart';
import '../models/import_deck.dart';
import '../models/import_result.dart';
import '../models/import_source.dart';
import '../services/import_package_reader.dart';
import '../services/import_service.dart';
import '../widgets/import_page.dart';
import '../widgets/import_source_card.dart';
import 'import_details_step.dart';
import 'import_review_step.dart';

/// Three-step import. Both sources share [ImportDetailsStep].
///
/// Pops `true` when the learner confirmed an import. The token stays in
/// memory only until this route closes, and is not written onto the preview.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  static const title = 'Import progress';
  static const description = 'Bring your progress into 5-Minute Kanji.';

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  final _token = TextEditingController();

  int _step = 1;
  ImportSource? _source;
  bool _obscure = true;
  bool _readingFile = false;
  bool _working = false;
  String _workingLabel = '';

  Uint8List? _bytes;
  String? _fileName;
  List<ImportDeck>? _decks;

  ImportPreview? _preview;
  String? _previewToken;
  Uint8List? _previewBytes;
  String? _error;

  bool get _locked => _readingFile || _working;

  @override
  void initState() {
    super.initState();
    _token.addListener(_onTokenChanged);
  }

  void _onTokenChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _token.removeListener(_onTokenChanged);
    _token.clear();
    _token.dispose();
    _bytes = null;
    _previewBytes = null;
    super.dispose();
  }

  void _choose(ProgressImporter importer) {
    if (_locked || !importer.isAvailable) return;
    final api = importer.methods.contains(ImportMethod.api);
    final archive = importer.methods.contains(ImportMethod.archiveFile);
    if (!api && !archive) return;
    setState(() {
      _source = importer.source;
      _step = 2;
      _error = null;
    });
  }

  void _back() {
    if (_locked) return;
    if (_step == 1) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _step -= 1;
      _error = null;
    });
  }

  void _goTo(int step) {
    if (_locked || step >= _step || step < 1) return;
    setState(() {
      _step = step;
      _error = null;
    });
  }

  bool _previewIsCurrent() {
    final preview = _preview;
    final source = _source;
    if (preview == null || source == null || preview.source != source) {
      return false;
    }
    if (source == ImportSource.wanikani) {
      return _previewToken == _token.text.trim();
    }
    return identical(_previewBytes, _bytes);
  }

  bool get _canReview {
    if (_locked) return false;
    final source = _source;
    if (source == null) return false;
    if (source == ImportSource.wanikani) {
      return _token.text.trim().isNotEmpty;
    }
    final decks = _decks;
    return _bytes != null && decks != null && decks.isNotEmpty;
  }

  Future<void> _openTokenPage() async {
    if (_locked) return;
    try {
      final opened = await launchUrl(
        Uri.parse(ImportDetailsStep.wanikaniTokenUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) {
        setState(() => _error = "Couldn't open WaniKani.");
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = "Couldn't open WaniKani.");
    }
  }

  Future<void> _pickFile() async {
    if (_locked || _source == null) return;
    setState(() {
      _readingFile = true;
      _error = null;
    });
    try {
      final picked = await context
          .read<ImportPackageReader>()
          .pickAnkiPackage();
      if (!mounted) return;
      if (picked == null) {
        setState(() => _readingFile = false);
        return;
      }
      if (!isAnkiPackageName(picked.name)) {
        setState(() {
          _readingFile = false;
          _bytes = null;
          _fileName = null;
          _decks = null;
          _preview = null;
          _previewBytes = null;
          _error = 'Choose an Anki .apkg or .colpkg file.';
        });
        return;
      }
      final decks = await context.read<ImportService>().listDecks(
        source: _source!,
        bytes: picked.bytes,
      );
      if (!mounted) return;
      setState(() {
        _readingFile = false;
        _bytes = picked.bytes;
        _fileName = picked.name;
        _decks = decks;
        _error = decks.isEmpty
            ? "This package doesn't contain any decks."
            : null;
      });
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _readingFile = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _readingFile = false;
        _error = "Couldn't read that Anki package.";
      });
    }
  }

  Future<void> _review() async {
    if (!_canReview) return;
    final source = _source;
    if (source == null) return;
    if (_previewIsCurrent()) {
      setState(() {
        _step = 3;
        _error = null;
      });
      return;
    }

    setState(() {
      _working = true;
      _workingLabel = source == ImportSource.wanikani
          ? 'Fetching your kanji…'
          : 'Reading cards…';
      _error = null;
    });
    try {
      final service = context.read<ImportService>();
      final preview = source == ImportSource.wanikani
          ? await service.previewApi(source: source, token: _token.text)
          : await _previewPackage(service, source);
      if (!mounted) return;
      setState(() {
        _working = false;
        _preview = preview;
        _previewToken = _token.text.trim();
        _previewBytes = _bytes;
        _step = 3;
      });
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = source == ImportSource.wanikani
            ? "Couldn't reach WaniKani. Check your connection and try again."
            : "Couldn't read that Anki package.";
      });
    }
  }

  Future<ImportPreview> _previewPackage(
    ImportService service,
    ImportSource source,
  ) {
    final bytes = _bytes;
    final decks = _decks;
    if (bytes == null || decks == null || decks.isEmpty) {
      throw const ImportException('Choose an Anki .apkg or .colpkg file.');
    }
    return service.previewPackage(
      source: source,
      bytes: bytes,
      deckIds: {for (final deck in decks) deck.id},
      fileName: _fileName,
      deckNames: [for (final deck in decks) deck.name],
    );
  }

  Future<void> _confirm() async {
    final preview = _preview;
    if (_locked || preview == null || preview.readyToImport == 0) return;
    setState(() {
      _working = true;
      _workingLabel = 'Importing…';
      _error = null;
    });
    try {
      final result = await context.read<ImportService>().apply(preview);
      if (!mounted) return;
      if (!result.advance) {
        setState(() {
          _working = false;
          _error = 'Nothing new to import. Existing progress was kept.';
        });
        return;
      }
      _token.clear();
      _bytes = null;
      Navigator.of(context).pop(true);
    } on ImportException catch (error) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = "Couldn't save this import.";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ImportService>();
    final source = _source;

    return PopScope(
      canPop: _step == 1 && !_locked,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _locked) return;
        _back();
      },
      child: ImportPage(
        step: _step,
        title: _title(source),
        subtitle: _subtitle(source),
        onBack: _locked ? null : _back,
        onStepSelected: _locked ? null : _goTo,
        footer: _step == 1 ? null : _footer(),
        child: switch (_step) {
          2 when source != null => ImportDetailsStep(
            source: source,
            tokenController: _token,
            obscureToken: _obscure,
            onToggleObscure: () => setState(() => _obscure = !_obscure),
            onOpenTokenPage: _openTokenPage,
            onSubmitToken: _review,
            onBrowse: _pickFile,
            readingFile: _readingFile,
            fileName: _fileName,
            error: _error,
            enabled: !_working,
          ),
          3 when _preview != null => ImportReviewStep(
            preview: _preview!,
            fileName: _fileName,
            error: _error,
          ),
          _ => _SourceStep(
            importers: service.importers,
            enabled: !_locked,
            onChoose: _choose,
          ),
        },
      ),
    );
  }

  String _title(ImportSource? source) {
    return switch (_step) {
      2 when source != null => source.label,
      3 => 'Review import',
      _ => ImportScreen.title,
    };
  }

  String? _subtitle(ImportSource? source) {
    if (_step == 1) return ImportScreen.description;
    if (_step == 2 && source == ImportSource.wanikani) {
      return 'Create a token in your WaniKani settings.';
    }
    return null;
  }

  Widget _footer() {
    if (_step == 3) {
      final ready = _preview?.readyToImport ?? 0;
      final canImport = ready > 0 && !_locked;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ImportPrimaryButton(
            label: _working ? _workingLabel : 'Import',
            onPressed: canImport ? _confirm : null,
          ),
          const SizedBox(height: 10),
          SecondaryButton(label: 'Back', onPressed: _locked ? null : _back),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ImportPrimaryButton(
          label: _working ? _workingLabel : 'Review import',
          onPressed: _canReview ? _review : null,
        ),
        const SizedBox(height: 10),
        SecondaryButton(label: 'Back', onPressed: _locked ? null : _back),
      ],
    );
  }
}

class _SourceStep extends StatelessWidget {
  const _SourceStep({
    required this.importers,
    required this.enabled,
    required this.onChoose,
  });

  final List<ProgressImporter> importers;
  final bool enabled;
  final ValueChanged<ProgressImporter> onChoose;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
      children: [
        for (final importer in importers) ...[
          ImportSourceCard(
            title: importer.title,
            subtitle: _cardSubtitle(importer.source),
            onTap: enabled && importer.isAvailable
                ? () => onChoose(importer)
                : null,
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

String _cardSubtitle(ImportSource source) {
  return switch (source) {
    ImportSource.wanikani => 'Paste a read-only API token.',
    ImportSource.anki => 'Choose an .apkg or .colpkg export.',
  };
}
