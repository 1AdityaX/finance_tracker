import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../data/money.dart';
import 'xls.dart';

export 'xls.dart' show SheetError;

/// One line of a bank statement.
class BankLine {
  BankLine({
    required this.id,
    required this.date,
    required this.text,
    required this.amount,
    this.balance,
  });

  /// "hdfc-" and the bank's reference. A record made from the line gets the
  /// same id, so the same line never counts twice.
  final String id;
  final DateTime date;

  /// What the bank wrote about it.
  final String text;

  /// In paise: positive when money came in, negative when it went out.
  final int amount;

  /// The account's balance after it, in paise.
  final int? balance;

  bool get cameIn => amount > 0;

  late final Payee payee = Payee.read(text);
}

/// Who a line was with, picked out of the bank's text.
class Payee {
  const Payee({
    required this.name,
    this.address,
    this.note,
    this.kind = PayKind.other,
  });

  factory Payee.read(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    // UPI-NAME-ADDRESS@BANK-IFSC-REFERENCE-NOTE. The name, address and note
    // can have dashes of their own, so read in from what can't.
    if ((_upi.firstMatch(flat) ?? _upiSpaced.firstMatch(flat)) case final m?) {
      final note = m[4]!.trim();
      return Payee(
        name: _tidy(m[1]!),
        address: m[2]!.replaceAll(' ', '').toLowerCase(),
        note: _saysNothing.hasMatch(note) ? null : note,
        kind: PayKind.upi,
      );
    }
    if (_card.firstMatch(flat) case final m?) {
      return Payee(name: _tidy(m[1]!), kind: PayKind.card);
    }
    if (_transfer.firstMatch(flat) case final m?) {
      return Payee(name: _tidy(m[1]!), kind: PayKind.transfer);
    }
    if (_cash.hasMatch(flat)) {
      return const Payee(name: 'Cash withdrawn', kind: PayKind.cash);
    }
    // Card numbers and codes say nothing; keep the words.
    final words = flat.split(' ').where((w) => !w.contains(RegExp(r'\d')));
    return Payee(name: _tidy(words.isEmpty ? flat : words.join(' ')));
  }

  final String name;

  /// The UPI address, part of it hidden by the bank.
  final String? address;

  /// What whoever paid wrote, like "breakfast".
  final String? note;
  final PayKind kind;

  /// The same for every payment with them, to remember them by.
  String get key =>
      '${name.toLowerCase()}${address == null ? '' : '|$address'}';

  static const _afterAddress =
      r'@[^-]+)-[A-Z]{4}[A-Z0-9 ]{7,9}-(\d[\d ]{11,13})-(.*)$';
  static final _upi = RegExp(
    '^UPI-(.*?)-([^-@\\s]*(?:-[^-@\\s]*)*$_afterAddress',
    caseSensitive: false,
  );

  /// Long lines come with stray spaces where the bank broke them.
  static final _upiSpaced = RegExp(
    '^UPI-(.*?)-([^-@]*$_afterAddress',
    caseSensitive: false,
  );
  static final _card = RegExp(
    r'^(?:POS|ME DC SI|DC INTL POS TXN|CRV POS)\s+\S+\s+(?:\d{6,}\s+)?'
    r'(?:\d{2}[A-Z]{3}\d{2}\s+)?(?:[\d:]{8}\s+)?(?:\+?\d{8,}\s+)?(.+)$',
    caseSensitive: false,
  );
  static final _transfer = RegExp(
    r'^(?:IMPS|FT|TPT|RTGS|NEFT(?: (?:CR|DR))?)\s*-\s*(?:[A-Z]{4}[A-Z0-9]{7}\s*-\s*)?'
    r'(?:[A-Z]*\d{6,}\s*-\s*)*([^-]+)',
    caseSensitive: false,
  );
  static final _cash = RegExp(
    r'^(?:ATW|NWD|EAW|ATM)\b|cash (?:wdl|withdrawal)',
    caseSensitive: false,
  );

  /// What apps fill the note in with when nobody writes one.
  static final _saysNothing = RegExp(
    r'^(?:upi|na|null|payment.*|pay(?:ing)? (?:to|via).*|sent (?:from|using).*|'
    r'collect.*|request.*|no remarks.*|\W*)$',
    caseSensitive: false,
  );

  /// "RAHUL  KUMAR S" as "Rahul Kumar S".
  static String _tidy(String text) => text
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .split(' ')
      .map(
        (w) => w == w.toUpperCase() && w.length > 1
            ? w[0] + w.substring(1).toLowerCase()
            : w,
      )
      .join(' ');
}

enum PayKind { upi, card, transfer, cash, other }

/// A bank statement, read and checked against itself.
class Statement {
  const Statement({required this.lines, required this.checked, this.problem});

  /// In the order of the statement.
  final List<BankLine> lines;

