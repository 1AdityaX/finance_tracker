import 'dart:convert';

import 'package:finance_tracker/data/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('an expense split by item saves its items and shares', () {
    final snacks = expense(
      amount: 10000,
      split: SplitMode.items,
      parts: itemParts(const [
        Item(name: 'Omelette', amount: 8000, people: [me, 'rahul']),
        Item(name: 'Tea', amount: 2000, people: ['rahul']),
      ]),
    );
    expect(snacks.shares, {me: 4000, 'rahul': 6000});
    final withItems = Expense.fromJson({
      ...snacks.toJson(),
      'items': [
        {
          'name': 'Omelette',
          'amount': 8000,
          'people': [me, 'rahul'],
        },
      ],
    });
    expect(Expense.fromJson(withItems.toJson()).items.single.people, [
      me,
      'rahul',
    ]);
    expect(expense().toJson().containsKey('items'), isFalse);
  });

  group('shares', () {
    test('equal, quantity, percent and exact all add up to the amount', () {
      expect(expense(parts: {me: 1, 'rahul': 1, 'priya': 1}).shares, {
        me: 40000,
        'rahul': 40000,
        'priya': 40000,
      });
      expect(
        expense(
          quantity: 4,
          split: SplitMode.quantity,
          parts: {me: 1, 'rahul': 3},
        ).shares,
        {me: 30000, 'rahul': 90000},
      );
      expect(
        expense(
          amount: 10000,
          split: SplitMode.percent,
          parts: {me: 3333, 'rahul': 6667},
        ).shares,
        {me: 3333, 'rahul': 6667},
      );
      expect(
        expense(split: SplitMode.exact, parts: {me: 0, 'rahul': 120000}).shares,
        {me: 0, 'rahul': 120000},
      );
    });
  });

  group('balance', () {
    test('a friend owes their share when you paid', () {
      expect(ledgerWith(expenses: [expense()]).balance('rahul'), 60000);
    });

    test('you owe your share when the friend paid', () {
      final ledger = ledgerWith(expenses: [expense(payerId: 'rahul')]);
      expect(ledger.balance('rahul'), -60000);
    });

    test('expenses between other people do not count', () {
      final ledger = ledgerWith(
        expenses: [
          expense(payerId: 'priya', parts: {'priya': 1, 'rahul': 1}),
        ],
      );
      expect(ledger.balance('rahul'), 0);
      expect(ledger.balance('priya'), 0);
    });

    test('money received lowers what they owe, money sent what you owe', () {
      final ledger = ledgerWith(
        expenses: [
          expense(),
          expense(id: 'e2', payerId: 'rahul', amount: 40000),
        ],
        payments: [
          payment(amount: 20000),
          payment(id: 'p2', direction: Direction.sent, amount: 5000),
        ],
      );
      // 600 owed − 200 their share of e2 − 200 received + 50 sent.
      expect(ledger.balance('rahul'), 60000 - 20000 - 20000 + 5000);
    });

    test('balances() agrees with balance() for everyone', () {
      final ledger = ledgerWith(
        expenses: [
          expense(parts: {me: 1, 'rahul': 1, 'priya': 1}),
          expense(id: 'e2', billId: 'goa', payerId: 'priya', amount: 99999),
          expense(id: 'e3', payerId: 'rahul', parts: {'rahul': 1, 'priya': 1}),
        ],
        payments: [
          payment(),
          payment(id: 'p2', friendId: 'priya', billId: 'goa'),
        ],
      );
      for (final billId in [null, generalBill, 'goa']) {
        final all = ledger.balances(billId: billId);
        for (final id in ['rahul', 'priya']) {
          expect(all[id] ?? 0, ledger.balance(id, billId: billId));
          if (billId != null) {
            expect(
              ledger.billBalances(id)[billId] ?? 0,
              ledger.balance(id, billId: billId),
            );
          }
        }
      }
    });

    test('narrows to one bill or one expense', () {
      final ledger = ledgerWith(
        expenses: [
          expense(),
          expense(id: 'e2', billId: 'goa', amount: 40000),
        ],
        payments: [payment(billId: 'goa', expenseId: 'e2')],
      );
      expect(ledger.balance('rahul', billId: 'goa'), 0);
      expect(ledger.balance('rahul', billId: generalBill), 60000);
      expect(ledger.balance('rahul', expenseId: 'e2'), 0);
      expect(ledger.balance('rahul'), 60000);
    });
  });

  group('openItems', () {
    final aug = expense(id: 'aug', name: 'Fuel', amount: 40000);
    final sep = expense(
      id: 'sep',
      name: 'Groceries',
      amount: 20000,
      date: day.add(const Duration(days: 30)),
    );
    final oct = expense(
      id: 'oct',
      name: 'Movie',
      amount: 10000,
      date: day.add(const Duration(days: 60)),
    );

    test('a lump payment settles the oldest expenses first', () {
      // Rahul owes 200 + 100 + 50 and sends 250 toward the balance.
      final ledger = ledgerWith(
        expenses: [oct, aug, sep],
        payments: [payment(amount: 25000)],
      );
      final items = ledger.openItems('rahul');
      expect([for (final i in items) i.expense!.id], ['sep', 'oct']);
      expect([for (final i in items) i.open], [5000, 5000]);
      expect(items.first.owed, 10000);
      expect(ledger.openByExpense('rahul'), {'sep': 5000, 'oct': 5000});
    });

    test('what you owe each other cancels out, oldest first', () {
      // Rahul owes 200 + 100 + 50; you owe him 250 for a Cab he paid.
      final cab = expense(
        id: 'cab',
        name: 'Cab',
        amount: 50000,
        payerId: 'rahul',
        date: day.add(const Duration(days: 61)),
      );
      final items = ledgerWith(
        expenses: [aug, sep, oct, cab],
      ).openItems('rahul');
      expect(
        [for (final i in items) (i.expense!.id, i.open)],
        [('sep', 5000), ('oct', 5000)],
      );
    });

    test('rows add up to the balance, with lent money last', () {
      // You send Rahul 300 without an expense, beyond the 50 he owes.
      final ledger = ledgerWith(
        expenses: [oct],
        payments: [payment(direction: Direction.sent, amount: 30000)],
      );
      final items = ledger.openItems('rahul');
      expect(
        [for (final i in items) (i.expense?.id, i.open)],
        [('oct', 5000), (null, 30000)],
      );
      expect(ledger.balance('rahul'), 35000);
    });

    test('nothing is open when settled', () {
      final ledger = ledgerWith(
        expenses: [aug],
        payments: [payment(amount: 20000)],
      );
      expect(ledger.openItems('rahul'), isEmpty);
    });
  });

  group('a payment toward several expenses', () {
    // Rahul owes ₹15 for a lollipop and ₹17.50 for nachos, and sends ₹31.
    final lollipop = expense(id: 'lolly', name: 'Lollipop', amount: 3000);
    final nachos = expense(id: 'nachos', name: 'Nachos', amount: 3500);
    final sent31 = payment(
      amount: 3100,
      settles: {'lolly': 1500, 'nachos': 1600},
    );

    test('pays off each expense by its part', () {
      final ledger = ledgerWith(
        expenses: [lollipop, nachos],
        payments: [sent31],
      );
      expect(ledger.expenseBalances('rahul'), {'lolly': 0, 'nachos': 150});
      expect(ledger.balance('rahul', expenseId: 'nachos'), 150);
      expect(ledger.balance('rahul'), 150);
      expect(ledger.balances(), {'rahul': 150});
    });

    test('counts each part in its expense’s bill, the rest in its own', () {
      final ledger = ledgerWith(
        expenses: [
          lollipop,
          expense(id: 'nachos', amount: 3500, billId: 'goa'),
        ],
        payments: [
          payment(amount: 4000, settles: {'lolly': 1500, 'nachos': 1600}),
        ],
      );
      expect(ledger.billBalances('rahul'), {generalBill: -900, 'goa': 150});
      expect(ledger.balance('rahul', billId: 'goa'), 150);
      expect(ledger.balances(billId: generalBill), {'rahul': -900});
    });

    test('follows its expenses once they have all moved', () {
      final ledger = ledgerWith(
        expenses: [lollipop, nachos],
        payments: [
          payment(amount: 3250, settles: {'lolly': 1500, 'nachos': 1750}),
        ],
      );
      final one = ledger.put(
        expense: expense(id: 'lolly', amount: 3000, billId: 'goa'),
      );
      expect(one.payment('p1')!.billId, generalBill);
      final both = one.put(
        expense: expense(id: 'nachos', amount: 3500, billId: 'goa'),
      );
      expect(both.payment('p1')!.billId, 'goa');
    });

    test('stays in its bill when one of its expenses moves', () {
      final ledger =
          ledgerWith(expenses: [lollipop, nachos], payments: [sent31]).put(
            expense: expense(id: 'nachos', amount: 3500, billId: 'goa'),
          );
      expect(ledger.payment('p1')!.billId, generalBill);
      expect(ledger.payment('p1')!.settles, sent31.settles);
      expect(ledger.balance('rahul', billId: 'goa'), 150);
    });

    test('keeps any rest in its own bill when its expense moves', () {
      // ₹31 in General, only ₹15 of it toward the lollipop.
      final paid = payment(amount: 3100, settles: {'lolly': 1500});
      final ledger = ledgerWith(expenses: [lollipop], payments: [paid]);
      expect(ledger.billBalances('rahul'), {generalBill: -1600});
      final moved = ledger.put(
        expense: expense(id: 'lolly', amount: 3000, billId: 'goa'),
      );
      expect(moved.payment('p1')!.billId, generalBill);
      expect(moved.billBalances('rahul'), {generalBill: -1600, 'goa': 0});
      // Changing an expense without moving it never moves a payment.
      final elsewhere =
          ledgerWith(
            expenses: [lollipop],
            payments: [
              payment(amount: 1500, billId: 'goa', expenseId: 'lolly'),
            ],
          ).put(
            expense: expense(id: 'lolly', name: 'Lolly', amount: 3000),
          );
      expect(elsewhere.payment('p1')!.billId, 'goa');
    });

    test('loses only the part for a deleted expense', () {
      final ledger = ledgerWith(
        expenses: [lollipop, nachos],
        payments: [sent31],
      ).removeExpense('lolly');
      expect(ledger.payment('p1')!.settles, {'nachos': 1600});
      expect(ledger.payment('p1')!.unassigned, 1500);
      expect(ledger.balance('rahul'), 1750 - 3100);
    });
  });

  group('changes', () {
    test('put replaces by id or appends', () {
      final ledger = ledgerWith(expenses: [expense()]);
      final renamed = ledger.put(expense: expense(name: 'Lunch'));
      expect(renamed.expenses.single.name, 'Lunch');
      expect(ledger.expenses.single.name, 'Dinner', reason: 'immutable');
      expect(renamed.put(expense: expense(id: 'e2')).expenses, hasLength(2));
    });

    test('payments follow an expense that moves to another bill', () {
      final ledger = ledgerWith(
        expenses: [expense()],
        payments: [
          payment(expenseId: 'e1'),
          payment(id: 'p2'),
        ],
      ).put(expense: expense(billId: 'goa'));
      expect(ledger.payment('p1')!.billId, 'goa');
      expect(ledger.payment('p1')!.settles, {'e1': 20000});
      expect(ledger.payment('p2')!.billId, generalBill);
      expect(ledger.balance('rahul', billId: 'goa'), 60000 - 20000);
    });

    test('removing an expense keeps its payments in the balance', () {
      final ledger = ledgerWith(
        expenses: [expense()],
        payments: [payment(expenseId: 'e1')],
      ).removeExpense('e1');
      expect(ledger.payments.single.settles, isEmpty);
      expect(ledger.balance('rahul'), -20000);
    });

    test(
      'removing a bill removes its expenses and moves payments to General',
      () {
        final ledger = ledgerWith(
          expenses: [expense(billId: 'goa')],
          payments: [payment(billId: 'goa', expenseId: 'e1')],
        ).removeBill('goa');
        expect(ledger.bill('goa'), isNull);
        expect(ledger.expenses, isEmpty);
        expect(ledger.payments.single.billId, generalBill);
        expect(ledger.payments.single.settles, isEmpty);
      },
    );

    test('involves counts parts, payers and payments', () {
      expect(ledgerWith().involves('rahul'), isFalse);
      expect(ledgerWith(expenses: [expense()]).involves('rahul'), isTrue);
      expect(
        ledgerWith(
          expenses: [
            expense(payerId: 'priya', parts: {me: 1}),
          ],
        ).involves('priya'),
        isTrue,
      );
      expect(ledgerWith(payments: [payment()]).involves('rahul'), isTrue);
    });
  });

  test('lists recent friends first, then the rest by name', () {
    const asha = Friend(id: 'asha', name: 'asha');
    final ledger = Ledger(
      friends: const [rahul, asha, priya],
      bills: Ledger.empty.bills,
      expenses: [
        expense(parts: {me: 1, 'rahul': 1}),
        expense(
          id: 'e2',
          parts: {me: 1, 'priya': 1},
          date: day.add(const Duration(days: 1)),
        ),
      ],
      payments: const [],
    );
    expect(ledger.recentFriends.map((f) => f.id), ['priya', 'rahul', 'asha']);
  });

  test('lists General first, then the newest bills', () {
    final older = Bill(id: 'old', name: 'Old', created: DateTime(2020));
    final ledger = ledgerWith().put(bill: older);
    expect(ledger.billsInOrder.map((b) => b.id), [generalBill, 'goa', 'old']);
  });

  test('round-trips through JSON', () {
    final ledger = ledgerWith(
      expenses: [
        expense(
          split: SplitMode.quantity,
          quantity: 3,
          parts: {me: 1, 'rahul': 2},
          categoryId: 'travel',
        ),
      ],
      payments: [payment(expenseId: 'e1')],
    );
    final copy = Ledger.fromJson(
      (jsonDecode(jsonEncode(ledger.toJson())) as Map).cast<String, Object?>(),
    );
    expect(jsonEncode(copy.toJson()), jsonEncode(ledger.toJson()));
    expect(copy.expenses.single.categoryId, 'travel');
    expect(copy.categories.map((c) => c.name), ['Travel', 'Rent']);
  });

  test('removing a category keeps its expenses, without a category', () {
    final ledger = ledgerWith(
      expenses: [
        expense(categoryId: 'travel'),
        expense(id: 'e2', categoryId: 'rent'),
      ],
    ).removeCategory('travel');
    expect(ledger.categories.map((c) => c.id), ['rent']);
    expect(ledger.expenses.map((e) => e.categoryId), [null, 'rent']);
    expect(ledger.expense('e1')!.shares, {me: 60000, 'rahul': 60000});
  });

  test('an expense is personal when you paid and nobody shared it', () {
    expect(expense(parts: {me: 1}).personal, isTrue);
    expect(expense().personal, isFalse);
    expect(expense(payerId: 'rahul', parts: {me: 1}).personal, isFalse);
  });

  test('money in and uncounted categories round-trip through JSON', () {
    final ledger = ledgerWith()
        .put(
          category: const Category(id: 'fees', name: 'Fees', counted: false),
        )
        .put(
          income: Income(
            id: 'i1',
            from: 'Mom',
            amount: 10000000,
            date: day,
            note: 'College fees',
          ),
        )
        .put(
          income: Income(id: 'i2', from: 'Dad', amount: 500000, date: day),
        );
    final copy = Ledger.fromJson(
      (jsonDecode(jsonEncode(ledger.toJson())) as Map).cast<String, Object?>(),
    );
    expect(copy.category('fees')!.counted, isFalse);
    expect(copy.category('travel')!.counted, isTrue);
    expect(copy.income('i1')!.note, 'College fees');
    expect(copy.income('i2')!.note, isNull);
    expect(copy.incomeSources, unorderedEquals(['Mom', 'Dad']));
    expect(copy.removeIncome('i1').incomes.single.id, 'i2');
  });
}
