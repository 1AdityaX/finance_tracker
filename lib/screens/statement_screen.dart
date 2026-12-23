import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bank/assistant.dart';
import '../bank/decision.dart';
import '../bank/sorting.dart';
import '../bank/statement.dart';
import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'sheets.dart';
import 'widgets.dart';

/// Opens the phone's file picker. Completes with the chosen file, or null if
/// nothing was picked. See `MainActivity.kt`.
Future<Uint8List?> pickFile() =>
    const MethodChannel('between/files').invokeMethod<Uint8List>('openBytes');

/// Choosing a bank statement and sorting it out: what matches is dealt with,
/// what can be guessed is, and the rest is a matter of saying what it was.
class StatementScreen extends StatefulWidget {
  const StatementScreen({
    super.key,
    required this.store,
    this.pick = pickFile,
    this.assistant,
    this.reader,
  });
  final Store store;
  final Future<Uint8List?> Function() pick;

  /// Made here when null.
  final Assistant? assistant;

  /// Reads what is said in place of [assistant], for tests.
  final Reader? reader;

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late final _assistant = widget.assistant ?? Assistant();
  final _said = TextEditingController();
  final _focus = FocusNode();
  Sorting? _sorting;
  String? _error;
  bool _opening = false;

  Store get store => widget.store;

  @override
  void initState() {
    super.initState();
    if (widget.reader == null) unawaited(_assistant.look());
  }

