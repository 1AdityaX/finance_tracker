import 'dart:io';
import 'dart:typed_data';

import 'package:finance_tracker/bank/decision.dart';
import 'package:finance_tracker/bank/reconcile.dart';
import 'package:finance_tracker/bank/statement.dart';
import 'package:finance_tracker/bank/xls.dart';
import 'package:finance_tracker/data/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Uint8List fixture(String name) => File('test/fixtures/$name').readAsBytesSync();

Statement december() => readStatement(fixture('statement.xls'));

BankLine line(
  int rupees, {
  String id = 'hdfc-1',
  String text = 'UPI-SOMEONE-**1@YBL-YESB0YBLUPI-634000000006-UPI',
  DateTime? date,
}) => BankLine(
  id: id,
  date: date ?? DateTime(2026, 12, 5),
  text: text,
  amount: rupees * 100,
);

Statement of(List<BankLine> lines) => Statement(lines: lines, checked: true);

void main() {
  group('an Excel statement', () {
    test('reads every line, proven by the balance', () {
      final s = december();
      expect(s.checked, isTrue);
      expect(s.problem, isNull);
      expect(s.lines, hasLength(8));
      expect(s.lines.first.id, 'hdfc-0000633500000001');
      expect(s.lines.map((l) => l.amount), [
        44025, -31500, -480000, -9950, 9950, 2500000, -6000, -50000, //
      ]);
      expect((s.from, s.to), (DateTime(2026, 12), DateTime(2026, 12, 7)));
      // The payment and its reversal have one reference.
      expect(s.lines[4].id, 'hdfc-0000633800000004-2');
    });

    test('picks out who, and what was written', () {
      final payees = [for (final l in december().lines) l.payee];
      expect(payees[0].name, 'Rahul Verma');
      expect(payees[0].note, 'MOVIE TICKETS');
      expect(payees[1].name, 'Swiggy');
      expect(payees[1].note, isNull, reason: '“UPI” says nothing');
      // Names and addresses can have dashes.
      expect(payees[2].name, 'Petrol-bunk Co');
      expect(payees[2].address, '******88-1@okicici');
      expect(payees[2].note, 'PETROL 4 WAY');
      expect((payees[3].kind, payees[3].name), (PayKind.card, 'Example.com'));
      expect((payees[5].kind, payees[5].name), (PayKind.transfer, 'Sunita'));
      expect(payees[7].kind, PayKind.cash);
    });

    test('reads long texts that run between records', () {
      final sheet = readXls(fixture('long.xls'));
      expect(sheet, hasLength(900));
      expect(sheet[899][0], '₹ café 899 ' * 4);
      expect(sheet[300][0], 'plain 300 ' * 4);
      expect(sheet[899][1], 899 * 1.25);
    });

    test('says what is wrong with a file it can’t read', () {
      final whole = fixture('statement.xls');
      Matcher says(String text) => throwsA(
        isA<SheetError>().having((e) => e.message, 'message', contains(text)),
      );
      expect(
        () => readStatement(Uint8List.sublistView(whole, 0, 2000)),
        says('damaged'),
      );
      expect(
        () => readStatement(Uint8List.fromList('%PDF-1.7'.codeUnits)),
        says('PDF'),
      );
      expect(
        () => readStatement(Uint8List.fromList('hello, world'.codeUnits)),
        says('no table'),
      );
    });

    test('never hangs or crashes on a broken file', () {
      final whole = fixture('statement.xls');
      for (var seed = 0; seed < 300; seed++) {
        final broken = Uint8List.fromList(whole);
        for (var i = 0; i < 8; i++) {
          broken[(seed * 7919 + i * 104729) % broken.length] = seed + i * 31;
        }
        try {
          readStatement(broken);
        } on SheetError {
          // Saying so is fine.
        }
      }
    });

    test('refuses chains and sizes made to waste time', () {
      Uint8List forged(int at, int value) {
        final bytes = Uint8List.fromList(fixture('statement.xls'));
        ByteData.sublistView(bytes).setUint32(at, value, Endian.little);
        return bytes;
      }

      // Sector size, how many extra tables, and where they start.
      for (final (at, value) in [
        (30, 0xFFFF),
        (72, 0xFFFFFFF0),
        (68, 0),
        (48, 0xFFFFF0),
      ]) {
        final watch = Stopwatch()..start();
        try {
          readXls(forged(at, value));
        } on SheetError {
          // Expected.
        }
        expect(watch.elapsedMilliseconds, lessThan(1000));
      }
    });
  });

  group('a CSV statement', () {
    Statement csv(String text) =>
        readStatement(Uint8List.fromList(text.codeUnits));

    test('from other banks, newest first', () {
      final s = csv(
        'Account,1\n'
        'Txn Date,Description,Ref No./Cheque No.,Debit,Credit,Balance\n'
        '05 Dec 2026,"SHOP, ONE",R2,"1,200.00",,"3,800.50"\n'
        '01-12-2026,SALARY,R1,,500.50,"5,000.50"\n',
      );
      expect(s.checked, isTrue);
      expect(s.lines.map((l) => l.id), ['bank-R1', 'bank-R2']);
      expect(s.lines.last.amount, -120000);
      expect(s.lines.last.text, 'SHOP, ONE');
    });

    test('with one amount and a direction', () {
      final s = csv(
        'Date;Details;Amount;Dr/Cr\n2026-12-01;Tea;20;DR\n2026-12-02;Pay;30;CR\n',
      );
      expect(s.lines.map((l) => l.amount), [-2000, 3000]);
      expect(s.checked, isFalse);
      // The same line gets the same id each time, without a reference.
      expect(s.lines.first.id, startsWith('bank-20261201-2000-'));
    });

    test('warns when a line is missing', () {
      final s = csv(
        'Date,Narration,Withdrawal,Deposit,Balance\n'
        '01/12/26,A,10,,90\n02/12/26,C,10,,60\n',
      );
      expect(s.checked, isFalse);
      expect(s.problem, contains('1 place'));
    });
  });

  group('reconcile', () {
    test('sorts what is done, cancelled and open', () {
      final ledger =
          ledgerWith(
            expenses: [
              expense(
                id: 'hdfc-0000633600000002',
                amount: 31500,
                parts: {me: 1},
                date: DateTime(2026, 12, 2),
              ),
            ],
          ).put(
            passed: const Passed(id: 'hdfc-0000633900000005', why: 'swap'),
          );
      final sorted = reconcile(ledger, december());
      expect(sorted.map((s) => s.state), [
        LineState.open, LineState.done, LineState.open, LineState.cancelled, //
        LineState.cancelled, LineState.done, LineState.open, LineState.open,
      ]);
      expect(sorted.map((s) => s.number), [1, 0, 2, 0, 0, 0, 3, 4]);
      // The friend's first name, and what they wrote, say who and why.
      final rahuls = sorted.first.guess!;
      expect((rahuls.decisions.single as Moved).friendId, 'rahul');
      expect(sorted[2].guess!.decisions.single, isA<Bought>());
    });

    test('finds what was typed in by hand, once', () {
      final typed = expense(
        id: 'mine',
        amount: 5000,
        parts: {me: 1},
        date: DateTime(2026, 12, 4, 19),
      );
      final ledger = ledgerWith(expenses: [typed]);
      final sorted = reconcile(
        ledger,
        of([line(-50), line(-50, id: 'hdfc-2')]),
      );
      expect(sorted.first.guess!.decisions.single, isA<SameAs>());
      expect(sorted.last.guess?.decisions.single, isNot(isA<SameAs>()));
      final after = applyDecisions(
        ledger,
        line(-50),
        sorted.first.guess!.decisions,
      );
      expect(after.expenses, hasLength(1));
      expect(reconcile(after, of([line(-50)])).single.state, LineState.done);
    });

    test('two alike are not guessed at', () {
      final ledger = ledgerWith(
        expenses: [
          for (final id in ['a', 'b'])
            expense(
              id: id,
              name: 'Xyzzy',
              amount: 5000,
              parts: {me: 1},
              date: DateTime(2026, 12, 4),
            ),
        ],
      );
      expect(reconcile(ledger, of([line(-50)])).single.guess, isNull);
    });

    test('remembers who someone was', () {
      final ledger = applyDecisions(ledgerWith(), line(-80), const [
        Bought(name: 'Tea', categoryId: 'travel'),
      ]);
      final next = reconcile(ledger, of([line(-30, id: 'hdfc-9')])).single;
      final bought = next.guess!.decisions.single as Bought;
      expect((bought.name, bought.categoryId), ('Tea', 'travel'));
      expect(next.guess!.sure, isTrue);
    });

    test('an old statement teaches what its records say', () {
      final ledger = ledgerWith(
        expenses: [
          expense(
            id: 'hdfc-1',
            name: 'Tea',
            categoryId: 'rent',
            parts: {me: 1},
          ),
        ],
      );
      final learned = remember(ledger, of([line(-1200)]));
      expect(learned.known.single.name, 'Tea');
      expect(learned.known.single.categoryId, 'rent');
    });
  });

  group('decisions', () {
    Ledger apply(BankLine l, List<Decision> d) =>
        applyDecisions(ledgerWith(), l, d);

    test('split equally, to the paisa', () {
      final e = apply(line(-100), const [
        Bought(name: 'Petrol', people: ['rahul', 'priya']),
      ]).expenses.single;
      expect(e.id, 'hdfc-1');
      expect(e.shares.values.fold(0, (a, b) => a + b), 10000);
      expect(e.split, SplitMode.equal);
      expect(e.date, DateTime(2026, 12, 5));
    });

    test('some pay a set share, the rest split what is left', () {
      final e = apply(line(-100), const [
        Bought(
          name: 'Dinner',
          people: ['rahul', 'priya'],
          shares: {'rahul': 4000},
        ),
      ]).expenses.single;
      expect(e.shares, {me: 3000, 'rahul': 4000, 'priya': 3000});
    });

    test('something bought only for a friend', () {
      final e = apply(line(-100), const [
        Bought(name: 'Ticket', people: ['rahul'], withMe: false),
      ]).expenses.single;
      expect(e.shares, {'rahul': 10000});
      expect(e.payerId, me);
    });

    test('one payment for two things', () {
      final after = apply(line(-350), const [
        Bought(name: 'Petrol', amount: 20000),
        Bought(name: 'Snacks', people: ['rahul']),
      ]);
      expect(after.expenses.map((e) => (e.id, e.amount)), [
        ('hdfc-1', 20000),
        ('hdfc-1-part2', 15000),
      ]);
    });

    test('money from a friend pays what it exactly fits', () {
      final ledger = ledgerWith(
        expenses: [
          for (final (i, amount) in [50000, 34000, 21000, 70000].indexed)
            expense(id: 'e$i', name: 'Film $i', amount: amount),
        ],
      );
      final after = applyDecisions(ledger, line(275), const [Moved('rahul')]);
      expect(after.payments.single.settles, {'e1': 17000, 'e2': 10500});
      expect(after.payments.single.direction, Direction.received);
      // Anything else counts toward the balance.
      final odd = applyDecisions(ledger, line(1), const [Moved('rahul')]);
      expect(odd.payments.single.settles, isEmpty);
    });

    test('refuses what doesn’t fit the line', () {
      String? wrong(BankLine l, List<Decision> d) =>
          problemWith(ledgerWith(), l, d);
      const tea = Bought(name: 'Tea');
      expect(wrong(line(-50), const [tea]), isNull);
      expect(wrong(line(50), const [tea]), contains('came in'));
      expect(wrong(line(-50), const [CameIn(from: 'Mom')]), contains('out'));
      expect(wrong(line(-50), const [tea, tea]), contains('add up'));
      expect(
        wrong(line(-50), const [Bought(name: 'Tea', amount: 4000)]),
        contains('add up'),
      );
      expect(
        wrong(line(-50), const [
          Bought(name: 'Tea', people: ['nobody']),
        ]),
        contains('isn’t a friend'),
      );
      expect(
        wrong(line(-50), const [
          Bought(name: 'Tea', people: ['rahul'], shares: {me: 1, 'rahul': 1}),
        ]),
        contains('add up'),
      );
      expect(wrong(line(-50), const [tea, Moved('rahul')]), contains('bought'));
      expect(wrong(line(-50), const []), isNotNull);
      expect(
        () => applyDecisions(ledgerWith(), line(50), const [tea]),
        throwsArgumentError,
      );
    });
  });
}
