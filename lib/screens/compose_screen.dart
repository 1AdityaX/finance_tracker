import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ledger.dart';
import '../data/moments.dart';
import '../data/money.dart';
import '../data/month.dart';
import '../data/search.dart';
import '../data/store.dart';
import '../flows/composer.dart';
import '../theme.dart';
import 'money_field.dart';
import 'month_hero.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

/// Opens the line where everything is added, or a saved [record] to change.
/// Completes with true once something was saved.
Future<bool> openComposer(
  BuildContext context,
  Store store, {
  Object? record,
  String? billId,
  String? categoryId,
  String text = '',
}) async {
  // Its Undo mustn't change the ledger while something is being entered.
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  return await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ComposeScreen(
            store: store,
            composer: record == null
                ? Composer(store.ledger, billId: billId, categoryId: categoryId)
                : Composer.edit(store.ledger, record),
            text: text,
          ),
        ),
      ) ??
      false;
}

/// Adding by typing one line. What it was understood as shows underneath,
/// each part a tap away from being changed, with the month above answering
/// as if it were already saved.
class ComposeScreen extends StatefulWidget {
  const ComposeScreen({
    super.key,
    required this.store,
    required this.composer,
    this.text = '',
  });
  final Store store;
  final Composer composer;

  /// What the line starts as.
  final String text;

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

/// The answers whose choices open right under the chips.
enum _Pane { category, people, day, payer, group }

class _ComposeScreenState extends State<ComposeScreen> {
  Composer get composer => widget.composer;
  Store get store => widget.store;

  late final _line = TextEditingController(text: widget.text);
  final _focus = FocusNode();
  _Pane? _pane;
  bool _edited = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    composer.type(widget.text);
  }

