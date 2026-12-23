import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// A file that can't be read as a spreadsheet, with why.
class SheetError implements Exception {
  const SheetError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The first sheet of a spreadsheet: rows of cells that are each a [String],
/// a [double] or null.
typedef Sheet = List<List<Object?>>;

/// Whether [bytes] start as an old Excel file does.
bool isXls(Uint8List bytes) =>
    bytes.length > 512 &&
    bytes[0] == 0xD0 &&
    bytes[1] == 0xCF &&
    bytes[2] == 0x11 &&
    bytes[3] == 0xE0;

/// Reads the first sheet of an Excel 97 to 2003 file, which banks still
/// export. Only values are read: no formats, formulas or macros.
///
/// The file holds a small file system (streams kept in chained sectors), and
/// the "Workbook" stream in it is a list of records, some of them cells.
Sheet readXls(Uint8List bytes) {
  try {
    return _Workbook(_workbookStream(bytes)).firstSheet();
  } on SheetError {
    rethrow;
  } on Object {
    // Any index past the end means the file is cut short or not what it says.
    throw const SheetError('This spreadsheet is damaged or incomplete.');
  }
}

const _endOfChain = 0xFFFFFFFE;

Uint8List _workbookStream(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int u16(int at) => data.getUint16(at, Endian.little);
  int u32(int at) => data.getUint32(at, Endian.little);

  // The only sizes the format has. Anything else is made up.
  if (!const {9, 12}.contains(u16(30)) || u16(32) != 6) {
    throw const SheetError('This spreadsheet is damaged.');
  }
  final sectorSize = 1 << u16(30);
  final miniSize = 1 << u16(32);
  final sectors = bytes.length ~/ sectorSize;
  final miniCutoff = u32(56);
  int offset(int sector) => (sector + 1) * sectorSize;
  final entries = sectorSize ~/ 4;

  // Where the table of sector chains itself is kept: the first 109 in the
  // header, the rest in a chain of their own.
  final tables = <int>[
    for (var i = 0; i < 109; i++)
      if (u32(76 + i * 4) < sectors) u32(76 + i * 4),
  ];
  var more = u32(68);
  // Never more passes than the file has sectors, whatever it claims.
  for (
    var n = math.min(u32(72), sectors);
    n > 0 && more < _endOfChain - 1;
    n--
  ) {
    for (var i = 0; i < entries - 1; i++) {
      final sector = u32(offset(more) + i * 4);
      if (sector < sectors) tables.add(sector);
    }
    more = u32(offset(more) + (entries - 1) * 4);
  }
  final chains = [
    for (final table in tables)
      for (var i = 0; i < entries; i++)
        if (offset(table) + i * 4 + 4 <= bytes.length)
          u32(offset(table) + i * 4),
  ];

  Uint8List read(int first) {
    final out = BytesBuilder(copy: false);
    // A chain longer than the file goes round in a circle.
    var left = chains.length + 1;
    for (var s = first; s < _endOfChain - 1; s = chains[s]) {
      if (left-- == 0) throw const SheetError('This spreadsheet is damaged.');
      final start = offset(s);
      out.add(
        Uint8List.sublistView(
          bytes,
          start,
          math.min(start + sectorSize, bytes.length),
        ),
      );
    }
    return out.toBytes();
  }

  final directory = read(u32(48));
  final entry = ByteData.sublistView(directory);
  Uint8List? rootStream;
  for (var at = 0; at + 128 <= directory.length; at += 128) {
    final length = entry.getUint16(at + 64, Endian.little);
    if (length < 2 || length > 64) continue;
    final name = String.fromCharCodes([
      for (var i = 0; i < length - 2; i += 2)
        entry.getUint16(at + i, Endian.little),
    ]);
    final start = entry.getUint32(at + 116, Endian.little);
    final size = entry.getUint32(at + 120, Endian.little);
    if (directory[at + 66] == 5) rootStream = read(start);
    if (name != 'Workbook' && name != 'Book') continue;
    if (size > bytes.length) {
      throw const SheetError('This spreadsheet is damaged.');
    }
    if (size >= miniCutoff) {
      return Uint8List.sublistView(read(start), 0, size);
    }
    // Small streams live in slices of the root's.
    final miniTable = read(u32(60));
    final mini = ByteData.sublistView(miniTable);
    final out = BytesBuilder(copy: false);
    // Each step adds a slice, so [size] also ends a chain that goes round.
    for (
      var s = start;
      s < _endOfChain - 1 && out.length < size;
      s = mini.getUint32(s * 4, Endian.little)
    ) {
      out.add(
        Uint8List.sublistView(rootStream!, s * miniSize, (s + 1) * miniSize),
      );
    }
    return Uint8List.sublistView(out.toBytes(), 0, size);
  }
  throw const SheetError('There is no sheet in this file.');
}

class _Workbook {
  _Workbook(this.bytes) : data = ByteData.sublistView(bytes);
  final Uint8List bytes;
  final ByteData data;

  int _u16(int at) => data.getUint16(at, Endian.little);

