import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vi_du/cloud.dart';
import 'package:vi_du/account.dart';
import 'package:vi_du/cloud_data.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/model.dart';

void main() {
  test(
    'Bản đồng bộ giữ khoản trả, danh mục và số dư, giữ giao diện của máy nhận',
    () {
      final day = DateTime(2026, 1, 1);
      final local = Book(
        opening: 10000000,
        theme: 2,
        entries: [
          Entry(2, 'Trả', -500000, day, 1, 0),
          Entry(1, 'Thu', 200000, day),
        ],
        loans: [Loan(1, 'Nợ', 1000000, 0, 0, 2, day)],
      );
      final copy = WalletCopy.pack(local);
      final remote = WalletCopy.unpack((copy.body, copy.hash, null, 1));
      expect(remote.book.theme, 1);
      expect(remote.book.balance, 9700000);
      expect(remote.book.outstanding, 500000);
      expect(remote.book.categories.length, local.categories.length);
      expect(remote.book.entries.last.category, local.entries.first.category);
      expect(WalletCopy.pack(remote.book).hash, copy.hash);
    },
  );
  test('Sai mã toàn vẹn hoặc vượt kích thước thì từ chối', () {
    final copy = WalletCopy.pack(const Book());
    expect(
      () => WalletCopy.unpack((copy.body, 'bad', null, 0)),
      throwsFormatException,
    );
    expect(
      () =>
          WalletCopy.unpack((Uint8List(maxCompressed + 1), copy.hash, null, 0)),
      throwsFormatException,
    );
  });
  test('Thay đổi một phía, đồng thời, mất bản gốc, đổi tài khoản', () {
    expect(compareCopies('A', 'A', null), Direction.equal);
    expect(compareCopies('B', 'A', 'A'), Direction.upload);
    expect(compareCopies('A', 'B', 'A'), Direction.download);
    expect(compareCopies('B', 'C', 'A'), Direction.conflict);
    expect(compareCopies('B', null, 'A'), Direction.conflict);
    expect(compareCopies('A', 'B', null), Direction.conflict);
  });
  for (final theme in [ThemeData.light(), ThemeData.dark()]) {
    testWidgets('Tài khoản ngoại tuyến ${theme.brightness}', (tester) async {
      final c = CloudWallet(
        () => const Book(),
        (_, _) async => fail('Không được ghi'),
        () => true,
      );
      addTearDown(c.dispose);
      tester.view.physicalSize = const Size(960, 1900);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: AccountPage(c, (_, _) async => false)),
      );
      expect(find.text('Đăng nhập bằng Google'), findsOneWidget);
      expect(c.automatic, isFalse);
      expect(tester.takeException(), isNull);
    });
  }
}
