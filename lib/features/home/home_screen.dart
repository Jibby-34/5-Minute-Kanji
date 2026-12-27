import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/navigation/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';
import '../../widgets/hanko_seal.dart';
import '../../widgets/streak_mark.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/curriculum/curriculum_products.dart';
import '../kanji_list/kanji_list_screen.dart';
import '../onboarding/reminder_prompt_screen.dart';
import '../purchase/unlock_curriculum_screen.dart';
import '../review/review_screen.dart';
import '../settings/settings_screen.dart';
import 'home_controller.dart';
import 'study_plan_card.dart';

const _page = Color(0xFFF3EFE7);
const _ink = Color(0xFF1C1A17);
const _muted = Color(0xFF5C574E);
const _line = Color(0xFFD9D2C3);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  /// A sitting has ended and nothing has been asked about it yet.
  bool _sittingEnded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<HomeController>().load(showLoading: false);
    }
  }

  Future<void> _startReview({
    required bool studyAnyway,
    bool learnMore = false,
  }) async {
    final home = context.read<HomeController>();
    final cards = learnMore
        ? await home.extraNewCards()
        : await home.cardsForSession(studyAnyway: studyAnyway);
    if (!mounted) return;
    if (cards.isEmpty) {
      await home.load(showLoading: false);
      return;
    }

    if (learnMore) {
      readAnalytics(context).extraKanjiStarted(newCards: cards.length);
    }
    await Navigator.of(context).push(
      AppRoutes.session(
        context,
        ReviewScreen(
          cards: cards,
          isStudyAnyway: studyAnyway || learnMore,
          config: home.config,
        ),
      ),
    );
    if (!mounted) return;
    await home.load(showLoading: false);
    _sittingEnded = true;
    unawaited(_followUpSitting());
  }

  /// Runs once Home is the screen in front.
  ///
  /// A finished sitting swaps itself for its summary, which ends the wait in
  /// [_startReview] while that summary is still showing.
  ///
  /// Finishing the free kanji is asked about first. One question a sitting:
  /// the reminder can wait for the next.
  Future<void> _followUpSitting() async {
    if (!_sittingEnded || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _sittingEnded = false;
    final access = context.read<HomeController>().curriculumAccess;
    if (access != null && access.limitOfferDue) {
      try {
        await access.markLimitOfferShown();
      } catch (_) {
        // Shown again after the next sitting, which beats never.
      }
      if (mounted) await _openPaywall(PaywallPlacement.freeLimit);
      return;
    }
    await maybeAskAboutRemindersAgain(
      context,
      daysStudied: context.read<HomeController>().streak,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribes to this route coming back to the front.
    ModalRoute.isCurrentOf(context);
    if (_sittingEnded) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_followUpSitting()),
      );
    }
  }

  Future<void> _openPaywall(PaywallPlacement placement) async {
    await openPaywall(context, placement);
    if (mounted) {
      await context.read<HomeController>().load(showLoading: false);
    }
  }

  Future<void> _openKanjiList() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const KanjiListScreen()));
    if (mounted) {
      await context.read<HomeController>().load(showLoading: false);
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    if (mounted) {
      await context.read<HomeController>().load(showLoading: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = context.watch<HomeController>();
    final now = DateTime.now();
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Scaffold(
      backgroundColor: _page,
      body: SafeArea(
        bottom: false,
        child: home.loading
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
            : Padding(
                padding: EdgeInsets.fromLTRB(20, 20, 20, 32 + bottomInset),
                child: _HomeBody(
                  home: home,
                  now: now,
                  onOpenSettings: _openSettings,
                  onOpenKanjiList: _openKanjiList,
                  onStart: () =>
                      _startReview(studyAnyway: home.studyAnywayAvailable),
                  onLearnMore: () =>
                      _startReview(studyAnyway: false, learnMore: true),
                  onOpenPaywall: () => _openPaywall(PaywallPlacement.home),
                  onRetry: () => home.load(),
                ),
              ),
      ),
    );
  }
}

class _HomeBody extends StatelessWidget {
  const _HomeBody({
    required this.home,
    required this.now,
    required this.onOpenSettings,
    required this.onOpenKanjiList,
    required this.onStart,
    required this.onLearnMore,
    required this.onOpenPaywall,
    required this.onRetry,
  });

  final HomeController home;
  final DateTime now;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenKanjiList;
  final VoidCallback onStart;
  final VoidCallback onLearnMore;
  final VoidCallback onOpenPaywall;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final action = home.studyAnywayAvailable
        ? 'Optional Practice'
        : home.recommendedCount > 0
        ? 'Start Review'
        : null;
    final done = home.studyAnywayAvailable || home.recommendedCount <= 0;
    final freeLearned = home.freeKanjiLearned;

    return Column(
      children: [
        _HomeHeader(
          streak: home.streak,
          onOpenSettings: onOpenSettings,
          onOpenKanjiList: onOpenKanjiList,
        ),
        Expanded(
          child: home.loadFailed
              ? const _LoadFailedNotice()
              : _HomeMiddle(home: home, now: now, onOpenPaywall: onOpenPaywall),
        ),
        if (home.loadFailed)
          _StartButton(label: 'Try Again', onPressed: onRetry)
        else if (done && freeLearned != null)
          _FreeKanjiBar(
            learned: freeLearned,
            limit: freeKanjiLimit,
            onTap: onOpenPaywall,
          ),
        if (action != null)
          _StartButton(label: action, onPressed: onStart)
        else if (home.extraNewCount > 0)
          _StartButton(
            label: 'Learn ${home.extraNewCount} More',
            onPressed: onLearnMore,
          ),
      ],
    );
  }
}

