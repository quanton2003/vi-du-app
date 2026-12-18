import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'model.dart';
import 'finance.dart';

String encodeBook(Book b) {
  b.validate();
  return jsonEncode(b.json);
}

Book decodeBook(String data) =>
    Book.read(jsonDecode(data) as DataRowMap)..validate();

class LegacyScan {
  final keep = <String, String>{}, remove = <String, String>{};
  int bytes = 0, total = 0;
}

class LocalBackup extends ChangeNotifier {
  static const channel = MethodChannel('vidu/backup');
  bool enabled = false, failed = false, encrypted = false, writing = false;
  String profile = profileId(null), location = '';
  static String profileId(String? uid) => sha256
      .convert(utf8.encode(uid == null ? 'guest' : 'google:$uid'))
      .toString();
  DateTime? last;
  int size = 0;
  Timer? _timer;
  Book? _pending;
  bool _closed = false;
  Future<void> _tail = Future.value();
  void emit() {
    if (!_closed) notifyListeners();
  }

  Future<T> _serial<T>(Future<T> Function() job) {
    final next = _tail.then((_) => job());
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<T?> call<T>(String action, [Map<String, Object?> args = const {}]) =>
      channel.invokeMethod<T>(action, {'profile': profile, ...args});
  Future<void> load([String? uid]) async {
    _timer?.cancel();
    if (_pending != null) await flush();
    await _serial(() async {
      profile = profileId(uid);
      enabled = false;
      _pending = null;
      failed = false;
      enabled = await call<bool>('status') ?? false;
      await info();
      emit();
    });
  }

  Future<void> info() async {
    final details = await call<Map>('info');
    location = details?['location'] as String? ?? '';
    size = details?['size'] as int? ?? 0;
    final ms = details?['time'] as int? ?? 0;
    last = ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
    encrypted = details?['encrypted'] == true;
  }

  Future<bool> enable(Book book, [String? password]) => _serial(() async {
    enabled =
        await call<bool>('enable', {
          'data': await compute(encodeBook, book),
          'password': password,
        }) ??
        false;
    if (enabled) {
      await info();
      failed = false;
    }
    emit();
    return enabled;
  });
  Future<void> disable() => _serial(() async {
    _timer?.cancel();
    _pending = null;
    await call<bool>('disable');
    enabled = false;
    emit();
  });
  void changed(Book book) {
    if (!enabled || _closed) return;
    _pending = book;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 40), flush);
  }

  Future<void> flush() async {
    _timer?.cancel();
    final b = _pending;
    if (b == null || !enabled) return;
    _pending = null;
    try {
      await write(b);
    } catch (_) {
      _pending ??= b;
      failed = true;
      emit();
    }
  }

  Future<void> write(Book book) async {
    if (!enabled) return;
    final scope = profile;
    if (identical(book, _pending)) {
      _pending = null;
      _timer?.cancel();
    }
    await _serial(() async {
      if (scope != profile || !enabled) {
        throw const FormatException('Hồ sơ đã thay đổi.');
      }
      writing = true;
      emit();
      try {
        if (await call<bool>('write', {
              'data': await compute(encodeBook, book),
            }) !=
            true) {
          throw const FormatException('Không ghi được bản sao.');
        }
        await info();
        failed = false;
      } catch (_) {
        failed = true;
        rethrow;
      } finally {
        writing = false;
        emit();
      }
    });
  }

  Future<Book> decode(String raw, [String? password]) async {
    if (raw.startsWith('{"viduBackup"') || raw.contains('"viduBackup":1')) {
      raw = (await call<String>('decode', {
        'data': raw,
        'password': password,
      }))!;
    }
    return compute(decodeBook, raw);
  }

  Future<(Book, String)> recover() async {
    final data = (await call<Map>('recover'))!;
    return (await decode(data['data'] as String), data['name'] as String);
  }

  Future<LegacyScan> scan() async {
    final scope = profile;
    final report = LegacyScan();
    for (final item in (await call<List>('legacy'))!) {
      if (scope != profile) throw const FormatException('Hồ sơ đã thay đổi.');
      final name = item['name'] as String;
      try {
        final match = RegExp(
          r'^ViDu-(\d{8})-(\d{6})-(\d{3})-[a-f0-9]{8}\.json$',
        ).firstMatch(name)!;
        final time = DateTime.parse('${match[1]}T${match[2]}.${match[3]}');
        if ((time.millisecondsSinceEpoch - (item['modified'] as int)).abs() >
            120000) {
          continue;
        }
        final raw = (await call<String>('legacyRead', {'name': name}))!;
        final digest = await compute(legacyDigest, raw);
        if (digest == null) continue;
        report.total += item['size'] as int;
        if (report.keep.length < 2) {
          report.keep[name] = digest;
        } else {
          report.remove[name] = digest;
          report.bytes += item['size'] as int;
        }
      } catch (_) {
        continue;
      }
    }
    return report;
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    super.dispose();
  }
}

String? legacyDigest(String raw) {
  final book = decodeBook(raw);
  if (jsonEncode(book.json) != raw) return null;
  return base64Encode(sha256.convert(utf8.encode(raw)).bytes);
}
