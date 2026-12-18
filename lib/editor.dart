import 'day_picker.dart';
import 'catalog.dart';
import 'pickers.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'model.dart';

final _vnd = NumberFormat.decimalPattern('vi');
String money(int n) => '${_vnd.format(n)} ₫';

class MoneyFormatter extends TextInputFormatter {
  final bool signed;
  MoneyFormatter({this.signed = false});
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var text = newValue.text;
    var cursor = newValue.selection.extentOffset;
    if (cursor < 0) cursor = text.length;
    // Backspacing a grouping dot should remove the preceding digit.
    if (oldValue.selection.isCollapsed &&
        oldValue.selection.extentOffset == cursor + 1 &&
        oldValue.text.length == text.length + 1 &&
        oldValue.text[cursor] == '.' &&
        cursor > 0) {
      text = text.replaceRange(cursor - 1, cursor, '');
      cursor--;
    }
    final raw = text.replaceAll('.', '');
    if (raw.isEmpty) return TextEditingValue.empty;
    if (signed && raw == '-') {
      return const TextEditingValue(
        text: '-',
        selection: TextSelection.collapsed(offset: 1),
      );
    }
    final n = int.tryParse(raw, radix: 10);
    if (n == null ||
        n > limit ||
        n < (signed ? -limit : 0) ||
        raw.contains('+')) {
      return oldValue;
    }
    final formatted = _vnd.format(n);
    if (formatted == newValue.text) return newValue;
    var remaining = text.substring(cursor).replaceAll('.', '').length;
    var offset = formatted.length;
    while (offset > 0 && remaining > 0) {
      if (formatted[--offset] != '.') remaining--;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

final _dayFormat = DateFormat('dd/MM/yyyy');
final _monthFormat = DateFormat('MM/yyyy');
String dm(DateTime d) => _dayFormat.format(d);
String ym(DateTime d) => _monthFormat.format(d);
const green = Color(0xff23634e);
const red = Color(0xffae482f);

class Editor extends StatefulWidget {
  final String title;
  final Map<String, Object> fields;
  final bool? incoming;
  final DateTime? initial;
  final String? note;
  final bool locked;
  final List<Category> categories;
  final int? category;
  final Future<Category?> Function(bool)? addCategory;
  const Editor(
    this.title,
    this.fields, {
    super.key,
    this.incoming,
    this.initial,
    this.note,
    this.locked = false,
    this.categories = const [],
    this.category,
    this.addCategory,
  });
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  final key = GlobalKey<FormState>();
  late final values = {...widget.fields};
  late bool? incoming = widget.incoming;
  late final categories = [...widget.categories];
  late int? chosen = widget.category;
  Widget choose() {
    final items = categories
        .where(
          (c) => c.income == incoming && (!c.hidden || c.id == widget.category),
        )
        .toList();
    chosen ??= items.firstOrNull?.id;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey((incoming, chosen)),
              initialValue: chosen,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Danh mục'),
              validator: (v) => v == null ? 'Hãy thêm danh mục' : null,
              items: [
                for (final c in items)
                  DropdownMenuItem(
                    value: c.id,
                    child: Row(
                      children: [
                        BadgeIcon(c),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: (v) => chosen = v,
            ),
          ),
          IconButton(
            tooltip: 'Thêm danh mục',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () async {
              final c = await widget.addCategory!(incoming!);
              if (c != null && mounted) {
                setState(() {
                  categories.add(c);
                  chosen = c.id;
                });
              }
            },
          ),
        ],
      ),
    );
  }

  late DateTime? selected = widget.initial;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.note != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(widget.note!),
              ),
            if (incoming != null)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Thu')),
                  ButtonSegment(value: false, label: Text('Chi')),
                ],
                selected: {incoming!},
                onSelectionChanged: (s) => setState(() {
                  incoming = s.first;
                  chosen = null;
                }),
              ),
            if (incoming != null) choose(),
            for (final f in widget.fields.entries)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: field(f.key, f.value),
              ),
            if (selected != null)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_today_outlined),
                  title: Text(
                    incoming == null ? 'Ngày trả kỳ đầu' : 'Ngày giao dịch',
                  ),
                  subtitle: Text(dm(selected!)),
                  onTap: widget.locked
                      ? null
                      : () async {
                          final d = await chooseDay(
                            context,
                            selected!,
                            incoming == null
                                ? DateTime(2200, 12, 31)
                                : DateTime.now(),
                          );
                          if (d != null && mounted) {
                            setState(() => selected = d);
                          }
                        },
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () {
                if (key.currentState!.validate()) {
                  key.currentState!.save();
                  Navigator.pop(context, {
                    ...values,
                    'date': selected,
                    'in': incoming,
                    'category': chosen,
                  });
                }
              },
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    ),
  );
  Widget field(String name, Object value) {
    final numeric = value is int;
    final count = name == 'Số kỳ';
    final signed = name == 'Số dư ban đầu';
    return TextFormField(
      initialValue: numeric && !count ? _vnd.format(value) : value.toString(),
      inputFormatters: numeric && !count
          ? [MoneyFormatter(signed: signed)]
          : null,
      readOnly: count && widget.locked,
      keyboardType: numeric
          ? TextInputType.numberWithOptions(signed: signed)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: name,
        suffixText: numeric && !count ? '₫' : null,
      ),
      validator: (s) {
        final t = s!.trim();
        if (!numeric) {
          return t.isEmpty || t.length > 200 ? 'Nhập từ 1 đến 200 ký tự' : null;
        }
        final n = int.tryParse(count ? t : t.replaceAll('.', ''), radix: 10);
        if (count) {
          return n == null || n < 1 || n > 600 ? 'Nhập từ 1 đến 600 kỳ' : null;
        }
        if (n == null || n > limit || n < (signed ? -limit : 0)) {
          return 'Nhập số nguyên tối đa 15 chữ số';
        }
        if (n == 0 && ['Số tiền', 'Tiền gốc'].contains(name)) {
          return 'Số tiền phải lớn hơn 0';
        }
        return null;
      },
      onSaved: (s) => values[name] = numeric
          ? int.parse(s!.trim().replaceAll('.', ''), radix: 10)
          : s!.trim(),
    );
  }
}
