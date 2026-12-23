import '../data/ledger.dart';
import '../data/money.dart';
import '../flows/category_guess.dart';
import 'decision.dart';
import 'reconcile.dart';
import 'statement.dart';

/// What a person said a bank line was.
enum ToldKind {
  /// Something they paid for.
  bought,

  /// Money between them and a friend.
  friend,

  /// Money that came in and nobody owes back.
  income,

  /// Leave it out.
  skip,

  /// The guess shown is right.
  right,

  /// Only some of it is different from what is shown.
  change,

  /// Not clear, so ask.
  unclear,
}

/// One instruction about some lines, as said: names and amounts are still
/// the person's own words. The assistant writes these as short lines of
/// text, because small models copy words well and do sums badly.
///
/// ```
/// 3 > bought: petrol; with Rahul, Priya; each 1200
/// 5, 6 > skip: swap
/// swiggy > bought: lunch
/// ```
class Told {
  const Told({
    required this.lines,
    required this.kind,
    this.what,
    this.people = const [],
    this.withMe = true,
    this.each,
    this.pays = const {},
    this.ways,
    this.part,
    this.category,
  });

  /// Which lines: "3", "5-8", "all", "rest", or words such as "swiggy".
  final List<String> lines;
  final ToldKind kind;

  /// What was bought, who it was from or with, or why it is left out.
  final String? what;
  final List<String> people;
  final bool withMe;

  /// What everyone in it pays, as typed: "1200" or "300+50".
  final String? each;

  /// What someone in particular pays. "me" is the person themselves.
  final Map<String, String> pays;

  /// How many people it was split between, when said.
  final int? ways;

  /// How much of the line it is, when one payment covered several things.
  final String? part;
  final String? category;

  @override
  String toString() => [
    '${lines.join(', ')} > ${kind.name}${what == null ? '' : ': $what'}',
    if (people.isNotEmpty) 'with ${people.join(', ')}',
    if (!withMe) 'not me',
    if (each != null) 'each $each',
    for (final MapEntry(:key, :value) in pays.entries) '$key pays $value',
    if (ways != null) 'ways $ways',
    if (part != null) 'part $part',
    if (category != null) 'in $category',
  ].join('; ');
}

/// Reads what the assistant wrote. Lines that don't fit the format are
/// dropped rather than guessed at, and nothing in it can do more than
/// describe a line.
List<Told> readTold(String text) => [
  for (final line in text.split('\n')) ?_readLine(line.trim()),
];

Told? _readLine(String line) {
  final arrow = line.indexOf('>');
  if (arrow < 1) return null;
  final refs = [
    for (final ref in line.substring(0, arrow).split(','))
      if (ref.trim().isNotEmpty) ref.trim().toLowerCase(),
  ];
  final fields = line.substring(arrow + 1).split(';');
  final head = fields.first;
  final colon = head.indexOf(':');
  final kind = ToldKind.values
      .where(
        (k) =>
            k.name ==
            (colon < 0 ? head : head.substring(0, colon)).trim().toLowerCase(),
      )
      .firstOrNull;
  if (refs.isEmpty || kind == null) return null;
  final what = colon < 0 ? '' : head.substring(colon + 1).trim();
  var people = const <String>[];
  var withMe = true;
  String? each;
  String? part;
  String? category;
  int? ways;
  final pays = <String, String>{};
  for (final field in fields.skip(1)) {
    final words = field.trim();
    final space = words.indexOf(' ');
    final rest = space < 0 ? '' : words.substring(space + 1).trim();
    if (words.toLowerCase() == 'not me') {
      withMe = false;
    } else if (_pays.firstMatch(words) case final m?) {
      pays[m[1]!.trim()] = m[2]!.trim();
    } else {
      switch (space < 0 ? words : words.substring(0, space).toLowerCase()) {
        case 'with':
          people = [
            for (final p in rest.split(','))
              if (p.trim().isNotEmpty) p.trim(),
          ];
        case 'each':
          each = rest;
        case 'ways':
          ways = int.tryParse(rest);
        case 'part':
          part = rest;
        case 'in':
          category = rest;
        default:
          return null;
      }
    }
  }
  return Told(
    lines: refs,
    kind: kind,
    what: what.isEmpty ? null : what,
    people: people,
    withMe: withMe,
    each: each,
    pays: pays,
    ways: ways,
    part: part,
    category: category,
  );
}

final _pays = RegExp(r'^(.+?) pays (.+)$', caseSensitive: false);

