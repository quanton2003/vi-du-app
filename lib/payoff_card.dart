import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'finance.dart';
import 'model.dart';

/// The payoff scenario always uses the full wallet, independently of report filters.
class PayoffCard extends StatelessWidget {
  const PayoffCard(this.book, {super.key, required this.dueThisMonth});
  final Book book;
  final int dueThisMonth;

  @override
  Widget build(BuildContext context) {
    final net = book.afterPayoff;
    final accent = net < 0 ? const Color(0xffffd1bf) : Colors.white;
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: green,
        borderRadius: BorderRadius.circular(18),
      ),
      child: DefaultTextStyle(
        style: const TextStyle(color: Colors.white, fontSize: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tài sản ròng nếu trả hết nợ hôm nay',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                money(net),
                style: TextStyle(
                  fontSize: 32,
                  color: accent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (net < 0)
              Text(
                'Còn thiếu ${money(-net)} để trả hết nợ.',
                style: TextStyle(color: accent),
              ),
            const Divider(height: 22, color: Colors.white30),
            _line('Số dư hiện tại', money(book.balance)),
            _line(
              'Tổng dư nợ',
              book.outstanding == 0 ? money(0) : '− ${money(book.outstanding)}',
            ),

            _line('Cần trả tháng này (đã tính trên)', money(dueThisMonth)),
          ],
        ),
      ),
    );
  }

  Widget _line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Color(0xffd7eee5))),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    ),
  );
}
