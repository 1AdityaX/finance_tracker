import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../cloud/account.dart';
import '../data/ledger.dart';
import '../data/moments.dart';
import '../data/money.dart';
import '../data/month.dart';
import '../data/spending.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'backup.dart';
import 'bill_screen.dart';
import 'compose_screen.dart';
import 'month_hero.dart';
import 'plan_setup.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

/// How a month's list is put together.
enum _Lens {
  moments('Moments'),
  category('Category'),
  people('People');

  const _Lens(this.label);
  final String label;
}

/// A month: what is left of it, and where it went.
class MonthTab extends StatefulWidget {
  const MonthTab({
    super.key,
    required this.store,
    required this.account,
    required this.onMore,
  });
  final Store store;
  final Account? account;
  final VoidCallback onMore;

  @override
  State<MonthTab> createState() => _MonthTabState();
}

class _MonthTabState extends State<MonthTab> {
  Store get store => widget.store;

  /// The month shown, or null for whichever is current.
  DateTime? _month;
  int? _day;
  _Lens _lens = _Lens.moments;

  /// Folded rows showing what is inside them.
  final _open = <String>{};

  /// Runs saves one after another, so quick taps on plus all count.
  Future<void> _saving = Future.value();

  void _go(DateTime month) => setState(() {
    final now = clock.now();
    _month = month.year == now.year && month.month == now.month ? null : month;
    _day = null;
  });

