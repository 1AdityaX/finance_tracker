import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:finance_tracker/cloud/account.dart';
import 'package:finance_tracker/data/ledger.dart';
import 'package:finance_tracker/data/store.dart';
import 'package:finance_tracker/main.dart';
import 'package:finance_tracker/screens/month_hero.dart';
import 'package:finance_tracker/screens/rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Every test runs on a Wednesday afternoon, with nine days left.
final now = DateTime(2026, 12, 23, 14, 5);

/// An app test at [now], whatever day it runs on.
void appTest(String what, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(
      what,
      (tester) => withClock(Clock.fixed(now), () => body(tester)),
    );

Future<Store> pumpApp(
  WidgetTester tester, [
  Ledger? ledger,
  Account? account,
  Storage? storage,
]) async {
  final store = Store(
    storage ??
        MemoryStorage(ledger == null ? null : jsonEncode(ledger.toJson())),
  );
  await store.load();
  await tester.pumpWidget(BetweenApp(store: store, account: account));
  await tester.pumpAndSettle();
  return store;
}

/// An expense on [day] of December.
Expense on(
  int day,
  String name,
  int rupees, {
  int hour = 12,
  int month = 12,
  List<String> people = const [],
  String payer = me,
  String? category,
  String bill = generalBill,
}) => expense(
  id: '$month-$day-$name',
  name: name,
  amount: rupees * 100,
  billId: bill,
  payerId: payer,
  parts: {me: 1, for (final p in people) p: 1},
  date: DateTime(2026, month, day, hour),
  categoryId: category,
);

extension on WidgetTester {
  /// Scrolls the screen's list until [finder] is built and on screen.
  Future<void> reveal(Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      final list = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await scrollUntilVisible(
        finder,
        120,
        scrollable: list.hitTestable().first,
      );
      await pumpAndSettle();
      await ensureVisible(finder.last);
    }
    await pumpAndSettle();
  }

  Future<void> tapText(String text) async {
    await reveal(find.text(text));
    await tap(find.text(text).hitTestable().last);
    await pumpAndSettle();
  }

  Future<void> tapTip(String tooltip) async {
    await tap(find.byTooltip(tooltip).last);
    await pumpAndSettle();
  }

  /// Opens the line and types [text] in it.
  Future<void> line(String text) async {
    if (find.text('What did you spend?').evaluate().isNotEmpty &&
        find.byType(TextField).evaluate().isEmpty) {
      await tapText('What did you spend?');
    }
    await enterText(find.byType(TextField).first, text);
    await pumpAndSettle();
  }

  /// Opens the More sheet and picks [row].
  Future<void> more(String row) async {
    await tap(find.byIcon(Icons.menu));
    await pumpAndSettle();
    await tapText(row);
  }

  /// Taps [day] in the month's bars.
  Future<void> tapDay(int day, {int days = 31}) async {
    final bars = getRect(find.byType(DayBars).hitTestable().first);
    await tapAt(
      Offset(bars.left + (day - 0.5) / days * bars.width, bars.top + 30),
    );
    await pumpAndSettle();
  }
}

/// The big sentence at the top of Month.
Finder headline(String text) => find.textContaining(text, findRichText: true);

