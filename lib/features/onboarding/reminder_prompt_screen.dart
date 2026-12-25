import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/notification_settings.dart';
import '../../core/navigation/app_routes.dart';
import '../../core/theme/app_theme.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/notification_gateway.dart';
import '../../services/reminder_scheduler.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/time_wheel_sheet.dart';
import '../settings/settings_controller.dart';
import 'widgets/onboarding_scaffold.dart';

/// Shows the reminder question and waits for it to close.
///
/// The first ask arranges the second before the screen opens, so leaving with
/// the back gesture counts as "Maybe Later" too. The second arranges nothing.
Future<void> showReminderPrompt(
  BuildContext context, {
  bool isSecondAsk = false,
}) async {
  final progress = context.read<ProgressRepository>();
  final navigator = Navigator.of(context);
  final route = AppRoutes.session<void>(
    context,
    ReminderPromptScreen(
      isSecondAsk: isSecondAsk,
      onDone: () => navigator.maybePop(),
    ),
  );
  final settings = await progress.getSettings();
  final daysStudied = (await progress.getStreak()).current;
  await progress.saveSettings(
    settings.copyWith(
      notifications: settings.notifications.copyWith(
        askAgainFromDay: isSecondAsk ? 0 : daysStudied + 1,
      ),
    ),
  );
  if (!navigator.mounted) return;
  await navigator.push(route);
}

/// Asks a second and last time, after a session on a later study day, if the
/// first question was put off.
Future<void> maybeAskAboutRemindersAgain(
  BuildContext context, {
  required int daysStudied,
}) async {
  if (context.read<ReminderScheduler?>() == null) return;
  try {
    final settings = await context.read<ProgressRepository>().getSettings();
    final fromDay = settings.notifications.askAgainFromDay;
    if (fromDay <= 0 || daysStudied < fromDay || !context.mounted) return;
    await showReminderPrompt(context, isSecondAsk: true);
  } catch (_) {
    // A question that cannot be asked is not worth an error.
  }
}

/// Offered after the first session, never at launch, and once more on a later
/// study day if it was put off.
///
/// Both answers lead to the same place: the app. Declining only turns the
/// app's own reminder off, which Settings can turn back on later.
class ReminderPromptScreen extends StatefulWidget {
  const ReminderPromptScreen({
    super.key,
    required this.onDone,
    this.isSecondAsk = false,
  });

  final VoidCallback onDone;
  final bool isSecondAsk;

  @override
  State<ReminderPromptScreen> createState() => _ReminderPromptScreenState();
}

class _ReminderPromptScreenState extends State<ReminderPromptScreen> {
  @override
  void initState() {
    super.initState();
    readAnalytics(context).reminderPromptShown(secondAsk: widget.isSecondAsk);
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => SettingsController(
        progressRepository: context.read<ProgressRepository>(),
        reminderScheduler: context.read<ReminderScheduler?>(),
        analytics: readAnalytics(context),
      )..load(),
      child: _ReminderPromptView(
        onDone: widget.onDone,
        isSecondAsk: widget.isSecondAsk,
      ),
    );
  }
}

class _ReminderPromptView extends StatelessWidget {
  const _ReminderPromptView({required this.onDone, required this.isSecondAsk});

  final VoidCallback onDone;
  final bool isSecondAsk;

  Future<void> _accept(BuildContext context) async {
    final controller = context.read<SettingsController>();
    final analytics = readAnalytics(context);
    await controller.acceptReminderPrompt();
    analytics.reminderPromptAnswered(
      secondAsk: isSecondAsk,
      accepted: true,
      permissionGranted:
          controller.notificationPermission == NotificationPermission.granted,
    );
    onDone();
  }

  Future<void> _decline(BuildContext context) async {
    final analytics = readAnalytics(context);
    await context.read<SettingsController>().declineReminderPrompt();
    analytics.reminderPromptAnswered(secondAsk: isSecondAsk, accepted: false);
    onDone();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SettingsController>();
    final busy = controller.loading;

    return OnboardingScaffold(
      action: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PrimaryButton(
            label: 'Remind Me',
            onPressed: busy ? null : () => _accept(context),
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            label: 'Maybe Later',
            onPressed: busy ? null : () => _decline(context),
          ),
        ],
      ),
      content: (context, height) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            OnboardingHeadline(
              title: isSecondAsk
                  ? 'Want a daily reminder?'
                  : 'Want a reminder tomorrow?',
              subtitle:
                  "We'll remind you when it's time\n"
                  'for your 5-minute kanji session.',
            ),
            SizedBox(height: (height * 0.06).clamp(24.0, 36.0)),
            _TimeChip(controller: controller),
          ],
        );
      },
    );
  }
}

/// The time the reminder would arrive, large enough to read as the answer.
/// Tapping it opens the time picker.
class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.controller});

  final SettingsController controller;

  Future<void> _pick(BuildContext context) async {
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
    final theme = Theme.of(context);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(
        hour: controller.reminderTime.hour,
        minute: controller.reminderTime.minute,
      ),
    );

    return Column(
      children: [
        Semantics(
          button: true,
          label: 'Reminder time $time. Tap to change.',
          excludeSemantics: true,
          child: Material(
            color: theme.cardWash,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: theme.hairline),
            ),
            child: InkWell(
              onTap: () => _pick(context),
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 28),
                alignment: Alignment.center,
                child: Text(
                  time,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Tap to change the time',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.mutedText,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}
