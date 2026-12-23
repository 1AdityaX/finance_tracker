import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:finance_tracker/bank/assistant.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory own, shared;
  final model = List.generate(5000, (i) => i % 251);
  var picked = <int>[];
  final sha = '${sha256.convert(model)}';

  setUp(() {
    own = Directory.systemTemp.createTempSync('own');
    shared = Directory.systemTemp.createTempSync('shared');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('between/files'), (
          call,
        ) async {
          if (call.method == 'keepFile') {
            final name = (call.arguments as Map)['name'] as String;
            return (File('${own.path}/$name')..writeAsBytesSync(picked)).path;
          }
          return {
            'folders': [own.path, shared.path],
            'sdk': 36,
            'arm64': true,
          };
        });
  });
  tearDown(() {
    own.deleteSync(recursive: true);
    shared.deleteSync(recursive: true);
  });
  void put(Directory folder, List<int> bytes) =>
      File('${folder.path}/$assistantFile').writeAsBytesSync(bytes);

  test('brings in a model put on the phone, even when asked twice', () async {
    put(shared, model);
    final one = Assistant(sha: sha);
    final two = Assistant(sha: sha);
    await Future.wait([one.look(), two.look(), one.look()]);
    expect(one.state, AssistantState.ready);
    expect(two.state, AssistantState.ready);
    expect(File('${own.path}/$assistantFile').readAsBytesSync(), model);
  });

  test('refuses any other file, wherever it is', () async {
    put(shared, [...model, 0]);
    put(own, [0, ...model]);
    final assistant = Assistant(sha: sha);
    await assistant.look();
    expect(assistant.state, AssistantState.missing);
    expect(assistant.problem, contains('isn’t the assistant’s file'));
    expect(File('${own.path}/$assistantFile.part').existsSync(), isFalse);
  });

  test('checks again when its own copy has changed', () async {
    put(own, model);
    final first = Assistant(sha: sha);
    await first.look();
    expect(first.state, AssistantState.ready);
    put(own, [...model, 0]);
    final second = Assistant(sha: sha);
    await second.look();
    expect(second.state, AssistantState.missing);
  });

  test('uses nothing when no model is set for this version', () async {
    put(shared, model);
    final assistant = Assistant(sha: '');
    await assistant.look();
    expect(assistant.state, AssistantState.missing);
  });

  test('a wrong pick never takes the place of the checked model', () async {
    put(own, model);
    final assistant = Assistant(sha: sha);
    await assistant.look();
    picked = [...model, 0];
    await assistant.choose();
    expect(assistant.problem, contains('isn’t the assistant’s file'));
    expect(File('${own.path}/$assistantFile').readAsBytesSync(), model);
    picked = model;
    await assistant.choose();
    expect(assistant.state, AssistantState.ready);
    expect(own.listSync(), hasLength(2)); // The model and its mark.
  });

  test('clears copies left half done long ago', () async {
    final old = File('${own.path}/$assistantFile.1.picked.part')
      ..writeAsBytesSync(model)
      ..setLastModifiedSync(DateTime(2020));
    final current = File('${own.path}/$assistantFile.2.picked')
      ..writeAsBytesSync(model);
    await Assistant(sha: sha).look();
    expect(old.existsSync(), isFalse);
    expect(current.existsSync(), isTrue);
  });
}
