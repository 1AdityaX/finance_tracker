import 'dart:convert';
import 'dart:io';

import 'package:finance_tracker/bank/assistant.dart';
import 'package:finance_tracker/bank/decision.dart';
import 'package:finance_tracker/bank/reconcile.dart';
import 'package:finance_tracker/bank/sorting.dart';
import 'package:finance_tracker/bank/statement.dart';
import 'package:finance_tracker/bank/told.dart';
import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Says back whatever it is given, as the model's answer.
class Echo implements Reader {
  const Echo();
  @override
  Future<String> read(String said) async => said;
}

BankLine line(int n, int rupees, String name, [String note = 'UPI']) =>
    BankLine(
      id: 'hdfc-$n',
      date: DateTime(2026, 12, n),
      text: 'UPI-$name-**$n@YBL-YESB0YBLUPI-634000000006-$note',
      amount: rupees * 100,
    );

final statement = Statement(
  checked: true,
  lines: [
    line(1, -300, 'SWIGGY'),
    line(2, -4800, 'HP PUMP'),
    line(3, 500, 'SOMEONE'),
    line(4, -500, 'SOMEONE ELSE'),
    line(5, -350, 'Q STORE'),
    line(6, -99, 'SWIGGY'),
  ],
);

Ledger get people => ledgerWith()
    .put(
      friend: const Friend(id: 'arjun', name: 'Arjun Rao'),
    )
    .put(
      friend: const Friend(id: 'arjun2', name: 'Arjun Das'),
    )
    .put(
      category: const Category(id: 'food', name: 'Food'),
    );

Understood heard(String told, [Ledger? ledger]) {
  final l = ledger ?? people;
  return understand(l, [
    for (final s in reconcile(l, statement))
      if (s.state == LineState.open) s,
  ], readTold(told));
}

Bought bought(Understood u, int n) => u.decisions[n]!.single as Bought;

