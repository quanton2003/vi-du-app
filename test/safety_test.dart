import 'package:flutter/services.dart' show MethodChannel;
import 'package:vi_du/editor.dart' show money;

import 'dart:convert';
import 'dart:io';

import 'package:vi_du/home_tiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vi_du/backup.dart';
import 'package:vi_du/database.dart';
import 'package:vi_du/day_picker.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/repository.dart';
import 'package:vi_du/catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  testWidgets('Yêu cầu ghim đúng mẫu và hướng dẫn khi launcher từ chối', (
    tester,
  ) async {
    const channel = MethodChannel('home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var supported = true;
    final pins = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'isRequestPinWidgetSupported') return supported;
      if (call.method == 'requestPinWidget') {
        pins.add(call.arguments['android'] as String);
        return null;
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(home: TilePreferences(HomeTiles(), () => const Book())),
    );
    for (final label in ['2×2', '4×1', '4×2']) {
      await tester.tap(find.textContaining(label).first);
      await tester.pumpAndSettle();
    }
    expect(pins, HomeTiles.providers);
    supported = false;
    await tester.tap(find.textContaining('2×2').first);
    await tester.pumpAndSettle();
    expect(find.text('Thêm từ màn hình chính'), findsOneWidget);
    expect(pins.length, 3);
  });
  test('Widget giữ tùy chọn, đồng bộ sau trả nợ và che giá trị', () async {
    const channel = MethodChannel('home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? raw;
    final updated = <String>[];
    messenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'getWidgetData') return raw;
      if (c.method == 'saveWidgetData') raw = c.arguments['data'] as String;
      if (c.method == 'updateWidget') {
        updated.add(c.arguments['android'] as String);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final now = DateTime.now();
    final tiles = HomeTiles();
    await tiles.sync(const Book(opening: 2000000));
    expect(jsonDecode(raw!)['hide'], true);
    expect(jsonDecode(raw!)['balance'], money(2000000));
    expect(
      tileSnapshot(const Book(opening: 9876543210), now, {})['balance'],
      money(9876543210),
    );
    tiles.options['hide'] = false;
    expect(jsonDecode(raw!).containsKey('dark'), false);
    final debt = Loan(1, 'Nợ', 1000000, 0, 0, 2, now);
    await tiles.sync(Book(opening: 2000000, loans: [debt]));
    expect(jsonDecode(raw!)['afterPayoff'], money(1000000));
    await tiles.sync(
      Book(
        opening: 2000000,
        loans: [debt],
        entries: [Entry(1, 'Trả', -500000, now, 1, 0)],
      ),
    );
    final m = jsonDecode(raw!);
    expect(m['balance'], money(1500000));
    expect(m['outstanding'], money(500000));
    expect(m['afterPayoff'], money(1000000));
    expect(m['expense'], money(500000));
    expect(updated, [for (var i = 0; i < 3; i++) ...HomeTiles.providers]);
    final reopened = HomeTiles();
    await reopened.load();
    expect(reopened.options, tiles.options);
    for (final a in WalletAction.values) {
      expect(walletAction(Uri.parse('vidu://widget/${a.name}')), a);
    }
    expect(walletAction(Uri.parse('vidu://widget/delete')), isNull);
  });
  databaseFactory = databaseFactoryFfi;
  test(
    'Nâng APK không tái tạo SQLite v2, sao lưu chỉ sau đồng ý và commit',
    () async {
      final directory = await Directory('build').createTemp('safe_');
      final path = '${directory.path}/wallet.db';
      var s = await Store.open(path: path);
      final backup = LocalBackup();
      final files = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(LocalBackup.channel, (call) async {
        if (call.method == 'disable' || call.method == 'status') return false;
        if (call.method == 'info') return <String, Object?>{};
        files.add(call.arguments['data'] as String);
        return true;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(LocalBackup.channel, null);
        await s.db.close();
      });
      await backup.load();
      s.afterCommit = backup.write;
      final first = await s.settings({'opening': 5000000});
      expect(files, isEmpty);
      await backup.enable(first);
      final d = DateTime(2024, 1, 1);
      final added = await CategoryRepository(s)
          .save(const Category(0, false, 'Tùy chọn', 'star', 0xff124578, 81));
      await s.save(
        'entries',
        Entry(0, 'Chi', -123456, d, null, null, added.categories.last.id).row,
      );
      await s.save('loans', Loan(0, 'Vay', 1000000, 0, 0, 2, d).row);
      final b = await s.save(
        'entries',
        Entry(0, 'Đã trả', -500000, d, 1, 0).row,
      );
      expect(files.length, 5);
      await expectLater(
        s.save('entries', Entry(0, 'Trùng', -500000, d, 1, 0).row),
        throwsA(isA<DatabaseException>()),
      );
      expect(files.length, 5);
      await s.db.close();
      s = await Store.open(path: path);
      final after = await s.read(s.db, validate: true);
      expect(after.json, b.json);
      expect(after.balance, 4376544);
      expect(after.outstanding, 500000);
      expect(after.categories.last.name, 'Tùy chọn');
      expect(Book.read(jsonDecode(files.last) as DataRowMap).json, after.json);
      await backup.disable();
      await backup.write(after);
      expect(files.length, 5);
    },
  );
  test('Không mở hạ schema và không thay bảng phiên bản mới hơn', () async {
    final folder = await Directory('build').createTemp('future_');
    final path = '${folder.path}/next.db';
    final future = await openDatabase(
      path,
      version: Store.schemaVersion + 1,
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE sentinel(id INTEGER)');
        await db.insert('sentinel', {'id': 97});
      },
    );
    await future.close();
    await expectLater(Store.open(path: path), throwsA(anything));
    final read = await openDatabase(path, readOnly: true);
    expect((await read.query('sentinel')).single['id'], 97);
    expect(await read.getVersion(), Store.schemaVersion + 1);
    await read.close();
  });
  testWidgets('Chọn ngày trên màn hình có kích thước lẻ và năm nhuận', (
    t,
  ) async {
    t.view.physicalSize = const Size(1220, 2712);
    t.view.devicePixelRatio = 3.2;
    addTearDown(t.view.reset);
    DateTime? result;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await chooseDay(
                  ctx,
                  DateTime(2024, 1, 29),
                  DateTime(2200, 12, 31),
                );
              },
              child: const Text('Ngày'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Ngày'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Tháng sau'));
    await t.pumpAndSettle();
    await t.tap(find.text('29'));
    await t.pumpAndSettle();
    await t.tap(find.text('Chọn'));
    await t.pumpAndSettle();
    expect(result, DateTime(2024, 2, 29));
    expect(t.takeException(), isNull);
  });
}