/// What the assistant may write about [said], as rules its writing is held to
/// letter by letter. Names, amounts and descriptions can only be made of the
/// words and numbers in [said], so nothing can be invented or misspelt.
///
/// `tool/assistant/grammar.py` trains with the same rules, and
/// `grammar_cases.json` there holds both to it.
String toldRules(String said) {
  String quoted(String text) =>
      '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  String choices(Iterable<String> items) => items.map(quoted).join(' | ');

  final all = <String>{};
  for (final raw in said.split(RegExp(r'[\s,;:!?()"“”=+>]+'))) {
    final word = raw.replaceAll(RegExp(r"^[.\-*/'’]+|[.\-*/'’]+$"), '');
    if (word.isEmpty || word.runes.length > 30) continue;
    // "Sanas" and "Sana's" are how people write that it is Sana's.
    final bare = word.replaceFirst(RegExp(r"['’]s$"), '');
    final owned =
        bare.runes.length > 3 &&
        RegExp(r'^\p{Lu}.*[sS]$', unicode: true).hasMatch(bare);
    all
      ..add(word)
      ..add(bare)
      ..add(owned ? bare.substring(0, bare.length - 1) : bare);
  }
  final words = all.take(160).toList();
  final names = [
    for (final w in words)
      if (RegExp(r'^\p{L}', unicode: true).hasMatch(w)) w,
  ];
  final numbers = <String>{};
  for (final m in RegExp(
    r'\d[\d,]*(?:\.\d+)?(?:\s*[-+*x×/]\s*\d[\d,]*(?:\.\d+)?)*',
  ).allMatches(said)) {
    for (final part in [
      m[0]!.replaceAll(RegExp(r'[\s,]'), ''),
      ...m[0]!.replaceAll(',', '').split(RegExp(r'[^\d.]+')),
    ]) {
      if (part.isNotEmpty && part.length < 24) numbers.add(part);
    }
  }
  final whole = numbers.where((n) => RegExp(r'^\d{1,7}$').hasMatch(n)).toList();
  final shops = {
    for (final w in names)
      if (w.runes.length > 1) w.toLowerCase(),
  };
  String when(bool there, String rule) => there ? rule : '';
  final (w, n, a) = (words.isNotEmpty, names.isNotEmpty, numbers.isNotEmpty);
  final refs = [
    if (whole.isNotEmpty) 'num ("-" num)?',
    if (shops.isNotEmpty) 'shop',
    '"all" | "rest" | "?"',
  ].join(' | ');
  return [
    r'root ::= line ("\n" line){0,24}',
    'line ::= refs " > " what',
    'refs ::= ref (", " ref){0,11}',
    'ref ::= $refs',
    'what ::= bought | ${when(n, 'friend | ')}${when(w, 'income | ')}'
        'skip | "right" | "unclear"',
    'bought ::= ("bought" | "change")${when(w, ' (": " text)?')}'
        '${when(n, ' ("; with " names)?')} ("; not me")?'
        '${when(a, ' ("; each " sum)?')}'
        '${when(a, ' ("; " payer " pays " sum){0,8}')}'
        ' ("; ways " [0-9] [0-9]?)?${when(a, ' ("; part " sum)?')}'
        '${when(w, ' ("; in " text)?')}',
    'skip ::= "skip"${when(w, ' (": " text)?')}',
    if (w) ...[
      'income ::= "income: " text',
      'text ::= word (" " word){0,9}',
      'word ::= ${choices(words)}',
    ],
    if (n) ...[
      'friend ::= "friend: " name',
      'names ::= name (", " name){0,9}',
      'name ::= one (" " one)?',
      'one ::= ${choices(names)}',
    ],
    if (shops.isNotEmpty) 'shop ::= ${choices(shops)}',
    if (a) ...[
      'payer ::= "me"${when(n, ' | name')}',
      'sum ::= ${choices(numbers)}',
    ],
    if (whole.isNotEmpty) 'num ::= ${choices(whole)}',
    '',
  ].join('\n');
}

/// Something to ask the person before a line can be settled.
class Question {
  const Question(this.number, this.text, {this.stranger});

  /// The line it is about, or null for what was said as a whole.
  final int? number;
  final String text;

  /// A name nobody has yet, to offer adding.
  final String? stranger;
}

/// What came of what was said: decisions per open line number, all checked
/// to fit, and questions about the rest.
typedef Understood = ({
  Map<int, List<Decision>> decisions,
  List<Question> questions,
});

