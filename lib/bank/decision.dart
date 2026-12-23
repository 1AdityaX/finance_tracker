import '../data/ledger.dart';
import '../data/settle.dart';
import 'statement.dart';

/// What a bank line turned out to be. Made by a rule, by the assistant or by
/// hand; whichever it is, only [applyDecisions] turns it into records, so
/// the same checks hold for all of them.
sealed class Decision {
  const Decision();
}

/// Something you paid for, alone or for others too.
final class Bought extends Decision {
  const Bought({
    required this.name,
    this.categoryId,
    this.amount,
    this.people = const [],
    this.withMe = true,
    this.shares = const {},
  });
  final String name;
  final String? categoryId;

  /// In paise, when the line paid for several things. Null for all of it.
  final int? amount;

  /// Friends who share it.
  final List<String> people;

  /// False when you only paid, and none of it was yours.
  final bool withMe;

  /// What some of them pay, in paise, by [me] or friend id. Whoever isn't
  /// here shares the rest equally.
  final Map<String, int> shares;
}

/// Money between you and a friend: paying back, or lending.
final class Moved extends Decision {
  const Moved(this.friendId);
  final String friendId;
}

/// Money that came in and nobody owes back.
final class CameIn extends Decision {
  const CameIn({required this.from, this.note});
  final String from;
  final String? note;
}

/// Not worth a record: a swap, an investment, your own money moving.
final class PassOver extends Decision {
  const PassOver([this.why]);
  final String? why;
}

/// Already recorded, by hand.
final class SameAs extends Decision {
  const SameAs(this.recordId);
  final String recordId;
}

/// Why [decisions] can't be what [line] was, in words for the person, or
/// null when they can.
String? problemWith(Ledger ledger, BankLine line, List<Decision> decisions) {
  if (decisions.isEmpty) return 'Nothing says what this was.';
  if (decisions.length > 1 && decisions.any((d) => d is! Bought)) {
    return 'Only things you bought can share one payment.';
  }
  final total = line.amount.abs();
  var given = 0;
  var open = 0;
  for (final d in decisions) {
    switch (d) {
      case Bought():
        if (line.cameIn) return 'Money came in here, so nothing was bought.';
        if (d.name.trim().isEmpty) return 'It needs a name.';
        d.amount == null ? open++ : given += d.amount!;
        if (d.amount != null && d.amount! <= 0) return 'It has no amount.';
        final amount = d.amount ?? total;
        final everyone = {if (d.withMe) me, ...d.people};
        if (everyone.isEmpty) return 'Nobody is in it.';
        if (!d.people.every((id) => ledger.friend(id) != null)) {
          return 'It is shared with someone who isn’t a friend yet.';
        }
        if (!d.shares.keys.every(everyone.contains) ||
            d.shares.values.any((part) => part < 0)) {
          return 'The shares don’t fit the people in it.';
        }
        final set = d.shares.values.fold(0, (a, b) => a + b);
        if (set > amount ||
            set < amount && d.shares.length == everyone.length) {
          return 'The shares don’t add up to it.';
        }
        if (d.categoryId != null && ledger.category(d.categoryId) == null) {
          return 'That category is gone.';
        }
      case Moved():
        if (ledger.friend(d.friendId) == null) {
          return 'That isn’t a friend yet.';
        }
      case CameIn():
        if (!line.cameIn) return 'Money went out here.';
        if (d.from.trim().isEmpty) return 'It needs to say who it’s from.';
      case PassOver():
        break;
      case SameAs():
        if (recordOf(ledger, d.recordId) == null) return 'That record is gone.';
    }
  }
  if (open > 1 || given > total || open == 0 && given > 0 && given != total) {
    return 'The parts don’t add up to the payment.';
  }
  if (open == 1 && given == total) {
    return 'The parts leave nothing for one of them.';
  }
  return null;
}

/// The expense, payment or money in with [id].
Object? recordOf(Ledger ledger, String id) =>
    ledger.expense(id) ?? ledger.payment(id) ?? ledger.income(id);

