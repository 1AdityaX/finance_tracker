import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/ledger.dart';
import '../data/money.dart';
import '../data/store.dart';
import '../flows/flows.dart';
import '../theme.dart';
import 'friend_screen.dart';
import 'sheets.dart';
import 'widgets.dart';

/// Everyone you share with, either side of a line down the middle: what you
/// owe to the left, what you are owed to the right.
class PeopleTab extends StatelessWidget {
  const PeopleTab({super.key, required this.store});
  final Store store;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = Look.of(context);
    final ledger = store.ledger;
    final balances = ledger.balances();
    int of(Friend f) => balances[f.id] ?? 0;
    final recent = ledger.recentFriends;
    final open = [
      for (final f in recent)
        if (of(f) != 0) f,
    ]..sort((a, b) => of(b).abs().compareTo(of(a).abs()));
    final settled = [
      for (final f in recent)
        if (of(f) == 0) f,
    ];
    final biggest = open.isEmpty ? 1 : of(open.first).abs();
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.only(top: 20, bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: ScreenTitle(
              _headline(ledger, [for (final f in open) of(f)]),
            ),
          ),
          if (ledger.friends.isEmpty)
            const EmptyNote(
              'Add the people you share costs with. Only you see this, and '
              'they don’t need the app.',
            ),
          if (open.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'You owe',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: look.owe,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Owes you',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: look.get,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          for (final f in open)
            _PersonRow(
              friend: f,
              balance: of(f),
              biggest: biggest,
              onTap: () => _open(context, f),
            ),
          if (settled.isNotEmpty) ...[
            const SectionHeader('Settled up'),
            for (final f in settled)
              ListTile(title: Text(f.name), onTap: () => _open(context, f)),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    showFlow(context, store, FriendFlow(store.ledger)),
                icon: const Icon(Icons.add),
                label: const Text('Add a friend'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, Friend friend) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => FriendScreen(store: store, friendId: friend.id),
    ),
  );

  static String _headline(Ledger ledger, List<int> balances) {
    final get = balances.where((b) => b > 0).fold(0, (a, b) => a + b);
    final owe = -balances.where((b) => b < 0).fold(0, (a, b) => a + b);
    return switch ((get > 0, owe > 0)) {
      (true, true) =>
        '${rupees(get)} is coming back to you, and you owe ${rupees(owe)}',
      (true, false) => '${rupees(get)} is coming back to you',
      (false, true) => 'You owe ${rupees(owe)}',
      _ when ledger.friends.isEmpty => 'Who do you share with?',
      _ => 'You’re settled up with everyone',
    };
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.friend,
    required this.balance,
    required this.biggest,
    required this.onTap,
  });
  final Friend friend;
  final int balance;

  /// The largest balance either way, which fills its side.
  final int biggest;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final look = Look.of(context);
    final size = math.max(balance.abs() / biggest, 0.02);
    Widget side({required bool mine}) => Expanded(
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: (balance < 0) != mine
            ? null
            : FractionallySizedBox(
                widthFactor: size,
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                    color: mine ? look.owe : look.get,
                    borderRadius: BorderRadius.horizontal(
                      left: mine ? const Radius.circular(5) : Radius.zero,
                      right: mine ? Radius.zero : const Radius.circular(5),
                    ),
                  ),
                ),
              ),
      ),
    );
    return Semantics(
      button: true,
      label: '${balancePhrase(balance, name: friend.name)}.',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Column(
            spacing: 8,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      friend.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 12),
                  TrailingAmount(rupees(balance.abs()), sign: balance.sign),
                ],
              ),
              SizedBox(
                height: 22,
                child: Row(
                  children: [
                    side(mine: true),
                    Container(width: 2, color: theme.colorScheme.onSurface),
                    side(mine: false),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
