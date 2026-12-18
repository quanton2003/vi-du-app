import 'package:material_ui/material_ui.dart';

import 'model.dart';

// Render just one month. No fixed-extent page sliver over several centuries.
Future<DateTime?> chooseDay(
  BuildContext context,
  DateTime initial,
  DateTime last,
) {
  final limit = day(last);
  var selected = day(initial);
  if (selected.isAfter(limit)) selected = limit;
  var visible = month(selected);
  return showDialog<DateTime>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (context, update) {
        final offset = visible.weekday - 1;
        final days = DateTime(visible.year, visible.month + 1, 0).day;
        final theme = Theme.of(context).colorScheme;
        void move(DateTime m) => update(() => visible = m);
        Widget cell(int i) {
          if (i < 1 || i > days) {
            return const Expanded(child: SizedBox.shrink());
          }
          final d = DateTime(visible.year, visible.month, i);
          final active = d == selected;
          return Expanded(
            child: Material(
              color: active ? theme.primary : Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: d.isAfter(limit)
                    ? null
                    : () => update(() => selected = d),
                child: SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      '$i',
                      style: TextStyle(
                        color: active
                            ? theme.onPrimary
                            : d.isAfter(limit)
                            ? Theme.of(context).disabledColor
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 18,
          ),
          contentPadding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 346,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Tháng trước',
                        onPressed: visible == DateTime(1900)
                            ? null
                            : () => move(month(visible, -1)),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: visible.month,
                          items: [
                            for (
                              int i = 1;
                              i <=
                                  (visible.year == limit.year
                                      ? limit.month
                                      : 12);
                              i++
                            )
                              DropdownMenuItem(
                                value: i,
                                child: Text(
                                  'Tháng $i',
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                          ],
                          onChanged: (v) => move(DateTime(visible.year, v!)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: DropdownButton<int>(
                          isExpanded: true,
                          value: visible.year,
                          items: [
                            for (int i = limit.year; i >= 1900; i--)
                              DropdownMenuItem(value: i, child: Text('$i')),
                          ],
                          onChanged: (v) => move(
                            DateTime(
                              v!,
                              v == limit.year && visible.month > limit.month
                                  ? limit.month
                                  : visible.month,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tháng sau',
                        onPressed: visible == month(limit)
                            ? null
                            : () => move(month(visible, 1)),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      for (final t in [
                        'T2',
                        'T3',
                        'T4',
                        'T5',
                        'T6',
                        'T7',
                        'CN',
                      ])
                        Expanded(
                          child: Center(
                            child: Text(
                              t,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                    ],
                  ),
                  for (int i = 0; i < days + offset; i += 7)
                    Row(
                      children: [
                        for (int j = 1; j <= 7; j++) cell(i + j - offset),
                      ],
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: month(selected) == visible
                  ? () => Navigator.pop(dialog, selected)
                  : null,
              child: const Text('Chọn'),
            ),
          ],
        );
      },
    ),
  );
}
