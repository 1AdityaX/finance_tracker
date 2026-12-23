import '../data/ledger.dart';
import '../data/money.dart';
import 'category_guess.dart';

/// What one typed line means, like "235 snacks with Rahul and Priya".
///
/// Reading a line never fails: whatever isn't understood stays in the name,
/// where it can be seen and corrected.
sealed class Typed {
  const Typed();
}

/// Nothing yet.
final class TypedNothing extends Typed {
  const TypedNothing();
}

/// Words without an amount, to look for in what is already recorded.
final class TypedSearch extends Typed {
  const TypedSearch(this.query);
  final String query;
}

final class TypedExpense extends Typed {
  const TypedExpense({
    required this.name,
    required this.amount,
    this.people = const [],
    this.payerId = me,
    this.billId,
    this.day,
    this.strangers = const [],
  });
  final String name;

  /// In paise.
  final int amount;

  /// Friends in it besides you, in the order typed.
  final List<String> people;

  /// [me] or one of [people].
  final String payerId;
  final String? billId;

  /// The day typed, or null for today.
  final DateTime? day;

  /// Names typed where a friend's would go that aren't friends yet.
  final List<String> strangers;
}

final class TypedPayment extends Typed {
  const TypedPayment({
    required this.friendId,
    required this.direction,
    required this.amount,
    this.day,
  });
  final String friendId;
  final Direction direction;
  final int amount;
  final DateTime? day;
}

/// Money nobody owes back.
final class TypedIncome extends Typed {
  const TypedIncome({
    required this.from,
    required this.amount,
    this.note,
    this.day,
  });
  final String from;
  final int amount;
  final String? note;
  final DateTime? day;
}

/// Reads [text], knowing your [friends] and [bills] by name.
Typed readLine(
  String text, {
  required Iterable<Friend> friends,
  required Iterable<Bill> bills,
  required DateTime now,
}) {
  final line = text.trim();
  if (line.isEmpty) return const TypedNothing();
  final (undated, day) = _takeDay(line, now);
  final found = _takeAmount(undated);
  if (found == null) return TypedSearch(line);
  final (marked, amount) = found;
  final words = _Line(marked)..findFriends(friends.toList());
  return words.payment(amount, day) ??
      words.income(amount, day) ??
      words.expense(amount, day, bills);
}

const _months = [
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', //
  'jul', 'aug', 'sep', 'oct', 'nov', 'dec',
];
const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

const _monthPattern =
    '(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    'aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
const _weekdayPattern =
    '(mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?';
const _dayPattern = r'([12]\d|3[01]|0?[1-9])(?:st|nd|rd|th)?';

RegExp _word(String pattern) => RegExp(
  '(?<![\\p{L}\\p{N}₹.])$pattern(?![\\p{L}\\p{N}])',
  caseSensitive: false,
  unicode: true,
);

final _relativeDay = _word('(?:on )?(yesterday|today)');
final _dayMonth = _word('(?:on )?$_dayPattern (?:of )?$_monthPattern');
final _monthDay = _word('(?:on )?$_monthPattern $_dayPattern');
// A weekday on its own is often part of a name, like "Sunday market".
final _onWeekday = _word('(?:on|last) $_weekdayPattern');
final _endsInWeekday = RegExp(' $_weekdayPattern\$', caseSensitive: false);

/// [text] without the day it names, and that day, which is never after [now].
(String, DateTime?) _takeDay(String text, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  String without(Match m) => text.replaceRange(m.start, m.end, ' ');

  if (_relativeDay.firstMatch(text) case final m?) {
    final back = m[1]!.toLowerCase() == 'today' ? 0 : 1;
    return (without(m), DateTime(now.year, now.month, now.day - back));
  }
  for (final (pattern, dayAt, monthAt) in [
    (_dayMonth, 1, 2),
    (_monthDay, 2, 1),
  ]) {
    final m = pattern.firstMatch(text);
    if (m == null) continue;
    final month =
        _months.indexOf(m[monthAt]!.substring(0, 3).toLowerCase()) + 1;
    final day = int.parse(m[dayAt]!);
    var date = DateTime(now.year, month, day);
    if (date.isAfter(today)) date = DateTime(now.year - 1, month, day);
    if (date.month == month) return (without(m), date);
  }
  for (final pattern in [_onWeekday, _endsInWeekday]) {
    final m = pattern.firstMatch(text);
    if (m == null) continue;
    final weekday = _weekdays.indexOf(m[1]!.substring(0, 3).toLowerCase()) + 1;
    // "last Friday" said on a Friday is a week ago.
    final back = (now.weekday - weekday) % 7;
    final last = m[0]!.toLowerCase().startsWith('last') && back == 0;
    return (
      without(m),
      DateTime(now.year, now.month, now.day - (last ? 7 : back)),
    );
  }
  return (text, null);
}

