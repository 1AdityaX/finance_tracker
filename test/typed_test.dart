import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/flows/category_guess.dart';
import 'package:finance_tracker/flows/typed.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// A Wednesday.
final now = DateTime(2026, 12, 23, 14);

const friends = [
  rahul,
  priya,
  Friend(id: 'meera', name: 'Meera Nair'),
  Friend(id: 'arun1', name: 'Arun K'),
  Friend(id: 'arun2', name: 'Arun S'),
];

Typed read(String text) => readLine(
  text,
  friends: friends,
  bills: [...Ledger.empty.bills, goa],
  now: now,
);

/// "name|rupees|people|payer", for short comparisons.
String spent(String text) {
  final t = read(text);
  if (t is! TypedExpense) return '$t';
  return '${t.name}|${t.amount / 100}|${t.people.join(',')}|${t.payerId}';
}

/// "friend|sent or received|rupees".
String paid(String text) {
  final t = read(text);
  if (t is! TypedPayment) return '$t';
  return '${t.friendId}|${t.direction.name}|${t.amount / 100}';
}

/// "from|rupees|note".
String gained(String text) {
  final t = read(text);
  return t is TypedIncome
      ? '${t.from}|${t.amount / 100}|${t.note}'
      : t is TypedExpense
      ? 'expense ${t.name}'
      : '$t';
}

