import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/features/import/importers/anki/anki_importer.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_api.dart';
import 'package:fiveminutekanji/features/import/importers/wanikani/wanikani_importer.dart';
import 'package:fiveminutekanji/features/import/screens/api_token_screen.dart';
import 'package:fiveminutekanji/features/import/screens/import_screen.dart';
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

import 'support/fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Future<MemoryProgressRepository> pumpFlow(
    WidgetTester tester, {
    required WaniKaniTransport transport,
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
          Provider(
            create: (_) => ImportService(
              kanjiRepository: kanji,
              progressRepository: progress,
              importers: [
                WaniKaniImporter(api: WaniKaniApi(transport: transport)),
                const AnkiImporter(),
              ],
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    return progress;
  }

  Future<void> openWaniKani(WidgetTester tester) async {
    await tester.tap(find.text('Or: Import WaniKani or Anki'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WaniKani'));
    await tester.pumpAndSettle();
  }

  testWidgets('the experience screen shows the import action', (tester) async {
    await pumpFlow(tester, transport: _Pages(const {}));

    expect(find.text('Where should we start?'), findsOneWidget);
    expect(find.text('Or: Import WaniKani or Anki'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
  });

  testWidgets('the import screen lists WaniKani and Anki and can go back', (
    tester,
  ) async {
    await pumpFlow(tester, transport: _Pages(const {}));

    await tester.tap(find.text('Beginner'));
    await tester.pump();
    await tester.tap(find.text('Or: Import WaniKani or Anki'));
    await tester.pumpAndSettle();

    expect(find.text(ImportScreen.title), findsOneWidget);
    expect(find.text(ImportScreen.description), findsOneWidget);
    expect(find.text('WaniKani'), findsOneWidget);
    expect(find.text('Available'), findsNWidgets(2));
    expect(find.text('Anki'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);

    await tester.tap(find.text('Anki'));
    await tester.pumpAndSettle();
    expect(find.text('Choose file'), findsOneWidget);
    expect(find.text('Review import'), findsNothing);
    expect(find.text('Open WaniKani API tokens'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(ImportScreen.title), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.text('Where should we start?'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    final continueButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue'),
    );
    expect(continueButton.onPressed, isNotNull);
  });

  testWidgets('a token previews and confirms without the level test', (
    tester,
  ) async {
    final progress = await pumpFlow(
      tester,
      transport: _Pages({
        '/v2/assignments': [_assignment],
        '/v2/subjects': [_subject],
        '/v2/review_statistics': const <Object?>[],
      }),
    );

    await openWaniKani(tester);
    expect(find.text('Open WaniKani API tokens'), findsOneWidget);
    expect(find.textContaining('not saved'), findsOneWidget);

    await tester.enterText(
      find.byKey(ApiTokenScreen.tokenFieldKey),
      'test-token-123456',
    );
    await tester.tap(find.text('Fetch progress'));
    await tester.pumpAndSettle();

    expect(find.text('Review import'), findsOneWidget);
    expect(find.text('Kanji found'), findsOneWidget);
    expect(find.text('In 5-Minute Kanji'), findsOneWidget);
    expect(find.text('Vocabulary and radicals ignored'), findsOneWidget);
    expect(find.text('Outside this curriculum'), findsOneWidget);
    expect(find.text('Scheduling extracted'), findsOneWidget);
    expect(find.text('日'), findsOneWidget);
    expect(find.textContaining('Guru 1'), findsOneWidget);
    expect(
      find.textContaining('not vocabulary or sentence study'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Import 1 Kanji'), findsOneWidget);
    final tokenField = tester.widget<TextField>(
      find.byKey(ApiTokenScreen.tokenFieldKey, skipOffstage: false),
    );
    expect(tokenField.controller?.text, isEmpty);

    await tester.tap(find.text('Import 1 Kanji'));
    await tester.pumpAndSettle();
    expect(find.text('Imported 1 kanji.'), findsOneWidget);
    expect(find.text('Skipped 0.'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('How long each day?'), findsOneWidget);
    expect(find.text('Yes'), findsNothing);
    expect((await progress.getPlacement()).completed, isTrue);
    final schedule = (await progress.getSchedule('sun'))!;
    expect(schedule.dueAt.isAtSameMomentAs(DateTime.utc(2026, 12, 20)), isTrue);
    expect(schedule.imported, isTrue);
  });

  testWidgets('token errors are shown and nothing is imported', (tester) async {
    final transport = _Pages(const {});
    final progress = await pumpFlow(tester, transport: transport);

    await openWaniKani(tester);
    await tester.tap(find.text('Fetch progress'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your WaniKani API token.'), findsOneWidget);

    transport.statusCode = 401;
    await tester.enterText(
      find.byKey(ApiTokenScreen.tokenFieldKey),
      'rejected-token-123',
    );
    await tester.tap(find.text('Fetch progress'));
    await tester.pumpAndSettle();
    expect(find.textContaining("didn't accept that token"), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data?.contains('rejected-token-123') ?? false),
      ),
      findsNothing,
    );

    transport.statusCode = 200;
    await tester.tap(find.text('Fetch progress'));
    await tester.pumpAndSettle();
    expect(find.text('No kanji were found.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byKey(ApiTokenScreen.tokenFieldKey), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(ImportScreen.title), findsOneWidget);
    expect(await progress.getSchedule('sun'), isNull);
    expect((await progress.getPlacement()).completed, isFalse);
  });

  testWidgets('the fetch button waits while WaniKani responds', (tester) async {
    final gate = _Gate();
    await pumpFlow(tester, transport: gate);
    await openWaniKani(tester);
    await tester.enterText(
      find.byKey(ApiTokenScreen.tokenFieldKey),
      'test-token-123456',
    );
    await tester.tap(find.text('Fetch progress'));
    await tester.pump();

    expect(find.text('Fetching your kanji…'), findsOneWidget);

    gate.release.complete(
      const WaniKaniHttpResult(statusCode: 401, body: '{}'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("didn't accept that token"), findsOneWidget);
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

class _Pages extends WaniKaniTransport {
  _Pages(this.recordsByPath);

  final Map<String, List<Object?>> recordsByPath;
  int statusCode = 200;

  @override
  Future<WaniKaniHttpResult> get(Uri uri, {required String token}) async {
    if (statusCode != 200) {
      return WaniKaniHttpResult(
        statusCode: statusCode,
        body: '{"error":"$token"}',
      );
    }
    final records = recordsByPath[uri.path] ?? const <Object?>[];
    return WaniKaniHttpResult(
      statusCode: 200,
      body: jsonEncode({
        'object': 'collection',
        'pages': {'per_page': 1000, 'next_url': null},
        'total_count': records.length,
        'data': records,
      }),
    );
  }
}

class _Gate extends WaniKaniTransport {
  final release = Completer<WaniKaniHttpResult>();

  @override
  Future<WaniKaniHttpResult> get(Uri uri, {required String token}) {
    return release.future;
  }
}

const _subject = {
  'id': 440,
  'object': 'kanji',
  'data': {'characters': '日'},
};

const _assignment = {
  'id': 9,
  'object': 'assignment',
  'data': {
    'subject_id': 440,
    'subject_type': 'kanji',
    'srs_stage': 5,
    'started_at': '2020-01-01T00:00:00.000Z',
    'passed_at': '2020-06-01T00:00:00.000Z',
    'burned_at': null,
    'available_at': '2026-12-20T00:00:00.000Z',
  },
};
