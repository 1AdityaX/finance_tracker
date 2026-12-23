import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/spending.dart';
import '../data/store.dart';
import '../theme.dart';

/// Confirms a saved change with a way to take it back.
void showUndo(ScaffoldMessengerState messenger, Store store, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // Screen reader users need time to reach Undo.
        persist: MediaQuery.accessibleNavigationOf(messenger.context),
        action: SnackBarAction(label: 'Undo', onPressed: store.undo),
      ),
    );
}

/// Shows the record [find] returns, rebuilding as the ledger changes.
///
/// If the record goes away (after an undo, say) the screen closes itself,
/// and while a screen slides away it keeps showing the last version.
class RecordScreen<T extends Object> extends StatefulWidget {
  const RecordScreen({
    super.key,
    required this.store,
    required this.find,
    required this.builder,
  });
  final Store store;
  final T? Function(Ledger ledger) find;
  final Widget Function(BuildContext context, Ledger ledger, T record) builder;

  @override
  State<RecordScreen<T>> createState() => _RecordScreenState<T>();
}

class _RecordScreenState<T extends Object> extends State<RecordScreen<T>> {
  T? _last;

  void _closeIfShown() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final route = mounted ? ModalRoute.of(context) : null;
    if (route != null && route.isCurrent) {
      Navigator.of(context).removeRoute(route);
    }
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final ledger = widget.store.ledger;
      final current = widget.find(ledger);
      if (current == null) _closeIfShown();
      final record = _last = current ?? _last;
      return record == null
          ? const Scaffold()
          : widget.builder(context, ledger, record);
    },
  );
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      child: Text(name.characters.firstOrNull?.toUpperCase() ?? '?'),
    );
  }
}

/// A screen's own sentence, large. It is big to begin with, so it doesn't
/// grow as much as the rest at large text sizes.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.4,
    child: Semantics(
      header: true,
      headingLevel: 1,
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.displaySmall?.copyWith(fontFeatures: tabular),
      ),
    ),
  );
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action});
  final String title;

  /// A small button at the end of the header, such as "Show all".
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    // A button is taller than the title, so it takes some of the spacing.
    padding: action == null
        ? const EdgeInsets.fromLTRB(20, 28, 20, 4)
        : const EdgeInsets.fromLTRB(20, 20, 8, 0),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            headingLevel: 2,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ),
        ?action,
      ],
    ),
  );
}

/// A money figure for the end of a row. It shrinks rather than crowding out
/// the row's title at large text sizes.
class TrailingAmount extends StatelessWidget {
  const TrailingAmount(this.text, {super.key, this.sign, this.widest = 0.35});
  final String text;

  /// Colours the figure by who owes whom; null keeps the normal colour.
  final int? sign;

  /// The most of the screen's width it takes.
  final double widest;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * widest,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text(
          text,
          style: theme.textTheme.titleMedium?.copyWith(
            fontFeatures: tabular,
            color: sign == null ? null : theme.colorScheme.forSign(sign!),
          ),
        ),
      ),
    );
  }
}

/// An icon on a soft tile, leading a row.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: scheme.primary),
    );
  }
}

/// A short message shown where a list has nothing to show yet.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

/// "Today", "Yesterday", "3 Oct", or "3 Oct 2024" for other years.
String shortDate(DateTime date, {DateTime? today}) {
  today ??= clock.now();
  if (DateUtils.isSameDay(date, today)) return 'Today';
  if (DateUtils.isSameDay(date, DateUtils.addDaysToDate(today, -1))) {
    return 'Yesterday';
  }
  // A non-breaking space keeps "3 Oct" together when a row wraps.
  final label = '${date.day}\u00A0${monthName(date).substring(0, 3)}';
  return date.year == today.year ? label : '$label\u00A0${date.year}';
}