void main() {
  test('nothing, and words without an amount', () {
    expect(read('  '), isA<TypedNothing>());
    expect((read(' dinner ') as TypedSearch).query, 'dinner');
    expect((read('7up') as TypedSearch).query, '7up');
    expect(read('0 tea'), isA<TypedSearch>());
  });

  test('an amount and a name, either way round', () {
    expect(spent('150 lunch'), 'Lunch|150.0||me');
    expect(spent('lunch 150'), 'Lunch|150.0||me');
    expect(spent('₹1,250.50 shoes'), 'Shoes|1250.5||me');
    expect(spent('spent 40 rs on tea'), 'Tea|40.0||me');
    expect(spent('chai 20/-'), 'Chai|20.0||me');
    expect(spent('5k rent'), 'Rent|5000.0||me');
    expect(spent('60'), 'Expense|60.0||me');
    expect(spent('bread and butter 60'), 'Bread and butter|60.0||me');
    expect(spent('got milk 60'), 'Milk|60.0||me');
  });

  test('sums', () {
    expect(spent('1000-300 shoes'), 'Shoes|700.0||me');
    expect(spent('3x45 tea'), 'Tea|135.0||me');
    expect(spent('(100+50)/2 lunch'), 'Lunch|75.0||me');
    expect(spent('groceries 120 + 80'), 'Groceries|200.0||me');
  });

  test('numbers that belong to the name', () {
    expect(spent('1200 iPhone 15 case'), 'IPhone 15 case|1200.0||me');
    expect(spent('iPhone 15 case 1200'), 'IPhone 15 case|1200.0||me');
    expect(spent('2 coffees 300'), '2 coffees|300.0||me');
    expect(spent('7up 40'), '7up|40.0||me');
    expect(spent('Spider-Man 2 ₹500'), 'Spider-Man 2|500.0||me');
    expect(spent('5:30 show 200'), '5:30 show|200.0||me');
    expect(spent('300 shirt 50% off'), 'Shirt 50% off|300.0||me');
  });

  test('friends share it, by full name or an unmistakable first name', () {
    expect(
      spent('235 snacks with Rahul and Priya'),
      'Snacks|235.0|rahul,priya|me',
    );
    expect(spent('dinner rahul, priya 900'), 'Dinner|900.0|rahul,priya|me');
    expect(spent('80 tea with meera'), 'Tea|80.0|meera|me');
    expect(spent('80 tea with meera nair'), 'Tea|80.0|meera|me');
    expect(spent('80 tea with arun s'), 'Tea|80.0|arun2|me');
    // Two friends are called Arun, so it can't be either.
    expect(spent('80 tea with arun'), 'Tea with arun|80.0||me');
    // Someone's thing isn't shared with them.
    expect(spent('500 Rahul’s gift'), 'Rahul’s gift|500.0||me');
  });

  test('a friend who paid is in it', () {
    expect(spent('Rahul paid 300 auto'), 'Auto|300.0|rahul|rahul');
    expect(spent('Rahul paid 300 for auto'), 'Auto|300.0|rahul|rahul');
    expect(spent('300 auto, Rahul paid'), 'Auto|300.0|rahul|rahul');
    expect(
      spent('movie 960 paid by priya with rahul'),
      'Movie|960.0|priya,rahul|priya',
    );
    expect(spent('paid 300 for dinner with Rahul'), 'Dinner|300.0|rahul|me');
  });

  test('money a friend gave back', () {
    for (final text in [
      'Priya paid me 200',
      'priya gave me 200',
      'got 200 from Priya',
      'received 200 from priya',
      '200 from Priya',
      'Priya returned 200',
    ]) {
      expect(paid(text), 'priya|received|200.0', reason: text);
    }
  });

  test('money sent to a friend', () {
    for (final text in [
      'sent 380 to Rahul',
      'paid Rahul 380',
      'paid 380 to rahul',
      'I paid Rahul back 380',
      'gave rahul 380',
      '380 to Rahul',
    ]) {
      expect(paid(text), 'rahul|sent|380.0', reason: text);
    }
  });

  test('money in from anyone else', () {
    expect(gained('5000 from Mom'), 'Mom|5000.0|null');
    expect(
      gained('got 5000 from mom for college fees'),
      'Mom|5000.0|College fees',
    );
    expect(gained('gift 500 from grandma'), 'Grandma|500.0|Gift');
    expect(gained('salary 45000'), 'Salary|45000.0|null');
    expect(gained('received 700'), 'Someone|700.0|null');
    // Bought somewhere, not given.
    expect(gained('300 groceries from DMart'), 'expense Groceries from DMart');
  });

  test('days', () {
    DateTime? day(String text) => switch (read(text)) {
      TypedExpense(:final day) => day,
      TypedPayment(:final day) => day,
      TypedIncome(:final day) => day,
      _ => throw StateError(text),
    };
    expect(day('150 lunch'), isNull);
    expect(day('150 lunch yesterday'), DateTime(2026, 12, 22));
    expect(day('150 lunch on monday'), DateTime(2026, 12, 21));
    expect(day('150 lunch friday'), DateTime(2026, 12, 18));
    expect(day('150 lunch last wednesday'), DateTime(2026, 12, 16));
    expect(day('150 lunch on 12 dec'), DateTime(2026, 12, 12));
    expect(day('dec 5 lunch 150'), DateTime(2026, 12, 5));
    // Not after today, so last year's.
    expect(day('150 lunch 28 december'), DateTime(2025, 12, 28));
    expect(day('Priya paid me 200 yesterday'), DateTime(2026, 12, 22));
    expect(spent('150 lunch on 12 dec'), 'Lunch|150.0||me');
    // A weekday inside a name stays there.
    expect(day('sunday market 300'), isNull);
    expect(spent('sunday market 300'), 'Sunday market|300.0||me');
  });

  test('a group named in the line', () {
    TypedExpense at(String text) => read(text) as TypedExpense;
    expect(at('1200 bus in goa trip').billId, 'goa');
    expect(at('1200 bus in goa trip').name, 'Bus');
    expect(at('goa trip bus 1200').name, 'Bus');
    // With nothing else to call it, it is the name.
    expect(at('1200 goa trip').billId, isNull);
    expect(at('1200 goa trip').name, 'Goa trip');
  });

  test('names that aren’t friends yet are offered, and stay in the name', () {
    TypedExpense at(String text) => read(text) as TypedExpense;
    expect(at('235 snacks with kabir').strangers, ['Kabir']);
    expect(at('235 snacks with kabir').name, 'Snacks with kabir');
    expect(at('235 snacks with Kabir, Rahul and Dev').strangers, [
      'Kabir',
      'Dev',
    ]);
    expect(at('Kabir paid 300 auto').strangers, ['Kabir']);
    expect(at('300 auto paid by kabir').strangers, ['Kabir']);
    expect(at('300 lunch with friends').strangers, isEmpty);
    expect(at('300 lunch with my roommates').strangers, isEmpty);
    expect(at('300 lunch with team').strangers, isEmpty);
    expect(at('i paid 300 for lunch').strangers, isEmpty);
    expect(at('i paid 300 for lunch').name, 'Lunch');
    // Things and fees aren't people.
    expect(at('90 coffee with cake').strangers, isEmpty);
    expect(at('fees paid 5000').strangers, isEmpty);
    expect(at('rent paid 5000 for flat').strangers, isEmpty);
  });

  group('guessCategory', () {
    const food = Category(id: 'eat', name: 'Eating out');
    Ledger ledger({List<Expense> expenses = const []}) =>
        ledgerWith(expenses: expenses).put(category: food);

    test('uses the one you gave it last time', () {
      final l = ledger(
        expenses: [
          expense(id: 'a', name: 'Lunch', categoryId: 'eat'),
          expense(
            id: 'b',
            name: 'lunch',
            categoryId: 'travel',
            date: day.add(const Duration(days: 1)),
          ),
        ],
      );
      expect(guessCategory(l, 'Lunch')!.id, 'travel');
    });

    test('knows everyday things, whatever you call the category', () {
      expect(guessCategory(ledger(), 'Biryani')!.id, 'eat');
      expect(guessCategory(ledger(), 'auto to station')!.id, 'travel');
      expect(guessCategory(ledger(), 'House rent')!.id, 'rent');
    });

    test('goes by a word it shares with something before', () {
      final l = ledger(
        expenses: [expense(name: 'Badminton court', categoryId: 'travel')],
      );
      expect(guessCategory(l, 'badminton')!.id, 'travel');
      expect(guessCategory(l, 'Xyzzy'), isNull);
    });

    test('suggests a name when you have none for it', () {
      expect(guessCategory(ledgerWith(), 'Biryani'), isNull);
      expect(suggestCategory('Biryani'), 'Food');
      expect(suggestCategory('Xyzzy'), isNull);
      expect(kindOfCategory('Medicals'), 'Health');
    });
  });
}
