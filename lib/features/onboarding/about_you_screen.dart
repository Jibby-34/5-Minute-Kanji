import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/onboarding.dart' hide OnboardingProgress;
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/onboarding_service.dart';
import '../../widgets/primary_button.dart';
import 'widgets/choice_option.dart';
import 'widgets/onboarding_scaffold.dart';

enum _Page { reason, obstacle, answer }

/// Two questions and what the app does about the second one.
///
/// Each answer is stored as it is given, so reopening the app continues at
/// the first question left.
class AboutYouScreen extends StatefulWidget {
  const AboutYouScreen({super.key, required this.onDone});

  final Future<void> Function() onDone;

  @override
  State<AboutYouScreen> createState() => _AboutYouScreenState();
}

class _AboutYouScreenState extends State<AboutYouScreen> {
  _Page? _page;
  LearningReason? _reason;
  StudyObstacle? _obstacle;
  bool _busy = false;
  final Set<_Page> _reported = {};

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final saved = await context.read<OnboardingService>().progress();
      _reason = saved.reason;
      _obstacle = saved.obstacle;
    } catch (_) {
      // Ask from the start.
    }
    if (!mounted) return;
    _show(
      _reason == null
          ? _Page.reason
          : _obstacle == null
          ? _Page.obstacle
          : _Page.answer,
    );
  }

  void _show(_Page page) {
    setState(() => _page = page);
    if (_reported.add(page)) {
      readAnalytics(context).onboardingStepViewed(step: page.name);
    }
  }

  void _back() {
    final page = _page;
    if (page == null || page == _Page.reason || _busy) return;
    _show(_Page.values[page.index - 1]);
  }

  Future<void> _continue() async {
    if (_busy) return;
    setState(() => _busy = true);
    final onboarding = context.read<OnboardingService>();
    final analytics = readAnalytics(context);
    try {
      switch (_page!) {
        case _Page.reason:
          analytics.onboardingReasonSelected(reason: _reason!.name);
          await onboarding.saveReason(_reason!);
          if (mounted) _show(_Page.obstacle);
        case _Page.obstacle:
          analytics.onboardingObstacleSelected(obstacle: _obstacle!.name);
          await onboarding.saveObstacle(_obstacle!);
          if (mounted) _show(_Page.answer);
        case _Page.answer:
          await widget.onDone();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    if (page == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final ready = switch (page) {
      _Page.reason => _reason != null,
      _Page.obstacle => _obstacle != null,
      _Page.answer => true,
    };

    return PopScope(
      canPop: page == _Page.reason,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: OnboardingScaffold(
        // A fresh scroll position for each page.
        key: ValueKey(page),
        step: 2 + page.index,
        onBack: page == _Page.reason ? null : _back,
        action: PrimaryButton(
          label: 'Continue',
          onPressed: ready && !_busy ? _continue : null,
        ),
        content: (context, height) => switch (page) {
          _Page.reason => _Question(
            title: 'Why are you learning kanji?',
            height: height,
            options: [
              for (final reason in LearningReason.values)
                ChoiceOption(
                  label: reason.label,
                  fontSize: 18,
                  selected: _reason == reason,
                  onTap: () => setState(() => _reason = reason),
                ),
            ],
          ),
          _Page.obstacle => _Question(
            title: 'What got in the way before?',
            height: height,
            options: [
              for (final obstacle in StudyObstacle.values)
                ChoiceOption(
                  label: obstacle.label,
                  fontSize: 18,
                  selected: _obstacle == obstacle,
                  onTap: () => setState(() => _obstacle = obstacle),
                ),
            ],
          ),
          _Page.answer => _Answer(obstacle: _obstacle!),
        },
      ),
    );
  }
}

class _Question extends StatelessWidget {
  const _Question({
    required this.title,
    required this.height,
    required this.options,
  });

  final String title;
  final double height;
  final List<Widget> options;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        OnboardingHeadline(title: title),
        SizedBox(height: (height * 0.05).clamp(20.0, 32.0)),
        for (final option in options) ...[option, const SizedBox(height: 8)],
      ],
    );
  }
}

/// How the app handles the thing that got in the way. Each line describes
/// something it really does.
class _Answer extends StatelessWidget {
  const _Answer({required this.obstacle});

  final StudyObstacle obstacle;

  @override
  Widget build(BuildContext context) {
    final (title, body, tiles) = switch (obstacle) {
      StudyObstacle.pileUp => (
        'Your reviews fit your time.',
        'You choose how long to study. The kanji that need it most come '
            'first, and the rest can wait, even after days away.',
        const [('忘', 'First'), ('会', 'Next'), ('山', 'Can wait')],
      ),
      StudyObstacle.forgetting => (
        'Kanji come back before they fade.',
        'Each kanji has its own schedule. Remember it and the wait grows. '
            'Miss it and you see it again sooner.',
        const [('水', 'Today'), ('水', 'In days'), ('水', 'In weeks')],
      ),
      StudyObstacle.writing => (
        "You'll write every kanji.",
        'You see the meaning, draw the kanji from memory, then compare it '
            'with the real one.',
        const [('?', 'Remember'), ('書', 'Draw'), ('書', 'Compare')],
      ),
      StudyObstacle.time => (
        'Five minutes is a full lesson.',
        'Pick your daily time and each lesson is planned to fit it, reviews '
            'and new kanji together.',
        const [('日', 'Review'), ('本', 'Review'), ('語', 'New')],
      ),
      StudyObstacle.starting => (
        "We'll start with the basics.",
        'You learn a few kanji a day. Each comes with a short story to '
            'remember it by, and you write it yourself.',
        const [('一', 'One'), ('日', 'Sun'), ('木', 'Tree')],
      ),
    };

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: _Example(tiles)),
        const SizedBox(height: 28),
        OnboardingHeadline(title: title),
        const SizedBox(height: 14),
        Text(
          body,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).mutedText,
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

/// Three kanji and what happens to each, left to right.
class _Example extends StatelessWidget {
  const _Example(this.tiles);

  final List<(String, String)> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        for (final (index, (glyph, caption)) in tiles.indexed) ...[
          if (index > 0) const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
              decoration: BoxDecoration(
                color: index == 0
                    ? theme.accentWash.withValues(alpha: 0.55)
                    : null,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: index == 0
                      ? theme.colorScheme.primary
                      : theme.hairline,
                  width: 1.4,
                ),
              ),
              child: Column(
                children: [
                  FittedBox(
                    child: Text(
                      glyph,
                      style: AppTypography.kanji(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: const [1.0, 0.75, 0.5][index],
                        ),
                        size: 46,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      caption,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: index == 0
                            ? theme.colorScheme.primary
                            : theme.mutedText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
