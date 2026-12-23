import 'ledger.dart';
import 'money.dart';

/// What is still open on one expense, as [Ledger.openItems] lists it.
typedef OpenItem = ({Expense? expense, int owed, int open});

/// The payment that settles everything with [friendId], or null when
/// nothing is open. It goes toward each open expense, so every group they
/// are in is settled as well.
Payment? settleUp(Ledger ledger, String friendId, DateTime now) {
  final open = ledger.openItems(friendId);
  final balance = open.fold(0, (sum, item) => sum + item.open);
  if (balance == 0) return null;
  return Payment(
    id: newId(),
    friendId: friendId,
    direction: balance > 0 ? Direction.received : Direction.sent,
    amount: balance.abs(),
    billId: generalBill,
    settles: {
      for (final item in open)
        if (item.expense case final e?) e.id: item.open.abs(),
    },
    date: now,
  );
}

/// A message to send [name] about the [open] things they owe you for, easy
/// to check and easy to receive.
String reminderFor(String name, List<OpenItem> open) {
  final total = open.fold(0, (sum, item) => sum + item.open);
  final parts = [
    for (final item in open.take(6))
      '${item.expense?.name ?? 'what I lent you'} ${rupees(item.open)}',
    if (open.length > 6)
      '${open.length - 6} more ${rupees(open.skip(6).fold(0, (s, i) => s + i.open))}',
  ];
  if (parts.length == 1) {
    return 'Hi $name! Just a reminder about ${parts.single}. No rush!';
  }
  final list = '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';
  return 'Hi $name! Here’s what’s still open between us: $list. That’s '
      '${rupees(total)} in all. No rush!';
}
