import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'ask_views.dart';
import 'money_field.dart';
import 'widgets.dart';

/// Saves [next] and offers to take it back, or says it couldn't be saved.
/// Completes with whether it was.
///
/// Changes with the same [step] in a row are undone together.
Future<bool> saveChange(
  BuildContext context,
  Store store,
  Ledger next,
  String message, {
  Object? step,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await store.save(next, message, step: step);
  } on Object {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Couldn’t save. Please try again.')),
      );
    return false;
  }
  showUndo(messenger, store, message);
  return true;
}

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder builder) {
  // Its Undo mustn't change the ledger while something is being entered.
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: builder,
  );
}

/// Names or renames a friend, group or category. Completes with true once
/// saved.
Future<bool> showFlow(
  BuildContext context,
  Store store,
  CommandFlow flow,
) async {
  final done = await _sheet<bool>(
    context,
    (_) => _Form(title: flow.title, asks: flow.asks, saveLabel: flow.saveLabel),
  );
  if (done != true || !context.mounted) return false;
  return saveChange(context, store, flow.save(store.ledger), flow.savedMessage);
}

/// Asks for one amount, starting from [paise]. Null when closed without one.
Future<int?> showAmount(
  BuildContext context, {
  required String title,
  required String question,
  int? paise,
}) async {
  final amount = AmountAsk(question, paise: paise);
  final done = await _sheet<bool>(
    context,
    (_) => _Form(title: title, asks: [amount], saveLabel: 'Done'),
  );
  return done == true ? amount.paise : null;
}

/// Asks how much to set aside for a day and what for.
Future<({int amount, String? note})?> showAside(
  BuildContext context, {
  required String day,
  Aside? aside,
}) async {
  final amount = AmountAsk(
    'How much?',
    hint: 'The other days left this month shrink to make room for it.',
    paise: aside?.amount,
  );
  final note = TextAsk(
    'What is it for?',
    placeholder: 'Priya’s birthday',
    text: aside?.note ?? '',
    emptyPhrase: '',
  );
  final done = await _sheet<bool>(
    context,
    (_) => _Form(
      title: 'Set aside for $day',
      asks: [amount, note],
      saveLabel: 'Set aside',
    ),
  );
  if (done != true) return null;
  final text = note.text.trim();
  return (amount: amount.paise!, note: text.isEmpty ? null : text);
}

/// A few simple questions on one sheet, saved together.
class _Form extends StatefulWidget {
  const _Form({
    required this.title,
    required this.asks,
    required this.saveLabel,
  });
  final String title;
  final List<Ask> asks;
  final String saveLabel;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  bool _tried = false;
  late final _controllers = <Ask, TextEditingController>{
    for (final ask in widget.asks)
      if (ask is TextAsk)
        ask: TextEditingController(text: ask.text)
      else if (ask is AmountAsk)
        ask: TextEditingController(
          text: ask.paise == null ? '' : hundredthsText(ask.paise!),
        ),
  };

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    if (widget.asks.any((a) => a.problem != null)) {
      return setState(() => _tried = true);
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(widget.title, style: theme.textTheme.headlineSmall),
            ),
            for (final (i, ask) in widget.asks.indexed) ...[
              const SizedBox(height: 16),
              Text(ask.question, style: theme.textTheme.titleMedium),
              if (ask.hint case final hint?)
                Text(
                  hint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 8),
              _field(ask, first: i == 0),
              if (_tried && ask.problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      ask.problem!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 20),
            FilledButton(onPressed: _done, child: Text(widget.saveLabel)),
          ],
        ),
      ),
    );
  }

  Widget _field(Ask ask, {required bool first}) => switch (ask) {
    final TextAsk a => TextField(
      controller: _controllers[a],
      autofocus: first,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(hintText: a.placeholder, counterText: ''),
      onChanged: (text) => setState(() => a.text = text),
      onSubmitted: (_) => _done(),
    ),
    final AmountAsk a => MoneyField(
      controller: _controllers[a]!,
      autofocus: first,
      textInputAction: TextInputAction.done,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontFeatures: tabular),
      decoration: const InputDecoration(prefixText: '₹ ', hintText: '0'),
      onValue: (paise) => setState(() => a.paise = paise),
      onSubmitted: (_) => _done(),
    ),
    final PickAsk a => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final c in a.choices())
          ChoiceChip(
            label: Text(c.label),
            selected: a.selected == c.id,
            onSelected: (_) => setState(() => a.selected = c.id),
          ),
      ],
    ),
    _ => throw UnsupportedError('${ask.runtimeType} needs its own page'),
  };
}

/// Opens the full page for one answer: searching a list, adding to it, or
/// splitting. [onChanged] runs with every change, and closing keeps them.
Future<void> showAsk(
  BuildContext context,
  Ask ask, {
  required VoidCallback onChanged,
  CountAsk? units,
}) async {
  await _sheet<void>(
    context,
    (_) => _AskSheet(ask: ask, onChanged: onChanged, units: units),
  );
  // Leaving the page counts as having looked at the answer.
  if (ask.problem == null) ask.accept();
  onChanged();
}

class _AskSheet extends StatefulWidget {
  const _AskSheet({
    required this.ask,
    required this.onChanged,
    required this.units,
  });
  final Ask ask;
  final VoidCallback onChanged;

  /// For a split: how many units there are to share out.
  final CountAsk? units;

  @override
  State<_AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends State<_AskSheet> {
  void _changed() {
    widget.onChanged();
    setState(() {});
  }

  void _done() {
    if (widget.ask.problem == null) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: 0.94,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Expanded(
            child: AskView(ask: widget.ask, onChanged: _changed, onDone: _done),
          ),
          if (widget.units case final units?) _unitsRow(units),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    ),
  );

  /// Splitting by quantity needs to know how many there were.
  Widget _unitsRow(CountAsk units) {
    void step(int by) {
      units.count = (units.count + by).clamp(1, CountAsk.max);
      _changed();
    }

    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'How many were there, like 4 pizzas?',
              style: theme.textTheme.bodySmall,
            ),
          ),
          IconButton(
            tooltip: 'One less',
            onPressed: units.count > 1 ? () => step(-1) : null,
            icon: const Icon(Icons.remove),
          ),
          Text(
            '${units.count}',
            style: theme.textTheme.titleMedium?.copyWith(fontFeatures: tabular),
          ),
          IconButton(
            tooltip: 'One more',
            onPressed: units.count < CountAsk.max ? () => step(1) : null,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }
}
