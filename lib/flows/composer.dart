import '../data/ledger.dart';
import '../data/money.dart';
import 'category_guess.dart';
import 'flows.dart';
import 'typed.dart';

export 'flows.dart';
export 'typed.dart';

/// Turns a typed line into a record as it is typed, and keeps what is picked
/// by hand afterwards.
///
/// Every answer lives in a [CommandFlow]. Reading the line fills in the
/// answers nobody has touched, so picking "Travel" stays picked while the
/// rest of the line is still being typed.
class Composer {
  Composer(this.ledger, {this.billId, this.categoryId, DateTime? now})
    : now = now ?? DateTime.now(),
      editing = false;

  /// Opens a saved [record], an [Expense], [Payment] or [Income], to change.
  Composer.edit(this.ledger, Object record, {DateTime? now})
    : now = now ?? DateTime.now(),
      billId = null,
      categoryId = null,
      editing = true {
    _flow = switch (record) {
      final Expense e => ExpenseFlow(ledger, existing: e, created: _created),
      final Payment p => PaymentFlow(
        ledger,
        p.direction,
        existing: p,
        created: _created,
      ),
      final Income i => IncomeFlow(ledger, existing: i),
      _ => throw ArgumentError.value(record, 'record'),
    };
  }

  /// The ledger when it was opened.
  final Ledger ledger;

  /// Where it was opened from, filled in unless the line says otherwise.
  final String? billId;
  final String? categoryId;
  final DateTime now;

  /// Whether it changes a saved record rather than adding one.
  final bool editing;

  final _created = NewRecords();

  /// One per kind of record the line has been, so going from "235 snacks" to
  /// "snacks" and back loses nothing picked.
  final _flows = <String, CommandFlow>{};
  final _picked = <Object>{};
  CommandFlow? _flow;

  String _text = '';
  String get text => _text;

  Typed _typed = const TypedNothing();

  /// What the line says, before anything picked by hand.
  Typed get typed => _typed;

  /// The record being put together, or null while there is no amount.
  CommandFlow? get flow => _flow;

  /// Whether money from a friend is a gift rather than paying you back.
  bool get gift => _gift;
  bool _gift = false;
  set gift(bool value) {
    _gift = value;
    type(_text);
  }

  void type(String text) {
    _text = text;
    if (editing) return;
    _typed = readLine(
      text,
      friends: [...ledger.friends, ..._created.friends],
      bills: [...ledger.bills, ..._created.bills],
      now: now,
    );
    _flow = switch (_typed) {
      TypedNothing() || TypedSearch() => null,
      final TypedExpense t => _expense(t),
      final TypedPayment t when _gift && t.direction == Direction.received =>
        _income(
          TypedIncome(from: _nameOf(t.friendId), amount: t.amount, day: t.day),
        ),
      final TypedPayment t => _payment(t),
      final TypedIncome t => _income(t),
    };
  }

  String _nameOf(String friendId) =>
      _created.friends.where((f) => f.id == friendId).firstOrNull?.name ??
      ledger.nameOf(friendId);

  /// Keeps [what], an answer or [day], as it is now however the line changes.
  void pick(Object what) => _picked.add(what);

  /// Stands for the date in [pick], which isn't a question of its own.
  static const day = 'day';

  /// Fills [ask] in unless it was picked by hand.
  void _fill(Ask ask, void Function() set) {
    if (!_picked.contains(ask)) set();
  }

  void _setDay(CommandFlow flow, DateTime? day) {
    if (_picked.contains(Composer.day)) return;
    // The time of day stays, so records keep the order they were added in.
    flow.date = day == null
        ? now
        : now.copyWith(year: day.year, month: day.month, day: day.day);
  }