  Sheet firstSheet() {
    final rows = <int, Map<int, Object>>{};
    var strings = const <String>[];
    var depth = 0;
    var sheets = 0;
    (int, int)? formulaCell;
    for (var at = 0; at + 4 <= bytes.length;) {
      final type = _u16(at);
      final size = _u16(at + 2);
      final body = at + 4;
      at = body + size;
      void put(int row, int column, Object value) {
        // The format stops at 256 columns.
        if (column > 255) {
          throw const SheetError('This spreadsheet is damaged.');
        }
        (rows[row] ??= {})[column] = value;
      }

      switch (type) {
        case 0x0809: // Start of the workbook or of a sheet.
          if (_u16(body) != 0x0600) {
            throw const SheetError(
              'This is a very old kind of spreadsheet. Open it in a '
              'spreadsheet app and save it as CSV.',
            );
          }
          depth++;
          // Worksheets are 0x10; charts and macros are not.
          if (depth == 1 && _u16(body + 2) == 0x10) sheets++;
        case 0x000A: // End of it.
          depth--;
          if (depth == 0 && sheets > 0) return _dense(rows);
        case 0x002F:
          throw const SheetError(
            'This file has a password. Open it, save a copy without one, '
            'and choose that.',
          );
        case 0x00FC: // Every text in the workbook, once.
          final parts = [(body, body + size)];
          while (at + 4 <= bytes.length && _u16(at) == 0x003C) {
            parts.add((at + 4, at + 4 + _u16(at + 2)));
            at += 4 + _u16(at + 2);
          }
          strings = _Strings(bytes, parts).read();
        case 0x00FD: // A cell that is one of those texts.
          put(
            _u16(body),
            _u16(body + 2),
            strings[data.getUint32(body + 6, Endian.little)],
          );
        case 0x0204 || 0x00D6: // A cell with its own text.
          put(
            _u16(body),
            _u16(body + 2),
            _Strings(bytes, [(body + 6, body + size)]).one(),
          );
        case 0x0203: // A number.
          put(
            _u16(body),
            _u16(body + 2),
            data.getFloat64(body + 6, Endian.little),
          );
        case 0x027E: // A number packed into four bytes.
          put(_u16(body), _u16(body + 2), _packed(body + 6));
        case 0x00BD: // Several of those in a row.
          final first = _u16(body + 2);
          for (var i = 0; body + 4 + i * 6 + 6 <= body + size - 2; i++) {
            put(_u16(body), first + i, _packed(body + 6 + i * 6));
          }
        case 0x0006: // A formula: its last result.
          if (_u16(body + 12) == 0xFFFF) {
            formulaCell = (_u16(body), _u16(body + 2));
          } else {
            put(
              _u16(body),
              _u16(body + 2),
              data.getFloat64(body + 6, Endian.little),
            );
          }
        case 0x0207: // The text a formula came to.
          if (formulaCell case (final row, final column)) {
            put(row, column, _Strings(bytes, [(body, body + size)]).one());
          }
          formulaCell = null;
      }
    }
    if (sheets == 0) throw const SheetError('There is no sheet in this file.');
    return _dense(rows);
  }

  /// Either the top 30 bits of a double or a whole number, perhaps in
  /// hundredths.
  double _packed(int at) {
    final raw = data.getUint32(at, Endian.little);
    final double value;
    if (raw & 2 != 0) {
      value = (data.getInt32(at, Endian.little) >> 2).toDouble();
    } else {
      value = (ByteData(8)..setUint32(4, raw & 0xFFFFFFFC, Endian.little))
          .getFloat64(0, Endian.little);
    }
    return raw & 1 != 0 ? value / 100 : value;
  }

  /// Every row, each only as long as what is in it.
  static Sheet _dense(Map<int, Map<int, Object>> rows) {
    if (rows.isEmpty) return [];
    final height = rows.keys.reduce(math.max) + 1;
    return [
      for (var r = 0; r < height; r++)
        if (rows[r] case final cells?)
          [for (var c = 0; c <= cells.keys.reduce(math.max); c++) cells[c]]
        else
          const [],
    ];
  }
}

/// Reads texts that may run on from one record into the next.
class _Strings {
  _Strings(this.bytes, this.parts) : _at = parts.first.$1;
  final Uint8List bytes;
  final List<(int, int)> parts;
  var _part = 0;
  int _at;

  int _byte() {
    while (_at >= parts[_part].$2) {
      _at = parts[++_part].$1;
    }
    return bytes[_at++];
  }

  int _u16() => _byte() | _byte() << 8;
  int _u32() => _u16() | _u16() << 16;

  List<String> read() {
    _u32(); // How many cells use them.
    final count = _u32();
    return [for (var i = 0; i < count; i++) one()];
  }

  String one() {
    final length = _u16();
    final flags = _byte();
    final runs = flags & 8 != 0 ? _u16() : 0;
    final extra = flags & 4 != 0 ? _u32() : 0;
    var wide = flags & 1 != 0;
    final units = <int>[];
    while (units.length < length) {
      if (_at >= parts[_part].$2) {
        // The rest of a text split between records says again how wide its
        // letters are.
        _at = parts[++_part].$1;
        wide = bytes[_at++] & 1 != 0;
      }
      units.add(wide ? _u16() : _byte());
    }
    for (var skip = runs * 4 + extra; skip > 0; skip--) {
      _byte();
    }
    return String.fromCharCodes(units);
  }
}

/// Reads comma, tab, semicolon or pipe separated text, with quotes.
Sheet readDelimited(String text) {
  final body = text.startsWith('﻿') ? text.substring(1) : text;
  final sample = const LineSplitter().convert(body).take(60).toList();
  int uses(String mark) => sample.fold(
    0,
    (sum, line) => sum + math.min(12, mark.allMatches(line).length),
  );
  final mark = [
    ',', '\t', ';', '|', //
  ].reduce((a, b) => uses(b) > uses(a) ? b : a);
  final rows = <List<Object?>>[];
  var row = <Object?>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    final text = cell.toString().trim();
    row.add(text.isEmpty ? null : text);
    cell.clear();
  }

  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < body.length && body[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.toString().trim().isEmpty) {
      quoted = true;
    } else if (c == mark) {
      endCell();
    } else if (c == '\n') {
      endCell();
      rows.add(row);
      row = [];
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    endCell();
    rows.add(row);
  }
  return rows;
}
