import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'model.dart';
import 'delta.dart';
import 'catalog.dart';
import 'finance.dart';

Book _decode(DataRowMap data) {
  final book = Book.read(data);
  if (data['validate'] == true) book.validate();
  return book;
}

class Store {
  static const schemaVersion = 3;
  final Database db;
  late final journal = Journal(db);
  Book? _book;
  bool remoteCommit = false;
  Future<void> Function(Book)? afterCommit;
  Store(this.db);
  static Future<Store> open({String? path}) async => Store(
    await openDatabase(
      path ?? join(await getDatabasesPath(), 'vidu.db'),
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onDowngrade: (db, old, version) async {
        throw StateError('Dữ liệu dùng phiên bản mới hơn. Hãy cập nhật Ví Dư.');
      },
      onUpgrade: (db, old, version) async {
        if (old == 1 && version == 3) {
          await migrate(db);
          final checks = await db.rawQuery('PRAGMA foreign_key_check');
          if (checks.isNotEmpty) {
            throw StateError('Liên kết danh mục không hợp lệ');
          }
        } else if (old != 2) {
          throw StateError('Chưa hỗ trợ nâng dữ liệu $old lên $version');
        }
        await Journal.install(db);
      },
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE settings(opening INTEGER,income INTEGER,cost INTEGER)',
        );
        await db.insert('settings', {'opening': 0, 'income': 0, 'cost': 0});
        await db.execute(
          'CREATE TABLE loans(id INTEGER PRIMARY KEY,name TEXT,principal INTEGER,interest INTEGER,fee INTEGER,count INTEGER,first TEXT)',
        );
        await db.execute(
          'CREATE TABLE entries(id INTEGER PRIMARY KEY,name TEXT,amount INTEGER,day TEXT,loan INTEGER,period INTEGER,UNIQUE(loan,period))',
        );
        await migrate(db);
        await Journal.install(db);
      },
    ),
  );
  static Future<void> migrate(Database db) async {
    await db.execute(
      'ALTER TABLE settings ADD COLUMN theme INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute(
      'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT,income INTEGER NOT NULL,name TEXT NOT NULL,icon TEXT NOT NULL,color INTEGER NOT NULL,position INTEGER NOT NULL,hidden INTEGER NOT NULL)',
    );
    final batch = db.batch();
    for (final c in defaults) {
      batch.insert('categories', c.row);
    }
    await batch.commit(noResult: true);
    await db.execute(
      'ALTER TABLE entries ADD COLUMN category INTEGER REFERENCES categories(id)',
    );
    await db.execute(
      'UPDATE entries SET category=CASE WHEN loan IS NOT NULL THEN 29 WHEN amount>0 THEN 11 ELSE 31 END',
    );
    await db.execute('CREATE INDEX entry_category ON entries(category)');
  }

  Future<Book> read(DatabaseExecutor tx, {bool validate = false}) async {
    final entries = await tx.query('entries');
    final loans = await tx.query('loans');
    final data = <String, Object?>{
      'version': 2,
      'categories': await tx.query('categories', orderBy: 'position,id'),
      ...(await tx.query('settings')).single,
      'validate': validate,
      'entries': entries,
      'loans': loans,
    };
    final result = entries.length > 500 || loans.length > 25
        ? await compute(_decode, data)
        : _decode(data);
    if (identical(tx, db)) _book = result;
    return result;
  }

  Future<Book> change(
    Future<void> Function(Transaction) write, {
    Book? Function(Book)? update,
    bool remote = false,
  }) async {
    final next = await db.transaction((tx) async {
      await write(tx);
      final cached = _book;
      if (update != null && cached != null) {
        final result = update(cached);
        if (result != null) {
          result.validate();
          return result;
        }
      }
      return read(tx, validate: true);
    });
    _book = next;
    remoteCommit = remote;
    try {
      await afterCommit?.call(next);
    } finally {
      remoteCommit = false;
    }
    return next;
  }

  Future<Book> merge(
    String uid,
    String epoch,
    int old,
    int revision,
    List<Change> incoming,
  ) => change(
    (tx) => journal.merge(tx, uid, epoch, old, revision, incoming),
    remote: true,
  );

  Book _entries(Book b, List<Entry> entries) => Book(
    opening: b.opening,
    theme: b.theme,
    income: b.income,
    cost: b.cost,
    categories: b.categories,
    loans: b.loans,
    entries: entries,
  );
  Future<Book> settings(DataRowMap values) => change((tx) async {
    await tx.update('settings', values);
  });
  Future<Book> save(String table, DataRowMap row) {
    int? inserted;
    return change(
      (tx) async {
        if (table == 'entries' && row['loan'] != null) {
          final found = await tx.query(
            'categories',
            where: 'id=?',
            whereArgs: [debtCategory],
          );
          if (found.isEmpty) {
            final item = defaults.firstWhere((c) => c.id == debtCategory);
            final names = (await tx.query(
              'categories',
              columns: ['name'],
              where: 'income=0',
            )).map((r) => (r['name'] as String).toLowerCase()).toSet();
            var label = item.name;
            for (var i = 2; names.contains(label.toLowerCase()); i++) {
              label = '${item.name} ($i)';
            }
            await tx.insert('categories', {...item.row, 'name': label});
          }
        }
        if (row['id'] == 0) {
          final data = {...row}..remove('id');
          if ((await tx.query('sync_state', columns: ['uid'])).isNotEmpty) {
            data['id'] = newId();
          }
          inserted = await tx.insert(table, data);
        } else {
          await tx.update(table, row, where: 'id=?', whereArgs: [row['id']]);
        }
      },
      update: table == 'entries' && row['loan'] == null
          ? (b) {
              final entry = Entry.read({...row, 'id': ?inserted});
              final next = b.entries.toList();
              if (inserted != null) {
                next.add(entry);
              } else {
                final i = next.indexWhere((e) => e.id == entry.id);
                if (i < 0) return null;
                next[i] = entry;
              }
              return _entries(b, next);
            }
          : null,
    );
  }

  Future<Book> remove(String table, int id) => change(
    (tx) async {
      if (table == 'loans') {
        await tx.update(
          'entries',
          {'loan': null, 'period': null},
          where: 'loan=?',
          whereArgs: [id],
        );
      }
      await tx.delete(table, where: 'id=?', whereArgs: [id]);
    },
    update: table == 'entries'
        ? (b) => _entries(b, b.entries.where((e) => e.id != id).toList())
        : null,
  );
  Future<Book> restore(Book book, {bool detach = false}) => change((tx) async {
    if (detach) {
      await tx.delete("sync_state");
      await tx.delete("sync_queue");
    }
    book.validate();
    final batch = tx.batch();
    batch.delete('entries');
    batch.delete('loans');
    batch.delete('categories');
    for (final c in book.categories) {
      batch.insert('categories', c.row);
    }
    batch.update('settings', book.settings);
    for (final l in book.loans) {
      batch.insert('loans', l.row);
    }
    for (final e in book.entries) {
      batch.insert('entries', e.row);
    }
    await batch.commit(noResult: true);
  });
}
