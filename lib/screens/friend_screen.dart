import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/settle.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'compose_screen.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

/// One friend: where you stand, settling it in a tap, and how it adds up.
class FriendScreen extends StatelessWidget {
  const FriendScreen({super.key, required this.store, required this.friendId});
  final Store store;
  final String friendId;

  Future<void> _remove(BuildContext context, Friend friend) async {
    if (store.ledger.involves(friend.id)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${friend.name} is in expenses or payments, so they can’t be '
              'removed. Delete those first.',
            ),
          ),
        );
      return;
    }
    // The screen closes itself once they are gone.
    await saveChange(
      context,
      store,
      store.ledger.removeFriend(friend.id),
      '${friend.name} removed',
    );
  }

  Future<void> _copyReminder(BuildContext context, String text) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Reminder copied')));
  }

  @override
  Widget build(BuildContext context) => RecordScreen(
    store: store,
    find: (ledger) => ledger.friend(friendId),
    builder: (context, ledger, friend) {
      final balance = ledger.balance(friend.id);
      final open = ledger.openItems(friend.id);
      final openById = {
        for (final o in open)
          if (o.expense case final e?) e.id: o.open,
      };
      final byBill = ledger.billBalances(friend.id);
      final bills = [
        for (final bill in ledger.billsInOrder)
          if (byBill[bill.id] case final balance? when balance != 0)
            (bill: bill, balance: balance),
      ];
      final records = <(DateTime, Object)>[
        for (final e in ledger.expenses)
          if (e.payerId == friend.id || e.parts.containsKey(friend.id))
            (e.date, e),
        for (final p in ledger.payments)
          if (p.friendId == friend.id) (p.date, p),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      return Scaffold(
        appBar: AppBar(
          title: const Text('People'),
          actions: [
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => showFlow(
                    context,
                    store,
                    FriendFlow(ledger, existing: friend),
                  ),
                  child: const Text('Rename'),
                ),
                PopupMenuItem(
                  value: () => _remove(context, friend),
                  child: const Text('Remove friend'),
                ),
              ],
            ),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            SliverList.list(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: ScreenTitle(
                    balance == 0
                        ? 'You and ${friend.name} are settled up'
                        : balancePhrase(balance, name: friend.name),
                  ),
                ),
                if (balance != 0) ..._settle(context, ledger, friend, open),
                // A single plain expense is already said by the balance.
                if (open.length > 1 ||
                    open.any((o) => o.expense?.items.isNotEmpty ?? false)) ...[
                  const SectionHeader('Still open, oldest first'),
                  for (final item in open) _openRow(context, friend, item),
                ],
                if (bills.length > 1) ...[
                  const SectionHeader('By group'),
                  for (final b in bills)
                    EntryRow(
                      title: b.bill.id == generalBill
                          ? 'Not in a group'
                          : b.bill.name,
                      amount: rupees(b.balance.abs()),
                      about: b.balance > 0 ? 'Owes you' : 'You owe',
                      sign: b.balance.sign,
                    ),
                ],
                const SectionHeader('How it adds up'),
                if (records.isEmpty)
                  EmptyNote(
                    'Nothing with ${friend.name} yet. Name them when you add '
                    'something, like “235 snacks with ${friend.name}”.',
                  ),
              ],
            ),
            SliverList.builder(
              itemCount: records.length,
              itemBuilder: (context, i) {
                final record = records[i].$2;
                return RecordRow(
                  store: store,
                  record: record,
                  view: RowView.friend,
                  friendId: friend.id,
                  open: record is Expense ? openById[record.id] ?? 0 : null,
                  showPeople: false,
                );
              },
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        ),
      );
    },
  );

  List<Widget> _settle(
    BuildContext context,
    Ledger ledger,
    Friend friend,
    List<OpenItem> open,
  ) {
    final theme = Theme.of(context);
    final payment = settleUp(ledger, friend.id, clock.now())!;
    final amount = rupees(payment.amount);
    final received = payment.direction == Direction.received;
    final reminder = received ? reminderFor(friend.name, open) : null;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: FilledButton(
          onPressed: () => saveChange(
            context,
            store,
            store.ledger.put(payment: payment),
            'Settled up with ${friend.name}',
          ),
          child: Text(received ? 'They paid me $amount' : 'I paid $amount'),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => openComposer(
              context,
              store,
              text: received
                  ? '${friend.name} paid me '
                  : 'Paid ${friend.name} ',
            ),
            child: const Text('A different amount'),
          ),
        ),
      ),
      if (reminder != null) ...[
        Container(
          margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomRight: Radius.circular(20),
              bottomLeft: Radius.circular(6),
            ),
          ),
          child: Text(
            reminder,
            style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: tabular),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Look.of(context).get,
              ),
              onPressed: () => _copyReminder(context, reminder),
              child: const Text('Copy this reminder'),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _openRow(BuildContext context, Friend friend, OpenItem item) {
    final e = item.expense;
    if (e == null) {
      return EntryRow(
        badge: const ColorBadge(Icons.payments_outlined, mixedColor),
        title: 'Not linked to an expense',
        about: item.open < 0
            ? 'Money from ${friend.name} beyond what they owed'
            : 'Money you sent beyond what you owed',
        amount: rupees(item.open.abs()),
        sign: item.open.sign,
      );
    }
    final had = [
      for (final i in e.items)
        if (i.people.contains(friend.id)) i.name,
    ];
    return EntryRow(
      badge: ColorBadge(
        categoryIcon(store.ledger, e.categoryId),
        categoryColor(store.ledger, e.categoryId),
      ),
      title: e.name,
      about: [
        shortDate(e.date),
        // For a split by item, what they had.
        if (had.isNotEmpty) had.join(', '),
        if (item.open != item.owed)
          '${rupees(item.open.abs())} of ${rupees(item.owed.abs())} left',
      ].join(', '),
      amount: rupees(item.open.abs()),
      sign: item.open.sign,
      onTap: () => openComposer(context, store, record: e),
    );
  }
}
