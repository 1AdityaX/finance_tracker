import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/moments.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'compose_screen.dart';
import 'widgets.dart';

/// A white icon on a tile of its category's colour.
class ColorBadge extends StatelessWidget {
  const ColorBadge(this.icon, this.color, {super.key});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Icon(icon, size: 22, color: Colors.white),
  );
}

/// One line of a list: what it was, a few words about it, and an amount.
class EntryRow extends StatelessWidget {
  const EntryRow({
    super.key,
    this.badge,
    required this.title,
    this.about,
    this.amount,
    this.sign,
    this.onTap,
    this.expanded,
    this.inset = 20,
  });
  final Widget? badge;
  final String title;
  final String? about;
  final String? amount;

  /// Colours [amount] by who owes whom; null keeps the normal colour.
  final int? sign;
  final VoidCallback? onTap;

  /// Whether what it stands for is showing below it, for rows that fold.
  final bool? expanded;

  /// Space on the left, so rows inside another line up under its title.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: onTap != null,
      expanded: expanded,
      child: MergeSemantics(
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, 20, 8),
              child: Row(
                children: [
                  if (badge case final badge?) ...[
                    badge,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        if (about case final about? when about.isNotEmpty)
                          Text(
                            about,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (amount case final amount?) ...[
                    const SizedBox(width: 12),
                    TrailingAmount(amount, sign: sign),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a row's amount is about.
enum RowView {
  /// What it cost you.
  mine,

  /// What it cost altogether.
  whole,

  /// What it moved between you and one friend.
  friend,
}

/// One saved expense, payment or money in. Tapping it opens it to change.
class RecordRow extends StatelessWidget {
  const RecordRow({
    super.key,
    required this.store,
    required this.record,
    this.view = RowView.mine,
    this.friendId,
    this.open,
    this.showDay = true,
    this.showGroup = true,
    this.showPeople = true,
    this.showBadge = true,
    this.inset = 20,
    this.onChanged,
  }) : assert(view != RowView.friend || friendId != null, 'Which friend?');
  final Store store;
  final Object record;
  final RowView view;
  final String? friendId;

  /// In [RowView.friend]: what is still open on it once everything between
  /// you is counted. Null when that isn't known.
  final int? open;
  final bool showDay;
  final bool showGroup;
  final bool showPeople;
  final bool showBadge;
  final double inset;

  /// Runs after it was opened and changed, for lists that don't follow the
  /// store.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => switch (record) {
    final Expense e => _expense(context, e),
    final Payment p => _payment(context, p),
    final Income i => _income(context, i),
    _ => const SizedBox.shrink(),
  };

  VoidCallback _edit(BuildContext context) => () async {
    if (await openComposer(context, store, record: record)) onChanged?.call();
  };

  Widget _expense(BuildContext context, Expense e) {
    final ledger = store.ledger;
    final others = othersIn(e).map(ledger.nameOf);
    final counted = ledger.category(e.categoryId)?.counted ?? true;
    final effect = view == RowView.friend ? e.owedBy(friendId!) : 0;
    final about = [
      if (showPeople)
        others.isEmpty ? 'Just you' : 'With ${names(others)}'
      else if (view == RowView.mine && others.isNotEmpty)
        '${rupees(e.amount)} in all',
      if (e.payerId != me)
        '${ledger.nameOf(e.payerId)} paid'
      else if (view != RowView.mine)
        'you paid',
      if (showGroup && e.billId != generalBill) ?ledger.bill(e.billId)?.name,
      if (view == RowView.mine && !counted) 'not counted',
      if (effect != 0 && open != null && open != effect)
        switch (open!) {
          0 => 'settled',
          final left when left.sign == effect.sign =>
            '${rupees(left.abs())} left',
          _ => 'overpaid',
        },
      if (showDay) shortDate(e.date),
    ].join(', ');
    return EntryRow(
      badge: showBadge
          ? ColorBadge(
              categoryIcon(ledger, e.categoryId),
              categoryColor(ledger, e.categoryId),
            )
          : null,
      title: e.name,
      about: _sentence(about),
      amount: switch (view) {
        RowView.mine => rupees(e.shares[me] ?? 0),
        RowView.whole => rupees(e.amount),
        // Someone else paid, so it changed nothing between you.
        RowView.friend when effect == 0 => null,
        RowView.friend => '${effect > 0 ? '+' : '−'}${rupees(effect.abs())}',
      },
      sign: view == RowView.friend ? effect.sign : null,
      onTap: _edit(context),
      inset: inset,
    );
  }

  Widget _payment(BuildContext context, Payment p) {
    final ledger = store.ledger;
    final name = ledger.nameOf(p.friendId);
    final sent = p.direction == Direction.sent;
    final towards = [
      for (final id in p.settles.keys) ?ledger.expense(id)?.name,
    ];
    return EntryRow(
      badge: showBadge
          ? ColorBadge(sent ? Icons.north_east : Icons.south_west, mixedColor)
          : null,
      title: sent ? 'You paid $name' : '$name paid you',
      about: _sentence(
        [
          if (towards.isNotEmpty) 'for ${names(towards)}',
          if (view == RowView.mine) 'not spending',
          if (showDay) shortDate(p.date),
        ].join(', '),
      ),
      amount: view == RowView.friend
          ? '${sent ? '+' : '−'}${rupees(p.amount)}'
          : rupees(p.amount),
      // Settling up isn't owing or being owed.
      sign: view == RowView.whole ? null : 0,
      onTap: _edit(context),
      inset: inset,
    );
  }

  Widget _income(BuildContext context, Income i) => EntryRow(
    badge: showBadge
        ? const ColorBadge(Icons.savings_outlined, mixedColor)
        : null,
    title: '${i.from} gave you',
    about: _sentence(
      [i.note ?? 'money in', if (showDay) shortDate(i.date)].join(', '),
    ),
    amount: rupees(i.amount),
    sign: 0,
    onTap: _edit(context),
    inset: inset,
  );

  static String _sentence(String text) => text.isEmpty
      ? text
      : text.replaceRange(0, 1, text.substring(0, 1).toUpperCase());
}
