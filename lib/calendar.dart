import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'finance.dart';
import 'model.dart';

class DebtCalendar extends StatelessWidget {
  final Book book;
  final DateTime visible;
  final ValueChanged<DateTime> onMonth;
  final void Function(Loan, Due) onPay;
  const DebtCalendar({
    super.key,
    required this.book,
    required this.visible,
    required this.onMonth,
    required this.onPay,
  });

  void showDay(BuildContext context, DateTime date, List<Payment> bills) {
    final sum = bills.fold<int>(0, (s, p) => s + p.due.amount);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .72,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(
                'Ngày ${dm(date)}',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              if (bills.isEmpty)
                const Text('Không có khoản nợ cần trả.')
              else ...[
                Text(
                  'Tổng cần trả: ${money(sum)}',
                  style: const TextStyle(
                    fontSize: 18,
                    color: red,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                for (final p in bills) ...[
                  const Divider(height: 26),
                  Text(
                    '${p.loan.name} · Kỳ ${p.due.index + 1}/${p.loan.count}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          money(p.due.amount),
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          onPay(p.loan, p.due);
                        },
                        child: const Text('Xác nhận đã trả'),
                      ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = month(visible);
    final today = day(DateTime.now());
    final bills = book.byDate();
    final offset = m.weekday - 1;
    final count = DateTime(m.year, m.month + 1, 0).day;
    final rows = ((offset + count) / 7).ceil();
    Widget cell(int n) {
      if (n < 1 || n > count) return const Expanded(child: SizedBox.shrink());
      final d = DateTime(m.year, m.month, n);
      final items = bills[d] ?? const <Payment>[];
      final marked = items.isNotEmpty;
      return Expanded(
        child: Semantics(
          button: true,
          label: '${dm(d)}, ${items.length} khoản cần trả',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey(stamp(d)),
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDay(context, d, items),
            child: Container(
              alignment: Alignment.center,
              margin: const EdgeInsets.all(2),
              height: 38,
              decoration: BoxDecoration(
                color: marked ? red : null,
                borderRadius: BorderRadius.circular(12),
                border: d == today
                    ? Border.all(
                        color: Theme.of(context).colorScheme.primary,
                        width: 2,
                      )
                    : null,
              ),
              child: Text(
                '$n',
                style: TextStyle(
                  color: marked
                      ? Colors.white
                      : d == today
                      ? Theme.of(context).colorScheme.primary
                      : null,
                  fontWeight: marked || d == today
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Lịch trả nợ',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: 'Tháng trước',
              onPressed: m.year <= 1900 && m.month == 1
                  ? null
                  : () => onMonth(month(m, -1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(ym(m), style: const TextStyle(fontWeight: FontWeight.bold)),
            IconButton(
              tooltip: 'Tháng sau',
              onPressed: m.year >= 2250 && m.month == 12
                  ? null
                  : () => onMonth(month(m, 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final s in ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'])
              Expanded(
                child: Center(
                  child: Text(
                    s,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (int i = 0; i < rows; i++)
          Row(
            children: [for (int j = 1; j <= 7; j++) cell(i * 7 + j - offset)],
          ),
        const SizedBox(height: 10),
        const Row(
          children: [
            Icon(Icons.circle, color: red, size: 11),
            SizedBox(width: 7),
            Expanded(
              child: Text(
                'Chạm ngày màu đỏ để xem khoản cần trả.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
