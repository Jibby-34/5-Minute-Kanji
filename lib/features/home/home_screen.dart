import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/navigation/app_routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/time_format.dart';
import '../../widgets/hanko_seal.dart';
import '../../widgets/streak_mark.dart';
import '../../services/analytics/analytics_scope.dart';
import '../kanji_list/kanji_list_screen.dart';
import '../onboarding/reminder_prompt_screen.dart';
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
  /// A sitting has ended since the reminder question was last considered.
  bool _reminderCheckDue = false;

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
    _reminderCheckDue = true;
    _checkReminderQuestion();
  }

  /// Runs once Home is the screen in front.
  ///
  /// A finished sitting swaps itself for its summary, which ends the wait in
  /// [_startReview] while that summary is still showing.
  void _checkReminderQuestion() {
    if (!_reminderCheckDue || !mounted) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _reminderCheckDue = false;
    maybeAskAboutRemindersAgain(
      context,
      daysStudied: context.read<HomeController>().streak,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribes to this route coming back to the front.
    ModalRoute.isCurrentOf(context);
    if (_reminderCheckDue) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _checkReminderQuestion(),
      );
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
  });

  final HomeController home;
  final DateTime now;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenKanjiList;
  final VoidCallback onStart;
  final VoidCallback onLearnMore;

  @override
  Widget build(BuildContext context) {
    final action = home.studyAnywayAvailable
        ? 'Optional Practice'
        : home.recommendedCount > 0
        ? 'Start Review'
        : null;

    return Column(
      children: [
        _HomeHeader(
          streak: home.streak,
          onOpenSettings: onOpenSettings,
          onOpenKanjiList: onOpenKanjiList,
        ),
        Expanded(
          child: _HomeMiddle(home: home, now: now),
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
  const _HomeMiddle({required this.home, required this.now});

  final HomeController home;
  final DateTime now;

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
                        trial: home.trialProgressLabel,
                        tomorrow: tomorrowLabel(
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

/// What will be waiting on the next study day, or null when nothing is.
String? tomorrowLabel({required int reviews, required int newKanji}) {
  final parts = [
    if (reviews > 0) '$reviews ${reviews == 1 ? 'review' : 'reviews'}',
    if (newKanji > 0) '$newKanji new kanji',
  ];
  return parts.isEmpty ? null : 'Ready tomorrow: ${parts.join(' and ')}';
}

/// Quiet close to the day. No card: the message sits on the page itself.
class _CompletedStatus extends StatelessWidget {
  const _CompletedStatus({this.trial, this.tomorrow});

  final String? trial;
  final String? tomorrow;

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
        const SizedBox(height: 6),
        Text(
          'Nice work!',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: _muted,
            fontSize: 16,
            fontWeight: FontWeight.w400,
            height: 1.3,
          ),
        ),
        if (tomorrow case final tomorrow?) ...[
          const SizedBox(height: 10),
          Text(
            tomorrow,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: _ink,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ],
        if (trial != null) ...[
          const SizedBox(height: 10),
          Text(trial!, textAlign: TextAlign.center, style: _trialStyle(theme)),
        ],
      ],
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
