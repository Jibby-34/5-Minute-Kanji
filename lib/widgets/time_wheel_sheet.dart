import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_theme.dart';
import '../core/theme/app_typography.dart';
import 'primary_button.dart';

const _rowHeight = 46.0;
const _visibleRows = 5;
const _columnWidth = 76.0;
const _colonWidth = 16.0;

/// Asks for a time of day with scrolling wheels in a bottom sheet.
///
/// Resolves to null when the sheet is cancelled or dismissed.
Future<TimeOfDay?> showTimeWheelSheet(
  BuildContext context, {
  required String title,
  required TimeOfDay initialTime,
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    // Lets the sheet use the height it needs on a short or landscape window.
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    builder: (_) => TimeWheelSheet(title: title, initialTime: initialTime),
  );
}

class TimeWheelSheet extends StatefulWidget {
  const TimeWheelSheet({
    super.key,
    required this.title,
    required this.initialTime,
  });

  final String title;
  final TimeOfDay initialTime;

  @override
  State<TimeWheelSheet> createState() => _TimeWheelSheetState();
}

class _TimeWheelSheetState extends State<TimeWheelSheet> {
  late TimeOfDay _time = widget.initialTime;

  void _setHour(int hour) =>
      setState(() => _time = _time.replacing(hour: hour));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final use24Hour = MediaQuery.alwaysUse24HourFormatOf(context);
    final periodStart = _time.period == DayPeriod.am ? 0 : 12;

    final wheels = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (use24Hour)
          _Wheel(
            key: const ValueKey('hour-wheel'),
            labels: [for (var h = 0; h < 24; h++) _twoDigits(h)],
            unit: 'hours',
            selected: _time.hour,
            onSelected: _setHour,
          )
        else
          _Wheel(
            key: const ValueKey('hour-wheel'),
            labels: [for (var h = 0; h < 12; h++) '${h == 0 ? 12 : h}'],
            unit: "o'clock",
            selected: _time.hour % 12,
            onSelected: (hour) => _setHour(periodStart + hour),
          ),
        ExcludeSemantics(
          child: SizedBox(
            width: _colonWidth,
            child: Text(
              ':',
              textAlign: TextAlign.center,
              style: AppTypography.display(
                color: theme.colorScheme.primary,
                size: 26,
              ),
            ),
          ),
        ),
        _Wheel(
          key: const ValueKey('minute-wheel'),
          labels: [for (var m = 0; m < 60; m++) _twoDigits(m)],
          unit: 'minutes',
          selected: _time.minute,
          onSelected: (minute) =>
              setState(() => _time = _time.replacing(minute: minute)),
        ),
        if (!use24Hour) ...[
          const SizedBox(width: 8),
          _Wheel(
            key: const ValueKey('period-wheel'),
            labels: [
              localizations.anteMeridiemAbbreviation,
              localizations.postMeridiemAbbreviation,
            ],
            looping: false,
            selected: _time.period.index,
            onSelected: (period) => _setHour(_time.hour % 12 + period * 12),
          ),
        ],
      ],
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 320,
                  maxHeight: _rowHeight * _visibleRows,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // One band behind every wheel, so the chosen row reads as
                    // a single time.
                    Container(
                      height: _rowHeight,
                      decoration: BoxDecoration(
                        color: theme.accentWash,
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    wheels,
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PrimaryButton(
                    label: 'Save',
                    onPressed: () => Navigator.of(context).pop(_time),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// One scrolling column. Tapping a row above or below the band brings it in.
class _Wheel extends StatefulWidget {
  const _Wheel({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.unit,
    this.looping = true,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Read after the number by a screen reader, to tell the columns apart.
  final String? unit;
  final bool looping;

  @override
  State<_Wheel> createState() => _WheelState();
}

class _WheelState extends State<_Wheel> {
  late final _controller = FixedExtentScrollController(
    initialItem: widget.selected,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleSelected(int index) {
    // The picker already ticks on iOS.
    if (Theme.of(context).platform == TargetPlatform.android) {
      HapticFeedback.selectionClick();
    }
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = widget.unit;

    return SizedBox(
      width: _columnWidth,
      // Rows have a fixed height, so very large text is capped to fit them.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: ScrollConfiguration(
          // The app turns mouse dragging off; a wheel is unusable without it.
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: PointerDeviceKind.values.toSet(),
          ),
          child: CupertinoPicker(
            scrollController: _controller,
            itemExtent: _rowHeight,
            diameterRatio: 1.5,
            squeeze: 1.1,
            looping: widget.looping,
            selectionOverlay: null,
            onSelectedItemChanged: _handleSelected,
            children: [
              for (final (index, label) in widget.labels.indexed)
                Center(
                  child: Text(
                    label,
                    semanticsLabel: unit == null ? null : '$label $unit',
                    maxLines: 1,
                    style:
                        AppTypography.display(
                          color: index == widget.selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface,
                          size: 26,
                          weight: index == widget.selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ).copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
