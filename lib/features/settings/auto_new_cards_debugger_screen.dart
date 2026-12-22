import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../repositories/kanji_repository.dart';
import '../../repositories/progress_repository.dart';
import '../../services/analytics/analytics_scope.dart';
import '../../services/auto_new_cards.dart';
import '../../services/auto_new_cards_scenarios.dart';
import '../../widgets/section_label.dart';
import '../../widgets/soft_card.dart';
import '../home/home_controller.dart';
import 'auto_new_cards_debugger_controller.dart';
import 'debugger_widgets.dart';

/// Shows how the automatic new-kanji count is worked out, and tunes it.
///
/// Settings shows this in debug runs and in TestFlight installs. Values stay
/// in memory; the shipped ones are in [AutoNewCardConfig].
class AutoNewCardsDebuggerScreen extends StatelessWidget {
  const AutoNewCardsDebuggerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => AutoNewCardsDebuggerController(
        kanjiRepository: context.read<KanjiRepository>(),
        progressRepository: context.read<ProgressRepository>(),
        analytics: readAnalytics(context),
      )..load(),
      child: const _DebuggerView(),
    );
  }
}

class _DebuggerView extends StatefulWidget {
  const _DebuggerView();

  @override
  State<_DebuggerView> createState() => _DebuggerViewState();
}

class _DebuggerViewState extends State<_DebuggerView> {
  final _fields = {
    for (final knob in AutoNewCardKnob.values) knob: TextEditingController(),
  };
  final _goal = TextEditingController();
  final _invalid = <AutoNewCardKnob>{};
  var _goalInvalid = false;
  var _filled = false;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    _goal.dispose();
    super.dispose();
  }

  void _fill(AutoNewCardsDebuggerController controller) {
    for (final MapEntry(key: knob, value: field) in _fields.entries) {
      field.text = knob.textIn(controller.diagnostic);
    }
    _goal.text = '${controller.goalMinutes}';
  }

  void _reset() {
    final controller = context.read<AutoNewCardsDebuggerController>()..reset();
    setState(() {
      _fill(controller);
      _invalid.clear();
      _goalInvalid = false;
    });
  }

  Future<void> _rebuild() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Rebuild today's saved plan?"),
        content: const Text(
          'This clears today\'s saved queue and builds it again with the '
          'production values. Learned schedules stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Rebuild'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<AutoNewCardsDebuggerController>().rebuildSavedPlan();
    if (!mounted) return;
    await context.read<HomeController>().load(showLoading: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = context.watch<AutoNewCardsDebuggerController>();
    final plan = controller.plan;
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.mutedText,
      height: 1.35,
    );
    if (plan != null && !_filled) {
      _filled = true;
      _fill(controller);
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DebuggerHeader('Auto New Kanji Debugger'),
            Expanded(
              child: plan == null
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : ListView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
                      children: [
                        Text(
                          'Values changed here stay on this screen. Today\'s '
                          'saved plan keeps its count.',
                          style: quiet,
                        ),
                        const SizedBox(height: 8),
                        Text(_savedLine(controller), style: quiet),
                        const SizedBox(height: 28),
                        const SectionLabel('Deck'),
                        const SizedBox(height: 12),
                        DropdownButton<AutoNewCardScenario>(
                          key: const Key('auto-debug-scenario'),
                          value: controller.scenario,
                          isExpanded: true,
                          items: [
                            for (final item in AutoNewCardScenario.values)
                              DropdownMenuItem(
                                value: item,
                                child: Text(item.label),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) controller.selectScenario(value);
                          },
                        ),
                        const SizedBox(height: 8),
                        Text(controller.scenario.detail, style: quiet),
                        const SizedBox(height: 28),
                        const SectionLabel('Result'),
                        const SizedBox(height: 12),
                        _ResultCard(plan: plan, quiet: quiet),
                        const SizedBox(height: 28),
                        const SectionLabel('Inputs'),
                        const SizedBox(height: 12),
                        _InputsCard(plan: plan),
                        const SizedBox(height: 28),
                        const SectionLabel('Forecast'),
                        const SizedBox(height: 8),
                        Text(
                          'Daily averages with ${plan.target} new kanji every '
                          'day. Backlog is what is left at the end of the week.',
                          style: quiet,
                        ),
                        const SizedBox(height: 12),
                        _ForecastTable(plan: plan),
                        const SizedBox(height: 28),
                        const SectionLabel('Other counts'),
                        const SizedBox(height: 8),
                        Text(
                          'Average backlog each count would lead to. Up to '
                          '${_minutes(plan.toleratedSeconds)} is tolerated.',
                          style: quiet,
                        ),
                        const SizedBox(height: 12),
                        _CountsTable(plan: plan),
                        const SizedBox(height: 28),
                        const SectionLabel('Values'),
                        const SizedBox(height: 8),
                        Text(
                          controller.usingProductionValues
                              ? 'These are the production values.'
                              : 'These values differ from production.',
                          style: quiet,
                        ),
                        const SizedBox(height: 12),
                        DebuggerNumberField(
                          fieldKey: const Key('auto-debug-goal'),
                          controller: _goal,
                          label: 'Daily study time (minutes)',
                          decimal: false,
                          error: _goalInvalid
                              ? 'Enter a whole number from 3 to 60.'
                              : null,
                          onChanged: (text) {
                            final ok = controller.applyGoal(text);
                            setState(() => _goalInvalid = !ok);
                          },
                        ),
                        for (final knob in AutoNewCardKnob.values)
                          DebuggerNumberField(
                            fieldKey: Key('auto-debug-${knob.name}'),
                            controller: _fields[knob]!,
                            label: knob.label,
                            decimal: !knob.whole,
                            error: !_invalid.contains(knob)
                                ? null
                                : knob.parse(_fields[knob]!.text) == null
                                ? knob.rangeError
                                : 'The pause must be above the tolerated '
                                      'backlog.',
                            onChanged: (text) {
                              final ok = controller.apply(knob, text);
                              setState(() {
                                ok ? _invalid.remove(knob) : _invalid.add(knob);
                              });
                            },
                          ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const Key('auto-debug-reset'),
                            onPressed: _reset,
                            child: const Text('Reset to production values'),
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton(
                          onPressed: controller.rebuilding ? null : _rebuild,
                          child: const Text("Rebuild today's saved plan"),
                        ),
                        if (controller.rebuildNote case final note?) ...[
                          const SizedBox(height: 8),
                          Text(note, style: quiet),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String _savedLine(AutoNewCardsDebuggerController controller) {
    final target = controller.savedPlan.newCardTarget;
    final saved = target == null
        ? 'No count is saved for today.'
        : 'Saved count: $target.';
    return controller.settings.autoNewKanji
        ? saved
        : '$saved Automatic is off in Settings, so the app uses a fixed '
              '${controller.settings.newKanjiPerDay} a day.';
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.plan, required this.quiet});

  final AutoNewCardPlan plan;
  final TextStyle? quiet;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'New kanji today: ${plan.target}',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(plan.limit.label, style: quiet),
          const SizedBox(height: 12),
          DebuggerMetric(
            'Forecast can carry: ${plan.sustainable.toStringAsFixed(2)} a day',
          ),
          DebuggerMetric(
            'Fits in today\'s goal: ${plan.shareLimit.toStringAsFixed(2)}',
          ),
          DebuggerMetric(
            'Minimum with room today: ${plan.minimum.toStringAsFixed(2)}',
          ),
          DebuggerMetric(
            'Overdue adjustment: × ${plan.backlogFactor.toStringAsFixed(2)}',
          ),
          Text(
            'The smaller of the first two, times the adjustment, rounded.',
            style: quiet,
          ),
        ],
      ),
    );
  }
}

