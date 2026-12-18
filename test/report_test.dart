import 'package:flutter_test/flutter_test.dart';
import 'package:vi_du/model.dart';
import 'package:vi_du/report.dart';

void main() {
  test('Tạo nợ không ghi chi, trả một kỳ chỉ tính khoản chi thực tế', () {
    final d = DateTime(2026, 1, 10);
    final p = Period.preset(2, d);
    final loans = [Loan(1, 'Vay', 900000, 80000, 20000, 2, d)];
    final unpaid = Book(opening: 3000000, loans: loans);
    expect(Report(unpaid, p).total.expense, 0);
    expect(Report(unpaid, p).groups, isEmpty);
    final paid = Book(
      opening: 3000000,
      loans: loans,
      entries: [Entry(1, 'Trả kỳ 1', -500000, d, 1, 0)],
    );
    expect(Report(paid, p).total.expense, 500000);
    expect(Report(paid, p).groups[29], 500000);
  });
  test('Thống kê đúng ngày, tháng, kỳ trước và phân loại thu chi', () {
    final d = DateTime(2024, 2, 29);
    final b = Book(
      entries: [
        Entry(1, 'Thu', 5000, d),
        Entry(2, 'Ăn', -700, d, null, null, 12),
        Entry(3, 'Chi', -300, DateTime(2024, 2, 1)),
        Entry(4, 'Cũ', -600, DateTime(2024, 1, 31)),
        Entry(5, 'Sau', -1, DateTime(2024, 3, 1)),
      ],
    );
    final r = Report(b, Period.preset(2, d));
    expect(r.total.net, 4000);
    expect(r.previous, 600);
    expect(r.daily, 34);
    expect(r.ids(b, false), [12, 31]);
    expect(r.bars.length, 29);
    expect(r.bars[d]!.expense, 700);
    expect(percent(700, 1000), '70,0%');
    expect(Report(b, Period.preset(6, d)).bars.length, 6);
    expect(Report(b, Period.preset(7, d)).bars.length, 12);
    expect(Report(b, Period.preset(0, d)).total.expense, 700);
  });
}