void main() {
  group('the first time', () {
    appTest('an example shows what one line can do', (tester) async {
      final store = await pumpApp(tester);
      expect(find.text('Type it like you’d say it'), findsOneWidget);
      await tester.tapText('235 snacks with Rahul');

      // It says who is new, and takes a first category from the words.
      expect(find.text('With Rahul'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.textContaining('Rahul is new'), findsOneWidget);
      expect(find.text('Your share'), findsOneWidget);
      expect(find.text('₹117.50'), findsWidgets);
      await tester.tapText('Add expense');

      expect(find.text('Type it like you’d say it'), findsNothing);
      final ledger = store.ledger;
      expect(ledger.friends.single.name, 'Rahul');
      expect(ledger.categories.single.name, 'Food');
      expect(ledger.expenses.single.name, 'Snacks');
      expect(ledger.balance(ledger.friends.single.id), 11750);
      // One undo takes all of it back.
      await tester.tapText('Undo');
      expect(store.ledger.friends, isEmpty);
      expect(store.ledger.expenses, isEmpty);
    });

    appTest('a plan can come first, with categories to start from', (
      tester,
    ) async {
      final store = await pumpApp(tester);
      await tester.tapText('Or plan this month first');
      expect(find.text('Start with ₹9,000 a month?'), findsOneWidget);
      await tester.tapText('Use this plan');
      expect(store.ledger.categories.map((c) => c.name), [
        'Food', 'Travel', 'Fun', 'Shopping', //
      ]);
      expect(headline('₹1,000 left for today'), findsOneWidget);
    });
  });

  group('adding', () {
    final planned = ledgerWith()
        .withLimit(now, 'travel', 90000)
        .withLimit(now, '', 90000);

    appTest('the month answers before anything is saved', (tester) async {
      final store = await pumpApp(tester, planned);
      expect(headline('₹200 left for today'), findsOneWidget);
      await tester.line('80 auto');
      expect(headline('₹120 left for today'), findsOneWidget);
      expect(find.text('Travel after this'), findsOneWidget);
      expect(find.text('₹820 left'), findsOneWidget);
      await tester.line('380 auto');
      expect(headline('Today’s money is spent'), findsOneWidget);
      expect(store.ledger.expenses, isEmpty);

      await tester.tapText('Cancel');
      expect(headline('₹200 left for today'), findsOneWidget);
    });

    appTest('the keyboard’s done button saves', (tester) async {
      final store = await pumpApp(tester, planned);
      await tester.line('80 auto');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.ledger.expenses.single.categoryId, 'travel');
      expect(find.text('“Auto” added'), findsOneWidget);
    });

    appTest('each part can be corrected with a tap', (tester) async {
      final store = await pumpApp(tester, planned);
      await tester.line('300 auto with rahul');
      await tester.tapText('Travel');
      await tester.tapText('Rent');
      await tester.tapText('With Rahul');
      await tester.tapText('Priya');
      await tester.tapText('With Rahul and Priya');
      await tester.tapText('You paid');
      await tester.tapText('Priya');
      expect(find.text('Priya paid'), findsOneWidget);
      await tester.tapText('Today');
      await tester.tapText('Monday 21');
      // Typing on doesn't undo what was picked.
      await tester.line('330 auto ride with rahul');
      await tester.tapText('Add expense');
      final e = store.ledger.expenses.single;
      expect((e.name, e.amount), ('Auto ride', 33000));
      expect((e.categoryId, e.payerId), ('rent', 'priya'));
      expect(e.parts.keys, [me, 'rahul', 'priya']);
      expect(e.date, DateTime(2026, 12, 21, 14, 5));
    });

    appTest('a name read wrong can be typed again', (tester) async {
      final store = await pumpApp(tester, planned);
      await tester.line('80 xyz');
      await tester.tapText('Xyz');
      await tester.enterText(find.byType(TextField).last, 'Badminton');
      await tester.pumpAndSettle();
      await tester.tapText('Done');
      await tester.tapText('Add expense');
      expect(store.ledger.expenses.single.name, 'Badminton');
    });

    appTest('splits by item, and won’t save one that doesn’t add up', (
      tester,
    ) async {
      final store = await pumpApp(tester, planned);
      await tester.line('235 snacks with Rahul');
      await tester.tapText('Split equally');
      await tester.tapText('By item');
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(fields.evaluate().length - 2), 'Tea');
      await tester.enterText(fields.last, '100');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Rahul'));
      await tester.pumpAndSettle();
      await tester.tapText('Done');
      expect(find.text('₹135 still to assign.'), findsOneWidget);
      await tester.tapText('Finish the split');
      await tester.tapText('Add item');
      await tester.enterText(find.byType(TextField).last, '135');
      await tester.pumpAndSettle();
      // Lifts it clear of the keys for typing sums.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final you = find.widgetWithText(FilterChip, 'You').last;
      await tester.ensureVisible(you);
      await tester.tap(you);
      await tester.pumpAndSettle();
      await tester.tapText('Done');
      await tester.tapText('Add expense');
      final e = store.ledger.expenses.single;
      expect(e.split, SplitMode.items);
      expect(e.shares, {me: 13500, 'rahul': 10000});
    });

    appTest('splits by how many each had', (tester) async {
      final store = await pumpApp(tester, planned);
      await tester.line('400 pizza with Rahul');
      await tester.tapText('Split equally');
      for (var i = 0; i < 3; i++) {
        await tester.tapTip('One more');
      }
      await tester.tapText('By quantity');
      await tester.tapTip('One more for You');
      await tester.tapText('Done');
      await tester.tapText('Add expense');
      final e = store.ledger.expenses.single;
      expect((e.quantity, e.split), (4, SplitMode.quantity));
      expect(e.shares, {me: 10000, 'rahul': 30000});
    });

    appTest('a friend paying you back, or a gift', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(
          expenses: [
            on(20, 'Dinner', 600, people: ['rahul']),
          ],
        ),
      );
      await tester.line('Rahul paid me 200');
      expect(find.text('Rahul owes you ₹300'), findsOneWidget);
      expect(find.text('Rahul owes you ₹100'), findsOneWidget);
      await tester.tapText('It’s a gift, not owed');
      expect(find.text('Rahul gave you'), findsOneWidget);
      await tester.tapText('It’s paying me back');
      await tester.tapText('Record ₹200 received');
      expect(store.ledger.balance('rahul'), 10000);
      expect(store.ledger.incomes, isEmpty);
    });

    appTest('a payment can go toward one expense', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(
          expenses: [
            on(20, 'Dinner', 600, people: ['rahul']),
          ],
        ),
      );
      await tester.line('got 200 from Rahul');
      await tester.tapText('Toward the balance');
      await tester.tapText('Dinner');
      await tester.tapText('Done');
      expect(find.text('For Dinner'), findsOneWidget);
      await tester.tapText('Record ₹200 received');
      expect(store.ledger.payments.single.settles, {'12-20-Dinner': 20000});
    });

    appTest('your usuals are one tap', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(21, 'Lunch', 150), on(22, 'Lunch', 160)]),
      );
      await tester.tapText('What did you spend?');
      expect(find.text('Your usuals around now'), findsOneWidget);
      await tester.tapText('Lunch');
      await tester.tapText('Add expense');
      expect(store.ledger.expenses.last.amount, 16000);
      expect(store.ledger.expenses, hasLength(3));
    });

    appTest('a failed save keeps what was typed', (tester) async {
      final storage = _FailingStorage();
      final store = await pumpApp(tester, null, null, storage);
      storage.failing = true;
      await tester.line('80 auto');
      await tester.tapText('Add expense');
      expect(find.text('Couldn’t save. Please try again.'), findsOneWidget);
      expect(store.ledger.expenses, isEmpty);
      storage.failing = false;
      await tester.tapText('Add expense');
      expect(store.ledger.expenses, hasLength(1));
    });
  });

  group('finding and changing', () {
    appTest('words without an amount search, and a result opens', (
      tester,
    ) async {
      final store = await pumpApp(
        tester,
        ledgerWith(
          expenses: [
            on(5, 'Dinner', 600, people: ['rahul']),
            on(6, 'Dinner', 100),
            on(7, 'Tea', 20),
          ],
        ),
      );
      await tester.line('dinner');
      expect(find.text('2 matches, ₹400 your share'), findsOneWidget);
      await tester.tapText('₹300');
      expect(find.text('Edit expense'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Dinner'), 'Feast');
      await tester.enterText(find.widgetWithText(TextField, '600'), '700-100');
      await tester.pumpAndSettle();
      await tester.tapText('Save changes');
      expect(store.ledger.expense('12-5-Dinner')!.name, 'Feast');
      expect(store.ledger.expense('12-5-Dinner')!.amount, 60000);
      expect(find.text('1 match, ₹100 your share'), findsOneWidget);
    });

    appTest('deleting can be undone', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(22, 'Dinner', 600)]),
      );
      await tester.tapText('Dinner');
      await tester.tapText('Delete this');
      expect(store.ledger.expenses, isEmpty);
      expect(
        find.text('Nothing yet this month. Type what you spend below.'),
        findsOneWidget,
      );
      await tester.tapText('Undo');
      expect(store.ledger.expenses, hasLength(1));
    });

    appTest('only looking changes nothing, and asks nothing', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(22, 'Dinner', 600)]),
      );
      await tester.tapText('Dinner');
      await tester.tapText('Done');
      expect(find.text('Edit expense'), findsNothing);
      expect(store.undoLabel, isNull);
    });

    appTest('leaving with changes asks first', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(22, 'Dinner', 600)]),
      );
      await tester.tapText('Dinner');
      await tester.enterText(find.widgetWithText(TextField, '600'), '700');
      await tester.pumpAndSettle();
      await tester.tapText('Cancel');
      await tester.tapText('Keep editing');
      expect(find.text('Edit expense'), findsOneWidget);
      await tester.tapText('Cancel');
      await tester.tapText('Discard');
      expect(find.text('Edit expense'), findsNothing);
      expect(store.ledger.expenses.single.amount, 60000);
    });

    appTest('More undoes the last change', (tester) async {
      final store = await pumpApp(tester, ledgerWith());
      await tester.line('80 auto');
      await tester.tapText('Add expense');
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await tester.more('Undo the last change');
      expect(store.ledger.expenses, isEmpty);
      expect(find.text('Undid: “Auto” added'), findsOneWidget);
    });
  });

  group('Month', () {
    final outing = [
      on(19, 'Movie', 600, hour: 18, people: ['rahul', 'priya']),
      on(
        19,
        'Dinner',
        900,
        hour: 20,
        people: ['priya', 'rahul'],
        payer: 'priya',
      ),
      on(19, 'Bus', 40, category: 'travel'),
    ];

    appTest('folds one evening out into one row', (tester) async {
      await pumpApp(tester, ledgerWith(expenses: outing));
      expect(
        find.text('Saturday evening with Priya and Rahul'),
        findsOneWidget,
      );
      expect(find.text('Movie, Dinner'), findsOneWidget);
      expect(find.text('₹500'), findsOneWidget);
      expect(find.widgetWithText(RecordRow, 'Movie'), findsNothing);
      await tester.tapText('Saturday evening with Priya and Rahul');
      await tester.reveal(find.widgetWithText(RecordRow, 'Movie'));
      expect(find.text('₹900 in all, Priya paid'), findsOneWidget);
    });

    appTest('groups by category and by person', (tester) async {
      final ledger =
          ledgerWith(
            expenses: [
              ...outing,
              on(3, 'Fees', 90000, category: 'fees'),
            ],
          ).put(
            category: const Category(id: 'fees', name: 'Fees', counted: false),
          );
      await pumpApp(tester, ledger);
      expect(headline('₹540 spent in December'), findsOneWidget);
      await tester.tapText('Category');
      expect(find.text('93% of the month'), findsOneWidget);
      await tester.tapText('Travel');
      expect(find.widgetWithText(RecordRow, 'Bus'), findsOneWidget);
      await tester.reveal(find.text('Not counted in your spending'));
      expect(find.widgetWithText(RecordRow, 'Fees'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'People'));
      await tester.pumpAndSettle();
      expect(find.text('Just you'), findsOneWidget);
      expect(find.text('With Rahul'), findsOneWidget);
    });

    appTest('a day tapped shows what it took', (tester) async {
      await pumpApp(tester, ledgerWith(expenses: outing));
      await tester.tapDay(19);
      expect(find.text('Saturday 19'), findsOneWidget);
      expect(find.text('₹540 spent'), findsOneWidget);
      expect(find.byType(RecordRow), findsNWidgets(3));
      await tester.tapDay(18);
      expect(find.text('Nothing recorded on this day.'), findsOneWidget);
      await tester.tapTip('Back to the whole month');
      expect(find.text('Moments'), findsOneWidget);
    });

    appTest('goes back to earlier months, as far as there are any', (
      tester,
    ) async {
      await pumpApp(
        tester,
        ledgerWith(expenses: [on(5, 'Rent', 500, month: 11), ...outing]),
      );
      await tester.tapTip('Previous month');
      expect(headline('₹500 spent in November'), findsOneWidget);
      expect(find.widgetWithText(RecordRow, 'Rent'), findsOneWidget);
      final back = find.ancestor(
        of: find.byIcon(Icons.chevron_left),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(back).onPressed, isNull);
      await tester.tapTip('Next month');
      expect(headline('₹540 spent in December'), findsOneWidget);
    });

    appTest('money set aside for a day shrinks the others', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith().withLimit(now, '', 180000),
      );
      expect(headline('₹200 left for today'), findsOneWidget);
      await tester.tapDay(31);
      for (var i = 0; i < 9; i++) {
        // Quicker than each save, as thumbs are.
        await tester.tap(
          find.byWidgetPredicate(
            (w) => w is Icon && w.semanticLabel == 'Set ₹100 more',
          ),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('₹900 set aside'), findsOneWidget);
      expect(headline('₹100 left for today'), findsOneWidget);
      expect(store.ledger.aside(DateTime(2026, 12, 31))!.amount, 90000);

      await tester.tapText('₹900 set aside');
      await tester.enterText(find.byType(TextField).last, 'New Year’s Eve');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Set aside'));
      await tester.pumpAndSettle();
      expect(find.text('₹900 set aside for New Year’s Eve'), findsOneWidget);
      await tester.tapText('Plan');
      await tester.reveal(find.text('New Year’s Eve'));

      // The taps on plus undo as one.
      await store.undo();
      await store.undo();
      expect(store.ledger.asides, isEmpty);
    });

    List<Expense> trip() => [
      on(12, 'Bus', 300, hour: 7, people: ['rahul', 'priya']),
      on(12, 'Hostel', 900, people: ['rahul', 'priya']),
      on(13, 'Scooter', 600, people: ['rahul', 'priya']),
      on(13, 'Lunch', 300, hour: 14, people: ['rahul', 'priya']),
    ];

    appTest('offers to keep a trip together', (tester) async {
      final store = await pumpApp(tester, ledgerWith(expenses: trip()));
      expect(find.text('These 4 look like one trip'), findsOneWidget);
      // A name that is taken can't be used twice.
      await tester.enterText(find.byType(TextField), 'goa trip');
      await tester.pumpAndSettle();
      expect(
        find.text('You already have a group called “goa trip”.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Pondy');
      await tester.pumpAndSettle();
      await tester.tapText('Keep together');
      final group = store.ledger.bills.last;
      expect(group.name, 'Pondy');
      expect(store.ledger.expenses.every((e) => e.billId == group.id), isTrue);
      expect(find.text('These 4 look like one trip'), findsNothing);
      expect(find.text('4 expenses with Rahul and Priya'), findsOneWidget);
    });

    appTest('doesn’t offer again once told it wasn’t one', (tester) async {
      final store = await pumpApp(tester, ledgerWith(expenses: trip()));
      await tester.tapText('Not a trip');
      expect(find.text('These 4 look like one trip'), findsNothing);
      expect(store.ledger.expenses.every((e) => e.loose), isTrue);
    });

    appTest('screen readers can step through the days', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(tester, ledgerWith(expenses: outing));
      final bars = find.bySemanticsLabel('Look at a day');
      expect(
        tester.getSemantics(bars),
        isSemantics(
          isSlider: true,
          value: 'Wednesday 23 December, ₹0 spent',
          hasIncreaseAction: true,
          hasDecreaseAction: true,
        ),
      );
      semantics.dispose();
    });
  });

  group('Plan', () {
    final ledger = ledgerWith(
      expenses: [on(3, 'Bus', 1200, category: 'travel')],
    ).withLimit(now, 'travel', 100000).withLimit(now, '', 200000);

    appTest('starts from what you usually spend', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(
          expenses: [
            on(3, 'Bus', 840, month: 11, category: 'travel'),
            on(4, 'Haircut', 200, month: 11),
          ],
        ),
      );
      await tester.tapText('Plan');
      await tester.tapText('Plan this month');
      expect(find.text('Start with ₹1,100 a month?'), findsOneWidget);
      expect(find.textContaining('you spent in November'), findsOneWidget);
      await tester.tapText('₹900');
      await tester.enterText(find.byType(TextField), '1500');
      await tester.pumpAndSettle();
      await tester.tapText('Done');
      expect(find.text('Start with ₹1,700 a month?'), findsOneWidget);
      await tester.tapText('Use this plan');
      expect(store.ledger.limitsFor(now), {'travel': 150000, '': 20000});
      expect(find.text('₹1,700 for December'), findsOneWidget);
    });

    appTest('covers a category that went over from one with room', (
      tester,
    ) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('Plan');
      expect(find.text('Travel went ₹200 over'), findsOneWidget);
      await tester.tapText('Move ₹200 from Everything else');
      expect(store.ledger.limitsFor(now), {'travel': 120000, '': 180000});
      expect(find.text('Travel went ₹200 over'), findsNothing);
      // Next month goes back to the plan.
      expect(store.ledger.limitsFor(DateTime(2027)), {
        'travel': 100000,
        '': 200000,
      });
    });

    appTest('a limit can be changed, or taken out', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('Plan');
      await tester.tapText('Everything else');
      final slider = find.byType(Slider);
      await tester.reveal(slider);
      await tester.drag(slider, const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(store.ledger.limitsFor(now)![''], 500000);
      await tester.tapText('Everything else');
      await tester.tapText('Travel');
      await tester.tapText('Take out of the plan');
      expect(store.ledger.limitsFor(now), {'': 500000});
    });

    appTest('a category can be added to it', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('Plan');
      await tester.tapText('Add a category to the plan');
      expect(find.text('Rent'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Travel'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Gym');
      await tester.pumpAndSettle();
      await tester.tapText('New category “Gym”');
      await tester.enterText(find.byType(TextField), '800');
      await tester.pumpAndSettle();
      await tester.tapText('Done');
      final gym = store.ledger.categories.last;
      expect(gym.name, 'Gym');
      expect(store.ledger.limitsFor(now)![gym.id], 80000);
    });

    appTest('shows what came in', (tester) async {
      await pumpApp(
        tester,
        ledger.put(
          income: Income(id: 'i', from: 'Mom', amount: 500000, date: now),
        ),
      );
      await tester.tapText('Plan');
      await tester.reveal(find.text('Mom gave you'));
      expect(find.text('₹5,000 came in'), findsOneWidget);
    });
  });

  group('People', () {
    final ledger = ledgerWith(
      expenses: [
        on(5, 'Movie', 600, people: ['rahul']),
        on(6, 'Hostel', 400, people: ['rahul'], bill: 'goa'),
        on(7, 'Dinner', 200, people: ['priya'], payer: 'priya'),
      ],
    );

    appTest('says where you stand in one sentence', (tester) async {
      await pumpApp(tester, ledger);
      await tester.tapText('People');
      expect(
        find.text('₹500 is coming back to you, and you owe ₹100'),
        findsOneWidget,
      );
    });

    appTest('settles up in a tap, in every group', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('People');
      await tester.tapText('Rahul');
      expect(find.text('Rahul owes you ₹500'), findsOneWidget);
      await tester.tapText('They paid me ₹500');
      expect(find.text('You and Rahul are settled up'), findsOneWidget);
      expect(store.ledger.balance('rahul', billId: 'goa'), 0);
      expect(store.ledger.balance('rahul', billId: generalBill), 0);
      await tester.tapText('Undo');
      expect(find.text('Rahul owes you ₹500'), findsOneWidget);
    });

    appTest('a different amount starts the line for you', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('People');
      await tester.tapText('Priya');
      expect(find.text('I paid ₹100'), findsOneWidget);
      await tester.tapText('A different amount');
      await tester.line('Paid Priya 60');
      await tester.tapText('Record ₹60 sent');
      expect(store.ledger.balance('priya'), -4000);
    });

    appTest('copies a reminder that adds up', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      await pumpApp(tester, ledger);
      await tester.tapText('People');
      await tester.tapText('Rahul');
      await tester.tapText('Copy this reminder');
      expect(
        copied,
        'Hi Rahul! Here’s what’s still open between us: Movie ₹300 and '
        'Hostel ₹200. That’s ₹500 in all. No rush!',
      );
      expect(find.text('Reminder copied'), findsOneWidget);
    });

    appTest('friends can be added, renamed and removed', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('People');
      await tester.tapText('Add a friend');
      await tester.enterText(find.byType(TextField), 'rahul');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add friend'));
      await tester.pumpAndSettle();
      expect(
        find.text('You already have a friend called “rahul”.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Kabir');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add friend'));
      await tester.pumpAndSettle();
      await tester.tapText('Kabir');
      await tester.tapTip('Show menu');
      await tester.tapText('Rename');
      await tester.enterText(find.byType(TextField), 'Kabir S');
      await tester.pumpAndSettle();
      await tester.tapText('Save name');
      expect(find.text('You and Kabir S are settled up'), findsOneWidget);
      await tester.tapTip('Show menu');
      await tester.tapText('Remove friend');
      expect(store.ledger.friends.map((f) => f.name), ['Rahul', 'Priya']);
      expect(find.text('Add a friend'), findsOneWidget);
    });

    appTest('someone in an expense can’t be removed', (tester) async {
      final store = await pumpApp(tester, ledger);
      await tester.tapText('People');
      await tester.tapText('Rahul');
      await tester.tapTip('Show menu');
      await tester.tapText('Remove friend');
      expect(find.textContaining('can’t be removed'), findsOneWidget);
      expect(store.ledger.friends, hasLength(2));
    });
  });

  group('More', () {
    appTest('a group takes expenses, and gives them up with it', (
      tester,
    ) async {
      final store = await pumpApp(tester, ledgerWith());
      await tester.more('Groups and trips');
      await tester.tapText('New group');
      await tester.enterText(find.byType(TextField), 'Flat');
      await tester.pumpAndSettle();
      await tester.tapText('Create group');
      // Straight to it, ready for its first expense.
      await tester.tapText('Add to this group');
      await tester.enterText(find.byType(TextField), '900 gas with Rahul');
      await tester.pumpAndSettle();
      expect(find.text('In Flat'), findsOneWidget);
      await tester.tapText('Add expense');
      expect(find.text('₹900 spent on 1 expense.'), findsOneWidget);
      await tester.tapTip('Show menu');
      await tester.tapText('Delete group');
      expect(store.ledger.expenses, isEmpty);
      expect(find.text('Goa trip'), findsOneWidget);
      await tester.tapText('Undo');
      expect(store.ledger.expenses, hasLength(1));
      expect(find.text('Flat'), findsOneWidget);
    });

    appTest('categories can be added, edited and deleted', (tester) async {
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(3, 'Bus', 100, category: 'travel')]),
      );
      await tester.more('Categories');
      await tester.tapText('New category');
      await tester.enterText(find.byType(TextField), 'Fees');
      await tester.pumpAndSettle();
      await tester.tapText('No, leave it out');
      await tester.tapText('Add category');
      expect(store.ledger.categories.last.counted, isFalse);
      await tester.tapText('Travel');
      expect(find.text('₹100 on Travel in December.'), findsOneWidget);
      await tester.tapTip('Show menu');
      await tester.tapText('Delete category');
      expect(store.ledger.expenses.single.categoryId, isNull);
      expect(find.text('New category'), findsOneWidget);
    });

    appTest('backs up to Google, and says how it went', (tester) async {
      final account = FakeAccount();
      final store = await pumpApp(
        tester,
        ledgerWith(expenses: [on(3, 'Bus', 100)]),
        account,
      );
      account.failure = const SignInFailure('Couldn’t sign in.');
      await tester.more('Back up to Google');
      Navigator.of(tester.element(find.text('Export'))).pop();
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t sign in.'), findsOneWidget);
      account.failure = null;
      await tester.more('Back up to Google');
      expect(find.text('someone@example.com'), findsOneWidget);
      await tester.tapText('Backed up to Google');
      await tester.tapText('Sign out');
      expect(account.state, SyncState.signedOut);
      expect(store.ledger.expenses, hasLength(1));
    });

    appTest('a failed backup is flagged, and can be tried again', (
      tester,
    ) async {
      final account = FakeAccount()..state = SyncState.failed;
      await pumpApp(tester, ledgerWith(), account);
      expect(find.byTooltip('More. Backup needs a look'), findsOneWidget);
      await tester.more('Couldn’t back up');
      expect(account.state, SyncState.synced);
    });

    appTest('a fresh install offers to restore', (tester) async {
      final account = FakeAccount();
      await pumpApp(tester, null, account);
      await tester.tapText('Restore from Google');
      expect(account.state, SyncState.synced);
      expect(find.text('Restore from Google'), findsNothing);
    });

    appTest('without Firebase there is no backup row', (tester) async {
      await pumpApp(tester, ledgerWith());
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Back up to Google'), findsNothing);
    });
  });

  appTest('an unreadable save shows an error and can retry', (tester) async {
    final storage = MemoryStorage('{broken');
    await pumpApp(tester, null, null, storage);
    expect(find.text('Your records couldn’t be opened'), findsOneWidget);
    storage.json = jsonEncode(ledgerWith().toJson());
    await tester.tapText('Try again');
    expect(find.text('What did you spend?'), findsOneWidget);
  });

  appTest('each tab has an icon, filled in while you are on it', (
    tester,
  ) async {
    await pumpApp(tester, ledgerWith());
    expect(find.byIcon(Icons.calendar_today), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pie_chart_outline));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pie_chart), findsOneWidget);
    expect(find.text('Know what’s left for today'), findsOneWidget);
  });

  appTest('back goes to Month before it leaves', (tester) async {
    await pumpApp(tester, ledgerWith());
    await tester.tapText('People');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(DayBars).hitTestable(), findsOneWidget);
  });

  group('fits', () {
    final ledger =
        ledgerWith(
              expenses: [
                on(
                  5,
                  'A long name for an expense that goes on',
                  123456,
                  people: ['rahul'],
                ),
                on(
                  6,
                  'Tea',
                  20,
                  people: ['priya'],
                  payer: 'priya',
                  bill: 'goa',
                ),
                on(7, 'Bus', 90000, category: 'travel'),
              ],
            )
            .withLimit(now, 'travel', 100000)
            .withLimit(now, '', 90000000)
            .setAside(
              DateTime(2026, 12, 30),
              100000,
              note: 'A birthday with a long name',
            );

    Future<void> tour(WidgetTester tester) async {
      await pumpApp(tester, ledger);
      for (final lens in ['Category', 'People', 'Moments']) {
        await tester.reveal(find.text(lens));
        await tester.tap(find.text(lens).hitTestable().first);
        await tester.pumpAndSettle();
      }
      await tester.line('900 snacks with Rahul and Priya');
      await tester.tapText('Split equally');
      await tester.tapText('By amount');
      await tester.tapText('Done');
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tapText('Discard');
      await tester.tap(find.text('Plan'));
      await tester.pumpAndSettle();
      await tester.tapText('Travel');
      await tester.tap(find.text('People').last);
      await tester.pumpAndSettle();
      await tester.tapText('Rahul');
      await tester.reveal(find.text('How it adds up'));
      expect(tester.takeException(), isNull);
    }

    for (final (name, size, scale) in [
      ('a small phone at twice the text size', const Size(320, 568), 2.0),
      ('a phone on its side', const Size(700, 340), 1.0),
      ('a tablet', const Size(1000, 1300), 1.0),
    ]) {
      appTest(name, (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tour(tester);
      });
    }

    appTest('the line above an open keyboard', (tester) async {
      tester.view
        ..physicalSize = const Size(700, 340)
        ..devicePixelRatio = 1
        ..viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.reset);
      await pumpApp(tester, ledger);
      await tester.tap(find.text('What did you spend?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '900 snacks with Rahul');
      await tester.pumpAndSettle();
      expect(find.text('Add expense').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

/// Refuses to write while [failing].
class _FailingStorage extends MemoryStorage {
  bool failing = false;

  @override
  Future<void> write(String json) async {
    if (failing) throw StateError('disk full');
    await super.write(json);
  }
}

class FakeAccount extends Account {
  @override
  SyncState state = SyncState.signedOut;

  /// When set, signing in throws it.
  SignInFailure? failure;

  @override
  String? get email =>
      state == SyncState.signedOut ? null : 'someone@example.com';

  @override
  Future<bool> signIn() async {
    if (failure case final failure?) throw failure;
    state = SyncState.synced;
    notifyListeners();
    return true;
  }

  @override
  Future<void> signOut() async {
    state = SyncState.signedOut;
    notifyListeners();
  }

  @override
  Future<void> retry() async {
    state = SyncState.synced;
    notifyListeners();
  }
}