/// Stands in for the study plan, so a failed load does not read as a finished
/// day.
class _LoadFailedNotice extends StatelessWidget {
  const _LoadFailedNotice();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Today's plan couldn't be loaded",
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(color: _ink),
            ),
            const SizedBox(height: 8),
            Text(
              'Your progress has not been changed.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: _muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings, days studied, and the kanji list. The count lives here so the
/// study card can stay about today's sitting.
class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.streak,
    required this.onOpenSettings,
    required this.onOpenKanjiList,
  });

  final int streak;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenKanjiList;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          _NavIconButton(
            tooltip: 'Settings',
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_outlined, size: 22, color: _ink),
          ),
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _StreakChip(streak: streak),
              ),
            ),
          ),
          _NavIconButton(
            tooltip: 'Kanji list',
            onPressed: onOpenKanjiList,
            icon: const SizedBox(
              width: 22,
              height: 22,
              child: CustomPaint(painter: _KanjiListIconPainter()),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavIconButton extends StatelessWidget {
  const _NavIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: icon,
        style: IconButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: _ink,
          fixedSize: const Size(48, 48),
          minimumSize: const Size(48, 48),
          maximumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          side: const BorderSide(color: _line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({required this.streak});

  final int streak;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = theme.textTheme.titleMedium?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: _ink,
      height: 1,
    );
    final caption = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      color: _muted,
      height: 1,
    );

    return SizedBox(
      height: 40,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const HankoSeal(size: 26),
          const SizedBox(width: 10),
          Text('$streak', style: value),
          const SizedBox(width: 6),
          Text(daysStudiedLabel(streak), style: caption),
        ],
      ),
    );
  }
}

/// Four rounded squares. A stroke icon, so it matches the settings outline.
class _KanjiListIconPainter extends CustomPainter {
  const _KanjiListIconPainter();

  static const _stroke = 1.6;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeJoin = StrokeJoin.round;

    const gap = 3.0;
    final box = (size.shortestSide - gap) / 2;
    final radius = Radius.circular(box * 0.28);
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < 2; column++) {
        final rect = Rect.fromLTWH(
          column * (box + gap),
          row * (box + gap),
          box,
          box,
        ).deflate(_stroke / 2);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _KanjiListIconPainter oldDelegate) => false;
}

