import 'package:flutter/material.dart';

import '../../core/models/practice_offer.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/bottom_action_inset.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/soft_card.dart';

/// An invitation to review a little more, shown after the session summary.
///
/// Pops true for the practice and false to leave.
class KeepGoingScreen extends StatefulWidget {
  const KeepGoingScreen({
    super.key,
    required this.offer,
    this.onOfferPracticeChanged,
  });

  final PracticeOffer offer;

  /// Called as the checkbox changes: false stops the question being asked.
  final ValueChanged<bool>? onOfferPracticeChanged;

  @override
  State<KeepGoingScreen> createState() => _KeepGoingScreenState();
}

class _KeepGoingScreenState extends State<KeepGoingScreen> {
  bool _dontShowAgain = false;

  void _setDontShowAgain(bool value) {
    setState(() => _dontShowAgain = value);
    widget.onOfferPracticeChanged?.call(!value);
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offer;
    final theme = Theme.of(context);
    final addsKanji = offer.newKanji.practiceAddsKanji;
    final count = offer.count;
    final minutes = offer.minutes;
    final quiet = theme.textTheme.bodyLarge?.copyWith(
      color: theme.mutedText,
      height: 1.4,
    );
    final ask =
        'Do $count more ${count == 1 ? 'card' : 'cards'} '
        '(about $minutes ${minutes == 1 ? 'minute' : 'minutes'})';

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Keep going?',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontSize: 32,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.5,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 12),
                        // More kanji tomorrow is only promised when predicted.
                        Text(
                          addsKanji
                              ? '$ask to give tomorrow a boost.'
                              : '$ask to make room for more new kanji.',
                          textAlign: TextAlign.center,
                          style: quiet,
                        ),
                        const SizedBox(height: 28),
                        _Boost(newKanji: offer.newKanji),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            BottomActionInset(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrimaryButton(
                    label: 'Optional practice',
                    onPressed: () => Navigator.of(context).pop(true),
                  ),
                  const SizedBox(height: 10),
                  SecondaryButton(
                    label: 'No thanks',
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                  const SizedBox(height: 4),
                  CheckboxListTile(
                    value: _dontShowAgain,
                    onChanged: (value) => _setDontShowAgain(value ?? false),
                    title: Text(
                      "Don't show this again",
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.mutedText,
                      ),
                    ),
                    subtitle: _dontShowAgain
                        ? Text(
                            'You can turn it back on in Settings.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.mutedText,
                            ),
                          )
                        : null,
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What practice adds, as `+50%`. Only the gain is shown, so stopping never
/// looks like a loss.
class _Boost extends StatelessWidget {
  const _Boost({required this.newKanji});

  final NewKanjiTomorrow newKanji;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
      child: MergeSemantics(
        child: Column(
          children: [
            // Large text shrinks the figure instead of breaking it apart.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '+${newKanji.boostPercent}%',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 56,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: theme.colorScheme.primary,
                  height: 1,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              newKanji.practiceAddsKanji
                  ? 'new kanji learning speed tomorrow'
                  : 'progress toward more new kanji',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.mutedText,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
