import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'widgets.dart';

class FriendScreen extends StatelessWidget {
  const FriendScreen({super.key, required this.store, required this.friendId});
  final Store store;
  final String friendId;

  Future<void> _remove(BuildContext context, Friend friend) async {
    final messenger = ScaffoldMessenger.of(context);
    if (store.ledger.involves(friend.id)) {
      messenger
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
    Navigator.of(context).pop();
    final message = '${friend.name} removed';
    await store.save(store.ledger.removeFriend(friend.id), message);
    showUndo(messenger, store, message);
  }

  @override
  Widget build(BuildContext context) => RecordScreen(
    store: store,
    find: (ledger) => ledger.friend(friendId),
    builder: (context, ledger, friend) {
      final theme = Theme.of(context);
      final balance = ledger.balance(friend.id);
      final byBill = ledger.billBalances(friend.id);
      final open = ledger.openItems(friend.id);
      // Expenses with money between you that are now fully settled.
      final settled = ledger.expenses
          .where(
            (e) =>
                e.owedBy(friend.id) != 0 &&
                !open.any((o) => o.expense?.id == e.id),
          )
          .length;
      final bills = [
        for (final bill in ledger.billsInOrder)
          if (byBill[bill.id] case final balance? when balance != 0)
            (bill: bill, balance: balance),
      ];
      return Scaffold(
        appBar: AppBar(
          title: Text(friend.name),
          actions: [
            PopupMenuButton<VoidCallback>(
              onSelected: (action) => action(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: () => startFlow(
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
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (balance == 0)
                          TextSpan(
                            text: 'You and ${friend.name} are settled up.',
                          )
                        else ...[
                          TextSpan(
                            text: '${owesPhrase(friend.name, balance)} ',
                          ),
                          TextSpan(
                            text: rupees(balance.abs()),
                            style: TextStyle(
                              color: theme.colorScheme.forSign(balance.sign),
                              fontFeatures: tabular,
                            ),
                          ),
                          const TextSpan(text: '.'),
                        ],
                      ],
                    ),
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => startFlow(
                            context,
                            store,
                            PaymentFlow(
                              ledger,
                              Direction.received,
                              friendId: friend.id,
                            ),
                          ),
                          icon: const Icon(Icons.south_west),
                          label: const Text('Received'),
                        ),
                      ),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () => startFlow(
                            context,
                            store,
                            PaymentFlow(
                              ledger,
                              Direction.sent,
                              friendId: friend.id,
                            ),
                          ),
                          icon: const Icon(Icons.north_east),
                          label: const Text('Sent'),
                        ),
                      ),
                    ],
                  ),
                ),
                if (open.isNotEmpty) ...[
                  SectionHeader('Still open (${open.length})'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(
                      [
                        'Oldest first. Payments, and what you owe each other, '
                            'settle the oldest expenses first.',
                        if (settled > 0)
                          '$settled earlier '
                              '${settled == 1 ? 'expense is' : 'expenses are'} '
                              'settled.',
                      ].join(' '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  for (final item in open)
                    _openTile(context, ledger, friend, item),
                ],
                if (bills.length > 1 ||
                    bills.any((b) => b.bill.id != generalBill)) ...[
                  const SectionHeader('By group'),
                  for (final b in bills)
                    ListTile(
                      title: Text(b.bill.name),
                      subtitle: BalanceText(b.balance),
                    ),
                ],
                const SectionHeader('Activity'),
                if (!ledger.involves(friend.id))
                  EmptyNote('Nothing with ${friend.name} yet.'),
              ],
            ),
            ActivityList(
              store: store,
              expenses: ledger.expenses.where(
                (e) => e.payerId == friend.id || e.parts.containsKey(friend.id),
              ),
              payments: ledger.payments.where((p) => p.friendId == friend.id),
              friendId: friend.id,
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        ),
      );
    },
  );

  Widget _openTile(
    BuildContext context,
    Ledger ledger,
    Friend friend,
    ({Expense? expense, int owed, int open}) item,
  ) {
    final amount = TrailingAmount(
      rupees(item.open.abs()),
      sign: item.open.sign,
    );
    final e = item.expense;
    if (e == null) {
      return ListTile(
        leading: const IconBadge(Icons.payments_outlined),
        title: const Text('Not linked to an expense'),
        subtitle: Text(
          item.open < 0
              ? 'Money from ${friend.name} beyond what they owed'
              : 'Money you sent beyond what you owed',
        ),
        trailing: amount,
      );
    }
    final owed = item.owed;
    final paid = owed - item.open;
    return ListTile(
      leading: const IconBadge(Icons.receipt_long_outlined),
      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          shortDate(e.date),
          // For a split by item, what they had.
          ...switch ([
            for (final i in e.items)
              if (i.people.contains(friend.id)) i.name,
          ]) {
            [] => const <String>[],
            final had => [had.join(', ')],
          },
          if (paid != 0)
            '${rupees(item.open.abs())} of ${rupees(owed.abs())} left',
          if (item.open < 0) 'you owe',
        ].join(' · '),
      ),
      trailing: amount,
      onTap: () => startFlow(context, store, ExpenseFlow(ledger, existing: e)),
    );
  }
}
