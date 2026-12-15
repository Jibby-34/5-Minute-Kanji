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
    final gain = offer.recallGainPoints;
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
                        // Retention is only promised when it is predicted.
                        Text(
                          gain == null
                              ? '$ask.'
                              : '$ask for increased retention.',
                          textAlign: TextAlign.center,
                          style: quiet,
                        ),
                        const SizedBox(height: 28),
                        if (gain == null)
                          _ReviewsCleared(offer: offer)
                        else
                          _RecallChange(offer: offer),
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

/// Predicted recall without and with the practice, as `82% → 89%`.
class _RecallChange extends StatelessWidget {
  const _RecallChange({required this.offer});

  final PracticeOffer offer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodyMedium?.copyWith(
      color: theme.mutedText,
      height: 1.35,
    );

    Widget figure(int percent, String label, Color? color) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$percent%',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontSize: 48,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.2,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: color,
              height: 1,
            ),
          ),
          const SizedBox(height: 6),
          Text(label, style: caption),
        ],
      );
    }

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
      child: Column(
        children: [
          Semantics(
            label:
                'Expected recall ${offer.stoppedPercent} percent if you stop, '
                '${offer.practicedPercent} percent with practice',
            excludeSemantics: true,
            // Large text shrinks the pair instead of breaking it apart.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  figure(offer.stoppedPercent!, 'stop now', theme.mutedText),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                    child: Icon(Icons.arrow_forward, color: theme.mutedText),
                  ),
                  figure(
                    offer.practicedPercent!,
                    'with practice',
                    theme.colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Divider(height: 1, thickness: 1, color: theme.hairline),
          const SizedBox(height: 14),
          Text(
            'Estimated recall of '
            '${offer.count == 1 ? 'this card' : 'these cards'} tomorrow',
            textAlign: TextAlign.center,
            style: caption,
          ),
        ],
      ),
    );
  }
}

/// What practice does when there is no recall gain of a point to show.
class _ReviewsCleared extends StatelessWidget {
  const _ReviewsCleared({required this.offer});

  final PracticeOffer offer;

  @override
  Widget build(BuildContext context) {
    final overdue = offer.overdueCount;
    final cleared = overdue > 0 ? overdue : offer.count;
    final kind = overdue > 0 ? 'overdue' : 'due';

    return SoftCard(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      child: Text(
        'Clears $cleared $kind ${cleared == 1 ? 'review' : 'reviews'}',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
    );
  }
}