const _number = r'(?:\d[\d,]*(?:\.\d+)?|\.\d+)k?';

/// A number or a sum, with or without a rupee sign.
final _amount = RegExp(
  '(?<![\\p{L}\\p{N}_.:])'
  '((?:₹|rs\\.?|inr)\\s*)?'
  '(\\(*$_number\\)*(?:\\s*[-+*/×÷x]\\s*\\(*$_number\\)*)*)'
  '(\\s*(?:₹|/-|rs|rupees|inr))?'
  '(?![\\p{L}\\p{N}:%]|\\.\\d)',
  caseSensitive: false,
  unicode: true,
);

/// Stands for the amount once it is read, so what is around it still tells
/// "paid 300 to Rahul" from "paid Rahul's 300".
const _mark = '\u0001';

/// [text] with its amount replaced by [_mark], and the amount in paise. Null
/// without one.
(String, int)? _takeAmount(String text) {
  final found = [
    for (final m in _amount.allMatches(text))
      if (_paise(m[2]!) case final paise? when paise > 0)
        (match: m, paise: paise, rupees: m[1] != null || m[3] != null),
  ];
  if (found.isEmpty) return null;
  // "iPhone 15 1200" ends with the price and "1200 iPhone 15" starts with
  // it. A small count in front is a quantity: "2 coffees 300".
  final marked = found.where((f) => f.rupees).firstOrNull;
  final first = found.first;
  final starts = text.substring(0, first.match.start).trim().isEmpty;
  final pick =
      marked ??
      (starts && (first.paise >= 1000 || found.last.paise < 1000)
          ? first
          : found.last);
  return (
    text.replaceRange(pick.match.start, pick.match.end, ' $_mark '),
    pick.paise,
  );
}

/// Works out "235", "1000-300", "3x45" or "5k".
int? _paise(String text) => evaluateHundredths(
  text
      .replaceAll(RegExp('x', caseSensitive: false), '×')
      .replaceAllMapped(
        RegExp(r'(\d[\d,]*(?:\.\d+)?|\.\d+)k', caseSensitive: false),
        (m) => '(${m[1]}*1000)',
      ),
);

/// One word of a line, or a friend's whole name.
class _Token {
  _Token(this.text, {this.friendId});
  final String text;
  final String? friendId;

  /// Lower case without punctuation around it, for comparing.
  late final String key = _key(text);

  bool get isAmount => text == _mark;
  bool get isFriend => friendId != null;
}

String _key(String text) => text.toLowerCase().replaceAll(
  RegExp(r'^[^\p{L}\p{N}&\u0001]+|[^\p{L}\p{N}&\u0001]+$', unicode: true),
  '',
);

String _capital(String text) => text.isEmpty
    ? text
    : text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());

const _gave = {
  'paid', 'gave', 'sent', 'returned', 'repaid', 'transferred', //
};
const _got = {'got', 'received'};

/// Words that only join a name to the people or the amount around it.
const _joins = {
  'with', 'and', '&', 'paid', 'by', 'for', 'to', 'from', 'between', 'split', //
};

/// Words that mean nothing at either end of a name.
const _edges = {
  'with', 'and', '&', 'paid', 'by', 'for', 'on', 'in', 'at', 'to', 'of', //
  'i', 'spent', 'bought', 'got', 'me', 'split', 'between', 'was', 'is', '-',
};

/// Money that comes in by itself, without anyone to say it's from.
const _earnings = {'salary', 'stipend', 'scholarship', 'pocket money'};

/// Not somebody's name, where one could be.
const _nobody = {
  'i', 'we', 'me', 'my', 'just', 'already', 'have', 'has', 'and', '&', //
  'friends', 'friend', 'family', 'everyone', 'the', 'a', 'an', 'extra',
  'some', 'of', 'half', 'bill', 'who', 'team', 'gang', 'group', 'guys',
  'colleagues', 'roommates', 'flatmates', 'classmates', 'office', 'others',
  'people', 'them', 'him', 'her', 'us', 'someone',
};

class _Line {
  _Line(String text)
    : tokens = [
        for (final word in text.replaceAll(',', ' , ').split(RegExp(r'\s+')))
          if (word.isNotEmpty) _Token(word),
      ];
  List<_Token> tokens;

