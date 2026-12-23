import 'package:flutter/foundation.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart' show names;
import 'decision.dart';
import 'reconcile.dart';
import 'statement.dart';
import 'told.dart';

/// Turns what was said into instructions, as `readTold` reads them.
abstract interface class Reader {
  Future<String> read(String said);
}

/// Where a card stands.
enum CardState {
  /// Nothing to go by, or something to answer.
  asking,

  /// A guess, waiting for a yes.
  guessed,

  /// Agreed, waiting to be saved.
  ready,
}

/// One bank line still to be settled.
class SortCard {
  const SortCard({
    required this.number,
    required this.line,
    required this.state,
    this.decisions,
    this.why,
    this.question,
  });
  final int number;
  final BankLine line;
  final CardState state;
  final List<Decision>? decisions;

  /// Where a guess comes from.
  final String? why;
  final Question? question;
}

/// Going through a statement: what is known about each line, what the person
/// says about them, and saving what is settled.
///
/// Nothing is saved until [save], and then all of it can be undone at once.
class Sorting extends ChangeNotifier {
  Sorting(this.store, this.statement) {
    _match();
  }

  final Store store;
  final Statement statement;

  late List<SortedLine> _lines;
  final _agreed = <int, List<Decision>>{};
  final _questions = <int, Question>{};

  /// Something to ask that isn't about one line.
  Question? get aside => _aside;
  Question? _aside;

  /// Instructions still held up by a question, to try again once answered.
  var _heldUp = <Told>[];

  bool get busy => _busy;
  bool _busy = false;

  /// Whether the last thing said led to anything.
  bool get understood => _understood;
  bool _understood = false;

  /// What came of the last thing said.
  String? get reply => _reply;
  String? _reply;

  void _match() {
    // Learns from lines that already have records before guessing at others.
    _lines = reconcile(store.ledger, statement);
  }

  Iterable<SortedLine> get _open =>
      _lines.where((l) => l.state == LineState.open);

  int get done => _lines.where((l) => l.state == LineState.done).length;
  int get cancelled =>
      _lines.where((l) => l.state == LineState.cancelled).length;

  List<SortCard> get cards => [
    for (final l in _open)
      SortCard(
        number: l.number,
        line: l.line,
        state: _questions.containsKey(l.number)
            ? CardState.asking
            : _agreed.containsKey(l.number)
            ? CardState.ready
            : l.guess != null
            ? CardState.guessed
            : CardState.asking,
        decisions: _agreed[l.number] ?? l.guess?.decisions,
        why: _agreed.containsKey(l.number) ? null : l.guess?.why,
        question: _questions[l.number],
      ),
  ];

  int get ready => _agreed.keys.where((n) => !_questions.containsKey(n)).length;

