import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'model.dart';
import 'pickers.dart';
import 'report.dart';

const inColor = Color(0xff24956e), outColor = Color(0xffdb6846);

class Statistics extends StatefulWidget {
  final Book book;
  const Statistics(this.book, {super.key});
  @override
  State<Statistics> createState() => _StatisticsState();
}

class _StatisticsState extends State<Statistics> {
  int range = 2;
  bool income = false;
  Period? custom;
  late Report report;
  static const labels = [
    'Hôm nay',
    'Tuần này',
    'Tháng này',
    'Tháng trước',
    'Năm nay',
    'Tùy chọn',
    '6 tháng',
    '12 tháng',
  ];
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(Statistics old) {
    super.didUpdateWidget(old);
    if (widget.book != old.book) refresh();
  }

  void refresh() {
    final p = range == 5 ? custom! : Period.preset(range, DateTime.now());
    Period? compare;
    if (range == 1) {
      compare = Period(Period.shift(p.start, -7), Period.shift(p.end, -7));
    }
    if (range == 3 || range >= 6) {
      compare = Period(
        month(
          p.start,
          range == 3
              ? -1
              : range == 6
              ? -6
              : -12,
        ),
        p.start,
      );
    }
    if (range == 2 || range == 4) {
      final start = month(p.start, range == 2 ? -1 : -12);
      final end = Period.shift(start, p.days);
      compare = Period(start, end.isAfter(p.start) ? p.start : end);
    }
    report = Report(widget.book, p, compare: compare);
  }

