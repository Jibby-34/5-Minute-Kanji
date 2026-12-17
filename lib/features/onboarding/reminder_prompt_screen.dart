import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/notification_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/notification_gateway.dart';
import '../../services/reminder_scheduler.dart';
import '../../widgets/primary_button.dart';
import '../settings/settings_controller.dart';
import 'widgets/onboarding_scaffold.dart';

/// Offered once, after the first session, never at launch.
///
/// Both answers lead to the same place: the app. Declining only turns the
/// app's own reminder off, which Settings can turn back on later.
class ReminderPromptScreen extends StatelessWidget {
  const ReminderPromptScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => SettingsController(
        progressRepository: context.read<ProgressRepository>(),
        reminderScheduler: context.read<ReminderScheduler?>(),
        analytics: readAnalytics(context),
      )..load(),
      child: _ReminderPromptView(onDone: onDone),
    );
  }
}

class _ReminderPromptView extends StatelessWidget {
  const _ReminderPromptView({required this.onDone});

  final VoidCallback onDone;

  Future<void> _accept(BuildContext context) async {
    final controller = context.read<SettingsController>();
    // Reminders are on by default, so the OS prompt is the only thing missing.
    if (!controller.dailyReminderEnabled) {
      await controller.setDailyReminderEnabled(true);
    } else if (controller.notificationPermission !=
        NotificationPermission.granted) {
      await controller.requestPermission();
    }
    onDone();
  }

  Future<void> _decline(BuildContext context) async {
    await context.read<SettingsController>().setDailyReminderEnabled(false);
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
            const OnboardingHeadline(
              title: 'Want a reminder tomorrow?',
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
    final picked = await showTimePicker(
      context: context,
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
