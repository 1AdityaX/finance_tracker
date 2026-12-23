import '../data/ledger.dart';
import '../flows/category_guess.dart';
import 'decision.dart';
import 'statement.dart';

/// Where a bank line stands.
enum LineState {
  /// It has a record, or was dealt with before.
  done,

  /// It cancelled out with another, like a payment that was reversed.
  cancelled,

  /// Nothing says what it was yet.
  open,
}

/// A guess at what a line was, with why, for the person to agree to.
typedef Guess = ({List<Decision> decisions, String why, bool sure});

class SortedLine {
  const SortedLine(this.number, this.line, this.state, {this.guess});

  /// Counts the open lines from 1, to talk about them by. Zero for others.
  final int number;
  final BankLine line;
  final LineState state;
  final Guess? guess;
}

/// Matches every line of [statement] to what [ledger] has: by the bank's
/// reference first, then by amount and day for what was typed in by hand.
/// Open lines come numbered, with a guess where there is something to go by.
///
/// No arithmetic here is left to a language model.
List<SortedLine> reconcile(Ledger ledger, Statement statement) {
  final ids = {
    for (final e in ledger.expenses) e.id,
    for (final p in ledger.payments) p.id,
    for (final i in ledger.incomes) i.id,
    for (final p in ledger.passed) p.id,
  };
  // Records made from a bank line, and typed ones a line was matched to.
  final fromBank = {
    for (final id in ids)
      if (_bankId.hasMatch(id)) id,
    for (final p in ledger.passed) ?p.recordId,
  };
  final cancelled = _cancelled(statement.lines);
  final learned = _learnFrom(ledger, statement, ids);
  final taken = <String>{};
  final sorted = <SortedLine>[];
  var number = 0;
  for (final line in statement.lines) {
    if (cancelled.contains(line)) {
      sorted.add(SortedLine(0, line, LineState.cancelled));
    } else if (ids.contains(line.id)) {
      sorted.add(SortedLine(0, line, LineState.done));
    } else {
      final typed = _typedIn(ledger, line, {...fromBank, ...taken});
      if (typed != null) taken.add(typed);
      sorted.add(
        SortedLine(
          ++number,
          line,
          LineState.open,
          guess: typed != null
              ? (
                  decisions: [SameAs(typed)],
                  why: 'You typed this in already',
                  sure: true,
                )
              : _guess(ledger, line, learned),
        ),
      );
    }
  }
  return sorted;
}

final _bankId = RegExp(r'^(?:hdfc|bank)-');

/// Payments and their reversals: the same reference, adding up to nothing.
Set<BankLine> _cancelled(List<BankLine> lines) {
  final byRef = <String, List<BankLine>>{};
  for (final line in lines) {
    final id = line.id.replaceFirst(RegExp(r'(?<=\w{6})-\d$'), '');
    (byRef[id] ??= []).add(line);
  }
  return {
    for (final group in byRef.values)
      if (group.length > 1 && group.fold(0, (sum, l) => sum + l.amount) == 0)
        ...group,
  };
}

/// The typed record that is [line]: the same amount, within three days, and
/// the only one like it.
String? _typedIn(Ledger ledger, BankLine line, Set<String> taken) {
  final amount = line.amount.abs();
  bool fits(String id, DateTime date, int recorded) =>
      !taken.contains(id) &&
      recorded == amount &&
      _days(date, line.date).abs() <= 3;
  final found = [
    if (!line.cameIn)
      for (final e in ledger.expenses)
        if (e.payerId == me && fits(e.id, e.date, e.amount)) e.id,
    for (final p in ledger.payments)
      if ((p.direction == Direction.received) == line.cameIn &&
          fits(p.id, p.date, p.amount))
        p.id,
    if (line.cameIn)
      for (final i in ledger.incomes)
        if (fits(i.id, i.date, i.amount)) i.id,
  ];
  return found.length == 1 ? found.single : null;
}

int _days(DateTime a, DateTime b) => DateTime.utc(
  a.year,
  a.month,
  a.day,
).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