  @override
  void dispose() {
    _said.dispose();
    _focus.dispose();
    _sorting?.dispose();
    if (widget.assistant == null) _assistant.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final bytes = await widget.pick();
      if (bytes == null || !mounted) return;
      final statement = readStatement(bytes);
      _sorting?.dispose();
      setState(() => _sorting = Sorting(store, statement));
      _assistant.warmUp();
    } on SheetError catch (error) {
      setState(() => _error = error.message);
    } on PlatformException {
      setState(() => _error = 'Couldn’t read that file.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _tell() async {
    final said = _said.text;
    await _sorting!.tell(said, widget.reader ?? _assistant);
    if (!mounted) return;
    // What wasn't followed stays, to say another way.
    if (_said.text == said && _sorting!.understood) _said.clear();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _sorting!.save();
    } on Object {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Couldn’t save. Please try again.')),
        );
      return;
    }
    unawaited(HapticFeedback.lightImpact());
    if (store.undoLabel case final label?) showUndo(messenger, store, label);
  }

  @override
  Widget build(BuildContext context) {
    final sorting = _sorting;
    return ListenableBuilder(
      listenable: Listenable.merge([_assistant, ?sorting]),
      builder: (context, _) => PopScope(
        canPop: (sorting?.ready ?? 0) == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leave();
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Bank statement'),
            actions: [
              if (sorting != null && sorting.ready > 0)
                TextButton(
                  onPressed: sorting.busy ? null : _save,
                  child: Text('Save ${sorting.ready}'),
                ),
            ],
          ),
          body: sorting == null ? _start() : _sort(sorting),
          bottomNavigationBar: sorting == null || sorting.cards.isEmpty
              ? null
              : _talk(sorting),
        ),
      ),
    );
  }

  Future<void> _leave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Leave without saving?'),
        content: const Text('What you’ve sorted so far isn’t saved yet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep sorting'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  Widget _start() => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: ScreenTitle('Sort out a month in a few minutes'),
      ),
      const EmptyNote(
        'Choose a statement from your bank, as .xls or CSV. What you’ve '
        'already recorded is matched, and you say what the rest was.',
      ),
      if (_error case final error?)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.forSign(-1),
              ),
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: FilledButton(
          onPressed: _opening ? null : _choose,
          child: Text(_opening ? 'Reading…' : 'Choose a statement'),
        ),
      ),
      const EmptyNote(
        'It’s read on this phone and not sent anywhere. Nothing is saved until '
        'you say so.',
      ),
    ],
  );

  Widget _sort(Sorting sorting) {
    final theme = Theme.of(context);
    final cards = sorting.cards;
    List<SortCard> of(CardState state) => [
      for (final c in cards)
        if (c.state == state) c,
    ];
    final (asking, guessed, ready) = (
      of(CardState.asking),
      of(CardState.guessed),
      of(CardState.ready),
    );
    final statement = sorting.statement;
    return CustomScrollView(
      slivers: [
        SliverList.list(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: ScreenTitle(
                cards.isEmpty
                    ? 'All sorted'
                    : switch (cards.length - ready.length) {
                        0 => 'Ready to save',
                        1 => 'One left to sort',
                        final left => '$left to sort',
                      },
              ),
            ),
            EmptyNote(
              [
                '${shortDate(statement.from)} to ${shortDate(statement.to)}.',
                if (sorting.done > 0) '${sorting.done} already recorded.',
                if (sorting.cancelled > 0)
                  '${sorting.cancelled} cancelled out.',
                statement.problem ?? 'Every balance adds up.',
              ].join(' '),
            ),
            if (cards.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                child: OutlinedButton(
                  onPressed: _choose,
                  child: const Text('Choose another statement'),
                ),
              ),
          ],
        ),
        for (final (title, list, action) in [
          ('What were these?', asking, null),
          (
            'I think these are',
            guessed,
            TextButton(
              onPressed: sorting.busy ? null : sorting.agreeWithAll,
              child: const Text('All right'),
            ),
          ),
          ('Ready to save', ready, null),
        ])
          if (list.isNotEmpty) ...[
            SliverToBoxAdapter(child: SectionHeader(title, action: action)),
            SliverList.builder(
              itemCount: list.length,
              itemBuilder: (context, i) => _card(theme, sorting, list[i]),
            ),
          ],
        const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
      ],
    );
  }

  Widget _card(ThemeData theme, Sorting sorting, SortCard card) {
    final ledger = store.ledger;
    final line = card.line;
    final payee = line.payee;
    final said = card.decisions == null
        ? null
        : describeDecisions(ledger, line, card.decisions!);
    final settled = card.state == CardState.ready;
    return Semantics(
      button: true,
      child: InkWell(
        key: ValueKey(card.number),
        onTap: () => _edit(sorting, card),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Number(card.number),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      payee.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      [
                        shortDate(line.date),
                        if (payee.note case final note?) '“$note”',
                      ].join(', '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (card.question case final question?) ...[
                      const SizedBox(height: 4),
                      Text(
                        question.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Look.of(context).owe,
                        ),
                      ),
                      if (question.stranger case final name?)
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () => sorting.meet(
                                name,
                                Friend(id: newId(), name: _capital(name)),
                              ),
                              child: Text('Add ${_capital(name)}'),
                            ),
                            TextButton(
                              onPressed: () => _whoIs(sorting, name),
                              child: const Text('Someone I have'),
                            ),
                          ],
                        ),
                    ] else if (said != null) ...[
                      const SizedBox(height: 4),
                      Text(said, style: theme.textTheme.bodyMedium),
                      if (card.why case final why?)
                        Text(
                          why,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TrailingAmount(
                    '${line.cameIn ? '+' : ''}${rupees(line.amount.abs())}',
                    sign: line.cameIn ? 1 : null,
                  ),
                  if (card.state == CardState.guessed)
                    IconButton(
                      tooltip: 'Yes, that’s right',
                      onPressed: () => sorting.agree(card.number),
                      icon: const Icon(Icons.check),
                    )
                  else if (settled)
                    IconButton(
                      tooltip: 'Not this',
                      onPressed: () => sorting.reopen(card.number),
                      icon: Icon(
                        Icons.check_circle,
                        color: Look.of(context).get,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _capital(String text) =>
      text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());

  Future<void> _whoIs(Sorting sorting, String name) async {
    final ask = PickAsk(
      'Who is ${_capital(name)}?',
      choices: () => [
        for (final f in store.ledger.recentFriends) Choice(f.id, f.name),
      ],
      describe: (c) => c.label,
    );
    await showAsk(context, ask, onChanged: () {});
    final friend = store.ledger.friend(ask.selected ?? '');
    if (friend != null) await sorting.meet(name, friend);
  }

  Future<void> _edit(Sorting sorting, SortCard card) async {
    if (sorting.busy) return;
    final decisions = await showModalBottomSheet<List<Decision>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _DecisionSheet(ledger: store.ledger, card: card),
    );
    if (decisions == null) return;
    sorting.decide(card.number, decisions);
  }

  /// Where the person says what things were, or gets the model that listens.
  Widget _talk(Sorting sorting) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final canTalk =
        widget.reader != null || _assistant.state == AssistantState.ready;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: canTalk
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          if (sorting.busy)
                            Text('Reading that…', style: muted)
                          else if (sorting.reply case final reply?)
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                reply,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          TextField(
                            controller: _said,
                            focusNode: _focus,
                            minLines: 1,
                            maxLines: 4,
                            maxLength: 600,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              hintText: '3 was petrol with Rahul, skip 5',
                              counterText: '',
                              suffixIcon: IconButton(
                                tooltip: 'Send',
                                onPressed: sorting.busy ? null : _tell,
                                icon: const Icon(Icons.arrow_upward),
                              ),
                            ),
                            onSubmitted: (_) => _tell(),
                          ),
                        ],
                      )
                    : _getAssistant(muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _getAssistant(TextStyle? muted) => switch (_assistant.state) {
    AssistantState.missing => Row(
      children: [
        Expanded(
          child: Text(
            _assistant.problem ??
                'Tap a line to say what it was. To say it in your own words, '
                    'add the assistant.',
            style: muted,
          ),
        ),
        TextButton(onPressed: _assistant.choose, child: const Text('Add it')),
      ],
    ),
    AssistantState.unsupported => Text(
      'Tap a line to say what it was.',
      style: muted,
    ),
    _ => Text('Getting the assistant ready…', style: muted),
  };
}

