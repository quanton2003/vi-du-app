import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' show TextFormField, ValueKey;
import 'package:vi_du/editor.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/database.dart';
import 'package:vi_du/main.dart';

void main() {
  test('Nhắc trước một ngày, gộp khoản cùng hạn, loại kỳ đã trả', () {
    final start = DateTime(2024, 1, 1);
    final loans = [
      Loan(1, 'A', 500, 0, 0, 1, start),
      Loan(2, 'B', 700, 0, 0, 1, start),
      Loan(3, 'C', 300, 0, 0, 1, DateTime(2024, 3, 1)),
    ];
    final today = DateTime(2023, 12, 31, 17);
    final b = Book(loans: loans);
    expect(b.reminders(today), {'2023-12-31': 1200, '2024-02-29': 300});
    expect(b.reminders(start), {'2024-02-29': 300});
    final updated = Book(
      loans: loans,
      entries: [Entry(1, 'Trả', -500, today, 1, 0)],
    );
    expect(updated.reminders(today)['2023-12-31'], 700);
    expect(updated.byDate()[start]!.single.loan.name, 'B');
    expect(const Book().reminders(today), isEmpty);
  });
  testWidgets('Chạm ngày đỏ xem tổng và từng kỳ, mở xác nhận', (tester) async {
    final d = month(DateTime.now());
    await tester.pumpWidget(
      Wallet(
        initial: Book(
          loans: [
            Loan(1, 'Máy tính', 1000000, 0, 0, 1, d),
            Loan(2, 'Học phí', 500000, 0, 0, 1, d),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ví Dư'), findsOneWidget);
    await tester.tap(find.text('Dư nợ').last);
    await tester.pumpAndSettle();
    final tile = find.byKey(ValueKey(stamp(d)));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Tổng cần trả: 1.500.000 ₫'), findsOneWidget);
    expect(find.text('Máy tính · Kỳ 1/1'), findsOneWidget);
    expect(find.text('Học phí · Kỳ 1/1'), findsOneWidget);
    await tester.tap(find.text('Xác nhận đã trả').first);
    await tester.pumpAndSettle();
    expect(find.text('Xác nhận đã trả?'), findsOneWidget);
  });
  final jan = DateTime(2024, 1, 31);
  final loan = Loan(1, 'Vay', 995, 4, 2, 3, jan);
  final paid = Entry(1, 'Kỳ 1', -333, jan, 1, 0);
  test('Tất toán không trừ trùng kỳ đã trả hoặc nợ đến hạn', () {
    final b = Book(
      opening: 2000,
      income: 300,
      cost: 100,
      entries: [paid],
      loans: [loan, Loan(2, 'Dài hạn', 1500, 0, 0, 1, DateTime(2026))],
    );
    expect(b.afterPayoff, -501);
    expect(Book(opening: 2000, loans: b.loans).afterPayoff, b.afterPayoff);
    expect(const Book(opening: 300).afterPayoff, 300);
  });
  test('Dấu chấm khi nhập, sửa giữa số, xóa, dán và số dư âm', () {
    final f = MoneyFormatter();
    TextEditingValue v(String text, [int? pos]) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: pos ?? text.length),
    );
    expect(f.formatEditUpdate(v(''), v('1000000')), v('1.000.000'));
    expect(f.formatEditUpdate(v('1.000'), v('12.000', 2)), v('12.000', 2));
    expect(f.formatEditUpdate(v('1.000', 2), v('1000', 1)), v('0', 0));
    expect(f.formatEditUpdate(v(''), v('12.345.678')), v('12.345.678'));
    expect(
      MoneyFormatter(signed: true).formatEditUpdate(v(''), v('-1000000')),
      v('-1.000.000'),
    );
  });
  test('Kỳ cuối tháng, chia hết số tiền đến từng đồng', () {
    final b = Book(loans: [loan]);
    expect(b.schedule(loan).map((e) => e.date), [
      jan,
      DateTime(2024, 2, 29),
      DateTime(2024, 3, 31),
    ]);
    expect(b.outstanding, 1001);
    expect(b.due(DateTime(2024, 2)), 667);
  });
  test('Từ chối bản sao sai hoặc thanh toán trùng', () {
    expect(() => Book.read({'version': 2}), throwsFormatException);
    expect(
      Book(
        loans: [loan],
        entries: [paid, Entry(2, 'Kỳ', -333, jan, 1, 0)],
      ).validate,
      throwsFormatException,
    );
    expect(Book(entries: [paid]).validate, throwsFormatException);
    expect(() => date('2024-02-30'), throwsFormatException);
  });
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  test('SQLite lưu lâu dài, cập nhật, chống trùng và khôi phục', () async {
    final dir = await Directory('build').createTemp('vidu_test_');
    final file = File('${dir.path}/test.db');
    addTearDown(() async {
      if (await file.exists()) await file.delete();
      await dir.delete();
    });
    var s = await Store.open(path: file.path);
    addTearDown(() => s.db.close());
    await s.settings({'opening': 2000});
    await s.save('loans', {...loan.row, 'id': 0});
    final b = await s.save('entries', {...paid.row, 'id': 0});
    await s.db.close();
    s = await Store.open(path: file.path);
    expect((await s.read(s.db)).balance, 1667);
    expect(b.balance, 1667);
    expect(b.outstanding, 668);
    expect(b.sum(jan, false), 333);
    expect(b.sum(DateTime(2024, 2), false), 0);
    await expectLater(
      s.save('entries', {...paid.row, 'id': 0}),
      throwsA(isA<DatabaseException>()),
    );
    final backup = Book.read(jsonDecode(jsonEncode(b.json)) as DataRowMap);
    expect((await s.remove('loans', 1)).balance, 1667);
    expect((await s.remove('entries', 1)).balance, 2000);
    expect((await s.restore(backup)).outstanding, 668);
    await expectLater(s.restore(Book(entries: [paid])), throwsFormatException);
    expect((await s.read(s.db)).balance, 1667);
    expect((await s.remove('entries', 1)).outstanding, 1001);
    await s.save('entries', Entry(0, 'Thu', 100, jan).row);
    expect(
      (await s.save('entries', Entry(1, 'Chi', -10, jan).row)).balance,
      1990,
    );
  });
  test('SQLite đọc dữ liệu lớn, thay đổi thu chi và cập nhật tổng', () async {
    final s = await Store.open(path: inMemoryDatabasePath);
    addTearDown(s.db.close);
    final b = Book(
      entries: List.generate(550, (i) => Entry(i + 1, 'Chi', -1000, jan)),
    );
    final saved = await s.restore(b);
    expect(saved.history(jan).first.id, 550);
    expect(saved.sum(jan, false), 550000);
    expect(identical(saved.history(jan), saved.history(jan)), isTrue);
    final changed = await s.remove('entries', 1);
    expect(changed.balance, -549000);
    expect(changed.history(jan).length, 549);
    expect(saved.history(jan).length, 550);
  });
  testWidgets('Mở năm màn hình và kiểm tra nhập liệu', (tester) async {
    await tester.pumpWidget(const Wallet(initial: Book()));
    await tester.pumpAndSettle();
    expect(find.text('Số dư hiện tại'), findsOneWidget);
    for (final label in ['Dư nợ', 'Thống kê', 'Cài đặt', 'Thu chi']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(find.text(label), findsWidgets);
    }
    await tester.tap(find.text('Thêm thu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Số tiền phải lớn hơn 0'), findsOneWidget);
    final fields = find.descendant(
      of: find.byType(Editor),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(fields.first, '1000000');
    await tester.enterText(fields.last, 'Thu 1000000');
    await tester.pump();
    expect(find.text('1.000.000'), findsOneWidget);
    expect(find.text('Thu 1000000'), findsOneWidget);
  });
}
