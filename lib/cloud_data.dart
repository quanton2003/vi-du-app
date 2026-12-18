import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'finance.dart';
import 'model.dart';

// A whole book keeps loan payments and their transactions in the same revision.
enum Direction { equal, upload, download, conflict }

Direction compareCopies(String local, String? remote, String? common) {
  if (local == remote) return Direction.equal;
  if (common == null || remote == null) return Direction.conflict;
  if (common == remote) return Direction.upload;
  if (common == local) return Direction.download;
  return Direction.conflict;
}

const maxCompressed = 900000;
const maxDecoded = 16000000;

class _LimitedBytes implements Sink<List<int>> {
  final bytes = BytesBuilder();
  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > maxDecoded) {
      throw const FormatException('Bản sao quá lớn.');
    }
    bytes.add(chunk);
  }

  @override
  void close() {}
}

Uint8List limitedInflate(Uint8List bytes) {
  final sink = _LimitedBytes();
  final decoder = gzip.decoder.startChunkedConversion(sink);
  decoder.add(bytes);
  decoder.close();
  return sink.bytes.takeBytes();
}

class WalletCopy {
  final String hash;
  final Uint8List body;
  final Book book;
  final DateTime? time;
  WalletCopy._(this.hash, this.body, this.book, this.time);

  factory WalletCopy.pack(Book book) {
    book.validate();
    final data = book.json;
    // The device theme is local. Row order is not part of the financial state.
    data['theme'] = 0;
    for (final name in ['entries', 'loans']) {
      (data[name] as List).sort(
        (a, b) => (a['id'] as int).compareTo(b['id'] as int),
      );
    }
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length > maxDecoded) {
      throw const FormatException(
        'Dữ liệu quá lớn để đồng bộ. Hãy xuất tệp cục bộ.',
      );
    }
    final zipped = gzip.encode(bytes);
    if (zipped.length > maxCompressed) {
      throw const FormatException(
        'Bản nén vượt 900 KB. Dữ liệu trên máy vẫn an toàn.',
      );
    }
    return WalletCopy._(
      sha256.convert(bytes).toString(),
      Uint8List.fromList(zipped),
      book,
      null,
    );
  }

  static WalletCopy unpack((Uint8List, String, DateTime?, int) input) {
    final (bytes, hash, time, theme) = input;
    if (bytes.length > maxCompressed) throw const FormatException();
    final sink = _LimitedBytes();
    final decoder = gzip.decoder.startChunkedConversion(sink);
    decoder.add(bytes);
    decoder.close();
    final raw = sink.bytes.takeBytes();
    if (sha256.convert(raw).toString() != hash) {
      throw const FormatException('Bản sao không toàn vẹn.');
    }
    final row = jsonDecode(utf8.decode(raw)) as DataRowMap;
    final book = Book.read({...row, 'theme': theme})..validate();
    if (WalletCopy.pack(book).hash != hash) {
      throw const FormatException('Phiên bản dữ liệu không tương thích.');
    }
    return WalletCopy._(hash, bytes, book, time);
  }
}

bool emptyWallet(Book book) =>
    book.entries.isEmpty &&
    book.loans.isEmpty &&
    book.opening == 0 &&
    book.income == 0 &&
    book.cost == 0 &&
    jsonEncode(book.json['categories']) ==
        jsonEncode(const Book().json['categories']);

Book combineWallets((Book, Book) input) {
  final (local, cloud) = input;
  if (emptyWallet(local)) return cloud;
  final merged = local.json;
  final other = cloud.json;
  for (final field in ['opening', 'income', 'cost']) {
    if (merged[field] == 0) merged[field] = other[field];
  }
  for (final table in ['categories', 'loans', 'entries']) {
    final rows = merged[table] as List;
    final byId = {for (final row in rows) row['id']: row};
    for (final row in other[table] as List) {
      final old = byId[row['id']];
      if (old == null) {
        rows.add(row);
        continue;
      }
      if (jsonEncode(old) != jsonEncode(row)) {
        throw const FormatException(
          'Cùng mã nhưng khác nội dung. Hãy kiểm tra hai ví trước khi chọn thay thế.',
        );
      }
    }
  }
  return Book.read(merged)..validate();
}
