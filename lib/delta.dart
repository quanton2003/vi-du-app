import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'model.dart';

import 'package:flutter/foundation.dart' show mapEquals;

import 'cloud_data.dart' show limitedInflate;
import 'catalog.dart';

const tables = ['categories', 'loans', 'entries', 'settings'];
const conflict =
    'Có thay đổi xung đột. Hãy kiểm tra hai bản trước khi chọn bản cần giữ.';
const cap = 900000;
final _random = Random.secure();
int newId() =>
    (DateTime.now().millisecondsSinceEpoch << 21) + _random.nextInt(1 << 21);

class Change {
  final String table;
  final int id;
  final DataRowMap? row;
  final int seq;
  Change(this.table, this.id, this.row, [this.seq = 0]);
  String get key => '$table/$id';
  Map<String, Object?> get json => {
    'table': table,
    'id': id,
    'deleted': row == null,
    'data': row,
  };
  factory Change.parse(DataRowMap map) {
    final table = map['table'] as String;
    final id = map['id'] as int;
    final raw = map['data'] as DataRowMap?;
    if (!tables.contains(table) ||
        id < 1 ||
        map['deleted'] != (raw == null) ||
        (table == 'settings' && (id != 1 || raw == null))) {
      throw const FormatException('Thay đổi không hợp lệ.');
    }
    if (raw == null) return Change(table, id, null);
    if (table != 'settings' && raw['id'] != id) {
      throw const FormatException('Sai mã bản ghi.');
    }
    final row = switch (table) {
      'entries' => Entry.read(raw).row,
      'loans' => Loan.read(raw).row,
      'categories' => Category.read(raw).row,
      _ => {
        for (final key in ['opening', 'income', 'cost']) key: raw[key] as int,
      },
    };
    return Change(table, id, row);
  }
}

Uint8List compressChanges(List<Change> list) {
  final bytes = utf8.encode(jsonEncode(list.map((e) => e.json).toList()));
  final zipped = gzip.encode(bytes);
  if (bytes.length > 16000000 || zipped.length > cap) {
    throw const FormatException('Lô thay đổi quá lớn. Hãy sao lưu thủ công.');
  }
  return Uint8List.fromList(zipped);
}

List<Change> expandChanges(Uint8List body) {
  if (body.length > cap) throw const FormatException();
  final raw = limitedInflate(body);
  return [
    for (final row in jsonDecode(utf8.decode(raw)) as List)
      Change.parse(row as DataRowMap),
  ];
}

class Journal {
  static Future<void> install(Database db) async {
    await db.execute(
      'CREATE TABLE sync_state(singleton INTEGER PRIMARY KEY CHECK(singleton=1),uid TEXT NOT NULL,device TEXT NOT NULL,epoch TEXT NOT NULL,revision INTEGER NOT NULL,applying INTEGER NOT NULL DEFAULT 0,confirmed INTEGER NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE sync_queue(seq INTEGER PRIMARY KEY AUTOINCREMENT,uid TEXT NOT NULL,kind TEXT NOT NULL,rid INTEGER NOT NULL,deleted INTEGER NOT NULL,UNIQUE(uid,kind,rid))',
    );
    for (final table in tables) {
      final settings = table == 'settings';
      for (final op in settings ? ['UPDATE'] : ['INSERT', 'UPDATE', 'DELETE']) {
        final deleted = op == 'DELETE';
        final key = settings
            ? '1'
            : deleted
            ? 'OLD.id'
            : 'NEW.id';
        final condition = settings
            ? ' AND (OLD.opening IS NOT NEW.opening OR OLD.income IS NOT NEW.income OR OLD.cost IS NOT NEW.cost)'
            : table == 'categories' && op == 'UPDATE'
            ? ' AND (OLD.position IS NOT NEW.position OR OLD.hidden IS NOT NEW.hidden OR OLD.name IS NOT NEW.name OR OLD.icon IS NOT NEW.icon OR OLD.color IS NOT NEW.color OR OLD.income IS NOT NEW.income)'
            : '';
        await db.execute(
          """CREATE TRIGGER queue_${table}_$op AFTER $op ON $table
 WHEN EXISTS(SELECT 1 FROM sync_state WHERE applying=0)$condition
 BEGIN
 DELETE FROM sync_queue WHERE kind='$table' AND rid=$key AND uid=(SELECT uid FROM sync_state);
 INSERT INTO sync_queue(uid,kind,rid,deleted) SELECT uid,'$table',$key,${deleted ? 1 : 0} FROM sync_state;
 END""",
        );
      }
    }
  }

