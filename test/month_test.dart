import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/month.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final now = DateTime(2026, 12, 23, 14);

/// ₹[rupees] of your own on [day] of December.
Expense own(int day, int rupees, {String? category, int month = 12}) => expense(
  id: '$month-$day-$rupees-$category',
  amount: rupees * 100,
  parts: {me: 1},
  date: DateTime(2026, month, day, 12),
  categoryId: category,
);

/// Travel ₹2,000 and ₹1,000 for everything else.
Ledger planned(List<Expense> expenses) => ledgerWith(
  expenses: expenses,
).withLimit(now, 'travel', 200000).withLimit(now, '', 100000);

MonthMoney money(Ledger ledger, [DateTime? today]) =>
    MonthMoney(ledger, DateTime(2026, 12), today: today ?? now);

void main() {
  test('shares what is left between the days left', () {
    // ₹3,000 less ₹1,200 before today leaves ₹1,800 for 9 days.
    final m = money(planned([own(1, 1200)]));
    expect(m.budget, 300000);
    expect(m.daysLeft, 9);
    expect(m.left, 20000);
    expect(m.perDay, 20000);
    expect(m.spent[1], 120000);
    expect([m.ahead(22), m.ahead(23), m.ahead(24)], [0, 20000, 20000]);
  });

  test('spending today lowers today, not the days after', () {
    final m = money(planned([own(1, 1200), own(23, 150)]));
    expect(m.left, 5000);
    expect(m.perDay, 20000);
  });

  test('going over today spreads over the days after', () {
    // ₹400 against ₹200: the ₹1,400 left is ₹175 for each of 8 days.
    final m = money(planned([own(1, 1200), own(23, 400)]));
    expect(m.left, -20000);
    expect(m.perDay, 17500);
    expect(m.ahead(23), 0);
    expect(m.over, 0);
  });

  test('money set aside comes out of the other days', () {
    final m = money(
      planned([own(1, 1200)]).setAside(DateTime(2026, 12, 31), 90000),
    );
    expect(m.left, 10000);
    expect(m.perDay, 10000);
    expect(m.ahead(31), 100000);
  });

  test('money set aside for today is today’s to spend', () {
    final m = money(planned([own(1, 1200), own(23, 950)]).setAside(now, 90000));
    // ₹900 left for 9 days, plus the ₹900 kept for today.
    expect(m.left, 5000);
    expect(m.perDay, 10000);
  });

  test('money set aside for days gone by is no longer kept back', () {
    final m = money(
      planned([own(1, 1200)]).setAside(DateTime(2026, 12, 20), 90000),
    );
    expect(m.left, 20000);
  });

  test('the days never add up to more than there is', () {
    final m = money(planned([own(1, 1234)]));
    expect(m.left % 100, 0);
    expect(m.left + m.perDay! * 8, lessThanOrEqualTo(300000 - 123400));
  });

  test('a month past its plan has nothing left, and says by how much', () {
    final m = money(planned([own(1, 3100)]));
    expect((m.left, m.perDay, m.over), (0, 0, 10000));
  });

  test('the last day has no days after it', () {
    final m = money(planned([own(1, 1200)]), DateTime(2026, 12, 31));
    expect((m.daysLeft, m.left, m.perDay), (1, 180000, null));
  });

  test('without a plan, or in another month, nothing lies ahead', () {
    final none = money(ledgerWith(expenses: [own(1, 1200)]));
    expect(none.budget, isNull);
    expect(none.ahead(25), 0);
    expect(none.plan, isEmpty);
    final past = money(planned([own(1, 1200)]), DateTime(2027, 1, 4));
    expect(past.today, isNull);
    expect(past.ahead(25), 0);
    expect(past.total, 120000);
  });

  test('plan rows count unplanned categories as everything else', () {
    final m = money(
      planned([own(1, 100, category: 'rent'), own(2, 50), own(3, 20)]),
    );
    expect(m.plan, [
      (id: 'travel', limit: 200000, used: 0),
      (id: '', limit: 100000, used: 17000),
    ]);
  });

  test('offers to cover a category that went over, in whole rupees', () {
    final over = money(
      planned([
        own(1, 1100),
        expense(
          id: 'odd',
          amount: 1050,
          parts: {me: 1},
          date: DateTime(2026, 12, 2),
        ),
      ]),
    );
    expect(over.cover, (
      over: '',
      from: 'travel',
      amount: 11100,
      spare: 200000,
    ));
    expect(money(planned([own(1, 900)])).cover, isNull);
    // Nothing has enough to spare.
    expect(money(planned([own(1, 3500)])).cover, isNull);
  });

  group('monthHeadline', () {
    String line(Ledger ledger, [DateTime? today]) {
      final h = monthHeadline(money(ledger, today));
      return '${h.first} ${h.second}';
    }

    test('says what today and the days after can take', () {
      expect(
        line(planned([own(1, 1200), own(23, 50)])),
        '₹150 left for today, then ₹200 a day',
      );
      expect(
        line(planned([own(1, 1200), own(23, 400)])),
        'Today’s money is spent, ₹175 a day from tomorrow',
      );
      expect(
        line(planned([own(1, 3100)])),
        'December’s plan is used up, by ₹100 so far',
      );
      expect(
        line(planned([own(1, 1200)]), DateTime(2026, 12, 31)),
        '₹1,800 left for today, and it’s the last day of December',
      );
      expect(
        line(planned([own(1, 1200)]).setAside(DateTime(2026, 12, 31), 180000)),
        'Nothing left for today, and the rest is set aside',
      );
    });

    test('sums a past month up against its plan', () {
      final later = DateTime(2027, 1, 3);
      expect(
        line(planned([own(1, 1200)]), later),
        '₹1,200 spent in December, ₹1,800 under your plan',
      );
    });

    test('compares with last month when there is no plan', () {
      expect(line(ledgerWith()), 'Nothing spent in December yet ');
      expect(
        line(
          ledgerWith(
            expenses: [
              own(1, 1200),
              own(2, 1000, month: 11),
              own(28, 900, month: 11),
            ],
          ),
        ),
        '₹1,200 spent in December ₹200 more than this time last month',
      );
    });
  });

  group('planIdea', () {
    test('averages up to three earlier months and rounds up', () {
      final idea = planIdea(
        ledgerWith(
          expenses: [
            own(3, 9000, month: 8),
            own(3, 300, month: 9, category: 'travel'),
            own(3, 305, month: 10, category: 'travel'),
            own(3, 100, month: 11),
            own(3, 7000),
          ],
        ),
        now,
      );
      expect(idea.months, 3);
      expect(idea.usual, {'travel': 20166, '': 3333});
      expect(idea.limits, {'travel': 30000, '': 10000});
    });

    test('counts only months since the first record', () {
      final idea = planIdea(
        ledgerWith(expenses: [own(3, 400, month: 11)]),
        now,
      );
      expect(idea.months, 1);
      expect(idea.usual[''], 40000);
    });

    test('stretches this month from its first record', () {
      // ₹2,100 over 21 days.
      final idea = planIdea(ledgerWith(expenses: [own(3, 2100)]), now);
      expect(idea.months, 0);
      expect(idea.usual[''], 310000);
    });

    test('says nothing until there is a week to go by', () {
      expect(planIdea(Ledger.empty, now).usual, {'': 0});
      expect(planIdea(ledgerWith(expenses: [own(18, 90)]), now).usual, {'': 0});
    });

    test('rounds to easy amounts', () {
      expect(PlanIdea.roundUp(0), 0);
      expect(PlanIdea.roundUp(10001), 20000);
      expect(PlanIdea.roundUp(1000100), 1050000);
    });
  });
}
