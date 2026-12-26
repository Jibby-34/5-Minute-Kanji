import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/legal/legal_links.dart';
import '../../core/models/daily_goal.dart';
import '../../core/models/notification_settings.dart';
import '../../core/models/start_of_day.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/time_format.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/curriculum/curriculum_access.dart';
import '../../services/curriculum/curriculum_links.dart';
import '../../services/placement_service.dart';
import '../../services/reminder_scheduler.dart';
import '../../services/test_flight.dart';
import '../../widgets/section_label.dart';
import '../../widgets/soft_card.dart';
import '../../widgets/time_wheel_sheet.dart';
import '../placement/placement_screen.dart';
import '../purchase/review_limit_prompt.dart';
import 'auto_new_cards_debugger_screen.dart';
import 'open_source_licenses_screen.dart';
import 'reinforcement_day_debugger_screen.dart';
import 'settings_controller.dart';

const _sectionGap = 28.0;
const _screenPadding = 20.0;

/// Inner padding of a card, and the icon column its rows line up on.
const _rowInset = 16.0;
const _iconSize = 22.0;
const _iconGap = 14.0;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => SettingsController(
        progressRepository: context.read<ProgressRepository>(),
        reminderScheduler: context.read<ReminderScheduler?>(),
        analytics: readAnalytics(context),
      )..load(),
      child: const _SettingsView(),
    );
  }
}

class _SettingsView extends StatefulWidget {
  const _SettingsView();