/// Works out what [told] means for the [open] lines, whose cards show
/// [current]. Every line number, name and amount is checked here, so
/// something misheard becomes a question and never a wrong record.
Understood understand(
  Ledger ledger,
  List<SortedLine> open,
  List<Told> told, {
  Map<int, List<Decision>> current = const {},
}) {
  final byNumber = {for (final s in open) s.number: s};
  final decisions = <int, List<Decision>>{};
  final questions = <Question>[];
  final said = <int>{};
  // "The rest" is whatever nothing else mentions, wherever it was said.
  final mentioned = {
    for (final t in told)
      if (!t.lines.contains('rest'))
        for (final ref in t.lines) ..._find(ref, open),
  };

  for (final t in told) {
    final numbers = <int>{};
    for (final ref in t.lines) {
      final found = ref == 'rest'
          ? byNumber.keys.where((n) => !mentioned.contains(n)).toList()
          : _find(ref, open);
      if (found.isEmpty && ref != 'rest') {
        questions.add(Question(null, 'Which one is “$ref”?'));
      }
      numbers.addAll(found);
    }
    for (final n in numbers) {
      final line = byNumber[n]!.line;
      final before =
          decisions[n] ?? current[n] ?? byNumber[n]!.guess?.decisions;
      void ask(String text, {String? stranger}) =>
          questions.add(Question(n, text, stranger: stranger));
      final decision = _decide(ledger, line, t, before, ask);
      if (decision == null) continue;
      // A second thing about the same line is another part of it, when it
      // says how much. Otherwise the person changed their mind.
      final parts = t.part != null && said.contains(n)
          ? [...decisions[n] ?? const <Decision>[], ...decision]
          : decision;
      decisions[n] = parts;
      said.add(n);
    }
  }
  for (final MapEntry(key: n, value: list) in decisions.entries.toList()) {
    final problem = problemWith(ledger, byNumber[n]!.line, list);
    if (problem != null) {
      decisions.remove(n);
      questions.add(Question(n, problem));
    }
  }
  return (decisions: decisions, questions: questions);
}

/// The open lines [ref] means: a number, a range, an amount, or words from
/// the payee, their note or a guess.
List<int> _find(String ref, List<SortedLine> open) {
  if (ref == 'all') return [for (final s in open) s.number];
  if (RegExp(r'^#?(\d+)$').firstMatch(ref) case final m?) {
    final n = int.parse(m[1]!);
    if (open.any((s) => s.number == n)) return [n];
  }
  if (RegExp(r'^(\d+)\s*(?:-|to)\s*(\d+)$').firstMatch(ref) case final m?) {
    final (a, b) = (int.parse(m[1]!), int.parse(m[2]!));
    final found = [
      for (final s in open)
        if (s.number >= a && s.number <= b) s.number,
    ];
    if (a <= b && found.isNotEmpty) return found;
  }
  if (evaluateHundredths(ref.replaceAll('₹', '')) case final paise?
      when paise > 0) {
    return [
      for (final s in open)
        if (s.line.amount.abs() == paise) s.number,
    ];
  }
  final words = [
    for (final w in ref.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.length > 1 && !const {'the', 'one', 'ones', 'all'}.contains(w)) w,
  ];
  if (words.isEmpty) return const [];
  return [
    for (final s in open)
      if ('${s.line.payee.name} ${s.line.payee.note ?? ''}'.toLowerCase()
          case final about when words.every(about.contains))
        s.number,
  ];
}