class _InputsCard extends StatelessWidget {
  const _InputsCard({required this.plan});

  final AutoNewCardPlan plan;

  @override
  Widget build(BuildContext context) {
    final profile = plan.profile;
    final perKanji = plan.newCard;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DebuggerMetric('Daily goal: ${_minutes(plan.goalSeconds)}'),
          DebuggerMetric('Reviews due today: ${plan.dueTodayCount}'),
          DebuggerMetric(
            'Overdue reviews: ${plan.overdueCount} '
            '(${_minutes(plan.overdueSeconds)})',
          ),
          DebuggerMetric(
            'Recall when due: ${(profile.passRate * 100).toStringAsFixed(1)}% '
            '(${profile.sampleCount} reviews measured)',
          ),
          DebuggerMetric(
            'Rated Hard: ${(profile.hardShare * 100).toStringAsFixed(1)}%',
          ),
          DebuggerMetric(
            'First day of a new kanji: ${perKanji.seconds.first.round()} s',
          ),
          DebuggerMetric(
            'Each new kanji over ${plan.days} days: '
            '${_sum(perKanji.reviews).toStringAsFixed(1)} showings, '
            '${_minutes(_sum(perKanji.seconds))}',
          ),
        ],
      ),
    );
  }
}

class _ForecastTable extends StatelessWidget {
  const _ForecastTable({required this.plan});

  final AutoNewCardPlan plan;

  @override
  Widget build(BuildContext context) {
    final perDay = plan.target.toDouble();
    final reviews = plan.reviewsWith(perDay);
    final seconds = plan.secondsWith(perDay);
    final backlog = plan.backlogWith(perDay);
    return _Table(
      header: const ['Days', 'Known', 'Total', 'Time', 'Backlog'],
      rows: [
        for (var from = 0; from < plan.days; from += 7)
          _week(from, math.min(from + 7, plan.days), reviews, seconds, backlog),
      ],
    );
  }

  List<String> _week(
    int from,
    int to,
    List<double> reviews,
    List<double> seconds,
    List<double> backlog,
  ) {
    double average(List<double> values) =>
        _sum(values.sublist(from, to)) / (to - from);
    return [
      '${from + 1}–$to',
      average(plan.deck.reviews).toStringAsFixed(1),
      average(reviews).toStringAsFixed(1),
      _minutes(average(seconds)),
      _minutes(backlog[to - 1]),
    ];
  }
}

class _CountsTable extends StatelessWidget {
  const _CountsTable({required this.plan});

  final AutoNewCardPlan plan;

  @override
  Widget build(BuildContext context) {
    final first = math.max(0, plan.sustainable.floor() - 2);
    return _Table(
      header: const ['New a day', 'Average backlog', 'Tolerated'],
      rows: [
        for (var count = first; count < first + 6; count++)
          _row(count, plan.averageBacklogWith(count.toDouble())),
      ],
    );
  }

  List<String> _row(int count, double backlog) => [
    '$count',
    _minutes(backlog),
    backlog <= plan.toleratedSeconds ? 'Yes' : 'No',
  ];
}

class _Table extends StatelessWidget {
  const _Table({required this.header, required this.rows});

  final List<String> header;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium;
    TableRow row(List<String> cells, TextStyle? style) => TableRow(
      children: [
        for (final (index, cell) in cells.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              cell,
              textAlign: index == 0 ? TextAlign.start : TextAlign.end,
              style: style,
            ),
          ),
      ],
    );
    return Table(
      children: [
        row(header, body?.copyWith(color: theme.mutedText)),
        for (final cells in rows) row(cells, body),
      ],
    );
  }
}

double _sum(List<double> values) =>
    values.fold(0, (total, value) => total + value);

String _minutes(double seconds) => '${(seconds / 60).toStringAsFixed(1)} min';
