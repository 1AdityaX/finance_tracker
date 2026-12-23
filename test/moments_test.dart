import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/moments.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final now = DateTime(2026, 12, 23, 14);
var _n = 0;

Expense on(
  int day,
  int hour,
  String name, {
  List<String> people = const ['rahul', 'priya'],
  String billId = generalBill,
  String payer = me,
  int month = 12,
}) => expense(
  id: 'm${_n++}',
  name: name,
  billId: billId,
  payerId: payer,
  parts: {me: 1, for (final p in people) p: 1},
  date: DateTime(2026, month, day, hour, 30),
);

List<String> namesOf(Moment m) => [for (final e in m.expenses) e.name];

void main() {
  group('momentsIn', () {
    test('folds a day out with the same people, whoever paid', () {
      final moments = momentsIn(
        ledgerWith(
          expenses: [
            on(5, 18, 'Movie'),
            on(5, 21, 'Dinner', payer: 'rahul'),
            on(5, 9, 'Bus', people: []),
            on(5, 10, 'Tea', people: ['rahul']),
          ],
        ),
        now,
      );
      expect(moments.map(namesOf), [
        ['Dinner', 'Movie'],
        ['Tea'],
        ['Bus'],
      ]);
      expect(moments.first.folded, isTrue);
      expect(moments.first.people, unorderedEquals(['rahul', 'priya']));
      expect(moments.first.partOfDay, 'evening');
      expect(moments.first.share, 80000);
    });

    test('keeps your own expenses apart, and days apart', () {
      final moments = momentsIn(
        ledgerWith(
          expenses: [
            on(5, 9, 'Bus', people: []),
            on(5, 10, 'Lunch', people: []),
            on(6, 10, 'Tea', people: ['rahul']),
            on(7, 10, 'Tea', people: ['rahul']),
          ],
        ),
        now,
      );
      expect(moments, hasLength(4));
    });

    test('lists a group once, at its latest day', () {
      final moments = momentsIn(
        ledgerWith(
          expenses: [
            on(12, 9, 'Bus', billId: 'goa'),
            on(14, 9, 'Hostel', billId: 'goa', people: ['priya']),
            on(13, 9, 'Lunch', people: []),
            on(30, 9, 'Earlier', billId: 'goa', month: 11),
          ],
        ),
        now,
      );
      expect(moments.map(namesOf), [
        ['Hostel', 'Bus'],
        ['Lunch'],
      ]);
      expect(moments.first.billId, 'goa');
    });

    test('includes payments and money in', () {
      final ledger = ledgerWith()
          .put(
            payment: Payment(
              id: 'p',
              friendId: 'rahul',
              direction: Direction.received,
              amount: 100,
              billId: generalBill,
              date: now,
            ),
          )
          .put(
            income: Income(
              id: 'i',
              from: 'Mom',
              amount: 100,
              date: now.subtract(const Duration(days: 1)),
            ),
          );
      final moments = momentsIn(ledger, now);
      expect(moments.first.records.single, isA<Payment>());
      expect(moments.last.records.single, isA<Income>());
    });

    test('a time of day needs times, and one part of the day', () {
      Moment at(List<DateTime> dates) => Moment(
        date: dates.first,
        records: [for (final d in dates) expense(id: '$d', date: d)],
      );
      final midnight = DateTime(2026, 12, 5);
      expect(at([midnight, midnight]).partOfDay, isNull);
      expect(
        at([DateTime(2026, 12, 5, 9), DateTime(2026, 12, 5, 20)]).partOfDay,
        isNull,
      );
      expect(at([DateTime(2026, 12, 5, 13)]).partOfDay, 'afternoon');
    });
  });

  group('guessTrip', () {
    List<Expense> trip() => [
      on(12, 7, 'Bus'),
      on(12, 12, 'Hostel'),
      on(12, 17, 'Café', people: ['priya']),
      on(13, 10, 'Scooter', payer: 'priya'),
      on(13, 20, 'Dinner'),
    ];

    test('finds days away with the same people, and what some shared', () {
      final guess = guessTrip(ledgerWith(expenses: trip()), now)!;
      expect(guess.expenses.map((e) => e.name), [
        'Bus', 'Hostel', 'Café', 'Scooter', 'Dinner', //
      ]);
      expect(guess.people, ['priya', 'rahul']);
    });

    test('waits until it is over', () {
      final ledger = ledgerWith(expenses: trip());
      expect(guessTrip(ledger, DateTime(2026, 12, 13, 22)), isNull);
      expect(guessTrip(ledger, DateTime(2026, 12, 14, 9)), isNotNull);
    });

    test('forgets old ones', () {
      expect(
        guessTrip(ledgerWith(expenses: trip()), DateTime(2027, 2, 1)),
        isNull,
      );
    });

    test('people you share with all the time are not a trip', () {
      final flat = [
        for (var day = 1; day <= 11; day++) on(day, 13, 'Lunch'),
        ...trip(),
      ];
      expect(guessTrip(ledgerWith(expenses: flat), now), isNull);
    });

    test('one evening out is not a trip', () {
      final evening = [
        for (final n in ['Movie', 'Popcorn', 'Dinner', 'Cab', 'Tea'])
          on(12, 19, n),
      ];
      expect(guessTrip(ledgerWith(expenses: evening), now), isNull);
    });

    test('leaves out what is grouped or was said not to be one', () {
      final loose = [for (final e in trip()) e.copyWith(loose: true)];
      expect(guessTrip(ledgerWith(expenses: loose), now), isNull);
      final grouped = [for (final e in trip()) e.copyWith(billId: 'goa')];
      expect(guessTrip(ledgerWith(expenses: grouped), now), isNull);
    });
  });

  group('usuals', () {
    test('are what you buy often, best for the time of day first', () {
      final ledger = ledgerWith(
        expenses: [
          for (var day = 1; day <= 5; day++) on(day, 9, 'Auto', people: []),
          for (var day = 1; day <= 3; day++) on(day, 13, 'Lunch', people: []),
          on(4, 13, 'Shoes', people: []),
        ],
      );
      expect(usuals(ledger, now).map((e) => e.name), ['Lunch', 'Auto']);
      expect(usuals(ledger, DateTime(2026, 12, 23, 9)).map((e) => e.name), [
        'Auto',
        'Lunch',
      ]);
      expect(usuals(ledger, now).first.date.day, 3);
    });

    test('need two different days, and forget after two months', () {
      final ledger = ledgerWith(
        expenses: [
          on(5, 13, 'Tea', people: []),
          on(5, 14, 'Tea', people: []),
        ],
      );
      expect(usuals(ledger, now), isEmpty);
      final old = ledgerWith(
        expenses: [on(1, 13, 'Tea', month: 9), on(2, 13, 'Tea', month: 9)],
      );
      expect(usuals(old, now), isEmpty);
    });
  });
}
