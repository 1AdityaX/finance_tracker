import 'dart:io';

import 'package:finance_tracker/bank/assistant.dart';
import 'package:finance_tracker/bank/sorting.dart';
import 'package:finance_tracker/data/store.dart';
import 'package:finance_tracker/screens/statement_screen.dart';
import 'package:finance_tracker/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';
import 'told_test.dart' show Echo;

Future<Store> pumpScreen(
  WidgetTester tester, {
  Reader? reader = const Echo(),
  List<int>? file,
}) async {
  final store = Store(MemoryStorage());
  await store.load();
  await store.save(ledgerWith(), 'start');
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: StatementScreen(
        store: store,
        reader: reader,
        pick: () async => Uint8List.fromList(
          file ?? File('test/fixtures/statement.xls').readAsBytesSync(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

extension on WidgetTester {
  Future<void> tapText(String text) async {
    final finder = find.text(text);
    if (finder.hitTestable().evaluate().isEmpty) {
      await scrollUntilVisible(
        finder,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await ensureVisible(finder.last);
      await pumpAndSettle();
    }
    await tap(finder.hitTestable().last);
    await pumpAndSettle();
  }

  Future<void> say(String text) async {
    await enterText(find.byType(TextField), text);
    await tap(find.byTooltip('Send'));
    await pumpAndSettle();
  }
}

void main() {
  testWidgets('sorts a statement by saying what things were', (tester) async {
    final store = await pumpScreen(tester);
    await tester.tapText('Choose a statement');
    expect(find.text('6 to sort'), findsOneWidget);
    expect(find.textContaining('Every balance adds up'), findsOneWidget);
    expect(find.textContaining('2 cancelled out'), findsOneWidget);

    await tester.say('2 > bought: lunch; with Priya');
    expect(find.text('Got one.'), findsOneWidget);
    expect(find.text('5 to sort'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tapText('Save 1');
    final e = store.ledger.expenses.single;
    expect((e.name, e.amount, e.id), ('Lunch', 31500, 'hdfc-0000633600000002'));
    expect(find.text('5 to sort'), findsOneWidget);
    await tester.tapText('Undo');
    expect(store.ledger.expenses, isEmpty);
  });

  testWidgets('what isn’t followed stays, to say another way', (tester) async {
    await pumpScreen(tester);
    await tester.tapText('Choose a statement');
    await tester.say('blah');
    expect(find.textContaining('didn’t follow'), findsOneWidget);
    expect(find.text('blah'), findsOneWidget);
  });

  testWidgets('someone new can be added from the question', (tester) async {
    final store = await pumpScreen(tester);
    await tester.tapText('Choose a statement');
    await tester.say('2 > bought: lunch; with kabir');
    await tester.tapText('Add Kabir');
    expect(store.ledger.friends.last.name, 'Kabir');
    expect(find.text('Save 1'), findsOneWidget);
  });

  testWidgets('works by tapping alone, without the model', (tester) async {
    final store = await pumpScreen(tester, reader: null);
    await tester.tapText('Choose a statement');
    expect(find.byType(TextField), findsNothing);
    await tester.tapText('Swiggy');
    await tester.enterText(find.byType(TextField), 'Burgers');
    await tester.tapText('Just you');
    await tester.tapText('Rahul');
    await tester.tapText('Done');
    expect(find.text('With Rahul'), findsOneWidget);
    await tester.tapText('That’s it');
    await tester.tapText('Save 1');
    expect(store.ledger.expenses.single.name, 'Burgers');
    expect(store.ledger.expenses.single.parts, hasLength(2));
  });

  testWidgets('leaving with something unsaved asks first', (tester) async {
    await pumpScreen(tester);
    await tester.tapText('Choose a statement');
    await tester.say('2 > skip');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tapText('Keep sorting');
    expect(find.text('5 to sort'), findsOneWidget);
  });

  testWidgets('a file it can’t read says why', (tester) async {
    await pumpScreen(tester, file: '%PDF-1.7 x'.codeUnits);
    await tester.tapText('Choose a statement');
    expect(find.textContaining('This is a PDF'), findsOneWidget);
  });

  testWidgets('fits a small phone at twice the text size', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester);
    await tester.tapText('Choose a statement');
    await tester.say('2 > bought: lunch; with kabir\n3 > skip');
    await tester.tapText('Swiggy');
    expect(tester.takeException(), isNull);
  });

  group('the model file', () {
    late Directory folder;
    late Directory shared;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('assistant');
      shared = Directory.systemTemp.createTempSync('shared');
    });
    tearDown(() {
      folder.deleteSync(recursive: true);
      shared.deleteSync(recursive: true);
    });

    Future<Assistant> look(
      WidgetTester tester, {
      required String sha,
      int sdk = 36,
    }) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('between/files'),
        (call) async => {
          'folders': [folder.path, shared.path],
          'sdk': sdk,
          'arm64': true,
        },
      );
      final assistant = Assistant(sha: sha);
      await tester.runAsync(assistant.look);
      return assistant;
    }

    // Of "model".
    const good =
        '9372c470eeadd5ecd9c3c74c2b3cb633f8e2f2fad799250a0f70d652b6b825e4';

    testWidgets('is used only when it is ours', (tester) async {
      expect((await look(tester, sha: good)).state, AssistantState.missing);
      final file = File('${folder.path}/$assistantFile')
        ..writeAsStringSync('model');
      expect((await look(tester, sha: good)).state, AssistantState.ready);
      file.writeAsStringSync('another model');
      final wrong = await look(tester, sha: good);
      expect(wrong.state, AssistantState.missing);
      expect(wrong.problem, contains('isn’t the assistant’s file'));
    });

    testWidgets('is brought in from where others could change it', (
      tester,
    ) async {
      final left = File('${shared.path}/$assistantFile')
        ..writeAsStringSync('not ours');
      expect((await look(tester, sha: good)).state, AssistantState.missing);
      expect(folder.listSync(), isEmpty);
      left.writeAsStringSync('model');
      expect((await look(tester, sha: good)).state, AssistantState.ready);
      // From then on only the copy inside counts.
      left.writeAsStringSync('swapped');
      expect((await look(tester, sha: good)).state, AssistantState.ready);
      expect(File('${folder.path}/$assistantFile').readAsStringSync(), 'model');
    });

    testWidgets('isn’t offered on phones that can’t run it', (tester) async {
      final old = await look(tester, sha: good, sdk: 27);
      expect(old.state, AssistantState.unsupported);
    });
  });
}
