import 'package:clock/clock.dart';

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
    : now = now ?? clock.now(),
      editing = false;

  /// Opens a saved [record], an [Expense], [Payment] or [Income], to change.
  Composer.edit(this.ledger, Object record, {DateTime? now})
    : now = now ?? clock.now(),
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
    _typed = _read();
    _meetStrangers();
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

  Typed _read() => readLine(
    _text,
    friends: [...ledger.friends, ..._created.friends],
    bills: [...ledger.bills, ..._created.bills],
    now: now,
  );

  /// Friends made from names in the line, by name. Kept, so a name typed
  /// again is still the same person.
  final _met = <String, Friend>{};
  final _leftOut = <String>{};

  /// Takes names that nobody has as new friends, since "with Kabir" means
  /// sharing it with Kabir. They are saved only with the record, so nothing
  /// comes of half a name on the way to a whole one.
  void _meetStrangers() {
    _created.friends.removeWhere(
      (f) => _met.containsValue(f) && !_pickedPeople.contains(f.id),
    );
    _typed = _read();
    final strangers = switch (_typed) {
      TypedExpense(:final strangers) => strangers,
      _ => const <String>[],
    }.where((name) => !_leftOut.contains(name));
    if (strangers.isEmpty) return;
    for (final name in strangers) {
      final friend = _met[name] ??= Friend(id: newId(), name: name);
      if (!_created.friends.contains(friend)) _created.friends.add(friend);
    }
    _typed = _read();
  }

  /// Everyone picked by hand, who stay whatever the line says.
  Set<String> get _pickedPeople => {
    for (final flow in _flows.values)
      if (flow is ExpenseFlow && _picked.contains(flow.people))
        ...flow.people.selected
      else if (flow is PaymentFlow && _picked.contains(flow.friend))
        ?flow.friend.selected,
  };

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
          categoryId ??
          guessCategory(ledger, t.name)?.id ??
          _firstCategory(t.name)?.id ??
          '';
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

  /// People in it who aren't friends yet and will be once it is saved.
  List<Friend> get newFriends => [
    for (final friend in _met.values)
      if (switch (_flow) {
        final ExpenseFlow flow => flow.people.selected.contains(friend.id),
        final PaymentFlow flow => flow.friend.selected == friend.id,
        _ => false,
      })
        friend,
  ];

  /// Says [friend] is only part of the name after all.
  void leaveOut(Friend friend) {
    _leftOut.add(friend.name);
    for (final flow in _flows.values) {
      if (flow is ExpenseFlow) flow.people.selected.remove(friend.id);
    }
    type(_text);
  }

  final _started = <String, Category>{};

  /// A first category for [name], for someone with none yet. With some
  /// already, a new one is offered instead: they may have their own way.
  Category? _firstCategory(String name) {
    _created.categories.removeWhere(_started.containsValue);
    if (ledger.categories.isNotEmpty || _created.categories.isNotEmpty) {
      return null;
    }
    final kind = suggestCategory(name);
    if (kind == null) return null;
    final category = _started[kind] ??= Category(id: newId(), name: kind);
    _created.categories.add(category);
    return category;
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
