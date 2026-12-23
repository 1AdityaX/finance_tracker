import 'ledger.dart';

/// Things that belong together in a month's list: one record, or several
/// expenses that were one outing or are kept in one group.
class Moment {
  const Moment({
    required this.date,
    required this.records,
    this.billId,
    this.people = const [],
  });

  /// The newest record's date, which decides where it is listed.
  final DateTime date;

  /// Expenses, payments and money in, newest first.
  final List<Object> records;

  /// The group the expenses are kept in, when they are listed as one.
  final String? billId;

  /// Everyone else in it, by friend id.
  final List<String> people;

  /// Whether it stands for several expenses rather than being one record.
  bool get folded => records.length > 1;

  Iterable<Expense> get expenses => records.whereType<Expense>();

  /// Your share of it, in paise.
  int get share => expenses.fold(0, (sum, e) => sum + (e.shares[me] ?? 0));

  /// "morning", "afternoon" or "evening" when all of it was then. Records
  /// from files often have no time of day, so midnight says nothing.
  String? get partOfDay {
    String? part;
    for (final e in expenses) {
      final d = e.date;
      if (d.hour == 0 && d.minute == 0) return null;
      final now = d.hour >= 17 || d.hour < 4
          ? 'evening'
          : d.hour >= 12
          ? 'afternoon'
          : 'morning';
      if (part != null && part != now) return null;
      part = now;
    }
    return part;
  }
}

/// Everyone but you in [e], including whoever paid.
List<String> othersIn(Expense e) =>
    {...e.parts.keys, e.payerId}.where((id) => id != me).toList();

/// The same for the same people, in whatever order they were added.
String _together(Expense e) => (othersIn(e)..sort()).join('/');

/// Everything recorded in [month], newest first, with what belongs together
/// folded into one: a group's expenses, and expenses shared with the same
/// people on the same day.
List<Moment> momentsIn(Ledger ledger, DateTime month) {
  bool counts(DateTime d) => d.year == month.year && d.month == month.month;
  final folds = <String, List<Expense>>{};
  for (final e in ledger.expenses) {
    if (!counts(e.date)) continue;
    final people = othersIn(e);
    final key = e.billId != generalBill && ledger.bill(e.billId) != null
        ? 'bill/${e.billId}'
        : people.isEmpty
        ? 'one/${e.id}'
        : 'day/${e.date.day}/${_together(e)}';
    (folds[key] ??= []).add(e);
  }
  return [
    for (final MapEntry(:key, value: list) in folds.entries)
      Moment(
        date: _newestFirst(list).first.date,
        records: list,
        billId: key.startsWith('bill/') ? list.first.billId : null,
        people: {for (final e in list) ...othersIn(e)}.toList(),
      ),
    for (final p in ledger.payments)
      if (counts(p.date))
        Moment(date: p.date, records: [p], people: [p.friendId]),
    for (final i in ledger.incomes)
      if (counts(i.date)) Moment(date: i.date, records: [i]),
  ]..sort((a, b) => b.date.compareTo(a.date));
}

List<Expense> _newestFirst(List<Expense> list) =>
    list..sort((a, b) => b.date.compareTo(a.date));

/// Expenses that look like one trip, oldest first, and who was on it.
typedef TripGuess = ({List<Expense> expenses, List<String> people});

/// The latest run of days, over by [now], that looks like a trip: several
/// things a day with the same people, for two days to two weeks, when you
/// don't usually share that much with them. People you live with are
/// therefore not a trip. Null when nothing does.
///
/// Expenses already in a group, or marked [Expense.loose], don't count.
TripGuess? guessTrip(Ledger ledger, DateTime now) {
  final today = _day(now);
  final open = [
    for (final e in ledger.expenses)
      if (e.billId == generalBill && !e.loose && _day(e.date).isBefore(today))
        e,
  ]..sort((a, b) => a.date.compareTo(b.date));
  final bySet = <String, List<Expense>>{};
  for (final e in open) {
    final people = _together(e);
    if (people.isNotEmpty) (bySet[people] ??= []).add(e);
  }
  TripGuess? best;
  for (final list in bySet.values) {
    for (final run in _runs(list)) {
      final (first, last) = (_day(run.first.date), _day(run.last.date));
      final days = _daysBetween(first, last) + 1;
      if (days < 2 || days > 14) continue;
      if (_daysBetween(last, today) > 30) continue;
      if (run.length < 4 || run.length < days * 1.5) continue;
      final before = list.where((e) {
        final gap = _daysBetween(_day(e.date), first);
        return gap > 0 && gap <= 30;
      }).length;
      if (before * 2 > run.length) continue;
      if (best != null && !last.isAfter(_day(best.expenses.last.date))) {
        continue;
      }
      final people = othersIn(run.first);
      best = (
        // What only some of them shared in those days belongs too.
        expenses: [
          for (final e in open)
            if (!_day(e.date).isBefore(first) &&
                !_day(e.date).isAfter(last) &&
                othersIn(e).isNotEmpty &&
                othersIn(e).every(people.contains))
              e,
        ],
        people: people,
      );
    }
  }
  return best;
}

/// [list], oldest first, cut wherever a whole day goes by without any.
Iterable<List<Expense>> _runs(List<Expense> list) sync* {
  var run = <Expense>[];
  for (final e in list) {
    if (run.isNotEmpty && _daysBetween(_day(run.last.date), _day(e.date)) > 1) {
      yield run;
      run = [];
    }
    run.add(e);
  }
  if (run.isNotEmpty) yield run;
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int _daysBetween(DateTime a, DateTime b) => b.difference(a).inDays;

/// What you often buy, likeliest at this time of day first: your latest
/// expense of each kind you paid for on two days or more in two months.
List<Expense> usuals(Ledger ledger, DateTime now, {int limit = 3}) {
  final since = now.subtract(const Duration(days: 60));
  final kinds = <String, List<Expense>>{};
  for (final e in ledger.expenses) {
    if (e.payerId != me || e.date.isBefore(since) || e.date.isAfter(now)) {
      continue;
    }
    final key = '${e.name.toLowerCase()}|${_together(e)}';
    (kinds[key] ??= []).add(e);
  }
  int score(List<Expense> list) =>
      list.length + 2 * list.where((e) => _near(e.date, now)).length;
  final often =
      [
        for (final list in kinds.values)
          if ({for (final e in list) _day(e.date)}.length > 1)
            _newestFirst(list),
      ]..sort((a, b) {
        final byScore = score(b).compareTo(score(a));
        return byScore != 0 ? byScore : b.first.date.compareTo(a.first.date);
      });
  return [for (final list in often.take(limit)) list.first];
}

/// Within two hours of each other on the clock.
bool _near(DateTime a, DateTime b) {
  final gap = (a.hour - b.hour).abs();
  return gap <= 2 || gap >= 22;
}