/// What is known about each payee: what was saved about them, and what the
/// lines of this statement that already have records say. So a statement
/// from before teaches as much as answering would.
Map<String, Known> _learnFrom(
  Ledger ledger,
  Statement statement,
  Set<String> ids,
) {
  final known = <String, Known>{};
  for (final line in statement.lines) {
    if (!ids.contains(line.id)) continue;
    final key = line.payee.key;
    final record = recordOf(ledger, line.id);
    final passed = ledger.passed.where((p) => p.id == line.id).firstOrNull;
    known[key] = switch (record) {
      final Expense e => Known(
        id: key,
        as: KnownAs.expense,
        name: e.name,
        categoryId: e.categoryId,
      ),
      final Payment p => Known(
        id: key,
        as: KnownAs.friend,
        friendId: p.friendId,
      ),
      final Income i => Known(id: key, as: KnownAs.income, name: i.from),
      _ => Known(id: key, as: KnownAs.passed, name: passed?.why),
    };
  }
  return {...known, for (final k in ledger.known) k.id: k};
}

/// [ledger] remembering every payee in [statement] whose lines are recorded,
/// so the next statement starts with them.
Ledger remember(Ledger ledger, Statement statement) {
  final ids = {
    for (final e in ledger.expenses) e.id,
    for (final p in ledger.payments) p.id,
    for (final i in ledger.incomes) i.id,
    for (final p in ledger.passed) p.id,
  };
  return _learnFrom(
    ledger,
    statement,
    ids,
  ).values.fold(ledger, (ledger, known) => ledger.put(known: known));
}

Guess? _guess(Ledger ledger, BankLine line, Map<String, Known> known) {
  final payee = line.payee;
  if (known[payee.key] case final k?) {
    switch (k.as) {
      case KnownAs.expense when !line.cameIn:
        // The note says what it was this time; the payee, what it usually is.
        final name = payee.note ?? k.name ?? payee.name;
        return (
          decisions: [
            Bought(name: _capital(name), categoryId: _alive(ledger, k)),
          ],
          why: 'Like last time with ${payee.name}',
          sure: payee.note == null,
        );
      case KnownAs.friend when ledger.friend(k.friendId ?? '') != null:
        return _withFriend(ledger, line, k.friendId!, sure: true);
      case KnownAs.income when line.cameIn:
        return (
          decisions: [CameIn(from: k.name ?? payee.name, note: payee.note)],
          why: 'Like last time from ${payee.name}',
          sure: true,
        );
      case KnownAs.passed:
        return (
          decisions: [PassOver(k.name)],
          why: 'You left ${payee.name} out before',
          sure: false,
        );
      default:
        break;
    }
  }
  if (_friendCalled(ledger, payee.name) case final friend?) {
    return _withFriend(ledger, line, friend.id, sure: false);
  }
  if (line.cameIn) return null;
  final about = payee.note ?? payee.name;
  final category =
      guessCategory(ledger, about) ?? guessCategory(ledger, payee.name);
  if (category != null) {
    return (
      decisions: [Bought(name: _capital(about), categoryId: category.id)],
      why: 'Sounds like ${category.name}',
      sure: false,
    );
  }
  return payee.note == null
      ? null
      : (
          decisions: [Bought(name: _capital(payee.note!))],
          why: 'You wrote “${payee.note}” when paying',
          sure: false,
        );
}

String? _alive(Ledger ledger, Known k) => ledger.category(k.categoryId)?.id;

String _capital(String text) => text.isEmpty
    ? text
    : text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());

Guess _withFriend(
  Ledger ledger,
  BankLine line,
  String friendId, {
  required bool sure,
}) {
  final name = ledger.nameOf(friendId);
  final pays = whatItPays(ledger, friendId, line.amount);
  return (
    decisions: [Moved(friendId)],
    why: pays != null
        ? 'Exactly what is open for '
              '${pays.expenses.take(3).map((e) => e.name).join(', ')}'
        : line.cameIn
        ? 'From $name'
        : 'To $name',
    sure: sure || pays != null,
  );
}

/// The friend a bank's name for someone belongs to: the first names match,
/// and only one friend has it.
Friend? _friendCalled(Ledger ledger, String payee) {
  List<String> words(String name) => [
    for (final w in name.toLowerCase().split(
      RegExp(r'[^\p{L}]+', unicode: true),
    ))
      if (w.length > 2) w,
  ];
  final theirs = words(payee);
  final found = [
    for (final f in ledger.friends)
      if (words(f.name) case [final first, ...] when theirs.contains(first)) f,
  ];
  return found.length == 1 ? found.single : null;
}
