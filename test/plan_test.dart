import 'dart:convert';

import 'package:finance_tracker/data/cloud.dart';
import 'package:finance_tracker/data/import.dart';
import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final november = DateTime(2026, 11, 5);
final december = DateTime(2026, 12, 23);
final january = DateTime(2027, 1, 2);

Ledger planned() => ledgerWith()
    .withLimit(november, 'travel', 200000)
    .withLimit(november, '', 100000);

Ledger reread(Ledger ledger) => decodeLedger(jsonEncode(ledger.toJson()));

void main() {
  group('a plan', () {
    test('holds from its month on, and not before', () {
      final ledger = planned();
      expect(ledger.limitsFor(DateTime(2026, 10)), isNull);
      expect(ledger.limitsFor(november), {'travel': 200000, '': 100000});
      expect(ledger.limitsFor(january), {'travel': 200000, '': 100000});
    });

    test('a new amount leaves earlier months as they were', () {
      final ledger = planned().withLimit(december, 'travel', 300000);
      expect(ledger.limitsFor(november)!['travel'], 200000);
      expect(ledger.limitsFor(december)!['travel'], 300000);
      expect(ledger.limitsFor(january)!['travel'], 300000);
      expect(ledger.limitsFor(january)![''], 100000);
    });

    test('money moved counts in that month alone', () {
      final ledger = planned().movePlanned(
        december,
        from: 'travel',
        to: '',
        amount: 50000,
      );
      expect(ledger.limitsFor(november), {'travel': 200000, '': 100000});
      expect(ledger.limitsFor(december), {'travel': 150000, '': 150000});
      expect(ledger.limitsFor(january), {'travel': 200000, '': 100000});
      // A new amount for the month is what the month then shows.
      expect(ledger.withLimit(december, 'travel', 180000).limitsFor(december), {
        'travel': 180000,
        '': 150000,
      });
    });

    test('a removed category’s amount goes to everything else', () {
      final ledger = planned()
          .movePlanned(december, from: '', to: 'travel', amount: 10000)
          .removeCategory('travel');
      expect(ledger.limitsFor(november), {'': 300000});
      expect(ledger.limitsFor(december), {'': 300000});
    });

    test('a category taken out of the plan has no limit', () {
      final ledger = planned().withoutLimit(december, 'travel');
      expect(ledger.limitsFor(november), {'travel': 200000, '': 100000});
      expect(ledger.limitsFor(december), {'': 100000});
    });

    test('leaves out categories that don’t count as spending', () {
      final ledger = planned().put(
        category: const Category(id: 'travel', name: 'Travel', counted: false),
      );
      expect(ledger.limitsFor(december), {'': 100000});
    });
  });

  test('money set aside is one amount per day', () {
    var ledger = ledgerWith().setAside(december, 50000, note: 'Party');
    ledger = ledger.setAside(DateTime(2026, 12, 23, 18), 60000, note: 'Party');
    expect(ledger.asides.single.amount, 60000);
    expect(ledger.aside(december)!.note, 'Party');
    expect(ledger.aside(january), isNull);
    expect(ledger.setAside(december, 0).asides, isEmpty);
  });

  test('plans, money set aside and loose expenses are saved', () {
    final ledger = planned()
        .movePlanned(november, from: 'travel', to: '', amount: 100)
        .setAside(december, 50000, note: 'Party')
        .put(expense: expense().copyWith(loose: true));
    final copy = reread(ledger);
    expect(jsonEncode(copy.toJson()), jsonEncode(ledger.toJson()));
    expect(copy.limitsFor(november), ledger.limitsFor(november));
    expect(copy.aside(december)!.date, DateTime(2026, 12, 23));
    expect(copy.expenses.single.loose, isTrue);
  });

  test('reads version 6 data, which had no plans', () {
    final json = ledgerWith(expenses: [expense()]).toJson()
      ..['version'] = 6
      ..remove('plans')
      ..remove('asides');
    final ledger = decodeLedger(jsonEncode(json));
    expect(ledger.plans, isEmpty);
    expect(ledger.asides, isEmpty);
    expect(ledger.expenses.single.loose, isFalse);
  });

  test('syncing merges plans and money set aside from both phones', () {
    Map<String, Object?> json(Ledger l) => normalLedger(jsonEncode(l.toJson()));
    final base = ledgerWith();
    final merged = mergeLedgers(
      base: json(base),
      local: json(planned()),
      remote: json(base.setAside(december, 5000)),
    );
    final ledger = decodeLedger(jsonEncode(merged));
    expect(ledger.plans, hasLength(1));
    expect(ledger.asides, hasLength(1));
  });

  group('importing', () {
    test('brings plans, with categories matched by name', () {
      final file = Ledger(
        friends: const [],
        bills: Ledger.empty.bills,
        expenses: const [],
        payments: const [],
        categories: const [Category(id: 'c9', name: 'TRAVEL')],
      ).withLimit(november, 'c9', 5000).setAside(december, 700);
      final source = jsonEncode(file.toJson());
      final preview = previewImport(ledgerWith(), source);
      expect(preview.isEmpty, isFalse);
      expect(preview.plans, 2);
      expect(preview.ledger.limitsFor(december), {'travel': 5000, '': 0});
      // A month and a day you already have stay as they are.
      final again = previewImport(
        ledgerWith().withLimit(november, 'travel', 1).setAside(december, 2),
        source,
      );
      expect(again.isEmpty, isTrue);
      expect(again.ledger.limitsFor(december)!['travel'], 1);
    });

    test('says what it learned from statements, and checks it', () {
      final file = ledgerWith()
          .put(
            passed: const Passed(id: 'hdfc-1', why: 'swap'),
          )
          .put(
            known: const Known(
              id: 'shop',
              as: KnownAs.expense,
              categoryId: 'travel',
            ),
          );
      final preview = previewImport(ledgerWith(), jsonEncode(file.toJson()));
      expect(preview.learned, 2);
      expect(preview.isEmpty, isFalse);
      expect(reread(preview.ledger).known.single.categoryId, 'travel');
      for (final bad in [
        ledgerWith().put(passed: const Passed(id: '')),
        ledgerWith().put(
          passed: const Passed(id: 'a', recordId: 'gone'),
        ),
        ledgerWith().put(
          known: const Known(id: 'a', as: KnownAs.friend, friendId: 'gone'),
        ),
      ]) {
        expect(
          () => previewImport(ledgerWith(), jsonEncode(bad.toJson())),
          throwsA(isA<ImportError>()),
        );
      }
    });

    test('refuses a plan that doesn’t add up', () {
      final json = planned().toJson();
      json['plans'] = [
        const Plan(id: '2026-11', limits: {'gone': 5}).toJson(),
      ];
      expect(
        () => previewImport(Ledger.empty, jsonEncode(json)),
        throwsA(isA<ImportError>()),
      );
    });
  });

  test('saves in one step are undone together', () async {
    final store = Store(MemoryStorage());
    await store.load();
    await store.save(ledgerWith(), 'start');
    for (final amount in [100, 200, 300]) {
      await store.save(
        store.ledger.setAside(december, amount),
        '$amount set aside',
        step: 'aside',
      );
    }
    expect(store.ledger.aside(december)!.amount, 300);
    expect(store.undoLabel, '300 set aside');
    await store.undo();
    expect(store.ledger.asides, isEmpty);
    expect(store.undoLabel, 'start');
  });
}