  Future<void> choose(int i) async {
    if (i == 5) {
      final dates = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
        saveText: 'Áp dụng',
      );
      if (dates == null || !mounted) return;
      custom = Period(dates.start, Period.shift(dates.end, 1));
    }
    setState(() {
      range = i;
      refresh();
    });
  }

  Widget box(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    elevation: 0,
    color: Theme.of(context).colorScheme.surface,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget metric(String label, int value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Flexible(
          child: FittedBox(
            child: Text(
              money(value),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    ),
  );
  void details(int id) {
    final c = widget.book.category(id);
    final entries = [...report.items[id]!]
      ..sort((a, b) => b.when.compareTo(a.when));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ListView.builder(
          itemCount: entries.length + 1,
          itemBuilder: (_, i) {
            if (i == 0) {
              return Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: BadgeIcon(c),
                  title: Text(c.name),
                  subtitle: Text('Tổng cộng · ${money(report.groups[id]!)}'),
                ),
              );
            }
            final e = entries[i - 1];
            return Material(
              type: MaterialType.transparency,
              child: ListTile(
                title: Text(e.name),
                subtitle: Text('${dm(e.when)} · ${money(e.amount)}'),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.book, r = report;
    final ids = r.ids(b, income), expenses = r.ids(b, false);
    final total = income ? r.total.income : r.total.expense;
    final title = Theme.of(context).textTheme.titleMedium;
    final diff = r.total.expense - r.previous;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: labels.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => ChoiceChip(
              showCheckmark: false,
              label: Text(labels[i]),
              selected: range == i,
              onSelected: (_) => choose(i),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            '${dm(r.period.start)} – ${dm(Period.shift(r.period.end, -1))}',
          ),
        ),
        box([
          metric('Tổng thu', r.total.income),
          metric('Tổng chi', r.total.expense),
          const Divider(),
          metric('Chênh lệch', r.total.net),
          metric('Chi bình quân/ngày', r.daily),
          metric(
            diff == 0
                ? 'Chi bằng kỳ trước'
                : diff > 0
                ? 'Chi tăng so với kỳ trước'
                : 'Chi giảm so với kỳ trước',
            diff.abs(),
          ),
          if (expenses.isNotEmpty)
            metric(
              'Chi nhiều nhất · ${b.category(expenses.first).name}',
              r.groups[expenses.first]!,
            ),
        ]),
        if (r.groups.isEmpty)
          box([
            const Icon(Icons.receipt_long_outlined, size: 42),
            const SizedBox(height: 10),
            const Text(
              'Chưa có giao dịch trong khoảng này.',
              textAlign: TextAlign.center,
            ),
          ])
        else ...[
          box([
            Text('Tỷ trọng theo danh mục', style: title),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Chi')),
                ButtonSegment(value: true, label: Text('Thu')),
              ],
              selected: {income},
              onSelectionChanged: (v) => setState(() => income = v.first),
            ),
            if (ids.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Chưa có giao dịch loại này.'),
              )
            else ...[
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: GestureDetector(
                    onTapUp: (e) {
                      final offset = e.localPosition - const Offset(100, 100);
                      if (offset.distance < 67 || offset.distance > 100) return;
                      var angle =
                          (atan2(offset.dy, offset.dx) + pi / 2) % (2 * pi);
                      for (final id in ids) {
                        angle -= 2 * pi * (r.groups[id]! / total);
                        if (angle <= 0) {
                          details(id);
                          break;
                        }
                      }
                    },
                    child: CustomPaint(
                      painter: _Ring([
                        for (final id in ids)
                          (Color(b.category(id).color), r.groups[id]! / total),
                      ]),
                      child: SizedBox.square(
                        dimension: 200,
                        child: Center(
                          child: SizedBox(
                            width: 120,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(money(total), style: title),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              for (final id in ids)
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: BadgeIcon(b.category(id)),
                    onTap: () => details(id),
                    title: Text(b.category(id).name),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${money(r.groups[id]!)} · ${percent(r.groups[id]!, total)}',
                        ),
                        const SizedBox(height: 5),
                        LinearProgressIndicator(
                          value: r.groups[id]! / total,
                          color: Color(b.category(id).color),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ]),
          box([
            Text(
              'Thu và chi theo ${r.monthly ? 'tháng' : 'ngày'}',
              style: title,
            ),
            const SizedBox(height: 8),
            const Wrap(
              spacing: 16,
              children: [
                Text('● Thu', style: TextStyle(color: inColor)),
                Text('● Chi', style: TextStyle(color: outColor)),
              ],
            ),
            const SizedBox(height: 8),
            _Bars(r, key: ObjectKey(r)),
          ]),
        ],
      ],
    );
  }
}

class _Ring extends CustomPainter {
  final List<(Color, double)> data;
  _Ring(this.data);
  @override
  void paint(Canvas canvas, Size size) {
    var start = -pi / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 30;
    for (final (color, share) in data) {
      final arc = 2 * pi * share;
      canvas.drawArc(
        const Rect.fromLTWH(16, 16, 168, 168),
        start,
        arc,
        false,
        paint..color = color,
      );
      start += arc;
    }
  }

  @override
  bool shouldRepaint(_Ring old) => old.data != data;
}

class _Bars extends StatefulWidget {
  final Report r;
  const _Bars(this.r, {super.key});
  @override
  State<_Bars> createState() => _BarsState();
}

class _BarsState extends State<_Bars> {
  late final bars = widget.r.bars.entries.toList();
  late int selected = bars.length - 1;
  late final peak = bars.fold<int>(
    1,
    (v, e) => max(v, max(e.value.income, e.value.expense)),
  );
  String label(int i) =>
      widget.r.monthly ? ym(bars[i].key) : dm(bars[i].key).substring(0, 5);
  Widget bar(int n, Color c) => Container(
    width: 12,
    height: n == 0 ? 0 : max(2.0, 120 * (n / peak)),
    decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        height: 166,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          reverse: true,
          itemCount: bars.length,
          itemBuilder: (_, j) {
            final i = bars.length - 1 - j;
            final t = bars[i].value;
            return InkWell(
              onTap: () => setState(() => selected = i),
              child: Container(
                width: 60,
                color: selected == i
                    ? Theme.of(context).colorScheme.primaryContainer
                          .withValues(alpha: .45)
                    : null,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        bar(t.income, inColor),
                        const SizedBox(width: 3),
                        bar(t.expense, outColor),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      child: Text(
                        label(i),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 10),
      Text(
        '${label(selected)} · Thu ${money(bars[selected].value.income)}\nChi ${money(bars[selected].value.expense)}',
      ),
    ],
  );
}
