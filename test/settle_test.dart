import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/settle.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  final now = DateTime(2026, 12, 23);

  test('nothing to settle when even', () {
    expect(settleUp(ledgerWith(), 'rahul', now), isNull);
  });

  test('pays off what is open, in every group', () {
    final ledger = ledgerWith(
      expenses: [
        expense(amount: 60000),
        expense(id: 'e2', amount: 40000, billId: 'goa'),
      ],
      payments: [payment(amount: 10000)],
    );
    final p = settleUp(ledger, 'rahul', now)!;
    expect((p.direction, p.amount), (Direction.received, 40000));
    // The earlier payment had already gone to the oldest one.
    expect(p.settles, {'e1': 20000, 'e2': 20000});
    final after = ledger.put(payment: p);
    expect(after.balance('rahul'), 0);
    expect(after.openItems('rahul'), isEmpty);
    expect(after.balance('rahul', billId: 'goa'), 0);
  });

  test('pays what you owe the other way', () {
    final ledger = ledgerWith(expenses: [expense(payerId: 'rahul')]);
    final p = settleUp(ledger, 'rahul', now)!;
    expect((p.direction, p.amount), (Direction.sent, 60000));
    expect(ledger.put(payment: p).balance('rahul'), 0);
  });

  test('settles money lent without an expense', () {
    final ledger = ledgerWith(
      payments: [payment(direction: Direction.sent, amount: 5000)],
    );
    final p = settleUp(ledger, 'rahul', now)!;
    expect(p.settles, isEmpty);
    expect(ledger.put(payment: p).balance('rahul'), 0);
  });

  group('reminderFor', () {
    String remind(Ledger ledger) =>
        reminderFor('Rahul', ledger.openItems('rahul'));

    test('is short for one thing', () {
      expect(
        remind(ledgerWith(expenses: [expense()])),
        'Hi Rahul! Just a reminder about Dinner ₹600. No rush!',
      );
    });

    test('lists a few things, then sums up the rest', () {
      final text = remind(
        ledgerWith(
          expenses: [
            for (var i = 1; i <= 9; i++)
              expense(id: 'e$i', name: 'Tea $i', amount: i * 200),
          ],
        ),
      );
      expect(text, contains('Tea 6 ₹6 and 3 more ₹24'));
      expect(text, contains('That’s ₹45 in all'));
    });
  });
}