  ExpenseFlow _expense(TypedExpense t) {
    final flow =
        (_flows['expense'] ??= ExpenseFlow(
              ledger,
              billId: billId,
              categoryId: categoryId,
              created: _created,
            ))
            as ExpenseFlow;
    _fill(flow.name, () => flow.name.text = t.name);
    _fill(flow.amount, () => flow.amount.paise = t.amount);
    _fill(flow.people, () {
      flow.people.selected
        ..clear()
        ..addAll(t.people);
    });
    _fill(flow.payer, () => flow.payer.selected = t.payerId);
    // Whoever paid may since have been taken out of it.
    if (flow.payer.choice == null) flow.payer.selected = me;
    _fill(flow.bill, () {
      flow.bill.selected = t.billId ?? billId ?? generalBill;
    });
    _fill(flow.category, () {
      flow.category.selected =
          categoryId ?? guessCategory(ledger, t.name)?.id ?? '';
    });
    _setDay(flow, t.day);
    return flow;
  }

  PaymentFlow _payment(TypedPayment t) {
    final flow =
        (_flows[t.direction.name] ??= PaymentFlow(
              ledger,
              t.direction,
              created: _created,
            ))
            as PaymentFlow;
    _fill(flow.amount, () => flow.amount.paise = t.amount);
    _fill(flow.friend, () => flow.friend.selected = t.friendId);
    _setDay(flow, t.day);
    return flow;
  }

  IncomeFlow _income(TypedIncome t) {
    final flow = (_flows['income'] ??= IncomeFlow(ledger)) as IncomeFlow;
    _fill(flow.amount, () => flow.amount.paise = t.amount);
    _fill(flow.from, () => flow.from.selected = _sourceId(flow, t.from));
    _fill(flow.note, () => flow.note.text = t.note ?? '');
    _setDay(flow, t.day);
    return flow;
  }

  /// [name] as a past giver spelled it, or added as a new one.
  static String _sourceId(IncomeFlow flow, String name) =>
      flow.from
          .choices()
          .where((c) => c.id.toLowerCase() == name.toLowerCase())
          .firstOrNull
          ?.id ??
      flow.from.creator!.create(name);

  /// Names in the line that aren't friends yet, to offer adding.
  List<String> get strangers => switch (_typed) {
    TypedExpense(:final strangers) when !editing => strangers,
    _ => const [],
  };

  /// Adds [name] as a friend, saved with the record, and reads the line
  /// again knowing them.
  void addFriend(String name) {
    _created.friends.add(Friend(id: newId(), name: name));
    type(_text);
  }

  /// A category to offer making, when this is an everyday kind of thing and
  /// none of yours is for it.
  String? get newCategory => switch (_flow) {
    final ExpenseFlow flow when flow.category.selected == '' =>
      _picked.contains(flow.category) ? null : suggestCategory(flow.name.text),
    _ => null,
  };

  void addCategory(String name) {
    final flow = _flow! as ExpenseFlow;
    flow.category.selected = flow.category.creator!.create(name);
    pick(flow.category);
  }

  /// The first answer that can't be saved as it is, and what is wrong.
  ({Ask ask, String message})? get problem {
    final flow = _flow;
    if (flow == null) return null;
    for (final ask in flow.asks) {
      if (ask.problem case final message?) return (ask: ask, message: message);
      if (ask.stale) {
        return (
          ask: ask,
          message: ask is SplitAsk
              ? 'Who shared it changed, so check the split.'
              : 'What’s open between you changed, so check what this pays.',
        );
      }
    }
    return null;
  }

  bool get ready => _flow != null && problem == null;

  /// [ledger] with the record as it stands, to show what it would change.
  Ledger get after => ready ? _flow!.save() : ledger;
}

/// A line that would record [e] again, like "150 lunch with Rahul".
String lineFor(Ledger ledger, Expense e) {
  final friends = [
    for (final id in e.parts.keys)
      if (id != me) ledger.nameOf(id),
  ];
  return [
    hundredthsText(e.amount),
    e.name,
    if (friends.isNotEmpty) 'with ${friends.join(', ')}',
  ].join(' ');
}
