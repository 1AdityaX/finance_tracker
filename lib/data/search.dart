import 'ledger.dart';
import 'spending.dart';

/// Expenses, payments and money in that mention every word of [query],
/// newest first: by name, item, category, group, person, note or month.
List<Object> findRecords(Ledger ledger, String query) {
  final words = [
    for (final w in query.toLowerCase().split(RegExp(r'\s+')))
      if (w.isNotEmpty) w,
  ];
  if (words.isEmpty) return const [];
  bool matches(Iterable<String?> about, DateTime date) {
    final text = [
      ...about.nonNulls,
      monthName(date),
      '${date.year}',
    ].join('\n').toLowerCase();
    return words.every(text.contains);
  }

  String? group(String id) => id == generalBill ? null : ledger.bill(id)?.name;
  final found = <(DateTime, Object)>[
    for (final e in ledger.expenses)
      if (matches([
        e.name,
        ledger.category(e.categoryId)?.name,
        group(e.billId),
        for (final id in {...e.parts.keys, e.payerId})
          if (id != me) ledger.nameOf(id),
        for (final i in e.items) i.name,
      ], e.date))
        (e.date, e),
    for (final p in ledger.payments)
      if (matches([
        'payment',
        ledger.nameOf(p.friendId),
        group(p.billId),
      ], p.date))
        (p.date, p),
    for (final i in ledger.incomes)
      if (matches(['money in', i.from, i.note], i.date)) (i.date, i),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, record) in found) record];
}
