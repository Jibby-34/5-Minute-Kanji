import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/legal/legal_links.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../services/curriculum/curriculum_access.dart';
import '../../services/curriculum/curriculum_links.dart';
import '../../services/curriculum/curriculum_products.dart';

/// Where a paywall was opened from. The words at the top depend on it.
enum PaywallPlacement {
  settings('settings'),

  /// The free-kanji count on Home.
  home('home'),

  /// Once, on the way back to Home after the last free kanji was learned.
  freeLimit('free_limit'),

  /// Once, after the first lesson.
  dayOne('day_one');

  const PaywallPlacement(this.analyticsName);

  final String analyticsName;

  /// Offers the learner did not ask for. They get a worded way out as well
  /// as the close button.
  bool get isOffer => this == freeLimit || this == dayOne;
}

/// Opens the paywall and waits for it to close.
Future<void> openPaywall(BuildContext context, PaywallPlacement placement) {
  // A leftover tip would cover the plans.
  ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => UnlockCurriculumScreen(placement: placement),
    ),
  );
}

/// The one purchase screen. [placement] says how the learner got here.
class UnlockCurriculumScreen extends StatefulWidget {
  const UnlockCurriculumScreen({
    super.key,
    this.placement = PaywallPlacement.settings,
  });

  final PaywallPlacement placement;

  @override
  State<UnlockCurriculumScreen> createState() => _UnlockCurriculumScreenState();
}

class _UnlockCurriculumScreenState extends State<UnlockCurriculumScreen> {
  CurriculumAccess? _access;
  CurriculumNotice? _seenNotice;
  bool _ownedLifetime = false;
  bool _subscribed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<CurriculumAccess>().analytics.paywallViewed(
        placement: widget.placement.analyticsName,
      );
    });
  }

  void _reportDismissed() {
    final access = _access;
    if (access == null) return;
    final bought =
        access.lifetimeOwned != _ownedLifetime ||
        access.subscriptionActive != _subscribed;
    if (bought) return;
    access.analytics.paywallDismissed(
      placement: widget.placement.analyticsName,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final access = context.read<CurriculumAccess>();
    if (identical(_access, access)) return;
    _access?.removeListener(_onAccess);
    _access = access;
    _seenNotice = access.notice;
    _ownedLifetime = access.lifetimeOwned;
    _subscribed = access.subscriptionActive;
    access.addListener(_onAccess);
    if (access.lifetimeOwned && !access.promptCancelMonthly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _access?.lifetimeOwned != true) return;
        if (_access?.promptCancelMonthly == true) return;
        Navigator.of(context).maybePop();
      });
    }
  }

  void _onAccess() {
    if (!mounted) return;
    final access = _access;
    if (access == null) return;
    final previous = _seenNotice;
    _seenNotice = access.notice;
    if (access.promptCancelMonthly) {
      setState(() {});
      return;
    }
    final justUnlocked =
        previous != CurriculumNotice.unlocked &&
        access.notice == CurriculumNotice.unlocked;
    if (justUnlocked) Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _access?.removeListener(_onAccess);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = context.watch<CurriculumAccess>();

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _reportDismissed();
      },
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final tight = constraints.maxHeight < 700;
              return CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 0, 24, tight ? 4 : 8),
                      child: _PaywallColumn(
                        access: access,
                        placement: widget.placement,
                        tight: tight,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PaywallColumn extends StatelessWidget {
  const _PaywallColumn({
    required this.access,
    required this.placement,
    required this.tight,
  });

  final CurriculumAccess access;
  final PaywallPlacement placement;
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = _statusMessage(access);
    final gap = tight ? 8.0 : 12.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: IconButton(
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close),
          ),
        ),
        Text(
          _title(access, placement),
          style: theme.textTheme.headlineMedium?.copyWith(
            fontSize: 32,
            fontWeight: FontWeight.w700,
            height: 1.05,
            letterSpacing: -0.6,
            color: AppColors.charcoal,
          ),
        ),
        SizedBox(height: tight ? 6 : 8),
        Text(
          _subtitle(access, placement),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontSize: 17,
            height: 1.25,
            color: AppColors.muted,
          ),
        ),
        SizedBox(height: tight ? 14 : 22),
        _BenefitList(gap: gap, compact: tight),
        SizedBox(height: tight ? 16 : 28),
        const Spacer(),
        _LifetimeHero(access: access, placement: placement, tight: tight),
        SizedBox(height: tight ? 10 : 14),
        _MonthlyRow(access: access, placement: placement),
        if (access.storeUnavailable) ...[
          const SizedBox(height: 12),
          Text(
            'The store is unavailable right now. You can keep reviewing.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.muted,
              height: 1.4,
            ),
          ),
        ] else if (access.productsFailedToLoad &&
            access.localizedPrice == null) ...[
          const SizedBox(height: 12),
          Text(
            'The store products could not be loaded.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
              height: 1.4,
            ),
          ),
        ],
        if (message != null) ...[
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: _messageStyle(theme, access),
          ),
        ],
        if (access.promptCancelMonthly) ...[
          const SizedBox(height: 12),
          Text(
            _cancelMonthlyCopy,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
          ),
        ],
        if (access.subscriptionActive)
          _ManageSubscriptionButton(access: access),
        SizedBox(height: tight ? 10 : 14),
        Text(
          access.monthlyDisclosure,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            height: 1.4,
            color: AppColors.muted,
          ),
        ),
        if (placement.isOffer && !access.unlocked) ...[
          SizedBox(height: tight ? 2 : 6),
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(
              access.trialLimitReached
                  ? 'Keep reviewing for free'
                  : 'Continue with free kanji',
            ),
          ),
        ],
        SizedBox(height: tight ? 4 : 8),
        _PaywallLinks(access: access),
      ],
    );
  }
}

