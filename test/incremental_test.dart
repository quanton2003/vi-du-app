import 'package:vi_du/main.dart' show Wallet, Home;
import 'package:vi_du/editor.dart' show money;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vi_du/backup.dart';
import 'package:vi_du/cloud.dart';
import 'package:vi_du/database.dart';
import 'package:vi_du/delta.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/sync_remote.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final day = DateTime(2025);
  testWidgets('20 lần cập nhật số dư từ SQLite giữ nguyên thanh điều hướng', (
    tester,
  ) async {
    await tester.pumpWidget(const Wallet(initial: Book()));
    await tester.pumpAndSettle();
    final dynamic home = tester.state(find.byType(Home));
    final nav = tester.widget(find.text('Tổng quan').last);
    final store = (await tester.runAsync(
      () => Store.open(path: inMemoryDatabasePath),
    ))!;
    try {
      for (int i = 1; i <= 20; i++) {
        final updated = await tester.runAsync(
          () => store.save('entries', Entry(0, 'Thu $i', 10000, day).row),
        );
        home.publish(updated!);
        await tester.pump();
        expect(find.text(money(i * 10000)), findsWidgets);
        expect(tester.takeException(), isNull);
      }
      expect(
        identical(nav, tester.widget(find.text('Tổng quan').last)),
        isTrue,
      );
    } finally {
      await tester.runAsync(store.db.close);
    }
  });
  test(
    '20 thao tác liên tiếp chỉ ghi một bản khi xuống nền và đọc bản dự phòng',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final backup = LocalBackup();
      final saved = <String>[];
      messenger.setMockMethodCallHandler(LocalBackup.channel, (call) async {
        switch (call.method) {
          case 'status':
            return true;
          case 'info':
            return <String, Object?>{};
          case 'write':
            saved.add(call.arguments['data'] as String);
            return true;
          case 'recover':
            return {'name': 'vidu_backup_previous.json', 'data': saved.single};
        }
        return null;
      });
      addTearDown(() {
        backup.dispose();
        messenger.setMockMethodCallHandler(LocalBackup.channel, null);
      });
      await backup.load('alice');
      for (int i = 0; i < 20; i++) {
        backup.changed(Book(opening: i));
      }
      expect(saved, isEmpty);
      await Future.wait([backup.flush(), backup.flush()]);
      expect(saved.length, 1);
      expect(jsonDecode(saved.single)['opening'], 19);
      final (book, slot) = await backup.recover();
      expect(slot, 'vidu_backup_previous.json');
      expect(book.opening, 19);
      expect(legacyDigest(saved.single), isNotNull);
      expect(legacyDigest('${saved.single} '), isNull);
    },
  );

  const uid = 'A', epoch = '01234567890123456789';
  test('Hai máy, 20 giao dịch offline, mở lại, xác nhận trễ và xóa', () async {
    final dir = await Directory('build').createTemp('delta');
    final path = '${dir.path}/a.db';
    var a = await Store.open(path: path);
    final b = await Store.open(path: '${dir.path}/b.db');
    addTearDown(() async {
      await a.db.close();
      await b.db.close();
    });
    for (final device in [a, b]) {
      await device.journal.bind(uid, epoch, 0);
    }
    for (int i = 0; i < 20; i++) {
      await a.save('entries', Entry(0, 'Chi $i', -500, day).row);
    }
    await a.db.close();
    a = await Store.open(path: path);
    final sent = await a.journal.pending(uid);
    expect(sent.length, 20);
    final packet = expandChanges(compressChanges(sent));
    expect(replay((const Book(), packet, null)).book.balance, -10000);
    final book = await b.merge(uid, epoch, 0, 1, packet);
    expect(book.balance, -10000);
    expect(await b.journal.pending(uid), isEmpty);
    await expectLater(b.merge(uid, epoch, 0, 1, packet), throwsFormatException);
    expect((await b.read(b.db)).entries.length, 20);
    final id = sent.first.id;
    await a.save('entries', Entry(id, 'Sửa', -800, day).row);
    await a.journal.ack(uid, epoch, 0, sent);
    expect((await a.journal.pending(uid)).single.row!['amount'], -800);
    await b.remove('entries', id);
    final tombstones = await b.journal.pending(uid);
    expect(tombstones.single.row, isNull);
    final end = await a.merge(uid, epoch, 1, 2, tombstones);
    expect(end.entries.length, 19);
    expect(await a.journal.pending(uid), isEmpty);
    await a.settings({'theme': 1});
    expect(await a.journal.pending(uid), isEmpty);
    await a.settings({'opening': 200000});
    expect(await a.journal.pending('B'), isEmpty);
    expect((await a.journal.pending(uid)).single.table, 'settings');
    await a.journal.unlink();
    await a.journal.bind('B', 'other', 0);
    await expectLater(a.merge(uid, epoch, 2, 3, packet), throwsFormatException);
    expect((await a.read(a.db)).entries.length, 19);
  });
  test('Hai máy sửa cùng bản ghi, rollback và không mất hàng đợi', () async {
    final s = await Store.open(path: inMemoryDatabasePath);
    addTearDown(s.db.close);
    await s.journal.bind(uid, epoch, 0);
    await s.settings({'opening': 1});
    await expectLater(
      s.merge(uid, epoch, 0, 1, [
        Change('settings', 1, {'opening': 2, 'income': 0, 'cost': 0}),
      ]),
      throwsFormatException,
    );
    expect((await s.read(s.db)).opening, 1);
    expect((await s.journal.state())!['revision'], 0);
    expect((await s.journal.pending(uid)).length, 1);
  });
  test('Tách hồ sơ và tăng khoảng thử lại có giới hạn', () {
    expect(
      {
        LocalBackup.profileId(null),
        LocalBackup.profileId('A'),
        LocalBackup.profileId('B'),
      }.length,
      3,
    );
    expect(List.generate(9, retrySeconds), [
      3,
      6,
      12,
      24,
      48,
      96,
      192,
      300,
      300,
    ]);
  });
  test('Nâng SQLite v2 lên v3 không thay dữ liệu gốc', () async {
    final dir = await Directory('build').createTemp('v2');
    final path = '${dir.path}/real.db';
    final old = await openDatabase(
      path,
      version: 2,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE settings(opening INTEGER,income INTEGER,cost INTEGER)',
        );
        await db.execute(
          'CREATE TABLE loans(id INTEGER PRIMARY KEY,name TEXT,principal INTEGER,interest INTEGER,fee INTEGER,count INTEGER,first TEXT)',
        );
        await db.execute(
          'CREATE TABLE entries(id INTEGER PRIMARY KEY,name TEXT,amount INTEGER,day TEXT,loan INTEGER,period INTEGER,UNIQUE(loan,period))',
        );
        await db.execute('INSERT INTO settings VALUES(123456,0,0)');
        await Store.migrate(db);
        await db.insert('loans', Loan(1, 'Nợ', 1000, 0, 0, 2, day).row);
        await db.insert('entries', Entry(3, 'Trả', -500, day, 1, 0).row);
      },
    );
    final before = await Store(old).read(old, validate: true);
    await old.close();
    final now = await Store.open(path: path);
    expect((await now.read(now.db, validate: true)).json, before.json);
    expect(await now.db.getVersion(), 3);
    await now.db.close();
  });
}
