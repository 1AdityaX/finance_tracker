import 'dart:math' as math;

import 'ledger.dart';
import 'spending.dart';

/// One line of a month's plan: a category's limit and what it has used, in
/// paise. The id '' is everything else.
typedef PlanRow = ({String id, int limit, int used});

/// A calendar month as money per day: what each past day took, and what the
/// plan leaves for each day still to come.
///
/// What is left is shared evenly between the days left, today included. So
/// spending more today never fails anything; it lowers the days after a
/// little. Money set aside for a day is taken out first and given to that day.
class MonthMoney {
  MonthMoney(this.ledger, DateTime month, {required DateTime today})
    : month = DateTime(month.year, month.month),
      days = DateTime(month.year, month.month + 1, 0).day,
      today = today.year == month.year && today.month == month.month
          ? today.day
          : null;

  final Ledger ledger;
  final DateTime month;

  /// How many days the month has.
  final int days;

  /// Today's day of the month, or null for another month.
  final int? today;

  late final Spending spending = Spending(ledger, month);

  /// Your spending on each day; the first day is at 1.
  late final List<int> spent = () {
    final list = List.filled(days + 1, 0);
    for (final i in spending.items) {
      list[i.expense.date.day] += i.share;
    }
    return list;
  }();

  int get total => spending.total;

  late final Map<String, int>? limits = ledger.limitsFor(month);

  /// The whole month's plan, or null without one.
  late final int? budget = limits?.values.fold<int>(0, (a, b) => a + b);

  /// Days left in the month, today included. Zero in another month.
  int get daysLeft => today == null ? 0 : days - today! + 1;

  /// Money set aside for today and the days after it, by day.
  late final Map<int, int> asides = {
    if (today case final today?)
      for (final a in ledger.asides)
        if (a.date.year == month.year &&
            a.date.month == month.month &&
            a.date.day >= today)
          a.date.day: a.amount,
  };

  /// What was left to share between the days when today began.
  int get _start =>
      budget! -
      (total - spent[today!]) -
      asides.values.fold(0, (a, b) => a + b);

  /// What today still has, in whole rupees; negative once it has gone over.
  late final int left = () {
    final share = math.max(0, _start ~/ daysLeft);
    return _whole(share + (asides[today] ?? 0) - spent[today!]);
  }();

  /// What each day after today has, in whole rupees, before anything set
  /// aside for it. Null on the last day.
  late final int? perDay = daysLeft == 1
      ? null
      : math.max(
          0,
          _whole(
            (_start +
                    (asides[today] ?? 0) -
                    spent[today!] -
                    math.max(0, left)) ~/
                (daysLeft - 1),
          ),
        );

  /// How far the month has gone past its plan; zero while it hasn't.
  int get over => budget == null ? 0 : math.max(0, total - budget!);

  /// What [day] can still take: today's rest, or a coming day's share.
  int ahead(int day) => switch (today) {
    final today? when budget != null && day == today => math.max(0, left),
    final today? when budget != null && day > today =>
      (perDay ?? 0) + (asides[day] ?? 0),
    _ => 0,
  };

  /// Rounds down to whole rupees, so the days never add up to more than
  /// there is.
  static int _whole(int paise) => (paise / 100).floor() * 100;

  /// The plan's categories, biggest limit first and everything else last.
  /// Empty without a plan.
  late final List<PlanRow> plan = () {
    final limits = this.limits;
    if (limits == null) return const <PlanRow>[];
    final used = {for (final id in limits.keys) id: 0};
    for (final row in spending.byCategory) {
      final id = limits.containsKey(row.id) ? row.id : '';
      used[id] = used[id]! + row.amount;
    }
    return [
      for (final MapEntry(key: id, value: limit) in limits.entries)
        (id: id, limit: limit, used: used[id]!),
    ]..sort((a, b) {
      if (a.id.isEmpty != b.id.isEmpty) return a.id.isEmpty ? 1 : -1;
      final bySize = b.limit.compareTo(a.limit);
      return bySize != 0 ? bySize : a.id.compareTo(b.id);
    });
  }();

  /// The category furthest over its limit, with another that can cover it,
  /// and how much to move, in whole rupees. Null when nothing is over, or
  /// nothing has enough to spare.
  late final ({String over, String from, int amount, int spare})? cover = () {
    int room(PlanRow r) => r.limit - r.used;
    final rows = plan.toList()..sort((a, b) => room(a).compareTo(room(b)));
    if (rows.length < 2 || room(rows.first) >= 0) return null;
    final amount = -_whole(room(rows.first));
    final spare = room(rows.last);
    if (spare < amount) return null;
    return (
      over: rows.first.id,
      from: rows.last.id,
      amount: amount,
      spare: spare,
    );
  }();
}

/// A plan to start from, worked out from what you usually spend.
class PlanIdea {
  const PlanIdea({required this.usual, required this.months});

  /// What you spend in a month in each category, in paise. The id '' is
  /// everything else, and is always there.
  final Map<String, int> usual;

  /// How many whole months it is worked out from. Zero when it is guessed
  /// from this month so far, or from nothing.
  final int months;

  /// [usual] rounded up to an easy amount to start from.
  Map<String, int> get limits =>
      usual.map((id, amount) => MapEntry(id, roundUp(amount)));

  /// Up to the next ₹100, or ₹500 above ₹10,000.
  static int roundUp(int paise) {
    final step = paise > 1000000 ? 50000 : 10000;
    return (paise / step).ceil() * step;
  }
}

/// Averages the three months before [now]'s, or as many as there are.
/// With none, it stretches this month so far over the whole month.
PlanIdea planIdea(Ledger ledger, DateTime now) {
  final first = ledger.expenses
      .map((e) => DateTime(e.date.year, e.date.month))
      .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
  final totals = <String, int>{'': 0};
  void add(DateTime month) {
    for (final row in Spending(ledger, month).byCategory) {
      totals[row.id] = (totals[row.id] ?? 0) + row.amount;
    }
  }

  var months = 0;
  for (var back = 1; back <= 3; back++) {
    final month = DateTime(now.year, now.month - back);
    if (first == null || month.isBefore(first)) break;
    add(month);
    months++;
  }
  if (months > 0) {
    return PlanIdea(
      usual: totals.map((id, sum) => MapEntry(id, sum ~/ months)),
      months: months,
    );
  }
  add(now);
  final days = DateTime(now.year, now.month + 1, 0).day;
  return PlanIdea(
    usual: totals.map((id, sum) => MapEntry(id, sum * days ~/ now.day)),
    months: 0,
  );
}
