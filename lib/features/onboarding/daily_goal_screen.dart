import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/daily_goal.dart';
import '../../core/theme/app_theme.dart';
import '../../services/onboarding_service.dart';
import '../../widgets/primary_button.dart';
import 'widgets/choice_option.dart';
import 'widgets/onboarding_scaffold.dart';

/// Asks for a time budget, not a kanji count: the number of new kanji a day is
/// derived from it and lands in the same setting the user can change later.
class DailyGoalScreen extends StatefulWidget {
  const DailyGoalScreen({
    super.key,
    required this.onSelected,
    this.importedCount = 0,
  });

  /// Kanji just brought over from WaniKani or Anki. Changes the wording for
  /// someone who arrives with a backlog.
  final int importedCount;

  /// Called with the chosen goal. Saving happens in the caller so the flow can
  /// advance only once the goal is stored.
  final Future<void> Function(DailyGoal goal) onSelected;

  @override
  State<DailyGoalScreen> createState() => _DailyGoalScreenState();
}

class _DailyGoalScreenState extends State<DailyGoalScreen> {
  int _minutes = DailyGoal.recommended.minutes;
  int _customMinutes = 20;
  bool _custom = false;
  bool _saving = false;

  void _selectPreset(DailyGoal goal) {
    setState(() {
      _custom = false;
      _minutes = goal.minutes;
    });
  }

  void _selectCustom() {
    setState(() {
      _custom = true;
      _minutes = _customMinutes;
    });
  }

  void _setCustomMinutes(int value) {
    setState(() {
      _customMinutes = value;
      _minutes = value;
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _saving = true);
    await widget.onSelected(DailyGoal(_minutes));
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newPerDay = context.read<OnboardingService>().newKanjiPerDayFor(
      DailyGoal(_minutes),
    );

    return OnboardingScaffold(
      step: 6,
      action: PrimaryButton(
        label: 'Continue',
        onPressed: _saving ? null : _submit,
      ),
      content: (context, height) {
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.importedCount > 0)
              OnboardingHeadline(
                title: 'Bring your progress, not your backlog.',
                subtitle:
                    '${widget.importedCount} kanji came over. How long do you '
                    'want to study each day? Your reviews are planned to fit.',
              )
            else
              const OnboardingHeadline(title: 'How long each day?'),
            SizedBox(height: (height * 0.06).clamp(24.0, 40.0)),
            for (final goal in DailyGoal.presets) ...[
              ChoiceOption(
                label: goal.label,
                note: goal == DailyGoal.recommended ? 'Recommended' : null,
                selected: !_custom && _minutes == goal.minutes,
                onTap: () => _selectPreset(goal),
              ),
              const SizedBox(height: 8),
            ],
            ChoiceOption(
              label: 'Custom',
              note: _custom ? '$_customMinutes minutes' : null,
              selected: _custom,
              onTap: _selectCustom,
            ),
            if (_custom)
              SliderTheme(
                data: SliderTheme.of(
                  context,
                ).copyWith(trackHeight: 3, inactiveTrackColor: theme.hairline),
                child: Slider(
                  min: DailyGoal.minCustomMinutes.toDouble(),
                  max: DailyGoal.maxCustomMinutes.toDouble(),
                  divisions:
                      DailyGoal.maxCustomMinutes - DailyGoal.minCustomMinutes,
                  value: _customMinutes.toDouble(),
                  label: '$_customMinutes minutes',
                  onChanged: (value) => _setCustomMinutes(value.round()),
                ),
              ),
            SizedBox(height: _custom ? 12 : 24),
            Text(
              'About ${newPerDay == 1 ? '1 new kanji' : '$newPerDay new kanji'} '
              'a day to start.\nYou can change this anytime in Settings.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.mutedText,
                fontSize: 15,
                height: 1.45,
              ),
            ),
          ],
        );
      },
    );
  }
}