  @override
  State<_SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<_SettingsView>
    with WidgetsBindingObserver {
  /// Debug runs show the tools immediately. A TestFlight release adds them
  /// once iOS reports a sandbox receipt. An App Store install leaves this off.
  bool _showDeveloperTools = kDebugMode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadDeveloperTools());
  }

  Future<void> _loadDeveloperTools() async {
    final testFlight = await installedFromTestFlight();
    if (!mounted) return;
    final visible = reinforcementDebuggerVisible(
      debugMode: kDebugMode,
      testFlight: testFlight,
    );
    if (visible == _showDeveloperTools) return;
    setState(() => _showDeveloperTools = visible);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The user may have just changed notification permission in system
    // settings.
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<SettingsController>().refreshPermission();
    }
  }

  /// A retake only ever adds known kanji: kanji with progress are left out of
  /// the test, so nothing already learned is disturbed.
  Future<void> _retakePlacementTest(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Retake placement test?'),
          content: const Text(
            'This will reassess your level and update your starting kanji.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Retake test'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final service = context.read<PlacementService>();
    await service.restart();
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => PlacementScreen(
          onFinished: () => Navigator.of(routeContext).maybePop(),
        ),
      ),
    );
  }

  Future<void> _pickStartOfDay(
    BuildContext context,
    SettingsController controller,
  ) async {
    final current = controller.startOfDay;
    final picked = await showTimeWheelSheet(
      context,
      title: 'Start of day',
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked == null || !context.mounted) return;
    await controller.setStartOfDay(
      StartOfDay(hour: picked.hour, minute: picked.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SettingsController>();

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SettingsHeader(),
            Expanded(
              child: controller.loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        _screenPadding,
                        16,
                        _screenPadding,
                        40,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _FullVersionSection(),
                          _StudySection(controller: controller),
                          const SizedBox(height: _sectionGap),
                          const _ReminderSection(),
                          const SizedBox(height: _sectionGap),
                          _PreferencesSection(
                            controller: controller,
                            onPickStartOfDay: () =>
                                _pickStartOfDay(context, controller),
                            onRetakePlacement: () =>
                                _retakePlacementTest(context),
                          ),
                          const SizedBox(height: _sectionGap),
                          _PrivacySection(controller: controller),
                          const SizedBox(height: _sectionGap),
                          const _AboutSection(),
                          if (_showDeveloperTools) ...[
                            const SizedBox(height: _sectionGap),
                            _DeveloperSection(controller: controller),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 16, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Settings',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullVersionSection extends StatelessWidget {
  const _FullVersionSection();

  @override
  Widget build(BuildContext context) {
    CurriculumAccess? access;
    try {
      access = Provider.of<CurriculumAccess>(context);
    } on ProviderNotFoundException {
      access = null;
    }
    if (access == null || !access.isLoaded) return const SizedBox.shrink();
    final showUpgrade = !access.lifetimeOwned;
    final showManage = access.subscriptionActive;
    if (!showUpgrade && !showManage) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: _sectionGap),
      child: _SettingsSection(
        label: 'Full version',
        child: _GroupedCard(
          children: [
            if (showUpgrade)
              _SettingsRow(
                icon: Icons.lock_open_outlined,
                label: 'Unlock full version',
                subtitle: access.subscriptionActive
                    ? 'Subscribed monthly'
                    : access.trialProgressLabel,
                showChevron: true,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UnlockCurriculumScreen(),
                    ),
                  );
                },
              ),
            if (showUpgrade && showManage) const _CardDivider(),
            if (showManage)
              _SettingsRow(
                icon: Icons.credit_card_outlined,
                label: 'Manage subscription',
                subtitle: access.promptCancelMonthly
                    ? 'Cancel monthly in your store settings'
                    : 'Opens your store account',
                showChevron: true,
                onTap: () {
                  unawaited(openSubscriptionManagement());
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _StudySection extends StatelessWidget {
  const _StudySection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return _SettingsSection(
      label: 'Study',
      child: _GroupedCard(
        children: [
          Padding(
            padding: const EdgeInsets.all(_rowInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ControlHeading(
                  label: 'Daily study time',
                  value: '${controller.dailyStudyMinutes} minutes',
                ),
                const SizedBox(height: 12),
                _StudyTimeChoices(controller: controller),
              ],
            ),
          ),
          const _CardDivider(indent: _rowInset),
          Padding(
            padding: const EdgeInsets.all(_rowInset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _AutoNewKanjiSwitch(controller: controller),
                if (!controller.autoNewKanji) ...[
                  const SizedBox(height: 16),
                  _ControlHeading(
                    label: 'New kanji per day',
                    value: '${controller.newKanjiPerDay}',
                  ),
                  const SizedBox(height: 4),
                  _NewKanjiSlider(controller: controller),
                  const SizedBox(height: 4),
                  Text(
                    '${controller.estimate.label}\n'
                    'Fewer are added while reviews are overdue.',
                    style: _quietText(theme),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Turns the automatic new-kanji count on or off, and says what that means.
class _AutoNewKanjiSwitch extends StatelessWidget {
  const _AutoNewKanjiSwitch({required this.controller});

  final SettingsController controller;

  String get _note {
    if (!controller.autoNewKanji) {
      return 'Off. A fixed number can lead to less optimal sessions, with '
          'too many reviews on some days and too few on others.';
    }
    const base =
        'Chosen each day from your upcoming reviews, study time and overdue '
        'reviews.';
    final today = controller.autoNewKanjiToday;
    return today == null ? base : '$base Today: $today.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return MergeSemantics(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Automatic new kanji', style: _settingTitle(theme)),
                const SizedBox(height: 4),
                Text(_note, style: _quietText(theme)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            key: const Key('auto-new-kanji'),
            value: controller.autoNewKanji,
            onChanged: controller.setAutoNewKanji,
          ),
        ],
      ),
    );
  }
}

/// Names a control and shows its current value.
class _ControlHeading extends StatelessWidget {
  const _ControlHeading({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // The value drops under the label when large text leaves no room beside it.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(label, style: _settingTitle(theme)),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          ),
        ),
      ],
    );
  }
}

/// Study time presets side by side. The heading above carries the unit.
class _StudyTimeChoices extends StatelessWidget {
  const _StudyTimeChoices({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(color: theme.hairline),
      ),
      child: Row(
        children: [
          for (final minutes in _studyMinuteChoices(
            controller.dailyStudyMinutes,
          ))
            Expanded(
              child: _StudyTimeOption(
                minutes: minutes,
                selected: controller.dailyStudyMinutes == minutes,
                onTap: () => controller.setDailyStudyMinutes(minutes),
              ),
            ),
        ],
      ),
    );
  }
}

/// Presets, plus the stored value when it is not one of them (a custom goal
/// chosen during onboarding).
List<int> _studyMinuteChoices(int current) {
  final choices = [for (final goal in DailyGoal.presets) goal.minutes];
  if (!choices.contains(current)) {
    choices.add(current);
    choices.sort();
  }
  return choices;
}

class _StudyTimeOption extends StatelessWidget {
  const _StudyTimeOption({
    required this.minutes,
    required this.selected,
    required this.onTap,
  });

  final int minutes;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(AppTheme.buttonRadius - 4);

    return Semantics(
      label: '$minutes minutes',
      selected: selected,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? theme.colorScheme.primary : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$minutes',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? theme.colorScheme.onPrimary : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewKanjiSlider extends StatelessWidget {
  const _NewKanjiSlider({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 6,
        activeTrackColor: primary,
        inactiveTrackColor: theme.hairline,
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 10,
          elevation: 0,
          pressedElevation: 0,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
      ),
      child: Slider(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        min: 0,
        max: 50,
        divisions: 50,
        value: controller.newKanjiPerDay.toDouble(),
        label: '${controller.newKanjiPerDay}',
        semanticFormatterCallback: (value) =>
            '${value.round()} new kanji per day',
        onChanged: (value) => controller.setNewKanjiPerDay(value.round()),
      ),
    );
  }
}

class _ReminderSection extends StatelessWidget {
  const _ReminderSection();

  Future<void> _pickReminderTime(BuildContext context) async {
    final controller = context.read<SettingsController>();
    final current = controller.reminderTime;
    final picked = await showTimeWheelSheet(
      context,
      title: 'Reminder time',
      initialTime: TimeOfDay(hour: current.hour, minute: current.minute),
    );
    if (picked == null || !context.mounted) return;
    await controller.setReminderTime(
      ReminderTime(hour: picked.hour, minute: picked.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SettingsController>();
    final enabled = controller.dailyReminderEnabled;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(
        hour: controller.reminderTime.hour,
        minute: controller.reminderTime.minute,
      ),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

    return _SettingsSection(
      label: 'Reminders',
      child: _GroupedCard(
        children: [
          _SettingsRow(
            icon: Icons.notifications_none,
            label: 'Daily reminder',
            trailing: Switch.adaptive(
              value: enabled,
              onChanged: controller.setDailyReminderEnabled,
            ),
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.schedule,
            label: 'Reminder time',
            value: time,
            enabled: enabled,
            showChevron: true,
            onTap: enabled ? () => _pickReminderTime(context) : null,
          ),
          if (controller.remindersBlockedBySystem) ...[
            const _CardDivider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(52, 10, _rowInset, 12),
              child: _SystemNotificationsNotice(controller: controller),
            ),
          ],
        ],
      ),
    );
  }
}

class _PreferencesSection extends StatelessWidget {
  const _PreferencesSection({
    required this.controller,
    required this.onPickStartOfDay,
    required this.onRetakePlacement,
  });

  final SettingsController controller;
  final VoidCallback onPickStartOfDay;
  final VoidCallback onRetakePlacement;

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      label: 'Preferences',
      child: _GroupedCard(
        children: [
          _SettingsRow(
            icon: Icons.add_task,
            label: 'Offer extra practice',
            subtitle: 'Ask to keep going after a session',
            trailing: Switch.adaptive(
              value: controller.offerExtraPractice,
              onChanged: controller.setOfferExtraPractice,
            ),
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.wb_twilight,
            label: 'Start of day',
            subtitle: 'When a new study day begins',
            value: formatStartOfDay(controller.startOfDay),
            showChevron: true,
            onTap: onPickStartOfDay,
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.school_outlined,
            label: 'Placement test',
            subtitle: 'Retake it to reassess your level',
            showChevron: true,
            onTap: onRetakePlacement,
          ),
        ],
      ),
    );
  }
}

class _PrivacySection extends StatelessWidget {
  const _PrivacySection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      label: 'Privacy',
      child: _GroupedCard(
        children: [
          _SettingsRow(
            icon: Icons.bar_chart,
            label: 'Share usage data',
            subtitle: controller.shareUsageDataFailed
                ? "That couldn't be saved. Try again."
                : 'Anonymous usage stats and crash reports that help improve '
                      'the app',
            trailing: Switch.adaptive(
              key: const Key('share-usage-data'),
              value: controller.shareUsageData,
              onChanged: controller.setShareUsageData,
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      label: 'About',
      child: _GroupedCard(
        children: [
          _SettingsRow(
            icon: Icons.mail_outline,
            label: 'Contact support',
            showChevron: true,
            onTap: () => unawaited(openSupport(context)),
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.gavel_outlined,
            label: 'Terms of Use',
            showChevron: true,
            onTap: () => unawaited(openTermsOfUse(context)),
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.privacy_tip_outlined,
            label: 'Privacy Policy',
            showChevron: true,
            onTap: () => unawaited(openPrivacyPolicy(context)),
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.description_outlined,
            label: 'Open source licenses',
            showChevron: true,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OpenSourceLicensesScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Debug and TestFlight builds only.
class _DeveloperSection extends StatelessWidget {
  const _DeveloperSection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    return _SettingsSection(
      label: 'Developer',
      child: _GroupedCard(
        children: [
          _SettingsRow(
            icon: Icons.tune,
            label: 'Reinforcement Day Debugger',
            subtitle: 'Tune thresholds and preview day types.',
            showChevron: true,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReinforcementDayDebuggerScreen(),
                ),
              );
            },
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.insights,
            label: 'Auto New Kanji Debugger',
            subtitle: 'See the review forecast and tune the daily count.',
            showChevron: true,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AutoNewCardsDebuggerScreen(),
                ),
              );
            },
          ),
          const _CardDivider(),
          _SettingsRow(
            icon: Icons.refresh,
            label: 'Replan today\'s cards',
            subtitle: controller.replanDone
                ? 'Today\'s cards will be chosen again.'
                : 'For app updates and changes in the kanji data. '
                      'Learned kanji stay learned.',
            onTap: controller.replanning ? null : controller.replanToday,
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SectionLabel(label), const SizedBox(height: 10), child],
    );
  }
}

class _GroupedCard extends StatelessWidget {
  const _GroupedCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _CardDivider extends StatelessWidget {
  /// Defaults to starting under the row text, clear of the icon.
  const _CardDivider({this.indent = _rowInset + _iconSize + _iconGap});

  final double indent;

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      indent: indent,
      color: Theme.of(context).hairline,
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.showChevron = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canTap = enabled && onTap != null;
    final faded = theme.mutedText.withValues(alpha: 0.55);
    final labelStyle = _settingTitle(
      theme,
    )?.copyWith(color: enabled ? null : theme.mutedText);
    final valueStyle = theme.textTheme.bodyLarge?.copyWith(
      color: enabled ? theme.mutedText : faded,
    );

    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: EdgeInsets.fromLTRB(_rowInset, 8, showChevron ? 8 : 12, 8),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                icon,
                size: _iconSize,
                color: enabled ? theme.colorScheme.primary : faded,
              ),
            ),
            const SizedBox(width: _iconGap),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: labelStyle),
                  if (subtitle case final subtitle?) ...[
                    const SizedBox(height: 2),
                    Text(subtitle, style: _quietText(theme)),
                  ],
                ],
              ),
            ),
            if (value case final value?) ...[
              const SizedBox(width: 12),
              Text(value, style: valueStyle),
            ],
            if (trailing case final trailing?) ...[
              const SizedBox(width: 8),
              trailing,
            ],
            if (showChevron) ...[
              const SizedBox(width: 2),
              ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: enabled ? theme.mutedText : faded,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    if (!canTap) {
      return MergeSemantics(child: row);
    }

    return MergeSemantics(
      child: Material(
        color: Colors.transparent,
        child: InkWell(onTap: onTap, child: row),
      ),
    );
  }
}

TextStyle? _settingTitle(ThemeData theme) {
  return theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600);
}

TextStyle? _quietText(ThemeData theme) {
  return theme.textTheme.bodyMedium?.copyWith(
    color: theme.mutedText,
    height: 1.4,
  );
}

/// Shown only when reminders are on and the OS will not deliver them.
class _SystemNotificationsNotice extends StatelessWidget {
  const _SystemNotificationsNotice({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canRequest = controller.canRequestPermission;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          canRequest
              ? 'Allow notifications to receive your daily reminder.'
              : 'Notifications are disabled in system settings.',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.mutedText),
        ),
        const SizedBox(height: 4),
        TextButton(
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            alignment: Alignment.centerLeft,
          ),
          onPressed: canRequest
              ? controller.requestPermission
              : controller.openSystemNotificationSettings,
          child: Text(canRequest ? 'Allow' : 'Open Settings'),
        ),
      ],
    );
  }
}