  /// True when the statement's own balances prove every line was read, with
  /// the right amount and direction.
  final bool checked;

  /// What didn't add up, to warn about before anything is built on it.
  final String? problem;

  DateTime get from => lines.map((l) => l.date).reduce(_earlier);
  DateTime get to => lines.map((l) => l.date).reduce(_later);

  static DateTime _earlier(DateTime a, DateTime b) => b.isBefore(a) ? b : a;
  static DateTime _later(DateTime a, DateTime b) => b.isAfter(a) ? b : a;
}

/// Reads a statement saved from a bank's site: an old Excel file or
/// delimited text. Throws a [SheetError] saying what is wrong otherwise.
Statement readStatement(Uint8List bytes) {
  if (isXls(bytes)) return statementFrom(readXls(bytes));
  if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    throw const SheetError(
      'This is a newer Excel file (.xlsx). Download the statement as .xls or '
      'CSV instead.',
    );
  }
  if (bytes.length > 4 && String.fromCharCodes(bytes.take(4)) == '%PDF') {
    throw const SheetError(
      'This is a PDF. Download the statement as Excel (.xls) or CSV instead.',
    );
  }
  return statementFrom(readDelimited(utf8.decode(bytes, allowMalformed: true)));
}

/// The columns statements have, by the words banks head them with.
const _headings = {
  'date': ['date', 'txn date', 'transaction date', 'tran date', 'post date'],
  'text': [
    'narration', 'description', 'particulars', 'transaction remarks', //
    'remarks', 'details', 'transaction details',
  ],
  'ref': [
    'chq./ref.no.', 'chq/ref number', 'ref no./cheque no.', 'reference', //
    'cheque number', 'ref no', 'chq no', 'transaction id', 'utr',
  ],
  'out': [
    'withdrawal amt.', 'debit amount', 'debit', 'withdrawal', //
    'withdrawal amount', 'withdrawal amount (inr )', 'withdrawals', 'dr',
  ],
  'in': [
    'deposit amt.', 'credit amount', 'credit', 'deposit', 'deposit amount', //
    'deposit amount (inr )', 'deposits', 'cr',
  ],
  'amount': ['amount', 'transaction amount', 'amount (inr)'],
  'type': ['dr / cr', 'dr/cr', 'cr/dr', 'type', 'debit/credit'],
  'balance': [
    'closing balance', 'balance', 'balance (inr )', 'running balance', //
    'available balance',
  ],
};

Map<String, int>? _columnsIn(List<Object?> row) {
  final columns = <String, int>{};
  for (final (i, cell) in row.indexed) {
    if (cell is! String) continue;
    final text = cell.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
    for (final MapEntry(:key, :value) in _headings.entries) {
      if (value.contains(text)) columns.putIfAbsent(key, () => i);
    }
  }
  final moves =
      columns.containsKey('out') && columns.containsKey('in') ||
      columns.containsKey('amount');
  return moves && columns.containsKey('date') && columns.containsKey('text')
      ? columns
      : null;
}

/// What comes after the table.
final _over = RegExp(
  r'statement summary|opening balance\s*$|end of statement',
  caseSensitive: false,
);

/// Reads the table of transactions out of [sheet].
Statement statementFrom(Sheet sheet) {
  Map<String, int>? columns;
  var headingAt = -1;
  for (final (i, row) in sheet.indexed) {
    if (_columnsIn(row) case final found?) {
      columns = found;
      headingAt = i;
      break;
    }
  }
  if (columns == null) {
    throw const SheetError(
      'There is no table of transactions here. It needs a date, a '
      'description, and money out and in.',
    );
  }
  final hdfc = sheet
      .take(headingAt)
      .followedBy(sheet.skip(math.max(headingAt, sheet.length - 8)))
      .expand((row) => row)
      .any((cell) => cell is String && cell.toUpperCase().contains('HDFC'));
  Object? cell(List<Object?> row, String name) {
    final at = columns![name];
    return at == null || at >= row.length ? null : row[at];
  }

  final lines = <BankLine>[];
  final seen = <String, int>{};
  Type? dates;
  for (final row in sheet.skip(headingAt + 1)) {
    if (row.any((c) => c is String && _over.hasMatch(c))) break;
    // Dates are all text or all numbers. A stray number, like the opening
    // balance under the table, isn't a date.
    final written = cell(row, 'date');
    final date = dates == null || written.runtimeType == dates
        ? _date(written)
        : null;
    final text = cell(row, 'text')?.toString().trim() ?? '';
    final amount = _moved(row, cell);
    if (date == null) {
      // A long description can run on to a line of its own.
      if (lines.isNotEmpty &&
          text.isNotEmpty &&
          row.where((c) => c != null).length == 1) {
        final last = lines.removeLast();
        if (!RegExp(r'^[*\-=\s]+$').hasMatch(text)) {
          lines.add(
            BankLine(
              id: last.id,
              date: last.date,
              text: '${last.text}$text',
              amount: last.amount,
              balance: last.balance,
            ),
          );
        } else {
          lines.add(last);
        }
      }
      continue;
    }
    if (amount == null || amount == 0) continue;
    dates = written.runtimeType;
    final ref = _ref(cell(row, 'ref'));
    final base = ref != null
        ? '${hdfc ? 'hdfc' : 'bank'}-$ref'
        : 'bank-${_day(date)}-${amount.abs()}-${_hash(text)}';
    // A payment and its reversal share a reference.
    final count = seen[base] = (seen[base] ?? 0) + 1;
    lines.add(
      BankLine(
        id: count == 1 ? base : '$base-$count',
        date: date,
        text: text,
        amount: amount,
        balance: _paise(cell(row, 'balance')),
      ),
    );
  }
  if (lines.isEmpty) {
    throw const SheetError('There are no transactions in this statement.');
  }
  return _check(lines);
}

