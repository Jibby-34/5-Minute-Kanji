import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/bottom_action_inset.dart';
import '../../../widgets/section_label.dart';

/// Number of set-up steps the dots represent: welcome, reason, obstacle, how
/// the app helps, placement, daily goal, plan.
/// The screens after the first session are a result and an ask, not set-up,
/// so they carry no progress.
const int onboardingSetupSteps = 7;

/// Builds the middle zone. [height] is the space the zone has to work with,
/// so screens can scale a hero element instead of guessing.
typedef OnboardingContentBuilder =
    Widget Function(BuildContext context, double height);

/// Shared frame for every onboarding screen: a light header, one main idea in
/// the middle, and the action pinned above the home indicator.
class OnboardingScaffold extends StatelessWidget {
  const OnboardingScaffold({
    super.key,
    required this.content,
    required this.action,
    this.step,
    this.header,
    this.onBack,
    this.horizontalPadding = 28,
  });

  /// Middle zone.
  final OnboardingContentBuilder content;

  /// Bottom zone. Usually a [PrimaryButton] or a pair of actions.
  final Widget action;

  /// 1-based set-up step, when the screen is part of the set-up sequence.
  final int? step;

  /// Replaces the default progress row, for screens with their own header.
  final Widget? header;

  /// Shows a back arrow beside the dots.
  final VoidCallback? onBack;

  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    // Screens without a header keep the same top space, so the middle zone
    // starts at the same height throughout the flow.
    final head =
        header ??
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            14,
            horizontalPadding,
            0,
          ),
          child: SizedBox(
            height: 28,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (step != null) Center(child: OnboardingProgress(step!)),
                if (onBack != null)
                  Positioned(
                    left: -12,
                    top: -10,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back),
                    ),
                  ),
              ],
            ),
          ),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            head,
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                      vertical: 8,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight - 16,
                      ),
                      child: content(context, constraints.maxHeight - 16),
                    ),
                  );
                },
              ),
            ),
            BottomActionInset(
              horizontalPadding: horizontalPadding,
              child: action,
            ),
          ],
        ),
      ),
    );
  }
}

/// Step dots. Only the current step is a navy pill, so the last step does
/// not collapse into a row of identical marks.
class OnboardingProgress extends StatelessWidget {
  const OnboardingProgress(
    this.step, {
    super.key,
    this.total = onboardingSetupSteps,
  });

  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inactive = Color.alphaBlend(
      theme.mutedText.withValues(alpha: 0.7),
      theme.scaffoldBackgroundColor,
    );

    return Semantics(
      label: 'Step $step of $total',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var index = 1; index <= total; index++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                width: index == step ? 18 : 7,
                height: 7,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  color: index == step ? theme.colorScheme.primary : inactive,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Title, with optional label above and supporting line below.
class OnboardingHeadline extends StatelessWidget {
  const OnboardingHeadline({
    super.key,
    required this.title,
    this.label,
    this.subtitle,
    this.align = TextAlign.center,
  });

  final String title;
  final String? label;
  final String? subtitle;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cross = align == TextAlign.center
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start;

    return Column(
      crossAxisAlignment: cross,
      children: [
        if (label != null) ...[
          SectionLabel(label!, align: align),
          const SizedBox(height: 12),
        ],
        Text(
          title,
          textAlign: align,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontSize: 32,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.8,
            height: 1.15,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 12),
          Text(
            subtitle!,
            textAlign: align,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.mutedText,
              fontSize: 15,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

/// A number worth reading from across the room, with its unit underneath.
class OnboardingStat extends StatelessWidget {
  const OnboardingStat({super.key, required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Text(
          value,
          style: theme.textTheme.displayMedium?.copyWith(
            fontWeight: FontWeight.w600,
            letterSpacing: -1.5,
            height: 1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w500,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}
