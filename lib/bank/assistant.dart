import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:llamadart/llamadart.dart';

import 'sorting.dart';
import 'told.dart';

/// What the model was taught to be told first. Changing a word of it means
/// training again: see `tool/assistant`.
const assistantTask =
    'Turn what was said about numbered bank lines into instructions.';

/// The only model file the app will load: ours, whole and unchanged. A model
/// file is read by native code, so one from anywhere else isn't trusted.
const assistantFile = 'between-assistant-1.gguf';
const assistantSha256 =
    'e2d3464879a16b1014c00f241d74ecd3c007c03b52c91978238b0ac5218cecc2';

enum AssistantState {
  /// Still looking.
  checking,

  /// This phone can't run it.
  unsupported,

  /// The model isn't on the phone.
  missing,

  /// Being copied or checked.
  preparing,
  ready,
}

/// The language model that turns what is said about bank lines into
/// instructions. It runs on the phone: nothing said is sent anywhere, and it
/// is never shown the statement itself.
class Assistant extends ChangeNotifier implements Reader {
  Assistant({this.sha = assistantSha256});

  static const _channel = MethodChannel('between/files');
  final String sha;

  AssistantState get state => _state;
  AssistantState _state = AssistantState.checking;

  /// Why the last file couldn't be used.
  String? get problem => _problem;
  String? _problem;

  String? _path;
  LlamaEngine? _engine;
  Future<LlamaEngine>? _loading;
  Timer? _idle;
  bool _gone = false;

  void _set(AssistantState state, [String? problem]) {
    _state = state;
    _problem = problem;
    if (!_gone) notifyListeners();
  }

  /// Looks for the model on this phone.
  Future<void> look() async {
    try {
      final device = (await _channel.invokeMapMethod<String, Object?>(
        'device',
      ))!;
      // What the model runs on is built for these.
      if (device['arm64'] != true || (device['sdk']! as int) < 28) {
        return _set(AssistantState.unsupported);
      }
      final [own, ...others] = (device['folders']! as List).cast<String>();
      final file = File('$own/$assistantFile');
      _tidy(own);
      if (file.existsSync() && await _trust(file.path)) return;
      // One put on the phone by a computer. Other apps may be able to change
      // it there, so it is brought in first, and only that copy is checked
      // and used.
      for (final folder in others) {
        final found = File('$folder/$assistantFile');
        if (!found.existsSync()) continue;
        _set(AssistantState.preparing);
        final ours = await (_copying ??= _bringIn(
          found,
          file.path,
        ).whenComplete(() => _copying = null));
        if (ours) return _use(file.path);
        _problem = _notOurs;
      }
      _set(AssistantState.missing, _problem);
    } on MissingPluginException {
      _set(AssistantState.unsupported);
    } on Object {
      _set(AssistantState.missing);
    }
  }

  /// Clears copies left half done when the app was closed.
  static void _tidy(String folder) {
    final before = DateTime.now().subtract(const Duration(hours: 1));
    for (final file in Directory(folder).listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name.startsWith(assistantFile) &&
          (name.endsWith('.part') || name.endsWith('.picked')) &&
          file.lastModifiedSync().isBefore(before)) {
        file.deleteSync();
      }
    }
  }

  /// The copying under way, shared so that leaving the screen and coming back
  /// meanwhile doesn't have two writing the same file.
  static Future<bool>? _copying;

  /// Copies [found] to [path] if it is the model.
  Future<bool> _bringIn(File found, String path) async {
    final part = await found.copy('$path.part');
    final ours = await _isOurs(part.path);
    ours ? part.renameSync(path) : part.deleteSync();
    return ours;
  }

  /// Asks for the model file and keeps a copy. The copy has a name of its own
  /// until it is checked, so the file the engine loads is never one that
  /// wasn't.
  Future<void> choose() async {
    _set(AssistantState.preparing);
    try {
      final now = DateTime.now().microsecondsSinceEpoch;
      final picked = await _channel.invokeMethod<String>('keepFile', {
        'name': '$assistantFile.$now.picked',
      });
      if (picked == null) return _set(AssistantState.missing);
      if (await _isOurs(picked)) {
        final path = '${File(picked).parent.path}/$assistantFile';
        File(picked).renameSync(path);
        return _use(path);
      }
      File(picked).deleteSync();
      _set(AssistantState.missing, _notOurs);
    } on Object {
      _set(AssistantState.missing, 'Couldn’t copy that file.');
    }
  }

  /// Whether the file at [path], in the app's own folder, is the model,
  /// noting it when it is. A mark beside it saves checking hundreds of
  /// megabytes every time.
  Future<bool> _trust(String path) async {
    final mark = File('$path.ok');
    if (!mark.existsSync() || mark.readAsStringSync() != _stamp(path)) {
      _set(AssistantState.preparing);
      if (!await _isOurs(path)) {
        _problem = _notOurs;
        return false;
      }
    }
    _use(path);
    return true;
  }

  String _stamp(String path) {
    final FileStat(:size, :modified) = File(path).statSync();
    return '$sha $size ${modified.millisecondsSinceEpoch}';
  }

  /// Takes the file at [path], which has been checked.
  void _use(String path) {
    File('$path.ok').writeAsStringSync(_stamp(path));
    _path = path;
    _set(AssistantState.ready);
  }

  static const _notOurs = 'That isn’t the assistant’s file for this version.';

  Future<bool> _isOurs(String path) async =>
      sha.isNotEmpty && await compute(_hash, path) == sha;

  static Future<String> _hash(String path) async =>
      '${await sha256.bind(File(path).openRead()).first}';

  Future<LlamaEngine> _load() => _loading ??= () async {
    final engine = await LlamaEngine.load(
      LlamaModel(ModelSource.path(_path!)),
      params: const ModelParams(
        device: ComputeDevice.cpu,
        gpuLayers: 0,
        contextSize: 1024,
        // Two fast cores do the writing; more only wait for the slow ones.
        numberOfThreads: 2,
        numberOfThreadsBatch: 4,
      ),
    );
    return _engine = engine;
  }();

  /// Loads the model ahead of the first question.
  void warmUp() {
    if (_state == AssistantState.ready) {
      unawaited(_load().then((_) => _rest(), onError: (_) => _loading = null));
    }
  }

  @override
  Future<String> read(String said) async {
    _idle?.cancel();
    final LlamaEngine engine;
    try {
      engine = await _load();
    } on Object {
      _loading = null;
      rethrow;
    }
    final out = StringBuffer();
    // Long messages are cut where the model's memory would run out.
    final text = said.length > 900 ? said.substring(0, 900) : said;
    try {
      await for (final chunk in engine.create(
        [
          const LlamaChatMessage.fromText(
            role: LlamaChatRole.system,
            text: assistantTask,
          ),
          LlamaChatMessage.fromText(role: LlamaChatRole.user, text: text),
        ],
        params: GenerationParams(
          maxTokens: 400,
          temp: 0,
          penalty: 1,
          grammar: toldRules(text),
        ),
        enableThinking: false,
      )) {
        out.write(chunk.text);
      }
    } finally {
      _rest();
    }
    return '$out';
  }

  /// Gives the memory back after a while without use.
  void _rest() {
    _idle?.cancel();
    _idle = Timer(const Duration(minutes: 3), unload);
  }

  Future<void> unload() async {
    _idle?.cancel();
    final engine = _engine;
    _engine = null;
    _loading = null;
    await engine?.dispose();
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(unload());
    super.dispose();
  }
}