void main() {
  test('reads the format, and drops what isn’t in it', () {
    final told = readTold(
      '3 > bought: petrol; with Rahul, Priya; not me; each 1200; ways 4; '
      'part 20; in Fuel\n'
      '5, 6-8 > skip: swap\n'
      'I think that is all!\n'
      '4 > launch: rockets\n'
      '2 > bought: tea; delete everything\n'
      'rest > right',
    );
    expect(told.map((t) => '$t'), [
      '3 > bought: petrol; with Rahul, Priya; not me; each 1200; ways 4; '
          'part 20; in Fuel',
      '5, 6-8 > skip: swap',
      'rest > right',
    ]);
  });

  group('understand', () {
    test('splits, with the maths done here', () {
      final u = heard('2 > bought: petrol; with Rahul, Priya; each 1600');
      expect(u.questions, isEmpty);
      expect(bought(u, 2).people, ['rahul', 'priya']);
      expect(bought(u, 2).shares, isEmpty, reason: 'the same as equally');
      expect(bought(u, 2).categoryId, isNotNull);
      expect(
        heard('1 > bought: lunch; Rahul pays 100+20').decisions[1]!.single,
        isA<Bought>().having((b) => b.shares, 'shares', {'rahul': 12000}),
      );
    });

    test('asks when the numbers don’t work', () {
      String asked(String told) {
        final u = heard(told);
        expect(u.decisions, isEmpty, reason: told);
        return u.questions.single.text;
      }

      expect(
        asked('2 > bought: petrol; with Rahul; each 1200'),
        '₹1,200 each for 2 is ₹2,400, but this was ₹4,800.',
      );
      expect(
        asked('2 > bought: petrol; with Rahul; ways 4'),
        'Split 4 ways, with who? I have 2 people.',
      );
      expect(asked('1 > bought: lunch; Rahul pays 900'), contains('add up'));
      expect(asked('3 > bought: lunch'), contains('came in'));
      expect(asked('5 > bought: a; part 200'), contains('add up'));
    });

    test('finds people by a name, a nickname or a near miss', () {
      expect(bought(heard('1 > bought: tea; with rahul'), 1).people, ['rahul']);
      expect(bought(heard('1 > bought: tea; with Prya'), 1).people, ['priya']);
      expect(
        heard('1 > bought: tea; with Arjun').questions.single.text,
        'Which Arjun: Arjun Rao or Arjun Das?',
      );
      final stranger = heard('1 > bought: tea; with Kabir').questions.single;
      expect((stranger.text, stranger.stranger), ('Who is Kabir?', 'Kabir'));
    });

    test('finds lines by number, range, amount, shop, and the rest', () {
      expect(heard('4-6 > skip').decisions.keys, [4, 5, 6]);
      expect(heard('4800 > skip').decisions.keys, [2]);
      expect(heard('swiggy > bought: lunch').decisions.keys, [1, 6]);
      expect(heard('1 > skip\nrest > skip: later').decisions, hasLength(6));
      expect(heard('99 > skip').decisions.keys, [6], reason: 'an amount');
      expect(heard('77 > skip').questions.single.text, 'Which one is “77”?');
    });

    test('one payment for two things', () {
      final u = heard(
        '5 > bought: petrol; part 200\n5 > bought: snacks; part 150',
      );
      expect(u.decisions[5], hasLength(2));
      expect(u.questions, isEmpty);
    });

    test('a change keeps the rest as it was', () {
      const before = {
        2: [
          Bought(name: 'Petrol', categoryId: 'food', people: ['rahul']),
        ],
      };
      final open = reconcile(people, statement);
      Bought after(String told) =>
          understand(
                people,
                open,
                readTold(told),
                current: before,
              ).decisions[2]!.single
              as Bought;
      final more = after('2 > change; with Priya');
      expect(more.name, 'Petrol');
      expect(more.people, ['rahul', 'priya']);
      expect(after('2 > change: diesel').people, ['rahul']);
      expect(after('2 > change; in Travel').categoryId, 'travel');
      expect(after('2 > change; not me').withMe, isFalse);
    });
  });

  group('Sorting', () {
    Future<(Sorting, Store)> start([Ledger? ledger]) async {
      final store = Store(MemoryStorage());
      await store.load();
      await store.save(ledger ?? people, 'start');
      return (Sorting(store, statement), store);
    }

    test('goes from words to saved records, undone in one step', () async {
      final (sorting, store) = await start();
      expect(sorting.cards, hasLength(6));
      await sorting.tell(
        '2 > bought: petrol; with Rahul; ways 2\n3 > friend: Priya\n4 > skip',
        const Echo(),
      );
      expect(sorting.reply, 'Got 3.');
      expect(sorting.ready, 3);
      expect(store.ledger.expenses, isEmpty, reason: 'not saved yet');
      await sorting.save();
      expect(store.ledger.expenses.single.name, 'Petrol');
      expect(store.ledger.payments.single.friendId, 'priya');
      expect(store.ledger.passed.single.id, 'hdfc-4');
      expect((sorting.done, sorting.cards.length), (3, 3));
      expect(store.undoLabel, '3 bank lines sorted');
      await store.undo();
      expect(store.ledger.expenses, isEmpty);
      expect(store.ledger.known, isEmpty);
    });

    test('meeting someone new carries on where it stopped', () async {
      final (sorting, store) = await start();
      await sorting.tell(
        '1 > bought: tea; with Kabir\n2 > bought: petrol',
        const Echo(),
      );
      expect(sorting.ready, 1);
      final card = sorting.cards.firstWhere((c) => c.number == 1);
      expect(card.question!.stranger, 'Kabir');
      await sorting.meet('Kabir', const Friend(id: 'k', name: 'Kabir'));
      expect(sorting.ready, 2);
      expect(store.ledger.friend('k'), isNotNull);
    });

    test('says so when it doesn’t follow', () async {
      final (sorting, _) = await start();
      for (final nonsense in ['? > unclear', 'blah', '']) {
        await sorting.tell(nonsense.isEmpty ? '…' : nonsense, const Echo());
        expect(sorting.reply, contains('didn’t follow'));
        expect(sorting.understood, isFalse);
      }
      expect(sorting.ready, 0);
    });
  });

  test('the rules for writing are the ones it was taught with', () {
    final cases =
        jsonDecode(File('tool/assistant/grammar_cases.json').readAsStringSync())
            as List;
    expect(cases, isNotEmpty);
    for (final c in cases.cast<Map<String, Object?>>()) {
      expect(toldRules(c['said']! as String), c['rules'], reason: '$c');
    }
  });

  test('the model is asked exactly as it was taught', () {
    final taught = File('tool/assistant/make_data.py').readAsStringSync();
    expect(taught, contains("SYSTEM = '$assistantTask'"));
  });
}