  /// Works out what [said] means with [reader], and applies what is clear.
  Future<void> tell(String said, Reader reader) async {
    if (_busy || said.trim().isEmpty) return;
    _busy = true;
    _understood = false;
    _reply = null;
    notifyListeners();
    try {
      final told = readTold(await reader.read(said.trim()));
      if (told.isEmpty) {
        _reply = _lost;
      } else {
        _apply(told);
      }
    } on Object {
      _reply = 'Something went wrong reading that. Please try again.';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  static const _lost =
      'I didn’t follow that. Say a number and what it was, like “3 was petrol '
      'with Rahul”.';

  void _apply(List<Told> told) {
    final about = [
      for (final t in told)
        if (!t.lines.contains('?')) t,
    ];
    if (about.isEmpty) {
      _reply = _lost;
      return;
    }
    final result = understand(
      store.ledger,
      _open.toList(),
      about,
      current: _agreed,
    );
    _aside = null;
    for (final MapEntry(key: n, value: decisions) in result.decisions.entries) {
      _agreed[n] = decisions;
      _questions.remove(n);
    }
    for (final q in result.questions) {
      q.number == null ? _aside = q : _questions[q.number!] = q;
    }
    _heldUp = result.questions.isEmpty ? [] : about;
    _understood = true;
    final got = result.decisions.length;
    final asked = {for (final q in result.questions) ?q.number}.length;
    _reply = [
      if (got > 0) 'Got ${got == 1 ? 'one' : '$got'}.',
      if (_aside case final q?) q.text,
      if (asked > 0)
        asked == 1 ? 'One needs an answer.' : '$asked need an answer.',
    ].join(' ');
  }

  /// Agrees with the guess for [number].
  void agree(int number) {
    final guess = _open.firstWhere((l) => l.number == number).guess;
    if (guess == null) return;
    decide(number, guess.decisions);
  }

  /// Agrees with every guess that has no question.
  void agreeWithAll() {
    for (final card in cards) {
      if (card.state == CardState.guessed) {
        _agreed[card.number] = card.decisions!;
      }
    }
    notifyListeners();
  }

  /// Settles [number] by hand. Returns what is wrong with it, if anything.
  String? decide(int number, List<Decision> decisions) {
    final line = _open.firstWhere((l) => l.number == number).line;
    final problem = problemWith(store.ledger, line, decisions);
    if (problem != null) return problem;
    _agreed[number] = decisions;
    _questions.remove(number);
    notifyListeners();
    return null;
  }

  /// Takes back what was agreed for [number].
  void reopen(int number) {
    _agreed.remove(number);
    _questions.remove(number);
    notifyListeners();
  }

  /// Answers "Who is [stranger]?" with [friend], and goes on with what was
  /// waiting for it. A [friend] who is new is saved first.
  Future<void> meet(String stranger, Friend friend) async {
    if (store.ledger.friend(friend.id) == null) {
      await store.save(
        store.ledger.put(friend: friend),
        '${friend.name} added',
      );
    }
    String known(String name) =>
        name.toLowerCase() == stranger.toLowerCase() ? friend.name : name;
    _apply([
      for (final t in _heldUp)
        Told(
          lines: t.lines,
          kind: t.kind,
          what: t.kind == ToldKind.friend && t.what != null
              ? known(t.what!)
              : t.what,
          people: [for (final p in t.people) known(p)],
          withMe: t.withMe,
          each: t.each,
          pays: {
            for (final MapEntry(:key, :value) in t.pays.entries)
              known(key): value,
          },
          ways: t.ways,
          part: t.part,
          category: t.category,
        ),
    ]);
    notifyListeners();
  }

  /// Saves everything that is ready, in one step.
  Future<void> save() async {
    var next = store.ledger;
    var count = 0;
    for (final l in _open) {
      final decisions = _agreed[l.number];
      if (decisions == null || _questions.containsKey(l.number)) continue;
      // The ledger may have changed since, by a sync or an edit.
      if (problemWith(next, l.line, decisions) != null) continue;
      next = applyDecisions(next, l.line, decisions);
      count++;
    }
    if (count == 0) return;
    await store.save(
      remember(next, statement),
      count == 1 ? '1 bank line sorted' : '$count bank lines sorted',
    );
    _afterSave();
  }

  void _afterSave() {
    // Open lines are numbered again, so nothing may point at the old ones.
    _agreed.clear();
    _questions.clear();
    _heldUp = [];
    _aside = null;
    _reply = null;
    _match();
    notifyListeners();
  }
}

/// What [decisions] say about [line], in a few words:
/// "Petrol with Rahul and Priya, ₹400 each".
String describeDecisions(
  Ledger ledger,
  BankLine line,
  List<Decision> decisions,
) => decisions.map((d) => _describe(ledger, line, d)).join('\n');

String _describe(Ledger ledger, BankLine line, Decision d) {
  switch (d) {
    case Bought():
      final others = names(d.people.map(ledger.nameOf));
      final amount = d.amount ?? line.amount.abs();
      final count = d.people.length + (d.withMe ? 1 : 0);
      final category = ledger.category(d.categoryId)?.name;
      return [
        [
          d.name,
          if (d.people.isNotEmpty) d.withMe ? 'with $others' : 'for $others',
        ].join(' '),
        if (d.amount != null) rupees(amount),
        if (d.shares.isNotEmpty)
          for (final MapEntry(:key, :value) in d.shares.entries)
            '${ledger.nameOf(key)} ${rupees(value)}'
        else if (count > 1)
          amount % count == 0
              ? '${rupees(amount ~/ count)} each'
              : 'about ${rupees((amount / count / 100).round() * 100)} each',
        ?category,
      ].join(', ');
    case Moved():
      final name = ledger.nameOf(d.friendId);
      final pays = whatItPays(ledger, d.friendId, line.amount);
      return [
        line.cameIn ? '$name paid you' : 'You paid $name',
        if (pays != null) 'for ${names(pays.expenses.map((e) => e.name))}',
      ].join(' ');
    case CameIn():
      return ['Money in from ${d.from}', ?d.note].join(', ');
    case PassOver():
      return ['Left out', if (d.why?.isNotEmpty ?? false) d.why].join(', ');
    case SameAs():
      return 'Already recorded'
          '${switch (recordOf(ledger, d.recordId)) {
            final Expense e => ' as ${e.name}',
            _ => '',
          }}';
  }
}
