import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/month.dart';
import '../data/spending.dart';
import '../data/store.dart';
import '../flows/category_guess.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'sheets.dart';
import 'widgets.dart';

Future<void> openPlanSetup(BuildContext context, Store store) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PlanSetupScreen(store: store),
      ),
    );

/// The most a limit's slider goes to: well past [usual], in steps that land
/// on easy amounts.
({double max, int divisions}) sliderFor(int usual) {
  final step = usual > 1000000 ? 50000 : 10000;
  final max = math.max(500000, PlanIdea.roundUp(usual * 2));
  return (max: max.toDouble(), divisions: max ~/ step);
}

/// A month's plan to start from, ready to use as it is: what you usually
/// spend, with a slider for anything that looks wrong.
class PlanSetupScreen extends StatefulWidget {
  const PlanSetupScreen({super.key, required this.store});
  final Store store;

  @override
  State<PlanSetupScreen> createState() => _PlanSetupScreenState();
}

class _PlanSetupScreenState extends State<PlanSetupScreen> {
  Store get store => widget.store;
  final _now = clock.now();
  late final PlanIdea _idea = planIdea(store.ledger, _now);

  /// Whether there is too little recorded to go by.
  bool get _guessing => _idea.usual.values.every((usual) => usual == 0);

  /// Categories the plan would add, for someone just starting.
  final _new = <Category>[];
  late final Map<String, int> _limits = _start();

  /// Amounts to start from when there is nothing to go by.
  static const _starter = {
    'Food': 400000,
    'Travel': 150000,
    'Fun': 150000,
    'Shopping': 100000,
  };

  Map<String, int> _start() {
    final ledger = store.ledger;
    if (_guessing) {
      final counted = ledger.recentCategories.where((c) => c.counted);
      // One of each everyday kind, using yours where you have one.
      for (final name in starterCategories) {
        if (!counted.any((c) => kindOfCategory(c.name) == name) &&
            !ledger.categories.any((c) => c.name == name)) {
          _new.add(Category(id: newId(), name: name));
        }
      }
      return {
        for (final c in [...counted, ..._new])
          c.id: _starter[kindOfCategory(c.name)] ?? 100000,
        '': 100000,
      };
    }
    return {
      for (final MapEntry(:key, :value) in _idea.limits.entries)
        if (key.isNotEmpty && value > 0) key: value,
      '': _idea.limits['']!,
    };
  }

  int get _total => _limits.values.fold(0, (a, b) => a + b);

  String _name(String id) =>
      _new.where((c) => c.id == id).firstOrNull?.name ??
      store.ledger.category(id)?.name ??
      CategoryFlow.everythingElse;

  Color _color(String id) {
    final added = _new.indexWhere((c) => c.id == id);
    return added < 0
        ? categoryColor(store.ledger, id)
        : categoryColor(store.ledger._withAll(_new), id);
  }

  Future<void> _use() async {
    var next = store.ledger;
    for (final c in _new) {
      if (_limits[c.id]! > 0) next = next.put(category: c);
    }
    next = next.put(
      plan: Plan(
        id: Plan.monthId(_now),
        limits: {
          for (final MapEntry(:key, :value) in _limits.entries)
            if (key.isEmpty || value > 0) key: value,
        },
      ),
    );
    final navigator = Navigator.of(context);
    if (await saveChange(context, store, next, 'Plan saved')) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final months = [
      for (var back = _idea.months; back > 0; back--)
        monthName(DateTime(_now.year, _now.month - back)),
    ];
    final from = switch (months) {
      [] when _idea.usual.values.any((usual) => usual > 0) =>
        'A guess from this month so far. Slide anything that looks wrong.',
      [] => 'A place to start. Slide each one to what feels right.',
      [final only] =>
        'From what you spent in $only. Slide anything that looks wrong.',
      [final first, ..., final last] =>
        'From what you spent $first to $last. Slide anything that looks '
            'wrong.',
    };
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: const Text('Plan your month'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ScreenTitle('Start with ${rupees(_total)} a month?'),
                      const SizedBox(height: 6),
                      Text(
                        from,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final id in _limits.keys)
                  LimitSlider(
                    name: _name(id),
                    color: _color(id),
                    limit: _limits[id]!,
                    usual: _guessing ? null : _idea.usual[id] ?? 0,
                    onChanged: (limit) => setState(() => _limits[id] = limit),
                  ),
                if (_guessing && _now.day > 7)
                  const EmptyNote(
                    'Already spent some this month? Add it as one line, like '
                    '“4000 earlier this month”, so what’s left is right.',
                  ),
                const EmptyNote(
                  'Nothing is ever blocked. Going over in one place just '
                  'lowers what’s left for the days after.',
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton(
                onPressed: _total > 0 ? _use : null,
                child: const Text('Use this plan'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension on Ledger {
  Ledger _withAll(List<Category> categories) =>
      categories.fold(this, (ledger, c) => ledger.put(category: c));
}

/// One category's limit: its name, the amount, and a slider. Tapping the
/// amount types it exactly.
class LimitSlider extends StatefulWidget {
  const LimitSlider({
    super.key,
    required this.name,
    required this.color,
    required this.limit,
    required this.usual,
    required this.onChanged,
    this.onDone,
    this.showName = true,
  });
  final String name;
  final Color color;

  /// In paise.
  final int limit;

  /// What is usually spent on it, or null when that isn't known yet.
  final int? usual;

  /// Runs while sliding.
  final ValueChanged<int> onChanged;

  /// Runs once the slider is let go, or an amount is typed.
  final ValueChanged<int>? onDone;
  final bool showName;

  @override
  State<LimitSlider> createState() => _LimitSliderState();
}

class _LimitSliderState extends State<LimitSlider> {
  // Fixed while it is on screen, so the scale doesn't move under a finger.
  late var _range = sliderFor(math.max(widget.usual ?? 0, widget.limit));

  Future<void> _typeAmount() async {
    final amount = await showAmount(
      context,
      title: widget.name,
      question: 'How much for a month?',
      paise: widget.limit,
    );
    if (amount == null || !mounted) return;
    if (amount > _range.max) setState(() => _range = sliderFor(amount));
    widget.onChanged(amount);
    widget.onDone?.call(amount);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final limit = widget.limit;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.showName ? widget.name : 'For a month',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: _typeAmount,
                child: Text(
                  rupees(limit),
                  semanticsLabel: '${rupees(limit)}. Type an amount',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 10,
                padding: const EdgeInsets.symmetric(vertical: 10),
                activeTrackColor: widget.color,
                inactiveTrackColor: Look.of(context).track,
                thumbColor: theme.colorScheme.onSurface,
                tickMarkShape: SliderTickMarkShape.noTickMark,
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                value: limit.clamp(0, _range.max).toDouble(),
                max: _range.max,
                divisions: _range.divisions,
                label: rupees(limit),
                semanticFormatterCallback: (value) =>
                    '${widget.name}, ${rupees(value.round())}',
                onChanged: (value) => widget.onChanged(value.round()),
                onChangeEnd: (value) => widget.onDone?.call(value.round()),
              ),
            ),
          ),
          if (widget.usual case final usual?)
            Text(
              usual == 0
                  ? 'Nothing spent on this lately.'
                  : 'You usually spend ${rupees(_whole(usual))}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  static int _whole(int paise) => (paise / 100).round() * 100;
}
