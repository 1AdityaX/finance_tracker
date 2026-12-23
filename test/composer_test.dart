import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/search.dart';
import 'package:finance_tracker/flows/composer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final now = DateTime(2026, 12, 23, 14, 5);

Composer compose(String text, [Ledger? ledger]) =>
    Composer(ledger ?? ledgerWith(), now: now)..type(text);

void main() {
  test('a line becomes an expense', () {
    final c = compose('235 auto with rahul, priya yesterday');
    final flow = c.flow! as ExpenseFlow;
    expect(c.ready, isTrue);
    expect(flow.category.selected, 'travel');
    final e = flow.save().expenses.single;
    expect(e.name, 'Auto');
    expect(e.shares.values.reduce((a, b) => a + b), 23500);
    expect(e.parts.keys, [me, 'rahul', 'priya']);
    expect(e.date, DateTime(2026, 12, 22, 14, 5));
    expect(c.after.balance('rahul'), greaterThan(0));
  });

  test('a line becomes a payment or money in', () {
    final paid = compose('Priya paid me 200').after.payments.single;
    expect((paid.friendId, paid.amount), ('priya', 20000));
    expect(paid.direction, Direction.received);
    final income = compose('5000 from mom for fees').after.incomes.single;
    expect((income.from, income.note, income.amount), ('Mom', 'Fees', 500000));
  });

  test('without an amount nothing is recorded', () {
    final c = compose('dinner');
    expect(c.flow, isNull);
    expect(c.ready, isFalse);
    expect(c.after, same(c.ledger));
  });

  test('what is picked by hand stays while typing goes on', () {
    final c = compose('235 auto');
    final flow = c.flow! as ExpenseFlow;
    flow.category.selected = 'rent';
    c
      ..pick(flow.category)
      ..type('auto')
      ..type('240 auto with rahul');
    final e = c.after.expenses.single;
    expect((e.amount, e.categoryId), (24000, 'rent'));
    expect(e.parts.keys, contains('rahul'));
  });

  test('someone new is in it, and saved only with it', () {
    final c = compose('235 snacks with kab');
    c.type('235 snacks with kabir');
    expect(c.newFriends.single.name, 'Kabir');
    expect((c.flow! as ExpenseFlow).people.choices(), hasLength(3));
    final after = c.after;
    expect(after.friends.map((f) => f.name), ['Rahul', 'Priya', 'Kabir']);
    expect(after.expenses.single.name, 'Snacks');
    expect(after.expenses.single.parts, hasLength(2));
    // The same person when it turns into a payment.
    c.type('kabir paid me 235');
    expect(c.after.payments.single.friendId, after.friends.last.id);
    expect(c.after.friends.last.name, 'Kabir');
    // And gone without a trace when the line no longer has them.
    c.type('235 snacks');
    expect(c.newFriends, isEmpty);
    expect(c.after.friends, hasLength(2));
  });

  test('a name can be left out, and stays in the words', () {
    final c = compose('500 phone with Case');
    c.leaveOut(c.newFriends.single);
    expect(c.newFriends, isEmpty);
    expect(c.after.friends, hasLength(2));
    expect(c.after.expenses.single.name, 'Phone with Case');
    expect(c.after.expenses.single.personal, isTrue);
  });

  test('someone new who is then picked by hand stays', () {
    final c = compose('235 snacks with kabir');
    final flow = c.flow! as ExpenseFlow;
    flow.people.selected.add('rahul');
    c
      ..pick(flow.people)
      ..type('240 snacks');
    expect(c.after.expenses.single.parts, hasLength(3));
    expect(c.after.friends, hasLength(3));
  });

  test('a first category comes with the first expense', () {
    final c = compose('150 biryani', Ledger.empty);
    expect(c.after.categories.single.name, 'Food');
    c.type('150 bus');
    expect(c.after.categories.single.name, 'Travel');
    expect(c.after.expenses.single.categoryId, c.after.categories.single.id);
    c.type('150 xyzzy');
    expect(c.after.categories, isEmpty);
  });

  test('offers a category when you have none for it', () {
    final c = compose('150 biryani');
    expect(c.newCategory, 'Food');
    c.addCategory('Food');
    expect(c.newCategory, isNull);
    expect(c.after.categories.last.name, 'Food');
    expect(c.after.expenses.single.categoryId, c.after.categories.last.id);
    expect(compose('150 auto').newCategory, isNull);
  });

  test('starts with the group or category it was opened from', () {
    final c = Composer(ledgerWith(), billId: 'goa', categoryId: 'rent')
      ..type('300 auto');
    final e = c.after.expenses.single;
    expect((e.billId, e.categoryId), ('goa', 'rent'));
  });

  test('money from a friend can be a gift instead', () {
    final c = compose('500 from Rahul');
    expect(c.flow, isA<PaymentFlow>());
    c.gift = true;
    expect(c.after.incomes.single.from, 'Rahul');
    expect(c.after.balance('rahul'), 0);
    c.gift = false;
    expect(c.after.payments, hasLength(1));
  });

  test('someone joining a split by amount asks for it again', () {
    final c = compose('300 lunch with rahul');
    final flow = c.flow! as ExpenseFlow;
    flow.split
      ..mode = SplitMode.exact
      ..values[SplitMode.exact]!.addAll({me: 10000, 'rahul': 20000})
      ..accept();
    expect(c.ready, isTrue);
    c.type('300 lunch with rahul, priya');
    expect(c.problem!.ask, flow.split);
    expect(c.ready, isFalse);
  });

  test('a payer taken out of it is replaced by you', () {
    final c = compose('Rahul paid 300 auto');
    final flow = c.flow! as ExpenseFlow;
    expect(flow.payer.selected, 'rahul');
    flow.people.selected.clear();
    c
      ..pick(flow.people)
      ..type('Rahul paid 300 auto ride');
    expect(c.after.expenses.single.payerId, me);
  });

  test('editing starts from the record and ignores the line', () {
    final e = expense();
    final c = Composer.edit(ledgerWith(expenses: [e]), e, now: now);
    expect(c.editing, isTrue);
    expect(c.ready, isTrue);
    (c.flow! as ExpenseFlow).amount.paise = 5000;
    expect(c.after.expenses.single.amount, 5000);
    expect(c.after.expenses.single.id, 'e1');
    expect(
      Composer.edit(ledgerWith(payments: [payment()]), payment()).flow,
      isA<PaymentFlow>(),
    );
  });

  test('says what the plan has left after it', () {
    final c = compose('300 auto', ledgerWith().withLimit(now, 'travel', 20000));
    final line = c.flow!.review.last.single;
    expect((line.label, line.value), ('Travel after this', '₹100 over'));
    final other = compose('300 xyzzy', ledgerWith().withLimit(now, '', 50000));
    expect(other.flow!.review.last.single.label, 'Everything else after this');
    expect(other.flow!.review.last.single.value, '₹200 left');
  });

  test('a line for a past expense records it again', () {
    final e = expense(amount: 15050, name: 'Lunch');
    expect(lineFor(ledgerWith(), e), '150.5 Lunch with Rahul');
    final again = compose(lineFor(ledgerWith(), e)).after.expenses.single;
    expect((again.amount, again.parts.keys.last), (15050, 'rahul'));
  });

  test('findRecords matches every word, newest first', () {
    final ledger =
        ledgerWith(
          expenses: [
            expense(categoryId: 'travel', billId: 'goa'),
            expense(id: 'e2', name: 'Tea', parts: {me: 1}, date: now),
          ],
          payments: [payment()],
        ).put(
          income: Income(id: 'i', from: 'Mom', amount: 5, date: now),
        );
    List<String> ids(String q) => [
      for (final r in findRecords(ledger, q))
        switch (r) {
          Expense(:final id) || Payment(:final id) || Income(:final id) => id,
          _ => '',
        },
    ];
    expect(ids('dinner'), ['e1']);
    expect(ids('rahul'), ['p1', 'e1']);
    expect(ids('goa travel'), ['e1']);
    expect(ids('december'), unorderedEquals(['e2', 'i']));
    expect(ids('mom'), ['i']);
    expect(ids('general'), isEmpty);
    expect(ids(' '), isEmpty);
  });
}