List<Decision>? _decide(
  Ledger ledger,
  BankLine line,
  Told t,
  List<Decision>? before,
  void Function(String text, {String? stranger}) ask,
) {
  /// The friend [name] is, or null after asking.
  String? friend(String name) {
    final found = friendsCalled(ledger, name);
    if (found.length == 1) return found.single.id;
    if (found.isEmpty) {
      ask('Who is $name?', stranger: name);
    } else {
      ask('Which $name: ${found.map((f) => f.name).join(' or ')}?');
    }
    return null;
  }

  int? money(String text) {
    final paise = evaluateHundredths(
      text
          .toLowerCase()
          .replaceAll(RegExp(r'₹|rs\.?|rupees'), '')
          .replaceAll('x', '×'),
    );
    if (paise == null || paise <= 0) ask('How much is “$text”?');
    return paise == null || paise <= 0 ? null : paise;
  }

  bool isMe(String name) =>
      const {'me', 'i', 'my', 'mine', 'myself'}.contains(name.toLowerCase());

  switch (t.kind) {
    case ToldKind.right:
      if (before == null) ask('There was no guess here. What was it?');
      return before;
    case ToldKind.unclear:
      ask('What was this one?');
      return null;
    case ToldKind.skip:
      return [PassOver(t.what)];
    case ToldKind.income:
      final from = t.what ?? line.payee.name;
      return [CameIn(from: _capital(from))];
    case ToldKind.friend:
      final id = friend(t.what ?? line.payee.name);
      return id == null ? null : [Moved(id)];
    case ToldKind.bought || ToldKind.change:
      break;
  }

  final old = switch (before) {
    [final Bought b] when t.kind == ToldKind.change => b,
    _ => null,
  };
  if (t.kind == ToldKind.change && old == null) {
    if (t.what == null) {
      ask('What was this one?');
      return null;
    }
  }
  final people = <String>[...?old?.people];
  for (final name in {...t.people, ...t.pays.keys}) {
    if (isMe(name)) continue;
    final id = friend(name);
    if (id == null) return null;
    if (!people.contains(id)) people.add(id);
  }
  final withMe = t.withMe && (old?.withMe ?? true);
  final everyone = people.length + (withMe ? 1 : 0);
  if (t.ways case final ways? when ways != everyone) {
    ask(
      ways > everyone
          ? 'Split $ways ways, with who? I have '
                '${everyone == 1 && withMe ? 'only you' : '$everyone people'}.'
          : 'You said $ways ways, but I count $everyone people. Who was in it?',
    );
    return null;
  }

  final part = t.part == null ? null : money(t.part!);
  if (t.part != null && part == null) return null;
  final total = part ?? old?.amount ?? line.amount.abs();
  final shares = <String, int>{...?old?.shares};
  if (t.each case final each?) {
    final paise = money(each);
    if (paise == null) return null;
    if (paise * everyone != total) {
      ask(
        '${rupees(paise)} each for $everyone is '
        '${rupees(paise * everyone)}, but this was ${rupees(total)}.',
      );
      return null;
    }
    shares
      ..clear()
      ..addAll({if (withMe) me: paise, for (final id in people) id: paise});
  }
  for (final MapEntry(key: name, value: amount) in t.pays.entries) {
    final paise = money(amount);
    final id = isMe(name) ? me : friendsCalled(ledger, name).single.id;
    if (paise == null) return null;
    shares[id] = paise;
  }
  final what = t.what ?? old?.name ?? line.payee.note ?? line.payee.name;
  final said = t.category == null ? null : _category(ledger, t.category!);
  if (t.category != null && said == null) {
    ask('You have no category called ${t.category}.');
  }
  return [
    Bought(
      name: _capital(what),
      categoryId:
          said ??
          (t.what == null ? old?.categoryId : null) ??
          guessCategory(ledger, what)?.id ??
          _guessed(before),
      amount: part ?? old?.amount,
      people: people,
      withMe: withMe,
      shares: shares.length == everyone && _even(shares.values)
          ? const {}
          : shares,
    ),
  ];
}

/// Shares that are all the same are an equal split.
bool _even(Iterable<int> shares) => shares.toSet().length <= 1;

String? _guessed(List<Decision>? before) => switch (before) {
  [final Bought b, ...] => b.categoryId,
  _ => null,
};

String? _category(Ledger ledger, String name) {
  final key = name.toLowerCase();
  final kind = kindOfCategory(name);
  return (ledger.categories
              .where((c) => c.name.toLowerCase() == key)
              .firstOrNull ??
          ledger.categories
              .where((c) => kind != null && kindOfCategory(c.name) == kind)
              .firstOrNull)
      ?.id;
}

/// The friends [name] could be: by full name, by any one of their names, or
/// by a spelling one letter off when nothing else fits.
List<Friend> friendsCalled(Ledger ledger, String name) {
  final key = name.toLowerCase().trim();
  if (key.isEmpty) return const [];
  List<Friend> where(bool Function(String name) test) => [
    for (final f in ledger.friends)
      if (test(f.name.toLowerCase())) f,
  ];
  for (final found in [
    where((n) => n == key),
    where((n) => n.split(' ').contains(key)),
    if (key.length > 2)
      where((n) => n.split(' ').any((w) => w.startsWith(key))),
    if (key.length > 3) where((n) => n.split(' ').any((w) => _nearly(w, key))),
  ]) {
    if (found.isNotEmpty) return found;
  }
  return const [];
}

/// Whether two words are one letter apart: added, missing or different.
bool _nearly(String a, String b) {
  if ((a.length - b.length).abs() > 1) return false;
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  String from(String s, int at) => at > s.length ? '' : s.substring(at);
  return from(a, i + 1) == from(b, i + 1) ||
      from(a, i + 1) == from(b, i) ||
      from(a, i) == from(b, i + 1);
}

String _capital(String text) => text.isEmpty
    ? text
    : text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());
