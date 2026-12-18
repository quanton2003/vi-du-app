import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vi_du/database.dart';
import 'package:vi_du/repository.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/catalog.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  test('Nâng từ v1 và đọc lại lịch sử, danh mục, sao lưu, giao diện', () async {
    final dir = await Directory('build').createTemp('migration_');
    final path = '${dir.path}/old.db';
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE settings(opening INTEGER,income INTEGER,cost INTEGER)',
        );
        await db.execute('INSERT INTO settings VALUES(1000,400,300)');
        await db.execute(
          'CREATE TABLE entries(id INTEGER PRIMARY KEY,name TEXT,amount INTEGER,day TEXT,loan INTEGER,period INTEGER,UNIQUE(loan,period))',
        );
        await db.execute(
          "INSERT INTO entries VALUES(1,'A',200,'2024-01-01',NULL,NULL),(2,'B',-10,'2024-01-01',NULL,NULL),(3,'Kỳ',-100,'2024-01-01',1,0)",
        );
        await db.execute(
          'CREATE TABLE loans(id INTEGER PRIMARY KEY,name TEXT,principal INTEGER,interest INTEGER,fee INTEGER,count INTEGER,first TEXT)',
        );
        await db.execute(
          "INSERT INTO loans VALUES(1,'Nợ',200,0,0,2,'2024-01-01')",
        );
      },
    );
    final legacy = Book.read({
      'version': 1,
      ...(await db.query('settings')).first,
      'entries': await db.query('entries'),
      'loans': await db.query('loans'),
    })..validate();
    await db.close();
    var s = await Store.open(path: path);
    addTearDown(() async {
      await s.db.close();
      await deleteDatabase(path);
      await dir.delete();
    });
    final b = await s.read(s.db, validate: true);
    expect(b.balance, 1090);
    expect(b.outstanding, 100);
    expect(b.income, 400);
    expect(b.cost, 300);
    expect(b.entries.map((e) => e.category), [11, 31, 29]);
    expect(b.json, legacy.json);
    final repo = CategoryRepository(s);
    final newBook = await repo.save(
      const Category(0, false, 'Mới', 'star', 0xff23634e, 50),
    );
    final added = newBook.categories.last;
    expect(added.id, greaterThan(31));
    await expectLater(
      repo.save(const Category(0, false, 'mới', 'star', 0xff23634e, 51)),
      throwsFormatException,
    );
    await expectLater(repo.remove(b.category(31)), throwsFormatException);
    final changed = await repo.save(
      Category(added.id, false, 'Tiện ích', 'home', 0xff3377aa, 50),
    );
    expect(changed.category(added.id).icon, 'home');
    expect(changed.category(added.id).color, 0xff3377aa);
    final moved = await repo.reorder([
      changed.category(added.id),
      ...changed.categories.where((c) => c.id != added.id),
    ]);
    expect(moved.categories.first.id, added.id);
    await repo.reorder(changed.categories);
    final hidden = await repo.hide(changed.category(added.id));
    expect(hidden.category(added.id).hidden, true);
    final shown = await repo.hide(hidden.category(added.id));
    expect(shown.category(added.id).hidden, false);
    await repo.hide(shown.category(added.id));
    await s.settings({'theme': 1});
    await s.db.close();
    s = await Store.open(path: path);
    final saved = await s.read(s.db);
    expect(saved.categories.length, 32);
    expect(saved.categories.last.hidden, true);
    expect(saved.theme, 1);
    expect(
      (await s.restore(
        Book.read(jsonDecode(jsonEncode(saved.json)) as DataRowMap),
      )).json,
      saved.json,
    );
    final fresh = CategoryRepository(s);
    expect(
      (await fresh.remove(saved.category(added.id))).categories.length,
      31,
    );
    expect((await s.restore(legacy)).entries.length, 3);
  });
}