  /// Replaces each friend's name with a token for them, by full name or by
  /// a first name only one friend has.
  void findFriends(List<Friend> friends) {
    List<String> keys(String name) => [
      for (final w in name.split(RegExp(r'\s+')))
        if (_key(w).isNotEmpty) _key(w),
    ];
    final names = <(List<String>, Friend)>[
      for (final f in friends) (keys(f.name), f),
    ];
    final firsts = <String, List<Friend>>{};
    for (final (words, f) in names) {
      if (words.length > 1) (firsts[words.first] ??= []).add(f);
    }
    final all = [
      ...names.where((n) => n.$1.isNotEmpty),
      for (final MapEntry(:key, :value) in firsts.entries)
        if (value.length == 1 &&
            !names.any((n) => n.$1.length == 1 && n.$1.first == key))
          ([key], value.single),
    ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
    for (final (words, friend) in all) {
      for (var at = _find(words); at >= 0; at = _find(words)) {
        tokens = [
          ...tokens.take(at),
          _Token(friend.name, friendId: friend.id),
          ...tokens.skip(at + words.length),
        ];
      }
    }
  }

  /// Where [words] stand next to each other, or -1.
  int _find(List<String> words) {
    for (var i = 0; i + words.length <= tokens.length; i++) {
      var same = true;
      for (var j = 0; same && j < words.length; j++) {
        same = !tokens[i + j].isFriend && tokens[i + j].key == words[j];
      }
      if (same) return i;
    }
    return -1;
  }

  _Token? _at(int i) => i >= 0 && i < tokens.length ? tokens[i] : null;

  /// The token [by] places from [i], passing over the amount.
  _Token? _beside(int i, int by) {
    var at = i + by;
    if (_at(at)?.isAmount ?? false) at += by;
    return _at(at);
  }

  /// Money between you and one friend, or null when it reads otherwise.
  Typed? payment(int amount, DateTime? day) {
    final i = tokens.indexWhere((t) => t.isFriend);
    if (i < 0 || tokens.where((t) => t.isFriend).length > 1) return null;
    TypedPayment paid(Direction direction) => TypedPayment(
      friendId: tokens[i].friendId!,
      direction: direction,
      amount: amount,
      day: day,
    );
    final words = [for (final t in tokens) t.key];
    final before = words.take(i).where((w) => w != _mark).toList();
    final after = words.skip(i + 1).where((w) => w != _mark).toList();

    // "Priya paid me 200", "Priya returned 200".
    if (after.isNotEmpty && _gave.contains(after.first)) {
      if (after.contains('me') ||
          (after.first == 'returned' || after.first == 'repaid')) {
        return paid(Direction.received);
      }
      return null;
    }
    bool only(List<String> words, Set<String> allowed) =>
        words.every(allowed.contains);
    // "got 200 from Priya", "200 from Priya".
    if (before.isNotEmpty &&
        before.last == 'from' &&
        only(before, const {
          'i', 'got', 'received', 'back', 'from', 'money', 'cash', //
        })) {
      return paid(Direction.received);
    }
    // "sent 380 to Rahul", "paid Rahul back 380", "380 to Rahul".
    if (only(before, {'i', 'to', 'back', 'just', ..._gave}) &&
        (before.isNotEmpty) &&
        (before.any(_gave.contains) || before.last == 'to')) {
      final verb = before.firstWhere(_gave.contains, orElse: () => 'sent');
      // "paid 300 Rahul lunch" is an expense; "paid Rahul 300" isn't.
      final direct = before.last == 'to' || !(_at(i - 1)?.isAmount ?? false);
      if (verb != 'paid' || direct) return paid(Direction.sent);
    }
    return null;
  }

  /// Money in that nobody owes back, or null when it reads otherwise.
  Typed? income(int amount, DateTime? day) {
    if (tokens.any((t) => t.isFriend)) return null;
    final words = [
      for (final t in tokens)
        if (!t.isAmount) t,
    ];
    final keys = [for (final t in words) t.key];
    if (_earnings.contains(keys.join(' '))) {
      return TypedIncome(
        from: _capital(keys.join(' ')),
        amount: amount,
        day: day,
      );
    }
    final from = keys.indexOf('from');
    const lead = {'i', 'got', 'received', 'money', 'cash', 'gift', 'pocket'};
    if (from >= 0 && !keys.take(from).every(lead.contains)) return null;
    if (from < 0 && (keys.isEmpty || !_got.contains(keys.first))) return null;
    // "got milk 60" bought milk; "received 60" didn't.
    if (from < 0 && keys.first == 'got' && keys.length > 1) return null;
    final rest = words.skip(from < 0 ? 1 : from + 1).toList();
    final forAt = rest.indexWhere((t) => t.key == 'for');
    String join(Iterable<_Token> t) =>
        _capital(t.map((t) => t.text).join(' ').trim());
    final who = join(forAt < 0 ? rest : rest.take(forAt));
    final why = forAt < 0
        ? (keys.contains('gift')
              ? 'Gift'
              : keys.contains('pocket')
              ? 'Pocket money'
              : '')
        : join(rest.skip(forAt + 1));
    if (from >= 0 && who.isEmpty) return null;
    return TypedIncome(
      from: who.isEmpty ? 'Someone' : who,
      amount: amount,
      note: why.isEmpty ? null : why,
      day: day,
    );
  }

  Typed expense(int amount, DateTime? day, Iterable<Bill> bills) {
    final strangers = _strangers();
    String payer = me;
    for (final (i, t) in tokens.indexed) {
      if (!t.isFriend) continue;
      if (_beside(i, 1)?.key == 'paid' ||
          (_at(i - 1)?.key == 'by' && _beside(i - 1, -1)?.key == 'paid')) {
        payer = t.friendId!;
      }
    }
    final people = {for (final t in tokens) ?t.friendId}.toList();

    final billId = _takeBill(bills);
    final name = _name();
    return TypedExpense(
      name: name.isEmpty ? 'Expense' : name,
      amount: amount,
      people: people,
      payerId: payer,
      billId: billId,
      day: day,
      strangers: strangers,
    );
  }

  /// What is left once the people, the amount and the words joining them
  /// are taken away.
  String _name() {
    final kept = <_Token>[];
    for (final (i, t) in tokens.indexed) {
      if (t.isFriend || t.isAmount || t.key.isEmpty) continue;
      final joins =
          _joins.contains(t.key) &&
          ((_beside(i, 1)?.isFriend ?? false) ||
              (_beside(i, -1)?.isFriend ?? false));
      if (!joins) kept.add(t);
    }
    while (kept.isNotEmpty && _edges.contains(kept.first.key)) {
      kept.removeAt(0);
    }
    while (kept.isNotEmpty && _edges.contains(kept.last.key)) {
      kept.removeLast();
    }
    return _capital(kept.map((t) => t.text).join(' '));
  }

  /// Takes out a group's name: "1200 bus in Goa trip". One word needs "in"
  /// or "for" before it, as it could be the expense's own name. Leaves it
  /// when nothing else would name the expense.
  String? _takeBill(Iterable<Bill> bills) {
    final byLength = bills.where((b) => b.id != generalBill).toList()
      ..sort((a, b) => b.name.length.compareTo(a.name.length));
    for (final bill in byLength) {
      final words = [
        for (final w in bill.name.split(RegExp(r'\s+')))
          if (_key(w).isNotEmpty) _key(w),
      ];
      if (words.isEmpty) continue;
      final at = _find(words);
      if (at < 0) continue;
      final joined = const {'in', 'for', 'on', 'to'}.contains(_at(at - 1)?.key);
      if (!joined && words.length < 2) continue;
      final all = tokens;
      tokens = [
        ...tokens.take(joined ? at - 1 : at),
        ...tokens.skip(at + words.length),
      ];
      if (_name().isNotEmpty) return bill.id;
      tokens = all;
    }
    return null;
  }

  /// Names after "with", or before "paid", that no friend has. Things aren't
  /// people: "coffee with cake" is about cake.
  List<String> _strangers() {
    final found = <String>[];
    void add(_Token? t) {
      if (t == null || t.isFriend || t.isAmount) return;
      if (!RegExp(r'^\p{L}{2,}$', unicode: true).hasMatch(t.key)) return;
      if (_nobody.contains(t.key) || _joins.contains(t.key)) return;
      if (isThing(t.key)) return;
      final name = _capital(_strip(t.text));
      if (!found.contains(name)) found.add(name);
    }

    for (final (i, t) in tokens.indexed) {
      if (t.key == 'paid') {
        final by = _beside(i, 1)?.key == 'by';
        // "Kabir paid 300 auto" and "Kabir paid me 300" name who paid;
        // "Fees paid 5000" says what for.
        final says = tokens
            .skip(i + 1)
            .any(
              (t) => t.key == 'me' || !_edges.contains(t.key) && !t.isAmount,
            );
        if (!by && !says) continue;
        add(
          by
              ? _beside(tokens.indexWhere((t) => t.key == 'by', i), 1)
              : _at(i - 1),
        );
      }
      if (t.key != 'with') continue;
      // "with Arjun, Kavya and Rahul", one word each.
      var name = true;
      for (final next in tokens.skip(i + 1)) {
        if (next.isAmount) continue;
        final joins = next.text == ',' || next.key == 'and' || next.key == '&';
        if (name == joins) break;
        if (name) add(next);
        name = !name;
      }
    }
    return found;
  }

  static String _strip(String text) =>
      text.replaceAll(RegExp(r'^[^\p{L}]+|[^\p{L}]+$', unicode: true), '');
}
