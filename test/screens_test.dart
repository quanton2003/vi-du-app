import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vi_du/categories.dart';
import 'package:vi_du/main.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/catalog.dart';
import 'package:vi_du/symbols.dart';
import 'package:vi_du/settings.dart';
import 'package:vi_du/pickers.dart';

void main() {
  test('Đủ danh mục, khóa icon và bảng màu', () {
    expect(defaults.where((c) => c.income).length, 11);
    expect(defaults.where((c) => !c.income).length, 20);
    expect(
      symbols.values.map((v) => v.$1).toSet().length,
      greaterThanOrEqualTo(100),
    );
    expect(symbols.keys.toSet(), iconKeys);
    expect(palette.toSet().length, greaterThanOrEqualTo(24));
    expect(foldText('ĐIỆN NƯỚC'), 'dien nuoc');
  });
  for (final theme in [0, 1]) {
    testWidgets('Màn hình hẹp, giao dịch, biểu đồ và cài đặt $theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(340, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final now = day(DateTime.now());
      await tester.pumpWidget(
        Wallet(
          initial: Book(
            theme: theme,
            entries: [
              Entry(1, 'Bữa sáng', -50000, now, null, null, 12),
              Entry(2, 'Công việc', 100000, now, null, null, 1),
            ],
            loans: [Loan(1, 'Máy', 40000, 0, 0, 1, now)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Thu chi', 'Dư nợ', 'Cài đặt', 'Thống kê']) {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        if (label == 'Thống kê') {
          expect(
            find.text('Tài sản ròng nếu trả hết nợ hôm nay'),
            findsNothing,
          );
          expect(find.text('− 40.000 ₫'), findsNothing);
        }
        if (label == 'Dư nợ') {
          expect(
            find.text('Tài sản ròng nếu trả hết nợ hôm nay'),
            findsOneWidget,
          );
          expect(find.text('10.000 ₫'), findsOneWidget);
          expect(find.text('− 40.000 ₫'), findsOneWidget);
        }
      }
      final tile = find.text('Ăn uống');
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('Bữa sáng'), findsOneWidget);
    });
  }
  testWidgets('Lọc icon, đổi màu HEX, xác thực tên', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: CategoryEditor(Book(), false, null, false)),
    );
    await tester.enterText(find.byType(TextFormField), 'Chăm sóc');
    await tester.tap(find.text('Chọn biểu tượng'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'mèo');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.pets));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.pets), findsOneWidget);
    await tester.ensureVisible(find.text('Màu tùy chỉnh · HEX'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Màu tùy chỉnh · HEX'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '#ZZZZZZ');
    await tester.pump();
    expect(find.text('Dùng dạng #23634E'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '#FA1234');
    await tester.pump();
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BadgeIcon>(find.byType(BadgeIcon)).category.color,
      0xfffa1234,
    );
    await tester.enterText(find.byType(TextFormField), 'Ăn uống');
    await tester.ensureVisible(find.text('Lưu danh mục'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu danh mục'));
    await tester.pumpAndSettle();
    expect(find.text('Tên đã có trong nhóm này'), findsOneWidget);
  });
  testWidgets('Khởi động có tên và slogan', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Startup()));
    expect(find.text('Ví Dư'), findsOneWidget);
    expect(find.text('Hiểu dòng tiền, làm chủ tài chính.'), findsOneWidget);
  });
}
