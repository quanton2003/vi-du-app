import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';

import 'cloud_data.dart';
import 'delta.dart';
import 'model.dart';
import 'finance.dart';

typedef Doc = DocumentReference<Map<String, dynamic>>;
const server = GetOptions(source: Source.server);

class Head {
  final String epoch;
  final int revision;
  final DateTime? time;
  Head(this.epoch, this.revision, [this.time]);
  String get tag => '${epoch}_$revision';
  Head get next => Head(epoch, revision + 1);
  Map<String, dynamic> get data => {
    'epoch': epoch,
    'revision': revision,
    'tag': tag,
    'updatedAt': FieldValue.serverTimestamp(),
  };
  static Head? parse(Map<String, dynamic>? map) {
    if (map == null) return null;
    final h = Head(
      map['epoch'] as String,
      map['revision'] as int,
      (map['updatedAt'] as Timestamp).toDate(),
    );
    if (map['tag'] != h.tag ||
        h.revision < 0 ||
        !RegExp(r'^[a-zA-Z0-9]{20}$').hasMatch(h.epoch)) {
      throw const FormatException(conflict);
    }
    return h;
  }
}

class RevisionChanged implements Exception {}

class DeltaRemote {
  final Doc head;
  DeltaRemote(this.head);
  Future<Head?> latest() async => Head.parse(
    (await head.get(server).timeout(const Duration(seconds: 15))).data(),
  );
  Future<List<Change>> changes(
    Head end,
    int after, {
    String? device,
    List<Change> pending = const [],
  }) async {
    final changes = <Change>[];
    for (int n = after + 1; n <= end.revision; n += 12) {
      final parts = await Future.wait([
        for (int r = n; r < n + 12 && r <= end.revision; r++)
          head.collection('log').doc('${end.epoch}_$r').get(server),
      ]).timeout(const Duration(seconds: 20));
      for (final part in parts) {
        final data = part.data();
        if (data == null || data['tag'] != part.id) {
          throw const FormatException(conflict);
        }
        final bytes = (data['body'] as Blob).bytes;
        if (sha256.convert(bytes).toString() != data['hash']) {
          throw const FormatException('Lô thay đổi bị lỗi.');
        }
        final rows = await compute(expandChanges, bytes);
        // An acknowledged write may have reached the server just before a crash.
        if (data['device'] == device && device != null) {
          final later = {
            for (final c in pending)
              if (c.seq > (data['seq'] as int)) c.key,
          };
          rows.removeWhere((c) => later.contains(c.key));
        }
        changes.addAll(rows);
      }
    }
    return changes;
  }

  Future<Head> push(Head old, List<Change> changes, String device) async {
    final body = await compute(compressChanges, changes);
    final next = old.next;
    final payload = {
      'tag': next.tag,
      'device': device,
      'seq': changes.last.seq,
      'body': Blob(body),
      'hash': sha256.convert(body).toString(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final ok = await head.firestore.runTransaction<bool>((tx) async {
      final remote = (await tx.get(head)).data();
      if (remote?['tag'] != old.tag) return false;
      tx.set(head.collection('log').doc(next.tag), payload);
      tx.set(head, next.data);
      return true;
    }, timeout: const Duration(seconds: 20));
    if (!ok) throw RevisionChanged();
    return next;
  }
}

// Full replay is reserved for explicit account bootstrap and recovery.
WalletCopy replay((Book, List<Change>, DateTime?) args) {
  final (book, changes, time) = args;
  final data = book.json;
  final index = {
    for (final name in tables.where((t) => t != 'settings'))
      name: {
        for (final row in data[name] as List)
          (row['id'] as int): row as DataRowMap,
      },
  };
  for (final c in changes) {
    if (c.table == 'settings') {
      data.addAll(c.row!);
      continue;
    }
    final fields = index[c.table]!;
    if (c.row == null) {
      fields.remove(c.id);
    } else {
      fields[c.id] = c.row!;
    }
  }
  for (final e in index.entries) {
    data[e.key] = e.value.values.toList();
  }
  (data['categories'] as List).sort((a, b) {
    final order = (a['position'] as int).compareTo(b['position'] as int);
    return order == 0 ? (a['id'] as int).compareTo(b['id'] as int) : order;
  });
  final next = Book.read(data)..validate();
  final copy = WalletCopy.pack(next);
  return WalletCopy.unpack((copy.body, copy.hash, time, next.theme));
}
