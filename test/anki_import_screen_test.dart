import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_importer.dart';
import 'package:fiveminutekanji/features/import/models/import_deck.dart';
import 'package:fiveminutekanji/features/import/models/import_result.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/screens/package_import_screen.dart';
import 'package:fiveminutekanji/features/import/services/import_package_reader.dart';
import 'package:fiveminutekanji/features/import/services/import_service.dart';
import 'package:fiveminutekanji/features/onboarding/daily_goal_screen.dart';
import 'package:fiveminutekanji/features/placement/placement_screen.dart';
import 'package:fiveminutekanji/repositories/kanji_repository.dart';
import 'package:fiveminutekanji/repositories/progress_repository.dart';
import 'package:fiveminutekanji/services/mark_as_known.dart';
import 'package:fiveminutekanji/services/onboarding_service.dart';
import 'package:fiveminutekanji/services/placement_service.dart';
import 'package:fiveminutekanji/services/srs_engine.dart';
import 'package:fiveminutekanji/services/srs_scheduler.dart';

import 'support/anki_fixture.dart';
import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List apkg;
  late Uint8List colpkg;

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    final fixture = AnkiFixture()..deck(1, 'Kanji');
    fixture.note(
      id: 1,
      fields: const ['日', 'sun'],
      fieldNames: const ['Kanji', 'Meaning'],
      cards: const [
        AnkiFixtureCard(
          id: 1,
          type: 2,
          queue: 2,
          due: 10,
          interval: 21,
          reps: 4,
        ),
      ],
    );
    apkg = fixture.apkg();
    colpkg = apkg;
  });

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<MemoryProgressRepository> pumpFlow(
    WidgetTester tester, {
    required ImportPackageReader reader,
  }) async {
    usePhone(tester);
    final progress = MemoryProgressRepository();
    final kanji = FakeKanjiRepository([
      testCard('sun', character: '日', keyword: 'sun', difficulty: 30),
    ]);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<KanjiRepository>.value(value: kanji),
          Provider<ProgressRepository>.value(value: progress),
          Provider<SrsScheduler>.value(value: const SrsEngine()),
          Provider<ImportPackageReader>.value(value: reader),
          Provider(
            create: (_) => ImportService(
              kanjiRepository: kanji,
              progressRepository: progress,
              importers: const [WaniKaniImporter(), _SyncAnkiImporter()],
            ),
          ),
          Provider(
            create: (context) => MarkAsKnownService(
              progressRepository: progress,
              srsEngine: context.read<SrsScheduler>(),
              kanjiRepository: kanji,
            ),
          ),
          Provider(
            create: (context) => PlacementService(
              kanjiRepository: kanji,
              progressRepository: progress,
              markAsKnown: context.read<MarkAsKnownService>(),
            ),
          ),
          Provider(
            create: (_) => OnboardingService(progressRepository: progress),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const _Flow()),
      ),
    );
    await tester.pumpAndSettle();
    return progress;
  }

  Future<void> openAnki(WidgetTester tester) async {
    await tester.tap(find.text('Or: Import WaniKani or Anki'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anki'));
    await tester.pumpAndSettle();
  }

  /// Lets the loading label paint, then runs the package read scheduled for
  /// the next turn.
  Future<void> finishPackageRead(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('an apkg previews after the deck is marked as kanji writing', (
    tester,
  ) async {
    final progress = await pumpFlow(
      tester,
      reader: _Reader(
        const [],
        files: [PickedImportPackage(name: 'kanji.apkg', bytes: apkg)],
      ),
    );
    await openAnki(tester);
    expect(find.text(PackageImportScreen.deckExplanation), findsOneWidget);
    await tester.tap(find.text('Choose file'));
    await finishPackageRead(tester);

    expect(find.text(PackageImportScreen.deckQuestion), findsOneWidget);
    expect(find.textContaining('Kanji writing practice'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue'),
    );
    expect(button.onPressed, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await finishPackageRead(tester);

    expect(find.text('kanji.apkg'), findsOneWidget);
    expect(find.text('日'), findsOneWidget);
    expect(find.textContaining('Review · 21 days'), findsOneWidget);
    expect(
      find.textContaining('not vocabulary or sentence study'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Import 1 Kanji'), findsOneWidget);

    await tester.tap(find.text('Import 1 Kanji'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('How long each day?'), findsOneWidget);
    expect((await progress.getPlacement()).completed, isTrue);
    expect((await progress.getSchedule('sun'))!.imported, isTrue);
    expect(
      (await progress.getSchedule('sun'))!.interval,
      const Duration(days: 21),
    );
  });

  testWidgets('a colpkg is accepted and cancel leaves progress alone', (
    tester,
  ) async {
    final progress = await pumpFlow(
      tester,
      reader: _Reader(
        const [],
        files: [PickedImportPackage(name: 'collection.colpkg', bytes: colpkg)],
      ),
    );
    await openAnki(tester);
    await tester.tap(find.text('Choose file'));
    await finishPackageRead(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await finishPackageRead(tester);
    expect(find.text('collection.colpkg'), findsWidgets);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(PackageImportScreen.deckQuestion), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(await progress.getSchedule('sun'), isNull);
    expect((await progress.getPlacement()).completed, isFalse);
  });

  testWidgets('a wrong extension and a failed read are shown', (tester) async {
    final progress = await pumpFlow(
      tester,
      reader: _Reader([
        PickedImportPackage(name: 'notes.txt', bytes: Uint8List(0)),
        null,
      ]),
    );
    await openAnki(tester);
    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.text('Choose an Anki .apkg or .colpkg file.'), findsOneWidget);

    await tester.tap(find.text('Choose file'));
    await tester.pumpAndSettle();
    expect(find.text('Choose file'), findsOneWidget);
    expect(await progress.getSchedule('sun'), isNull);
  });

  testWidgets('the file button shows a loading label', (tester) async {
    final gate = _Gate();
    await pumpFlow(tester, reader: gate);
    await openAnki(tester);
    await tester.tap(find.text('Choose file'));
    await tester.pump();
    expect(find.text('Reading decks…'), findsOneWidget);
    gate.release.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Choose file'), findsOneWidget);
  });
}

class _Flow extends StatefulWidget {
  const _Flow();

  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    if (_done) return DailyGoalScreen(onSelected: (_) async {});
    return PlacementScreen(onFinished: () => setState(() => _done = true));
  }
}

/// Same parser as [AnkiImporter], scheduled on the test clock instead of an
/// isolate. The isolate path is covered by the package tests.
class _SyncAnkiImporter extends AnkiImporter {
  const _SyncAnkiImporter();

  @override
  Future<List<ImportDeck>> listDecks(Uint8List bytes) async {
    await Future<void>.delayed(Duration.zero);
    return readAnkiDecks(bytes);
  }

  @override
  Future<ImportedBatch> parsePackage(
    Uint8List bytes, {
    required Set<String> deckIds,
    String? fileName,
    List<String> deckNames = const [],
  }) async {
    await Future<void>.delayed(Duration.zero);
    return readAnkiPackage(
      bytes,
      deckIds: deckIds,
      fileName: fileName,
      deckNames: deckNames,
    );
  }
}

class _Reader extends ImportPackageReader {
  _Reader(this._script, {this.files = const []});

  final List<PickedImportPackage?> _script;
  final List<PickedImportPackage> files;
  var _index = 0;

  @override
  Future<PickedImportPackage?> pickAnkiPackage() async {
    if (files.isNotEmpty) return files.first;
    final next = _script[_index];
    _index++;
    return next;
  }
}

class _Gate extends ImportPackageReader {
  final release = Completer<PickedImportPackage?>();

  @override
  Future<PickedImportPackage?> pickAnkiPackage() => release.future;
}
