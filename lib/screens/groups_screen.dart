import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'bill_screen.dart';
import 'rows.dart';
import 'sheets.dart';
import 'widgets.dart';

/// Every group, newest first.
class GroupsScreen extends StatelessWidget {
  const GroupsScreen({super.key, required this.store});
  final Store store;

  void _open(BuildContext context, String id) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => BillScreen(store: store, billId: id),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final ledger = store.ledger;
      final groups = ledger.billsInOrder.where((b) => b.id != generalBill);
      return Scaffold(
        appBar: AppBar(title: const Text('Groups and trips')),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const EmptyNote(
              'A group keeps the expenses of one trip or event together, '
              'with its own total. To add to one, name it in the line, like '
              '“1200 bus in Goa trip”.',
            ),
            for (final group in groups)
              EntryRow(
                badge: const ColorBadge(Icons.luggage_outlined, mixedColor),
                title: group.name,
                about: switch (_expenses(ledger, group).length) {
                  0 => 'Nothing in it yet',
                  1 => '1 expense',
                  final n => '$n expenses',
                },
                amount: rupees(
                  _expenses(ledger, group).fold(0, (sum, e) => sum + e.amount),
                ),
                onTap: () => _open(context, group.id),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final flow = BillFlow(store.ledger);
                    if (await showFlow(context, store, flow) &&
                        context.mounted) {
                      _open(context, flow.id);
                    }
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('New group'),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  static Iterable<Expense> _expenses(Ledger ledger, Bill group) =>
      ledger.expenses.where((e) => e.billId == group.id);
}
