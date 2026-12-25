import 'package:fiveminutekanji/core/theme/app_theme.dart';
import 'package:fiveminutekanji/widgets/time_wheel_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final hourWheel = find.byKey(const ValueKey('hour-wheel'));
  final minuteWheel = find.byKey(const ValueKey('minute-wheel'));
  final periodWheel = find.byKey(const ValueKey('period-wheel'));

  /// Opens the sheet and returns a reader for what it resolved to.
  Future<TimeOfDay? Function()> open(
    WidgetTester tester,
    TimeOfDay initial, {
    bool use24Hour = false,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    TimeOfDay? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            alwaysUse24HourFormat: use24Hour,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTimeWheelSheet(
              context,
              title: 'Reminder time',
              initialTime: initial,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  Future<void> tapIn(WidgetTester tester, Finder wheel, String label) async {
    await tester.tap(find.descendant(of: wheel, matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('saving untouched wheels keeps the time', (tester) async {
    for (final time in const [
      TimeOfDay(hour: 0, minute: 0),
      TimeOfDay(hour: 12, minute: 7),
      TimeOfDay(hour: 23, minute: 59),
    ]) {
      final result = await open(tester, time);
      await save(tester);
      expect(result(), time);
    }
  });

  testWidgets('each wheel changes its own part', (tester) async {
    final result = await open(tester, const TimeOfDay(hour: 19, minute: 0));
    await tapIn(tester, hourWheel, '8');
    // Backwards past zero, onto the looped part of the wheel.
    await tapIn(tester, minuteWheel, '59');
    await tapIn(tester, periodWheel, 'AM');
    await save(tester);
    expect(result(), const TimeOfDay(hour: 8, minute: 59));
  });

  testWidgets('dragging a wheel scrolls it to a whole row', (tester) async {
    final result = await open(tester, const TimeOfDay(hour: 4, minute: 0));
    await tester.timedDrag(
      minuteWheel,
      const Offset(0, -150),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    await save(tester);
    expect(result()!.hour, 4);
    expect(result()!.minute, inInclusiveRange(2, 10));
  });

  testWidgets('a 24-hour device gets no AM or PM', (tester) async {
    final result = await open(
      tester,
      const TimeOfDay(hour: 23, minute: 30),
      use24Hour: true,
    );
    expect(periodWheel, findsNothing);
    await tapIn(tester, hourWheel, '00');
    await save(tester);
    expect(result(), const TimeOfDay(hour: 0, minute: 30));
  });

  testWidgets('cancel discards the change', (tester) async {
    final result = await open(tester, const TimeOfDay(hour: 19, minute: 0));
    await tapIn(tester, hourWheel, '8');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result(), isNull);
    expect(find.byType(TimeWheelSheet), findsNothing);
  });

  testWidgets('fits small, landscape and large-text windows', (tester) async {
    for (final size in const [Size(320, 568), Size(568, 320)]) {
      for (final scale in const [1.0, 2.0]) {
        await open(
          tester,
          const TimeOfDay(hour: 22, minute: 45),
          size: size,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        await save(tester);
      }
    }
  });
}