/// Proves the lines against each other: every balance should be the one
/// before it plus what moved. Statements run either way.
Statement _check(List<BankLine> lines) {
  if (lines.length < 2 || lines.any((l) => l.balance == null)) {
    return Statement(
      lines: lines,
      checked: false,
      problem: 'This statement has no running balance to check it against.',
    );
  }
  int breaks(List<BankLine> list) {
    var count = 0;
    for (var i = 1; i < list.length; i++) {
      if (list[i - 1].balance! + list[i].amount != list[i].balance) count++;
    }
    return count;
  }

  final forward = breaks(lines);
  final backward = forward == 0 ? 0 : breaks(lines.reversed.toList());
  final worst = forward < backward ? forward : backward;
  return Statement(
    lines: backward < forward ? lines.reversed.toList() : lines,
    checked: worst == 0,
    problem: worst == 0
        ? null
        : 'The balance doesn’t add up in $worst '
              '${worst == 1 ? 'place' : 'places'}, so a line may be missing '
              'or misread.',
  );
}

int? _moved(
  List<Object?> row,
  Object? Function(List<Object?> row, String name) cell,
) {
  final out = _paise(cell(row, 'out'));
  final into = _paise(cell(row, 'in'));
  if (out != null || into != null) return (into ?? 0) - (out ?? 0);
  final amount = _paise(cell(row, 'amount'));
  if (amount == null) return null;
  final type = cell(row, 'type')?.toString().toLowerCase() ?? '';
  return type.startsWith('d') ? -amount.abs() : amount;
}

/// Rupees from a number, or text like "1,234.50 Dr".
int? _paise(Object? value) {
  if (value is double) return (value * 100).round();
  if (value is! String) return null;
  final m = RegExp(
    r'^\s*(?:₹|INR|Rs\.?)?\s*(-?)([\d,]+(?:\.\d{1,2})?)\s*(dr|cr)?\.?\s*$',
    caseSensitive: false,
  ).firstMatch(value);
  if (m == null) return null;
  final paise = parseHundredths(m[2]!.replaceAll(',', ''));
  if (paise == null) return null;
  final minus = m[1] == '-' || m[3]?.toLowerCase() == 'dr';
  return minus ? -paise : paise;
}

String? _ref(Object? value) {
  final text = switch (value) {
    final double d => d.toStringAsFixed(0),
    final String s => s.trim(),
    _ => '',
  };
  return RegExp(r'^[0\-\s]*$').hasMatch(text)
      ? null
      : text.replaceAll(RegExp(r'\s+'), '');
}

const _months = 'janfebmaraprmayjunjulaugsepoctnovdec';

/// "23/12/26", "23-12-2026", "2026-12-23" or "23 Dec 2026", or the days
/// since 1900 that spreadsheets keep.
DateTime? _date(Object? value) {
  if (value is double) {
    return value > 20000 && value < 80000
        ? DateTime(1899, 12, 30 + value.floor())
        : null;
  }
  if (value is! String) return null;
  final text = value.trim();
  if (RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text) case final m?) {
    return _real(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }
  final m = RegExp(
    r'^(\d{1,2})[-/ .](\d{1,2}|[A-Za-z]{3,9})[-/ .](\d{4}|\d{2})\b',
  ).firstMatch(text);
  if (m == null) return null;
  final month =
      int.tryParse(m[2]!) ??
      _months.indexOf(m[2]!.substring(0, 3).toLowerCase()) ~/ 3 + 1;
  final year = int.parse(m[3]!);
  return _real(year < 100 ? 2000 + year : year, month, int.parse(m[1]!));
}

DateTime? _real(int year, int month, int day) {
  final date = DateTime(year, month, day);
  return date.month == month && date.day == day ? date : null;
}

String _day(DateTime d) =>
    '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';

/// The same for the same text on every phone, unlike [String.hashCode].
String _hash(String text) {
  var hash = 0x811C9DC5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(36);
}