class _BenefitList extends StatelessWidget {
  const _BenefitList({required this.gap, required this.compact});

  final double gap;
  final bool compact;

  /// Only what the purchase adds. Reviews, and everything else about the
  /// free kanji, stay free.
  static const _items = [
    'All $curriculumKanjiCountLabel kanji, not just your first $freeKanjiLimit',
    'New kanji keep joining your daily plan',
    'A mnemonic and writing practice for each one',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge?.copyWith(
      fontSize: compact ? 16 : 17,
      height: 1.2,
      color: AppColors.charcoal,
    );
    return Column(
      children: [
        for (var i = 0; i < _items.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.indigoWash,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check,
                  size: 15,
                  color: AppColors.indigo,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(_items[i], style: style)),
            ],
          ),
        ],
      ],
    );
  }
}

class _LifetimeHero extends StatelessWidget {
  const _LifetimeHero({
    required this.access,
    required this.placement,
    required this.tight,
  });

  final CurriculumAccess access;
  final PaywallPlacement placement;
  final bool tight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final price = access.localizedPrice;

    return Padding(
      padding: const EdgeInsets.only(top: 13),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.indigoWash,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: AppColors.indigo, width: 2),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Lifetime',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.charcoal,
                    ),
                  ),
                  SizedBox(height: tight ? 4 : 8),
                  if (price == null)
                    Text(
                      'The price will appear when the store responds.',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontSize: 16,
                        height: 1.3,
                        color: AppColors.muted,
                      ),
                    )
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            price,
                            style: theme.textTheme.displaySmall?.copyWith(
                              fontSize: 60,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              letterSpacing: -2,
                              color: AppColors.charcoal,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'one time',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 16,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 18),
                  Text(
                    'Learn every kanji, with no subscription.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 16,
                      height: 1.3,
                      color: AppColors.muted,
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: access.purchaseInProgress || access.lifetimeOwned
                        ? null
                        : () => access.buy(placement: placement.analyticsName),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.indigo,
                      foregroundColor: theme.colorScheme.onPrimary,
                      disabledBackgroundColor: AppColors.indigo.withValues(
                        alpha: 0.45,
                      ),
                      disabledForegroundColor: theme.colorScheme.onPrimary,
                      elevation: 0,
                      minimumSize: const Size.fromHeight(0),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      textStyle: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    child: Text(
                      access.purchaseInProgress
                          ? 'Contacting the store…'
                          : 'Unlock full version',
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: -13,
            left: 18,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.indigo,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 4,
                  horizontal: 12,
                ),
                child: Text(
                  'BEST VALUE',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: theme.colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyRow extends StatelessWidget {
  const _MonthlyRow({required this.access, required this.placement});

  final CurriculumAccess access;
  final PaywallPlacement placement;

  @override
  Widget build(BuildContext context) {
    if (access.lifetimeOwned || access.subscriptionActive) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final price = access.monthlyPrice;
    final line = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 15,
      height: 1.2,
    );

    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.hairline)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: line,
                  children: [
                    TextSpan(
                      text: 'Monthly',
                      style: line?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.charcoal,
                      ),
                    ),
                    if (price != null)
                      TextSpan(
                        text: ' · $price / month',
                        style: line?.copyWith(color: AppColors.muted),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: access.purchaseInProgress
                  ? null
                  : () => access.buyMonthly(placement: placement.analyticsName),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.indigo,
                backgroundColor: Colors.transparent,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 16,
                ),
                side: const BorderSide(color: AppColors.indigo, width: 1.5),
                shape: const StadiumBorder(),
                textStyle: theme.textTheme.labelLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Subscribe'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaywallLinks extends StatelessWidget {
  const _PaywallLinks({required this.access});

  final CurriculumAccess access;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: AppColors.indigo,
    );
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          _PaywallLink(
            label: 'Terms of Use',
            style: style,
            onPressed: () => unawaited(openTermsOfUse(context)),
          ),
          const SizedBox(width: 18),
          _PaywallLink(
            label: 'Privacy Policy',
            style: style,
            onPressed: () => unawaited(openPrivacyPolicy(context)),
          ),
          const SizedBox(width: 18),
          _PaywallLink(
            label: 'Restore Purchases',
            style: style,
            onPressed: access.purchaseInProgress ? null : access.restore,
          ),
        ],
      ),
    );
  }
}

