import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/month.dart';
import '../data/spending.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'month_hero.dart';
import 'plan_setup.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

/// This month's plan: each category against its limit, money set aside, and
/// what came in.
class PlanTab extends StatefulWidget {
  const PlanTab({super.key, required this.store});
  final Store store;

  @override
  State<PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<PlanTab> {
  Store get store => widget.store;

  /// The category whose limit is open to change.
  String? _open;

  /// Its limit while it is being slid, before it is saved.
  int? _sliding;

  @override
  Widget build(BuildContext context) {
    final now = clock.now();
    final money = MonthMoney(store.ledger, now, today: now);
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(top: 20, bottom: 24),
        children: money.budget == null
            ? _invite(money)
            : _plan(money, planIdea(store.ledger, now)),
      ),
    );
  }

  Widget _title(String title, String about) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ScreenTitle(title),
          const SizedBox(height: 6),
          Text(
            about,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: tabular,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _invite(MonthMoney money) => [
    _title(
      'Know what’s left for today',
      'Pick what you’d like to spend in a month, and Between shares it out '
          'between the days. Nothing is ever blocked.',
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: FilledButton(
        onPressed: () => openPlanSetup(context, store),
        child: const Text('Plan this month'),
      ),
    ),
    ..._moneyIn(money),
  ];

  List<Widget> _plan(MonthMoney money, PlanIdea idea) {
    final theme = Theme.of(context);
    final ledger = store.ledger;
    final name = monthName(money.month);
    final left = money.budget! - money.total;
    final days = switch (money.daysLeft) {
      1 => 'on the last day',
      final n => 'with $n days to go',
    };
    return [
      _title(
        '${rupees(money.budget!)} for $name',
        '${rupees(left.abs())} ${left < 0 ? 'over' : 'left'} $days',
      ),
      if (money.cover case final cover?) _coverCard(money, cover),
      for (final row in money.plan) _row(money, idea, row),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Text(
          'The line across each bar is today. Tap a row to change its amount.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _addCategory(money),
            icon: const Icon(Icons.add),
            label: const Text('Add a category to the plan'),
          ),
        ),
      ),
      const SectionHeader('Set aside'),
      if (money.asides.isEmpty)
        const EmptyNote(
          'Something coming up? On Month, slide to its day and set money '
          'aside for it.',
        ),
      for (final aside in _asides(money))
        EntryRow(
          badge: const ColorBadge(Icons.event_outlined, mixedColor),
          title: aside.note ?? dayName(aside.date),
          about: aside.note == null
              ? monthName(aside.date)
              : '${dayName(aside.date)} ${monthName(aside.date)}',
          amount: rupees(aside.amount),
          onTap: () => _editAside(ledger, aside),
        ),
      ..._moneyIn(money),
    ];
  }

  List<Aside> _asides(MonthMoney money) => [
    for (final a in store.ledger.asides)
      if (a.date.year == money.month.year &&
          a.date.month == money.month.month &&
          money.asides.containsKey(a.date.day))
        a,
  ]..sort((a, b) => a.date.compareTo(b.date));

  Future<void> _editAside(Ledger ledger, Aside aside) async {
    final day = dayName(aside.date);
    final next = await showAside(context, day: day, aside: aside);
    if (next == null || !mounted) return;
    await saveChange(
      context,
      store,
      store.ledger.setAside(aside.date, next.amount, note: next.note),
      '${rupees(next.amount)} set aside for $day',
    );
  }

  /// Money in belongs next to what you plan to do with it.
  List<Widget> _moneyIn(MonthMoney money) {
    final incomes = money.spending.incomes;
    return [
      if (incomes.isNotEmpty) ...[
        SectionHeader('${rupees(money.spending.moneyIn)} came in'),
        for (final income in incomes) RecordRow(store: store, record: income),
      ],
    ];
  }

  String _nameOf(String id) =>
      store.ledger.category(id)?.name ?? CategoryFlow.everythingElse;

  /// Going over in one place, said calmly, with the way to put it right.
  Widget _coverCard(
    MonthMoney money,
    ({String over, String from, int amount, int spare}) cover,
  ) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final over = _nameOf(cover.over);
    final from = _nameOf(cover.from);
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: look.hero,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$over went ${rupees(cover.amount)} over',
            style: text.titleLarge?.copyWith(color: look.onHero),
          ),
          const SizedBox(height: 2),
          Text(
            '$from has ${rupees(cover.spare)} to spare, so the month still '
            'works.',
            style: text.bodyMedium?.copyWith(color: look.onHero),
          ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => saveChange(
              context,
              store,
              store.ledger.movePlanned(
                money.month,
                from: cover.from,
                to: cover.over,
                amount: cover.amount,
              ),
              'Moved ${rupees(cover.amount)} to $over',
            ),
            child: Text('Move ${rupees(cover.amount)} from $from'),
          ),
        ],
      ),
    );
  }

  Widget _row(MonthMoney money, PlanIdea idea, PlanRow row) {
    final theme = Theme.of(context);
    final ledger = store.ledger;
    final open = _open == row.id;
    final limit = open ? _sliding ?? row.limit : row.limit;
    final left = limit - row.used;
    final state = '${rupees(left.abs())} ${left < 0 ? 'over' : 'left'}';
    final name = _nameOf(row.id);
    final color = categoryColor(ledger, row.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: '$name, $state of ${rupees(limit)}',
          excludeSemantics: true,
          onTap: () => _toggle(row.id),
          child: InkWell(
            onTap: () => _toggle(row.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Column(
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 12),
                      TrailingAmount(state, widest: 0.5),
                    ],
                  ),
                  _LimitBar(
                    fraction: limit == 0
                        ? (row.used > 0 ? 1 : 0)
                        : row.used / limit,
                    today: money.today! / money.days,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (open) ...[
          LimitSlider(
            key: ValueKey('limit/${row.id}'),
            name: name,
            color: color,
            limit: limit,
            usual: idea.usual.values.every((usual) => usual == 0)
                ? null
                : idea.usual[row.id] ?? 0,
            showName: false,
            onChanged: (limit) => setState(() => _sliding = limit),
            onDone: (limit) => _setLimit(money.month, row.id, limit),
          ),
          if (row.id.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => saveChange(
                    context,
                    store,
                    store.ledger.withoutLimit(money.month, row.id),
                    '$name now counts as everything else',
                  ),
                  child: const Text('Take out of the plan'),
                ),
              ),
            ),
        ],
      ],
    );
  }

  void _toggle(String id) => setState(() {
    _open = _open == id ? null : id;
    _sliding = null;
  });

  Future<void> _setLimit(DateTime month, String id, int limit) async {
    await saveChange(
      context,
      store,
      store.ledger.withLimit(month, id, limit),
      '${_nameOf(id)} is now ${rupees(limit)} a month',
      step: 'limit $id',
    );
    if (mounted) setState(() => _sliding = null);
  }

  Future<void> _addCategory(MonthMoney money) async {
    final planned = money.limits!.keys.toSet();
    final flow = ExpenseFlow(store.ledger);
    final ask = PickAsk(
      'Which category?',
      hint: 'It gets its own limit. Type a name to add a new one.',
      choices: () => [
        for (final c in flow.categories)
          if (c.counted && !planned.contains(c.id)) Choice(c.id, c.name),
      ],
      describe: (c) => c.label,
      creator: flow.categoryCreator,
    );
    await showAsk(context, ask, onChanged: () {});
    final id = ask.selected;
    if (id == null || !mounted) return;
    final name = ask.choice!.label;
    final amount = await showAmount(
      context,
      title: name,
      question: 'How much for a month?',
      paise: switch (planIdea(store.ledger, clock.now()).limits[id]) {
        final usual? when usual > 0 => usual,
        _ => null,
      },
    );
    if (amount == null || !mounted) return;
    await saveChange(
      context,
      store,
      flow
          .withCreated(store.ledger, (created) => created == id)
          .withLimit(money.month, id, amount),
      '$name planned at ${rupees(amount)} a month',
    );
  }
}

/// How much of a limit is used, with a line for how much of the month is.
/// A bar short of the line is on course.
class _LimitBar extends StatelessWidget {
  const _LimitBar({
    required this.fraction,
    required this.today,
    required this.color,
  });
  final double fraction;
  final double today;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 22,
    child: Stack(
      alignment: Alignment.centerLeft,
      children: [
        Container(
          width: double.infinity,
          height: 14,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Look.of(context).track,
            borderRadius: BorderRadius.circular(5),
          ),
          child: AnimatedFractionallySizedBox(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.centerLeft,
            widthFactor: fraction.clamp(0, 1).toDouble(),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Align(
          alignment: Alignment(today * 2 - 1, 0),
          child: Container(
            width: 2,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    ),
  );
}