  @override
  Widget build(BuildContext context) {
    final ledger = store.ledger;
    final now = clock.now();
    final money = MonthMoney(ledger, _month ?? now, today: now);
    final look = Look.of(context);
    final first = [
      for (final e in ledger.expenses) e.date,
      for (final p in ledger.payments) p.date,
      for (final i in ledger.incomes) i.date,
    ].fold(now, (a, b) => b.isBefore(a) ? b : a);
    final month = money.month;
    final day = _day;
    return Column(
      children: [
        ColoredBox(
          color: look.hero,
          child: SafeArea(
            bottom: false,
            child: _header(
              month,
              previous: month.isAfter(DateTime(first.year, first.month)),
              next: money.today == null && month.isBefore(now),
            ),
          ),
        ),
        Expanded(
          child: CustomScrollView(
            key: ValueKey(month),
            slivers: [
              SliverToBoxAdapter(
                child: ColoredBox(
                  color: look.hero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MonthHero(
                          money: money,
                          showDays: !_isNew(ledger),
                          selected: day,
                          onSelect: (day) => setState(() => _day = day),
                        ),
                        if (day != null) _dayPanel(money, day),
                      ],
                    ),
                  ),
                ),
              ),
              if (day != null && (money.today == null || day <= money.today!))
                ..._dayList(money, day)
              else
                ..._monthList(money),
              const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _header(DateTime month, {required bool previous, required bool next}) {
    final look = Look.of(context);
    final style = IconButton.styleFrom(
      foregroundColor: look.onHero,
      disabledForegroundColor: look.onHero.withValues(alpha: 0.3),
    );
    final failed = widget.account?.state == SyncState.failed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
      child: Row(
        children: [
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Row(
                children: [
                  IconButton(
                    style: style,
                    tooltip: 'Previous month',
                    onPressed: previous
                        ? () => _go(DateTime(month.year, month.month - 1))
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(
                    child: Text(
                      [
                        monthName(month),
                        if (month.year != clock.now().year) '${month.year}',
                      ].join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(color: look.onHero),
                    ),
                  ),
                  IconButton(
                    style: style,
                    tooltip: 'Next month',
                    onPressed: next
                        ? () => _go(DateTime(month.year, month.month + 1))
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            style: style,
            tooltip: failed ? 'More. Backup needs a look' : 'More',
            onPressed: widget.onMore,
            icon: Badge(
              isLabelVisible: failed,
              backgroundColor: look.owe,
              child: const Icon(Icons.menu),
            ),
          ),
        ],
      ),
    );
  }

  /// The day looked at: what it took, or for one to come, setting money
  /// aside for it.
  Widget _dayPanel(MonthMoney money, int day) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final date = DateTime(money.month.year, money.month.month, day);
    final coming = money.today != null && day > money.today!;
    final aside = store.ledger.aside(date);
    final canSetAside = coming && money.budget != null;
    final about = !coming
        ? '${rupees(money.spent[day])} spent'
        : !canSetAside
        ? 'Still to come'
        : aside == null
        ? 'Something coming up? Set money aside.'
        : '${rupees(aside.amount)} set aside'
              '${aside.note == null ? '' : ' for ${aside.note}'}';
    final button = OutlinedButton.styleFrom(
      foregroundColor: look.onHero,
      side: BorderSide(color: look.onHero, width: 2),
      minimumSize: const Size(48, 48),
      padding: EdgeInsets.zero,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Semantics(
              button: canSetAside,
              child: InkWell(
                onTap: canSetAside ? () => _editAside(date, aside) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dayName(date),
                        style: text.titleMedium?.copyWith(color: look.onHero),
                      ),
                      Text(
                        about,
                        style: text.bodySmall?.copyWith(color: look.onHero),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (canSetAside) ...[
            OutlinedButton(
              style: button,
              onPressed: aside == null ? null : () => _stepAside(date, -10000),
              child: const Icon(Icons.remove, semanticLabel: 'Set ₹100 less'),
            ),
            OutlinedButton(
              style: button,
              onPressed: () => _stepAside(date, 10000),
              child: const Icon(Icons.add, semanticLabel: 'Set ₹100 more'),
            ),
          ],
          IconButton(
            style: IconButton.styleFrom(foregroundColor: look.onHero),
            tooltip: 'Back to the whole month',
            onPressed: () => setState(() => _day = null),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  void _stepAside(DateTime day, int by) {
    // Read when its turn comes, so taps in a row add up.
    _saving = _saving.then((_) async {
      if (!mounted) return;
      final now = store.ledger.aside(day);
      final amount = (now?.amount ?? 0) + by;
      await saveChange(
        context,
        store,
        store.ledger.setAside(day, amount, note: now?.note),
        amount <= 0
            ? 'Nothing set aside for ${dayName(day)}'
            : '${rupees(amount)} set aside for ${dayName(day)}',
        step: 'aside ${Aside.dayId(day)}',
      );
    });
  }

  Future<void> _editAside(DateTime day, Aside? aside) async {
    final next = await showAside(context, day: dayName(day), aside: aside);
    if (next == null || !mounted) return;
    await saveChange(
      context,
      store,
      store.ledger.setAside(day, next.amount, note: next.note),
      '${rupees(next.amount)} set aside for ${dayName(day)}',
    );
  }

  List<Widget> _dayList(MonthMoney money, int day) {
    final moments = [
      for (final m in momentsIn(store.ledger, money.month))
        for (final r in m.records)
          if (_dateOf(r).day == day) r,
    ]..sort((a, b) => _dateOf(b).compareTo(_dateOf(a)));
    return [
      if (moments.isEmpty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: 12),
            child: EmptyNote('Nothing recorded on this day.'),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.only(top: 8),
        sliver: SliverList.builder(
          itemCount: moments.length,
          itemBuilder: (context, i) =>
              RecordRow(store: store, record: moments[i], showDay: false),
        ),
      ),
    ];
  }

  static DateTime _dateOf(Object record) => switch (record) {
    final Expense e => e.date,
    final Payment p => p.date,
    final Income i => i.date,
    _ => throw ArgumentError.value(record),
  };

  List<Widget> _monthList(MonthMoney money) {
    final ledger = store.ledger;
    if (_isNew(ledger)) return [SliverToBoxAdapter(child: _welcome())];
    final rows = switch (_lens) {
      _Lens.moments => _moments(money),
      _Lens.category => _byCategory(money),
      _Lens.people => _byPeople(money),
    };
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (money.today != null && money.budget == null)
              EntryRow(
                badge: const ColorBadge(
                  Icons.calendar_month_outlined,
                  mixedColor,
                ),
                title: 'Plan this month',
                about: 'See what’s left for each day. It takes a minute.',
                onTap: () => openPlanSetup(context, store),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 20, 0),
              child: Wrap(
                spacing: 4,
                children: [
                  for (final lens in _Lens.values)
                    ChoiceChip(
                      label: Text(lens.label),
                      selected: _lens == lens,
                      side: BorderSide.none,
                      backgroundColor: Colors.transparent,
                      selectedColor: Look.of(context).track,
                      labelStyle: Theme.of(context).textTheme.labelLarge,
                      onSelected: (_) => setState(() => _lens = lens),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      SliverList.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) => rows[i],
      ),
    ];
  }

  /// Nothing recorded, and nothing set up to record it with.
  static bool _isNew(Ledger ledger) =>
      ledger.friends.isEmpty &&
      ledger.bills.length == 1 &&
      ledger.expenses.isEmpty &&
      ledger.categories.isEmpty &&
      ledger.incomes.isEmpty &&
      ledger.plans.isEmpty;

  /// The month newest first, with what belongs together in one row.
  List<Widget> _moments(MonthMoney money) {
    final ledger = store.ledger;
    final moments = momentsIn(ledger, money.month);
    final guess = money.today == null ? null : guessTrip(ledger, clock.now());
    final rows = <Widget>[
      if (guess != null)
        _TripCard(
          key: ValueKey(guess.expenses.first.id),
          store: store,
          guess: guess,
        ),
    ];
    if (moments.isEmpty) {
      rows.add(
        EmptyNote(
          money.today == null
              ? 'Nothing was recorded this month.'
              : 'Nothing yet this month. Type what you spend below.',
        ),
      );
    }
    DateTime? day;
    for (final m in moments) {
      if (!DateUtils.isSameDay(day, m.date)) {
        day = m.date;
        rows.add(_DayHeader(m.date));
      }
      if (m.billId case final id?) {
        rows.addAll(
          _fold(
            'bill/$id/${money.month}',
            title: ledger.bill(id)!.name,
            about: _count(m.expenses.length, m.people),
            amount: m.share,
            badge: const ColorBadge(Icons.luggage_outlined, mixedColor),
            records: m.records,
            more: (
              'Open ${ledger.bill(id)!.name}',
              () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BillScreen(store: store, billId: id),
                ),
              ),
            ),
          ),
        );
      } else if (m.folded) {
        final part = m.partOfDay;
        rows.addAll(
          _fold(
            'day/${m.records.map((r) => (r as Expense).id).join('/')}',
            title: [
              _weekdayOf(m.date),
              ?part,
              'with ${names(m.people.map(ledger.nameOf))}',
            ].join(' '),
            about: m.expenses.toList().reversed.map((e) => e.name).join(', '),
            amount: m.share,
            badge: const ColorBadge(Icons.star_outline, mixedColor),
            records: m.records,
            showDay: false,
          ),
        );
      } else {
        rows.add(
          RecordRow(store: store, record: m.records.single, showDay: false),
        );
      }
    }
    return rows;
  }

  static String _weekdayOf(DateTime date) => dayName(date).split(' ').first;

  String _count(int expenses, List<String> people) => [
    expenses == 1 ? '1 expense' : '$expenses expenses',
    if (people.isNotEmpty) 'with ${names(people.map(store.ledger.nameOf))}',
  ].join(' ');

  List<Widget> _byCategory(MonthMoney money) {
    final ledger = store.ledger;
    final spending = money.spending;
    return [
      if (spending.byCategory.isEmpty)
        const EmptyNote('Nothing spent this month.'),
      for (final row in spending.byCategory)
        ..._fold(
          'category/${row.id}',
          title: ledger.category(row.id)?.name ?? CategoryFlow.noCategory,
          about: _percent(row.amount, spending.total),
          amount: row.amount,
          badge: ColorBadge(
            categoryIcon(ledger, row.id),
            categoryColor(ledger, row.id),
          ),
          records: _newest([
            for (final i in spending.items)
              if ((ledger.category(i.expense.categoryId)?.id ?? '') == row.id)
                i.expense,
          ]),
        ),
      // Kept apart so they don't swamp what you spend day to day.
      if (spending.uncounted.isNotEmpty) ...[
        const SectionHeader('Not counted in your spending'),
        for (final record in _newest(spending.uncounted.map((i) => i.expense)))
          RecordRow(store: store, record: record),
      ],
    ];
  }

  static List<Expense> _newest(Iterable<Expense> list) =>
      list.toList()..sort((a, b) => b.date.compareTo(a.date));

  static String _percent(int part, int whole) =>
      switch ((part * 100 / whole).round()) {
        0 => 'Under 1% of the month',
        100 => 'All of the month',
        final n => '$n% of the month',
      };

  List<Widget> _byPeople(MonthMoney money) {
    final ledger = store.ledger;
    final items = money.spending.items;
    final byPerson = <String, List<({Expense expense, int share})>>{};
    for (final i in items) {
      final others = othersIn(i.expense);
      for (final id in others.isEmpty ? const [me] : others) {
        (byPerson[id] ??= []).add(i);
      }
    }
    int total(String id) => byPerson[id]!.fold(0, (sum, i) => sum + i.share);
    final order = byPerson.keys.toList()
      ..sort((a, b) {
        if ((a == me) != (b == me)) return a == me ? -1 : 1;
        return total(b).compareTo(total(a));
      });
    return [
      if (items.isEmpty) const EmptyNote('Nothing spent this month.'),
      for (final id in order)
        ..._fold(
          'person/$id',
          title: id == me ? 'Just you' : 'With ${ledger.nameOf(id)}',
          about: id == me
              ? _count(byPerson[id]!.length, const [])
              : '${_count(byPerson[id]!.length, const [])}, your share',
          amount: total(id),
          badge: ColorBadge(
            id == me ? Icons.person_outline : Icons.group_outlined,
            mixedColor,
          ),
          records: _newest(byPerson[id]!.map((i) => i.expense)),
        ),
    ];
  }

  /// A row that opens to show the records it stands for.
  List<Widget> _fold(
    String key, {
    required String title,
    required String about,
    required int amount,
    required Widget badge,
    required List<Object> records,
    bool showDay = true,
    (String, VoidCallback)? more,
  }) {
    final open = _open.contains(key);
    return [
      EntryRow(
        key: ValueKey(key),
        badge: badge,
        title: title,
        about: about,
        amount: rupees(amount),
        expanded: open,
        onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
      ),
      if (open) ...[
        for (final record in records)
          RecordRow(
            store: store,
            record: record,
            showDay: showDay,
            showBadge: false,
            showPeople: false,
            showGroup: false,
            inset: 68,
          ),
        if (more case (final label, final tap))
          Padding(
            padding: const EdgeInsets.only(left: 56, right: 20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: tap, child: Text(label)),
            ),
          ),
      ],
    ];
  }

  Widget _welcome() {
    final text = Theme.of(context).textTheme;
    final account = widget.account;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Type it like you’d say it', style: text.headlineSmall),
          const SizedBox(height: 6),
          Text(
            'One line is enough. Between works out the category, who shared '
            'it and who owes whom.',
            style: text.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          for (final line in const [
            '150 lunch',
            '235 snacks with Rahul',
            '5000 from Mom',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                ),
                onPressed: () => openComposer(context, store, text: line),
                child: Text(line),
              ),
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => openPlanSetup(context, store),
            child: const Text('Or plan this month first'),
          ),
          if (account != null && account.state == SyncState.signedOut)
            TextButton(
              onPressed: () => signInWithGoogle(context, account),
              child: const Text('Restore from Google'),
            ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.date);
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final short = shortDate(date);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Semantics(
        header: true,
        child: Text(
          short == 'Today' || short == 'Yesterday' ? short : dayName(date),
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Offers to keep a few days away together.
class _TripCard extends StatefulWidget {
  const _TripCard({super.key, required this.store, required this.guess});
  final Store store;
  final TripGuess guess;

  @override
  State<_TripCard> createState() => _TripCardState();
}

class _TripCardState extends State<_TripCard> {
  late final _name = TextEditingController(text: _suggestion);

  Store get store => widget.store;
  List<Expense> get expenses => widget.guess.expenses;
  Iterable<String> get people => widget.guess.people.map(store.ledger.nameOf);

  String get _suggestion => 'Trip with ${names(people)}';

  bool _taken(String name) => Ledger.nameTaken([
    for (final b in store.ledger.bills) (id: b.id, name: b.name),
  ], name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _keep() async {
    final name = _name.text.trim();
    if (name.isEmpty || _taken(name)) return;
    final bill = Bill(id: newId(), name: name, created: clock.now());
    var next = store.ledger.put(bill: bill);
    for (final e in expenses) {
      final now = next.expense(e.id);
      if (now != null) next = next.put(expense: now.copyWith(billId: bill.id));
    }
    await saveChange(context, store, next, 'Kept together as “$name”');
  }

  Future<void> _separate() async {
    var next = store.ledger;
    for (final e in expenses) {
      final now = next.expense(e.id);
      if (now != null) next = next.put(expense: now.copyWith(loose: true));
    }
    await saveChange(context, store, next, 'Left as they were');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (from, to) = (expenses.first.date, expenses.last.date);
    final what = expenses.length > 4
        ? '${expenses.take(3).map((e) => e.name).join(', ')} and '
              '${expenses.length - 3} more'
        : names(expenses.map((e) => e.name));
    final name = _name.text.trim();
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'These ${expenses.length} look like one trip',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 2),
          Text(
            '$what, ${from.day}${from.month == to.month ? '' : ' ${monthName(from)}'} '
            'to ${to.day} ${monthName(to)}, with ${names(people)}.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Call it',
              counterText: '',
              errorText: name.isNotEmpty && _taken(name)
                  ? 'You already have a group called “$name”.'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: name.isEmpty || _taken(name) ? null : _keep,
                child: const Text('Keep together'),
              ),
              TextButton(onPressed: _separate, child: const Text('Not a trip')),
            ],
          ),
        ],
      ),
    );
  }
}
