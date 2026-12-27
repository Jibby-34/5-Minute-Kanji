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
import 'package:fiveminutekanji/features/home/home_controller.dart';
import 'package:fiveminutekanji/features/home/home_screen.dart';
import 'package:fiveminutekanji/features/import/screens/import_details_step.dart';
import 'package:fiveminutekanji/features/import/screens/import_screen.dart';
import 'package:fiveminutekanji/features/import/services/import_service.dart';
import 'package:fiveminutekanji/features/onboarding/daily_goal_screen.dart';
import 'package:fiveminutekanji/features/onboarding/onboarding_gate.dart';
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
    expect(find.text('Paste a read-only API token.'), findsOneWidget);
    expect(find.text('Anki'), findsOneWidget);
    expect(find.text('Choose an .apkg or .colpkg export.'), findsOneWidget);
    expect(find.text('Available'), findsNothing);
    expect(find.text('Coming soon'), findsNothing);

    await tester.tap(find.text('Anki'));
    await tester.pumpAndSettle();
    expect(find.text('Browse files'), findsOneWidget);
    expect(find.text('Export from Anki'), findsOneWidget);
    expect(find.textContaining('Settings → API Tokens'), findsNothing);
    final review = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review import'),
    );
    expect(review.onPressed, isNull);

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
    expect(find.textContaining('Settings → API Tokens'), findsOneWidget);
    expect(find.text('Read only'), findsNWidgets(2));
    expect(find.text('Leave write permissions off.'), findsOneWidget);
    expect(
      find.text('Your token is used to read your WaniKani data.'),
      findsOneWidget,
    );

    final blocked = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review import'),
    );
    expect(blocked.onPressed, isNull);

    await tester.enterText(
      find.byKey(ImportDetailsStep.tokenFieldKey),
      'test-token-123456',
    );
    await tester.pump();
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();

    expect(find.text('Review import'), findsOneWidget);
    expect(find.text('Ready to import'), findsWidgets);
    expect(find.text('Kanji found'), findsOneWidget);
    expect(find.text('In your curriculum'), findsOneWidget);
    expect(find.text('Vocabulary / radicals skipped'), findsNothing);
    expect(find.text('With schedule'), findsNothing);
    expect(find.text('1 kanji'), findsOneWidget);
    expect(find.text('日'), findsOneWidget);
    expect(find.text('sun'), findsOneWidget);
    expect(find.textContaining('Guru 1'), findsOneWidget);
    expect(find.text('Imported 1 kanji.'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Import'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    final kept = tester.widget<TextField>(
      find.byKey(ImportDetailsStep.tokenFieldKey),
    );
    expect(kept.controller?.text, 'test-token-123456');

    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('First lesson'), findsOneWidget);
    expect(find.text('Imported 1 kanji.'), findsNothing);
    expect(find.text('How long each day?'), findsNothing);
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
    final empty = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Review import'),
    );
    expect(empty.onPressed, isNull);

    transport.statusCode = 401;
    await tester.enterText(
      find.byKey(ImportDetailsStep.tokenFieldKey),
      'rejected-token-123',
    );
    await tester.pump();
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.textContaining("didn't accept that token"), findsOneWidget);
    expect(find.text('Review import'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Text &&
            (widget.data?.contains('rejected-token-123') ?? false),
      ),
      findsNothing,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(ImportDetailsStep.tokenFieldKey))
          .controller
          ?.text,
      'rejected-token-123',
    );

    transport.statusCode = 200;
    await tester.tap(find.text('Review import'));
    await tester.pumpAndSettle();
    expect(find.text('No kanji were found.'), findsOneWidget);
    expect(find.text('Imported 0 kanji.'), findsNothing);
    final nothing = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Import'),
    );
    expect(nothing.onPressed, isNull);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byKey(ImportDetailsStep.tokenFieldKey), findsOneWidget);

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
      find.byKey(ImportDetailsStep.tokenFieldKey),
      'test-token-123456',
    );
    await tester.pump();
    await tester.tap(find.text('Review import'));
    await tester.pump();

    expect(find.text('Fetching your kanji…'), findsOneWidget);

    gate.release.complete(
      const WaniKaniHttpResult(statusCode: 401, body: '{}'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining("didn't accept that token"), findsOneWidget);
  });

  testWidgets(
    'a confirmed import leads to the goal, the plan and the first lesson',
    (tester) async {
      usePhone(tester);
      final progress = MemoryProgressRepository();
      await startPlacementStep(progress);
      final kanji = FakeKanjiRepository([
        testCard('sun', character: '日', keyword: 'sun', difficulty: 40),
        testCard('moon', character: '月', keyword: 'moon', difficulty: 10),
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
                  WaniKaniImporter(
                    api: WaniKaniApi(
                      transport: _Pages({
                        '/v2/assignments': [_futureAssignment],
                        '/v2/subjects': [_subject],
                        '/v2/review_statistics': const <Object?>[],
                      }),
                    ),
                  ),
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
            ChangeNotifierProvider(
              create: (_) => HomeController(
                kanjiRepository: kanji,
                progressRepository: progress,
              )..load(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const OnboardingGate(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await openWaniKani(tester);
      await tester.enterText(
        find.byKey(ImportDetailsStep.tokenFieldKey),
        'test-token-123456',
      );
      await tester.pump();
      await tester.tap(find.text('Review import'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Import'));
      await tester.pumpAndSettle();

      // The time is theirs to choose, and the plan says what came along.
      expect(
        find.text('Bring your progress, not your backlog.'),
        findsOneWidget,
      );
      expect(find.textContaining('1 kanji came over.'), findsOneWidget);
      await tester.tap(find.text('10 minutes'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('1 kanji you already know'), findsOneWidget);
      await tester.tap(find.text('Begin'));
      await tester.pumpAndSettle();

      expect(find.text('Practice Writing'), findsOneWidget);
      expect(find.text('moon'), findsOneWidget);
      expect(find.text('Imported 1 kanji.'), findsNothing);
      expect(find.text('How long each day?'), findsNothing);
      expect(find.text(ImportScreen.title), findsNothing);
      expect((await progress.getSettings()).dailyStudyMinutes, 10);
      expect((await progress.getSchedule('sun'))!.imported, isTrue);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text(ImportScreen.title), findsNothing);
      expect(find.text('Review import'), findsNothing);
      expect(find.byKey(ImportDetailsStep.tokenFieldKey), findsNothing);
    },
  );
}

class _Flow extends StatefulWidget {
  const _Flow();

  @override
  State<_Flow> createState() => _FlowState();
}

class _FlowState extends State<_Flow> {
  _After _after = _After.placement;

  @override
  Widget build(BuildContext context) {
    return switch (_after) {
      _After.placement => PlacementScreen(
        onFinished: () => setState(() => _after = _After.goal),
        onImported: () async => setState(() => _after = _After.lesson),
      ),
      _After.goal => DailyGoalScreen(onSelected: (_) async {}),
      _After.lesson => const Scaffold(
        body: Center(child: Text('First lesson')),
      ),
    };
  }
}

enum _After { placement, goal, lesson }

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

const _futureAssignment = {
  'id': 9,
  'object': 'assignment',
  'data': {
    'subject_id': 440,
    'subject_type': 'kanji',
    'srs_stage': 5,
    'started_at': '2020-01-01T00:00:00.000Z',
    'passed_at': '2020-06-01T00:00:00.000Z',
    'burned_at': null,
    'available_at': '2099-01-01T00:00:00.000Z',
  },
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
