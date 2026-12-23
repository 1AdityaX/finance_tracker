import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'compose_screen.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

class BillScreen extends StatelessWidget {
  const BillScreen({super.key, required this.store, required this.billId});
  final Store store;
  final String billId;

  Future<void> _delete(BuildContext context, Bill bill, int expenses) async {
    final message = switch (expenses) {
      0 => '“${bill.name}” deleted',
      1 => '“${bill.name}” and its expense deleted',
      _ => '“${bill.name}” and its $expenses expenses deleted',
    };
    // The screen closes itself once the group is gone.
    await saveChange(context, store, store.ledger.removeBill(bill.id), message);
  }

  @override
  Widget build(BuildContext context) => RecordScreen(
    store: store,
    find: (ledger) => ledger.bill(billId),
    builder: (context, ledger, bill) {
      final theme = Theme.of(context);
      final expenses = ledger.expenses.where((e) => e.billId == bill.id);
      // A payment shows where any of its money counts: toward an expense
      // here, or not toward any expense in a payment made in this bill.
      final ids = {for (final e in expenses) e.id};
      final payments = ledger.payments.where(
        (p) =>
            p.settles.keys.any(ids.contains) ||
            (p.billId == bill.id && p.unassigned != 0),
      );
      final total = expenses.fold(0, (sum, e) => sum + e.amount);
      final inBill = ledger.balances(billId: bill.id);
      final balances = [
        for (final friend in ledger.recentFriends)
          if (inBill[friend.id] case final balance? when balance != 0)
            (friend: friend, balance: balance),
      ];
      final records = <(DateTime, Object)>[
        for (final e in expenses) (e.date, e),
        for (final p in payments) (p.date, p),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      return Scaffold(
        appBar: AppBar(
          title: Text(bill.name),
          actions: [
            if (bill.id != generalBill)
              PopupMenuButton<VoidCallback>(
                onSelected: (action) => action(),
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: () => showFlow(
                      context,
                      store,
                      BillFlow(ledger, existing: bill),
                    ),
                    child: const Text('Rename'),
                  ),
                  PopupMenuItem(
                    value: () => _delete(context, bill, expenses.length),
                    child: const Text('Delete group'),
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
                      children: expenses.isEmpty
                          ? [const TextSpan(text: 'No expenses yet.')]
                          : [
                              TextSpan(
                                text: rupees(total),
                                style: const TextStyle(fontFeatures: tabular),
                              ),
                              TextSpan(
                                text: expenses.length == 1
                                    ? ' spent on 1 expense.'
                                    : ' spent across ${expenses.length} expenses.',
                              ),
                            ],
                    ),
                    style: theme.textTheme.headlineSmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: FilledButton.icon(
                    onPressed: () =>
                        openComposer(context, store, billId: bill.id),
                    icon: const Icon(Icons.add),
                    label: const Text('Add to this group'),
                  ),
                ),
                if (balances.isNotEmpty) ...[
                  const SectionHeader('Balances'),
                  for (final b in balances)
                    EntryRow(
                      title: b.friend.name,
                      about: b.balance > 0 ? 'Owes you' : 'You owe',
                      amount: rupees(b.balance.abs()),
                      sign: b.balance.sign,
                    ),
                ],
                const SectionHeader('Everything in it'),
                if (expenses.isEmpty && payments.isEmpty)
                  const EmptyNote(
                    'Expenses you add to this group show up here.',
                  ),
              ],
            ),
            SliverList.builder(
              itemCount: records.length,
              itemBuilder: (context, i) => RecordRow(
                store: store,
                record: records[i].$2,
                view: RowView.whole,
                showGroup: false,
              ),
            ),
            const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
          ],
        ),
      );
    },
  );
}