  final Database db;
  Journal(this.db);
  Future<DataRowMap?> state() async =>
      (await db.query('sync_state')).firstOrNull;
  Future<void> unlink() => db.transaction((tx) async {
    await tx.delete('sync_state');
    await tx.delete('sync_queue');
  });
  Future<void> bind(
    String uid,
    String epoch,
    int revision, {
    bool Function()? unchanged,
  }) => db.transaction((tx) async {
    if (unchanged != null && !unchanged()) {
      throw const FormatException(conflict);
    }
    await tx.delete('sync_queue');
    await tx.insert('sync_state', {
      'singleton': 1,
      'device': newId().toString(),
      'uid': uid,
      'epoch': epoch,
      'revision': revision,
      'confirmed': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<List<Change>> pending(String uid) =>
      db.transaction((tx) => _pending(tx, uid));
  Future<List<Change>> _pending(Transaction tx, String uid) async {
    final list = await tx.query(
      'sync_queue',
      where: 'uid=?',
      whereArgs: [uid],
      orderBy: 'seq',
    );
    if (list.isEmpty) return [];
    final rows = <String, DataRowMap>{};
    for (final name in list.map((r) => r['kind'] as String).toSet()) {
      if (name == 'settings') {
        rows['settings/1'] = {...(await tx.query('settings')).single}
          ..remove('theme');
      } else {
        for (final r in await tx.rawQuery(
          'SELECT t.* FROM $name t JOIN sync_queue q ON q.rid=t.id WHERE q.kind=? AND q.uid=?',
          [name, uid],
        )) {
          rows['$name/${r['id']}'] = r;
        }
      }
    }
    return [
      for (final r in list)
        Change(
          r['kind'] as String,
          r['rid'] as int,
          r['deleted'] == 1 ? null : rows['${r['kind']}/${r['rid']}']!,
          r['seq'] as int,
        ),
    ];
  }

  Future<void> advance(
    Transaction tx,
    String uid,
    String epoch,
    int old,
    int revision,
  ) async {
    final n = await tx.update(
      'sync_state',
      {
        'revision': revision,
        'applying': 0,
        'confirmed': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'uid=? AND epoch=? AND revision=?',
      whereArgs: [uid, epoch, old],
    );
    if (n != 1) throw const FormatException(conflict);
  }

  Future<void> ack(String uid, String epoch, int old, List<Change> sent) =>
      db.transaction((tx) async {
        await advance(tx, uid, epoch, old, old + 1);
        await tx.delete(
          'sync_queue',
          where: 'uid=? AND seq<=?',
          whereArgs: [uid, sent.last.seq],
        );
      });

  // Called inside the same transaction as validation and cursor advancement.
  Future<void> merge(
    Transaction tx,
    String uid,
    String epoch,
    int old,
    int revision,
    List<Change> incoming,
  ) async {
    final pending = {for (final c in await _pending(tx, uid)) c.key: c};
    final updates = <String, Change>{};
    for (final c in incoming) {
      if (updates[c.key]?.row == null &&
          updates.containsKey(c.key) &&
          c.row != null) {
        throw const FormatException(conflict);
      }
      updates[c.key] = c;
    }
    await tx.update('sync_state', {'applying': 1});
    final batch = tx.batch();
    for (final c in updates.values) {
      final local = pending[c.key];
      if (local != null) {
        if (local.row == null && c.row != null) continue;
        if (c.row != null && !mapEquals(local.row, c.row)) {
          throw const FormatException(conflict);
        }
        batch.delete('sync_queue', where: 'seq=?', whereArgs: [local.seq]);
      }
    }
    for (final c in updates.values.where(
      (c) => c.table == 'entries' && c.row != null,
    )) {
      if (pending.containsKey(c.key) && pending[c.key]!.row == null) continue;
      batch.delete('entries', where: 'id=?', whereArgs: [c.id]);
    }
    // Resolve foreign keys at commit so related edits travel together.
    await tx.execute('PRAGMA defer_foreign_keys=ON');
    for (final c in updates.values) {
      if (pending[c.key]?.row == null &&
          pending.containsKey(c.key) &&
          c.row != null) {
        continue;
      }
      if (c.row == null) {
        batch.delete(c.table, where: 'id=?', whereArgs: [c.id]);
      } else if (c.table == 'entries') {
        batch.insert('entries', c.row!);
      } else if (c.table == 'settings') {
        batch.update('settings', c.row!);
      } else {
        batch.insert(
          c.table,
          c.row!,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        batch.update(c.table, c.row!, where: 'id=?', whereArgs: [c.id]);
      }
    }
    await batch.commit(noResult: true);
    await advance(tx, uid, epoch, old, revision);
  }
}