class _PaywallLink extends StatelessWidget {
  const _PaywallLink({
    required this.label,
    required this.style,
    required this.onPressed,
  });

  final String label;
  final TextStyle? style;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.indigo,
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: style,
      ),
      child: Text(label),
    );
  }
}

class _ManageSubscriptionButton extends StatelessWidget {
  const _ManageSubscriptionButton({required this.access});

  final CurriculumAccess access;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: access.purchaseInProgress
          ? null
          : () {
              unawaited(openSubscriptionManagement());
            },
      child: const Text('Manage subscription'),
    );
  }
}

String _title(CurriculumAccess access, PaywallPlacement placement) {
  final learned = access.studiedCount;
  // Someone whose subscription ended can be well past the free kanji.
  if (placement == PaywallPlacement.freeLimit && learned <= freeKanjiLimit) {
    return "You've learned your first $freeKanjiLimit kanji";
  }
  if (placement == PaywallPlacement.dayOne && learned > 0) {
    return "You've learned your first $learned kanji";
  }
  return 'Unlock the full curriculum';
}

String _subtitle(CurriculumAccess access, PaywallPlacement placement) {
  final left = access.newKanjiLeft;
  if (left == null) return 'You have the full curriculum.';
  if (left == 0) {
    return 'Unlock the full curriculum to learn more. Reviews stay free.';
  }
  if (placement == PaywallPlacement.dayOne) {
    return 'You have $left more free. Unlock the rest now, or keep going '
        'and decide later.';
  }
  return 'You have $left free kanji left. Reviews always stay free.';
}

const _cancelMonthlyCopy =
    'Lifetime is unlocked. Cancel the monthly subscription in your store '
    'account settings so you are not billed again. It can\'t be cancelled '
    'from inside the app.';

String? _statusMessage(CurriculumAccess access) {
  return switch (access.notice) {
    CurriculumNotice.failed ||
    CurriculumNotice.pending ||
    CurriculumNotice.cancelled ||
    CurriculumNotice.nothingToRestore ||
    CurriculumNotice.cancelMonthly => access.purchaseMessage,
    CurriculumNotice.none || CurriculumNotice.unlocked => null,
  };
}

TextStyle? _messageStyle(ThemeData theme, CurriculumAccess access) {
  final failed = access.notice == CurriculumNotice.failed;
  return theme.textTheme.bodyMedium?.copyWith(
    color: failed ? theme.colorScheme.error : theme.mutedText,
    height: 1.4,
  );
}