/// [ledger] with the records [decisions] make from [line], and what they
/// teach about whoever it was with. Throws an [ArgumentError] when they
/// don't fit; ask [problemWith] first.
Ledger applyDecisions(
  Ledger ledger,
  BankLine line,
  List<Decision> decisions, {
  bool remember = true,
}) {
  if (problemWith(ledger, line, decisions) case final problem?) {
    throw ArgumentError(problem);
  }
  var next = ledger;
  final total = line.amount.abs();
  final given = decisions.whereType<Bought>().fold<int>(
    0,
    (sum, d) => sum + (d.amount ?? 0),
  );
  for (final (i, d) in decisions.indexed) {
    // The line's own id first, so the line is known to be recorded.
    final id = i == 0 ? line.id : '${line.id}-part${i + 1}';
    switch (d) {
      case Bought():
        final amount = d.amount ?? total - given;
        final everyone = [if (d.withMe) me, ...d.people];
        final free = everyone.where((p) => !d.shares.containsKey(p)).toList();
        final rest = amount - d.shares.values.fold<int>(0, (a, b) => a + b);
        final exact = d.shares.isNotEmpty;
        final even = free.isEmpty
            ? const <String, int>{}
            : sharesOf(SplitMode.equal, rest, {for (final p in free) p: 1});
        next = next.put(
          expense: Expense(
            id: id,
            billId: generalBill,
            name: d.name.trim(),
            amount: amount,
            quantity: 1,
            payerId: me,
            split: exact ? SplitMode.exact : SplitMode.equal,
            parts: exact
                ? {for (final p in everyone) p: d.shares[p] ?? even[p]!}
                : {for (final p in everyone) p: 1},
            date: line.date,
            categoryId: d.categoryId,
          ),
        );
      case Moved():
        next = next.put(
          payment: Payment(
            id: id,
            friendId: d.friendId,
            direction: line.cameIn ? Direction.received : Direction.sent,
            amount: total,
            billId: generalBill,
            settles:
                whatItPays(next, d.friendId, line.amount)?.settles ?? const {},
            date: line.date,
          ),
        );
      case CameIn():
        next = next.put(
          income: Income(
            id: id,
            from: d.from.trim(),
            amount: total,
            date: line.date,
            note: d.note,
          ),
        );
      case PassOver():
        next = next.put(
          passed: Passed(id: id, why: d.why),
        );
      case SameAs():
        next = next.put(
          passed: Passed(id: id, recordId: d.recordId),
        );
    }
  }
  if (!remember) return next;
  final learned = _learn(line, decisions);
  return learned == null ? next : next.put(known: learned);
}

/// What to expect of the same payee next time. Something shared or in parts
/// says little about the next payment, so only the name and category stay.
Known? _learn(BankLine line, List<Decision> decisions) {
  final key = line.payee.key;
  return switch (decisions) {
    [final Bought d] => Known(
      id: key,
      as: KnownAs.expense,
      name: d.name.trim(),
      categoryId: d.categoryId,
    ),
    [final Moved d] => Known(id: key, as: KnownAs.friend, friendId: d.friendId),
    [final CameIn d] => Known(id: key, as: KnownAs.income, name: d.from),
    [final PassOver d] => Known(id: key, as: KnownAs.passed, name: d.why),
    _ => null,
  };
}

/// The open expenses with [friendId] that [amount] exactly pays, when it
/// fits some: "₹540 is the ticket and the cab". Signed as a bank line
/// is. Null when nothing fits, and then it counts toward the balance.
({Map<String, int> settles, List<Expense> expenses})? whatItPays(
  Ledger ledger,
  String friendId,
  int amount,
) {
  final List<OpenItem> open = [
    for (final item in ledger.openItems(friendId))
      if (item.expense != null && item.open.sign == amount.sign) item,
  ];
  // Fewest and oldest first; past a few it is only chance.
  for (var size = 1; size <= 4 && size <= open.length; size++) {
    final fit = _fit(open.take(24).toList(), amount, size, 0);
    if (fit != null) {
      return (
        settles: {for (final i in fit) i.expense!.id: i.open.abs()},
        expenses: [for (final i in fit) i.expense!],
      );
    }
  }
  final all = open.fold(0, (sum, item) => sum + item.open);
  if (open.isNotEmpty && all == amount) {
    return (
      settles: {for (final i in open) i.expense!.id: i.open.abs()},
      expenses: [for (final i in open) i.expense!],
    );
  }
  return null;
}

List<OpenItem>? _fit(List<OpenItem> open, int amount, int size, int from) {
  if (size == 0) return amount == 0 ? const [] : null;
  for (var i = from; i <= open.length - size; i++) {
    final left = amount - open[i].open;
    if (left != 0 && left.sign != amount.sign) continue;
    final rest = _fit(open, left, size - 1, i + 1);
    if (rest != null) return [open[i], ...rest];
  }
  return null;
}