/// What to call a line by, when talking about it.
class _Number extends StatelessWidget {
  const _Number(this.number);
  final int number;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Text(
      '$number',
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontFeatures: tabular),
    ),
  );
}

enum _Choice { bought, friend, income, leave }

/// Saying what one line was by tapping.
class _DecisionSheet extends StatefulWidget {
  const _DecisionSheet({required this.ledger, required this.card});
  final Ledger ledger;
  final SortCard card;

  @override
  State<_DecisionSheet> createState() => _DecisionSheetState();
}

class _DecisionSheetState extends State<_DecisionSheet> {
  Ledger get ledger => widget.ledger;
  BankLine get line => widget.card.line;

  late final Decision? _was = widget.card.decisions?.singleOrNull;
  late _Choice _choice = switch (_was) {
    Moved() => _Choice.friend,
    CameIn() => _Choice.income,
    PassOver() => _Choice.leave,
    Bought() => _Choice.bought,
    _ => line.cameIn ? _Choice.friend : _Choice.bought,
  };
  late final _name = TextEditingController(
    text: switch (_was) {
      final Bought b => b.name,
      final CameIn c => c.from,
      _ => line.payee.note ?? line.payee.name,
    },
  );
  late final _people = MultiPickAsk(
    'Who shared it?',
    choices: () => [for (final f in ledger.recentFriends) Choice(f.id, f.name)],
    describe: (chosen) => chosen.isEmpty
        ? 'Just you'
        : '${_withMe ? 'With' : 'For'} ${names(chosen.map((c) => c.label))}',
    selected: switch (_was) {
      final Bought b => b.people,
      _ => const [],
    },
  );
  late final _category = PickAsk(
    'Which category is it?',
    choices: () => [
      for (final c in ledger.recentCategories) Choice(c.id, c.name),
      const Choice('', CategoryFlow.noCategory),
    ],
    describe: (c) => c.label,
    selected: switch (_was) {
      final Bought b => b.categoryId ?? '',
      _ => '',
    },
  );
  late final _friend = PickAsk(
    'Which friend?',
    choices: () => [for (final f in ledger.recentFriends) Choice(f.id, f.name)],
    describe: (c) => c.label,
    selected: switch (_was) {
      final Moved m => m.friendId,
      _ => null,
    },
  );
  late bool _withMe = switch (_was) {
    final Bought b => b.withMe,
    _ => true,
  };
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Decision? get _decision => switch (_choice) {
    _Choice.bought => Bought(
      name: _name.text.trim(),
      categoryId: _category.selected == '' ? null : _category.selected,
      people: _people.selected,
      withMe: _withMe || _people.selected.isEmpty,
      // Set shares only hold while the people in it are the same.
      shares: switch (_was) {
        final Bought b
            when b.withMe == _withMe &&
                {...b.people}.containsAll(_people.selected) &&
                b.people.length == _people.selected.length =>
          b.shares,
        _ => const {},
      },
    ),
    _Choice.friend =>
      _friend.selected == null ? null : Moved(_friend.selected!),
    _Choice.income => CameIn(from: _name.text.trim()),
    _Choice.leave => const PassOver(),
  };

  void _done() {
    final decision = _decision;
    final problem = decision == null
        ? 'Pick who it was with.'
        : problemWith(ledger, line, [decision]);
    if (problem != null) return setState(() => _problem = problem);
    Navigator.pop(context, [decision!]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget open(String label, Ask ask) => ActionChip(
      label: Text(label),
      onPressed: () => showAsk(context, ask, onChanged: () => setState(() {})),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${rupees(line.amount.abs())} '
              '${line.cameIn ? 'from' : 'to'} ${line.payee.name}',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontFeatures: tabular,
              ),
            ),
            Text(
              line.text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final (choice, label) in [
                  if (!line.cameIn) (_Choice.bought, 'I bought something'),
                  (
                    _Choice.friend,
                    line.cameIn ? 'From a friend' : 'To a friend',
                  ),
                  if (line.cameIn) (_Choice.income, 'Money in'),
                  (_Choice.leave, 'Leave it out'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _choice == choice,
                    onSelected: (_) => setState(() {
                      _choice = choice;
                      _problem = null;
                    }),
                  ),
              ],
            ),
            if (_choice == _Choice.bought || _choice == _Choice.income) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: _choice == _Choice.bought
                      ? 'What it was'
                      : 'Who it’s from',
                  counterText: '',
                ),
              ),
            ],
            if (_choice == _Choice.bought) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  open(_people.phrase, _people),
                  open(_category.phrase, _category),
                  if (_people.selected.isNotEmpty)
                    FilterChip(
                      label: const Text('I shared it too'),
                      selected: _withMe,
                      onSelected: (on) => setState(() => _withMe = on),
                    ),
                ],
              ),
            ],
            if (_choice == _Choice.friend) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: open(_friend.choice?.label ?? 'Pick a friend', _friend),
              ),
            ],
            if (_problem case final problem?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(problem, style: theme.textTheme.bodyMedium),
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _done, child: const Text('That’s it')),
          ],
        ),
      ),
    );
  }
}