  @override
  void dispose() {
    _line.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _type(String text) => setState(() {
    composer.type(text);
    _error = null;
  });

  /// Puts [text] in the line, ready to go on typing.
  void _fill(String text) {
    _line.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _type(text);
    _focus.requestFocus();
  }

  /// Notes that [what] was changed by hand.
  void _changed(Object what) => setState(() {
    composer.pick(what);
    _edited = true;
    _error = null;
  });

  Future<void> _open(Ask ask) async {
    FocusScope.of(context).unfocus();
    setState(() => _pane = null);
    final before = _answer(ask);
    await showAsk(
      context,
      ask,
      units: switch (composer.flow) {
        final ExpenseFlow flow when ask == flow.split => flow.quantity,
        _ => null,
      },
      onChanged: () {
        if (!mounted) return;
        // Only looking doesn't count as picking.
        if (_answer(ask) == before) return setState(() {});
        _changed(ask);
        if (composer.flow case final ExpenseFlow flow when ask == flow.split) {
          composer.pick(flow.quantity);
        }
      },
    );
  }

  /// The answer as text, to tell whether it changed.
  String _answer(Ask ask) => switch (ask) {
    final TextAsk a => a.text,
    final AmountAsk a => '${a.paise}',
    final PickAsk a => '${a.selected}',
    final MultiPickAsk a => a.selected.join('/'),
    final SplitAsk a => '${a.mode} ${a.parts} ${a.values} ${a.excluded}',
    final SettleAsk a => a.selected.join('/'),
    final CountAsk a => '${a.count}',
  };

  Future<void> _save() async {
    if (_saving) return; // A double tap must not save twice.
    final flow = composer.flow;
    if (flow == null) return;
    if (composer.problem case final problem?) {
      setState(() => _error = problem.message);
      return;
    }
    if (composer.editing && !_edited) return Navigator.pop(context, false);
    await _commit(flow.save(store.ledger), flow.savedMessage);
  }

  Future<void> _commit(Ledger next, String message) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await store.save(next, message);
    } on Object {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Couldn’t save. Please try again.';
        });
      }
      return;
    }
    if (!mounted) return;
    unawaited(HapticFeedback.lightImpact());
    Navigator.of(context).pop(true);
    showUndo(messenger, store, message);
  }

  Future<void> _discard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Discard your changes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.pop(context, false);
  }

  /// The month this would land in, as it would be once saved.
  MonthMoney get _money => MonthMoney(
    composer.after,
    composer.flow?.date ?? composer.now,
    today: composer.now,
  );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final text = Theme.of(context).textTheme;
    final flow = composer.flow;
    return PopScope(
      // One typed line is quick to type again; picked answers aren't.
      canPop: !_edited && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _discard();
      },
      child: Scaffold(
        body: SumScope(
          child: LayoutBuilder(
            builder: (context, box) {
              // With the keyboard up on a short phone, or at large text
              // sizes, the line itself needs the room.
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final roomy = box.maxHeight / scale >= 420;
              return Column(
                children: [
                  ColoredBox(
                    color: look.hero,
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            MediaQuery.withClampedTextScaling(
                              maxScaleFactor: 1.3,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      composer.editing
                                          ? flow!.title
                                          : 'Add something',
                                      style: text.titleMedium?.copyWith(
                                        color: look.onHero,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: look.onHero,
                                    ),
                                    onPressed: _saving
                                        ? null
                                        : () => Navigator.maybePop(context),
                                    child: const Text('Cancel'),
                                  ),
                                ],
                              ),
                            ),
                            if (roomy) MonthHero(money: _money, compact: true),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      children: [
                        if (composer.editing) _fields(flow!) else _typedLine(),
                        ...switch (flow) {
                          final flow? => _draft(flow),
                          null when _line.text.trim().isEmpty => _ideas(),
                          null => _found(),
                        },
                      ],
                    ),
                  ),
                  if (flow != null) _saveBar(flow),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _typedLine() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: TextField(
      controller: _line,
      focusNode: _focus,
      autofocus: true,
      maxLength: 120,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w500),
      decoration: InputDecoration(
        hintText: 'Like: 235 snacks',
        counterText: '',
        labelText: _line.text.isEmpty ? null : 'What did you spend?',
        suffixIcon: _line.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                onPressed: () => _fill(''),
                icon: const Icon(Icons.close),
              ),
      ),
      onChanged: _type,
      onEditingComplete: () {},
      onSubmitted: (_) => _save(),
    ),
  );

  /// A saved record's name and amount, to change directly.
  Widget _fields(CommandFlow flow) {
    final (TextAsk? name, AmountAsk amount) = switch (flow) {
      final ExpenseFlow f => (f.name, f.amount),
      final PaymentFlow f => (null, f.amount),
      final IncomeFlow f => (null, f.amount),
      _ => throw StateError('$flow'),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: _RecordFields(
        name: name,
        amount: amount,
        onChanged: (ask) => _changed(ask),
        onDone: _save,
      ),
    );
  }

  List<Widget> _ideas() {
    final ledger = store.ledger;
    final often = usuals(ledger, composer.now);
    final friend = ledger.recentFriends.firstOrNull?.name;
    return [
      if (often.isNotEmpty) ...[
        const SectionHeader('Your usuals around now'),
        for (final e in often)
          EntryRow(
            badge: ColorBadge(
              categoryIcon(ledger, e.categoryId),
              categoryColor(ledger, e.categoryId),
            ),
            title: e.name,
            about: switch (othersIn(e).map(ledger.nameOf)) {
              final others when others.isNotEmpty => 'With ${names(others)}',
              _ => null,
            },
            amount: rupees(e.amount),
            onTap: () => _fill(lineFor(ledger, e)),
          ),
      ],
      const SectionHeader('You can type things like'),
      for (final (line, meaning) in [
        if (friend == null)
          ('235 snacks', 'Something you bought')
        else ...[
          ('235 snacks with $friend', 'You paid, and you share it'),
          ('$friend paid 300 auto', '$friend paid, and you share it'),
          ('$friend paid me 200', 'Paying you back'),
        ],
        ('5000 from Mom', 'Money in'),
        ('1000-300 shoes', 'Sums work too'),
        ('dinner', 'Finds past dinners'),
      ])
        EntryRow(title: line, about: meaning, onTap: () => _fill(line)),
    ];
  }

  List<Widget> _found() {
    final found = findRecords(store.ledger, _line.text);
    final query = _line.text.trim();
    final share = found.whereType<Expense>().fold(
      0,
      (sum, e) => sum + (e.shares[me] ?? 0),
    );
    const most = 30;
    if (found.isEmpty) {
      return [
        const SectionHeader('Add an amount to record this'),
        EmptyNote('Nothing recorded so far mentions “$query”.'),
      ];
    }
    return [
      SectionHeader(switch (found.length) {
        1 => '1 match, ${rupees(share)} your share',
        final n => '$n matches, ${rupees(share)} your share',
      }),
      const EmptyNote('Add an amount to record something new.'),
      for (final record in found.take(most))
        RecordRow(
          key: ObjectKey(record),
          store: store,
          record: record,
          // It may change or go while it is open.
          onChanged: () => setState(() {}),
        ),
      if (found.length > most)
        EmptyNote('And ${found.length - most} more. Type more to narrow it.'),
    ];
  }

  List<Widget> _draft(CommandFlow flow) {
    final text = Theme.of(context).textTheme;
    return [
      if (!composer.editing)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: _heading(flow, text.headlineSmall),
        ),
      _chipRow(_chips(flow)),
      if (_pane != null) _paneOptions(flow),
      ..._offers(flow),
      if (composer.problem == null) _outcome(flow),
      if (composer.editing)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _saving
                  ? null
                  : () {
                      final deleted = flow.delete(store.ledger)!;
                      _commit(deleted.ledger, deleted.message);
                    },
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Delete this'),
            ),
          ),
        ),
    ];
  }

  /// What the line came to: a name and an amount, each tappable in case it
  /// was read wrong.
  Widget _heading(CommandFlow flow, TextStyle? style) {
    final (String title, Ask name, AmountAsk amount) = switch (flow) {
      final ExpenseFlow f => (f.name.phrase, f.name, f.amount),
      final PaymentFlow f => (f.heading.title, f.friend, f.amount),
      final IncomeFlow f => (f.heading.title, f.from, f.amount),
      _ => throw StateError('$flow'),
    };
    Widget part(String text, Ask ask, String what) => Semantics(
      button: true,
      label: '$text. Change $what',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _open(ask),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(text, style: style?.copyWith(fontFeatures: tabular)),
        ),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: part(title, name, 'the name'),
          ),
        ),
        const SizedBox(width: 12),
        part(rupees(amount.paise ?? 0), amount, 'the amount'),
      ],
    );
  }

  /// Every answer as a chip. While typing they keep to one line that slides,
  /// so what it means stays in view above the keyboard.
  Widget _chipRow(List<Widget> chips) {
    const padding = EdgeInsets.fromLTRB(20, 12, 20, 0);
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return typing && _pane == null
        ? SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: padding,
            child: Row(spacing: 8, children: chips),
          )
        : Padding(
            padding: padding,
            // Each already has space around it to be easy to tap.
            child: Wrap(spacing: 8, runSpacing: 4, children: chips),
          );
  }

  Widget _chip(String label, {_Pane? pane, Ask? ask}) {
    final scheme = Theme.of(context).colorScheme;
    final open = pane != null && _pane == pane;
    return Semantics(
      expanded: pane == null ? null : open,
      child: ActionChip(
        label: Text(label),
        side: BorderSide(
          color: open ? scheme.onSurface : scheme.outlineVariant,
          width: 2,
        ),
        onPressed: () => pane == null
            ? _open(ask!)
            : setState(() => _pane = open ? null : pane),
      ),
    );
  }

  List<Widget> _chips(CommandFlow flow) {
    final day = _chip(_dayLabel(flow.date!), pane: _Pane.day);
    switch (flow) {
      case final ExpenseFlow f:
        final people = f.people.chosen;
        return [
          _chip(f.category.choice!.label, pane: _Pane.category),
          _chip(
            people.isEmpty
                ? 'Just you'
                : 'With ${names(people.map((c) => c.label))}',
            pane: _Pane.people,
          ),
          day,
          if (people.isNotEmpty) ...[
            _chip(
              f.payer.selected == me
                  ? 'You paid'
                  : '${f.payer.choice?.label ?? 'Someone'} paid',
              pane: _Pane.payer,
            ),
            _chip(_capital(f.split.phrase), ask: f.split),
          ],
          if (f.bills.length > 1)
            _chip(
              f.bill.selected == generalBill
                  ? 'No group'
                  : 'In ${f.bill.choice!.label}',
              pane: _Pane.group,
            ),
        ];
      case final PaymentFlow f:
        return [
          if (composer.editing)
            _chip(
              '${f.direction == Direction.sent ? 'To' : 'From'} '
              '${f.nameOf(f.friend.selected!)}',
              ask: f.friend,
            ),
          day,
          if (f.bills.length > 1)
            _chip(
              f.bill.selected == generalBill
                  ? 'No group'
                  : 'In ${f.bill.choice!.label}',
              pane: _Pane.group,
            ),
          _chip(_capital(f.settle.phrase), ask: f.settle),
        ];
      case final IncomeFlow f:
        return [
          if (composer.editing) _chip('From ${f.from.selected}', ask: f.from),
          day,
          _chip(
            f.note.text.trim().isEmpty ? 'Add a note' : f.note.phrase,
            ask: f.note,
          ),
        ];
      default:
        return const [];
    }
  }

  String _dayLabel(DateTime date) => shortDate(date, today: composer.now);

  static String _capital(String text) =>
      text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());

  /// The choices for the open chip.
  Widget _paneOptions(CommandFlow flow) {
    // Shown right away; the rest are behind More, with search.
    const most = 8;
    Widget option(String label, {required bool on, required VoidCallback tap}) {
      return ChoiceChip(
        label: Text(label),
        selected: on,
        side: BorderSide.none,
        backgroundColor: Colors.transparent,
        onSelected: (_) => tap(),
      );
    }

    /// One choice, which closes the pane.
    List<Widget> pick(PickAsk ask, {String more = 'More…'}) {
      final choices = ask.choices();
      final shown = choices.take(most).toList();
      if (ask.choice case final chosen?
          when !shown.any((c) => c.id == chosen.id)) {
        shown.add(chosen);
      }
      return [
        for (final c in shown)
          option(
            c.id == generalBill && _pane == _Pane.group ? 'No group' : c.label,
            on: c.id == ask.selected,
            tap: () {
              ask.selected = c.id;
              _pane = null;
              _changed(ask);
            },
          ),
        if (choices.length > shown.length || ask.creator != null)
          option(more, on: false, tap: () => _open(ask)),
      ];
    }

    final options = switch ((_pane, flow)) {
      (_Pane.category, final ExpenseFlow f) => pick(f.category, more: 'Other…'),
      (_Pane.payer, final ExpenseFlow f) => pick(f.payer),
      (_Pane.group, final ExpenseFlow f) => pick(f.bill, more: 'Other…'),
      (_Pane.group, final PaymentFlow f) => pick(f.bill),
      (_Pane.people, final ExpenseFlow f) => [
        for (final c in {
          ...f.people.chosen,
          ...f.people.choices().take(most),
        }.fold(<String, Choice>{}, (seen, c) => seen..[c.id] ??= c).values)
          option(
            c.label,
            on: f.people.selected.contains(c.id),
            tap: () {
              final chosen = f.people.selected;
              chosen.contains(c.id) ? chosen.remove(c.id) : chosen.add(c.id);
              if (f.payer.choice == null) f.payer.selected = me;
              _changed(f.people);
            },
          ),
        option('Someone else…', on: false, tap: () => _open(f.people)),
      ],
      (_Pane.day, _) => [
        for (var back = 0; back < 5; back++)
          if (DateTime(
                composer.now.year,
                composer.now.month,
                composer.now.day - back,
              )
              case final day)
            option(
              back < 2 ? _dayLabel(day) : dayName(day),
              on: DateUtils.isSameDay(day, flow.date),
              tap: () => _setDay(flow, day),
            ),
        option('Another day…', on: false, tap: () => _pickDay(flow)),
      ],
      _ => const <Widget>[],
    };
    if (options.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Wrap(spacing: 4, runSpacing: 4, children: options),
    );
  }

  /// Keeps the time of day, so records from one day stay in the order they
  /// were added.
  void _setDay(CommandFlow flow, DateTime day) {
    flow.date = flow.date!.copyWith(
      year: day.year,
      month: day.month,
      day: day.day,
    );
    _pane = null;
    _changed(Composer.day);
  }

  Future<void> _pickDay(CommandFlow flow) async {
    FocusScope.of(context).unfocus();
    final date = flow.date!;
    final now = composer.now;
    final picked = await showDatePicker(
      context: context,
      initialDate: date.isAfter(now) ? now : date,
      firstDate: DateTime(date.year < 2000 ? date.year : 2000),
      lastDate: now,
    );
    if (picked != null && mounted) _setDay(flow, picked);
  }

  /// Things that would help but need a yes first: someone new, a category
  /// that doesn't exist yet, or a gift rather than paying back.
  List<Widget> _offers(CommandFlow flow) {
    final offers = [
      if (composer.newCategory case final name?)
        (
          'Put it in a new “$name” category',
          () => setState(() => composer.addCategory(name)),
        ),
      if (composer.typed case TypedPayment(direction: Direction.received))
        if (!composer.editing)
          (
            composer.gift ? 'It’s paying me back' : 'It’s a gift, not owed',
            () => setState(() => composer.gift = !composer.gift),
          ),
    ];
    final theme = Theme.of(context);
    return [
      for (final friend in composer.newFriends)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${friend.name} is new, and becomes a friend when you save.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => composer.leaveOut(friend)),
                child: const Text('Leave out'),
              ),
            ],
          ),
        ),
      for (final (label, tap) in offers)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: tap,
              icon: const Icon(Icons.add),
              label: Text(label),
            ),
          ),
        ),
    ];
  }

  /// What saving would mean, for you and for everyone in it.
  Widget _outcome(CommandFlow flow) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(
        children: [
          for (final line in flow.review.expand((section) => section))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: MergeSemantics(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.label, style: theme.textTheme.bodyLarge),
                          if (line.detail case final detail?)
                            Text(
                              detail,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * 0.5,
                      ),
                      child: Text(
                        line.value,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFeatures: tabular,
                          color: line.sign == 0
                              ? null
                              : theme.colorScheme.forSign(line.sign),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _saveBar(CommandFlow flow) {
    final theme = Theme.of(context);
    final problem = composer.problem;
    final message = _error ?? problem?.message;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(message, style: theme.textTheme.bodyMedium),
                ),
              ),
            FilledButton(
              onPressed: _saving
                  ? null
                  : switch (problem?.ask) {
                      // Straight to what needs fixing.
                      final SplitAsk ask => () => _open(ask),
                      final SettleAsk ask => () => _open(ask),
                      _ => _save,
                    },
              child: Text(switch (problem?.ask) {
                SplitAsk() => 'Finish the split',
                SettleAsk() => 'Check what it pays',
                _ when composer.editing && !_edited => 'Done',
                _ => flow.saveLabel,
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// The name and amount of a saved record, side by side.
class _RecordFields extends StatefulWidget {
  const _RecordFields({
    required this.name,
    required this.amount,
    required this.onChanged,
    required this.onDone,
  });
  final TextAsk? name;
  final AmountAsk amount;
  final ValueChanged<Ask> onChanged;
  final VoidCallback onDone;

  @override
  State<_RecordFields> createState() => _RecordFieldsState();
}

class _RecordFieldsState extends State<_RecordFields> {
  late final _name = TextEditingController(text: widget.name?.text);
  late final _amount = TextEditingController(
    text: hundredthsText(widget.amount.paise ?? 0),
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge;
    final amount = MoneyField(
      controller: _amount,
      textInputAction: TextInputAction.done,
      style: style?.copyWith(fontFeatures: tabular),
      decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹ '),
      onValue: (paise) {
        widget.amount.paise = paise;
        widget.onChanged(widget.amount);
      },
      onSubmitted: (_) => widget.onDone(),
    );
    final name = widget.name;
    if (name == null) return amount;
    final what = TextField(
      controller: _name,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.next,
      style: style,
      decoration: const InputDecoration(
        labelText: 'What it was',
        counterText: '',
      ),
      onChanged: (text) {
        name.text = text;
        widget.onChanged(name);
      },
    );
    // Side by side squeezes long names and large text.
    return LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth / MediaQuery.textScalerOf(context).scale(1) < 280
          ? Column(spacing: 10, children: [what, amount])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Expanded(flex: 3, child: what),
                Expanded(flex: 2, child: amount),
              ],
            ),
    );
  }
}