/// Today's card, centered in whatever height is left. The greeting sits above
/// it only while there is a study plan to start.
///
/// The page stays locked when everything fits. Short screens can still
/// scroll instead of overflowing.
class _HomeMiddle extends StatelessWidget {
  const _HomeMiddle({
    required this.home,
    required this.now,
    required this.onOpenPaywall,
  });

  final HomeController home;
  final DateTime now;
  final VoidCallback onOpenPaywall;

  @override
  Widget build(BuildContext context) {
    // Nothing left in today's plan, with or without optional cards.
    final done = home.studyAnywayAvailable || home.recommendedCount <= 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(
            context,
          ).copyWith(overscroll: false, physics: const ClampingScrollPhysics()),
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (done)
                      _CompletedStatus(
                        tomorrow: tomorrowItems(
                          reviews: home.tomorrowReviews,
                          newKanji: home.tomorrowNew,
                        ),
                      )
                    else ...[
                      Text(
                        greetingFor(now),
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: _muted,
                              fontSize: 24,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                      ),
                      const SizedBox(height: 32),
                      StudyPlanCard(
                        allocation: home.studyAllocation,
                        dayType: home.studyDayType,
                        trial: home.trialProgressLabel,
                        onTrialTap: onOpenPaywall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What will be waiting on the next study day, as (count, noun) pairs.
/// Empty when nothing is.
List<(int, String)> tomorrowItems({
  required int reviews,
  required int newKanji,
}) {
  return [
    if (reviews > 0) (reviews, reviews == 1 ? 'review' : 'reviews'),
    if (newKanji > 0) (newKanji, 'new kanji'),
  ];
}

/// Quiet close to the day. No card: the message sits on the page itself.
class _CompletedStatus extends StatelessWidget {
  const _CompletedStatus({this.tomorrow = const []});

  final List<(int, String)> tomorrow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        const HankoSeal(glyph: '完', size: 44),
        const SizedBox(height: 20),
        Text(
          "You're done for today!",
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            color: _ink,
            fontSize: 30,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        if (tomorrow.isNotEmpty) ...[
          const SizedBox(height: 22),
          Text(
            'Tomorrow',
            textAlign: TextAlign.center,
            style: _trialStyle(theme).copyWith(fontSize: 13),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (count, noun) in tomorrow)
                _CountBubble(count: count, noun: noun),
            ],
          ),
        ],
      ],
    );
  }
}

/// A small read-only pill such as "2 reviews". Not a button.
class _CountBubble extends StatelessWidget {
  const _CountBubble({required this.count, required this.noun});

  final int count;
  final String noun;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: _ink, fontSize: 14, height: 1.2);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.slip,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _line),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$count',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: ' $noun'),
          ],
        ),
        style: style,
      ),
    );
  }
}

/// How much of the free trial is used, sitting with the button that spends it.
/// Opens the paywall.
class _FreeKanjiBar extends StatelessWidget {
  const _FreeKanjiBar({
    required this.learned,
    required this.limit,
    required this.onTap,
  });

  final int learned;
  final int limit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = _trialStyle(Theme.of(context)).copyWith(fontSize: 13);
    final shown = learned.clamp(0, limit);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: limit == 0 ? 0 : shown / limit,
                    minHeight: 5,
                    backgroundColor: _line,
                    color: AppColors.shu,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        shown >= limit ? 'Unlock more kanji' : 'Free kanji',
                        style: style,
                      ),
                    ),
                    Text('$shown / $limit', style: style),
                    const SizedBox(width: 2),
                    const Icon(Icons.chevron_right, size: 18, color: _muted),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

TextStyle _trialStyle(ThemeData theme) {
  return (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
    color: _muted,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.3,
  );
}

class _StartButton extends StatelessWidget {
  const _StartButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      width: double.infinity,
      height: 64,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.indigo,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size.fromHeight(64),
          textStyle: theme.textTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
