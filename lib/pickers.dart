import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'symbols.dart';

String foldText(String text) {
  var s = text.toLowerCase().trim();
  const sets = [
    'àáảãạăằắẳẵặâầấẩẫậ',
    'èéẻẽẹêềếểễệ',
    'ìíỉĩị',
    'òóỏõọôồốổỗộơờớởỡợ',
    'ùúủũụưừứửữự',
    'ỳýỷỹỵ',
    'đ',
  ];
  for (var i = 0; i < sets.length; i++) {
    s = s.replaceAll(RegExp('[${sets[i]}]'), 'aeiouyd'[i]);
  }
  return s;
}

class BadgeIcon extends StatelessWidget {
  final Category category;
  const BadgeIcon(this.category, {super.key});
  @override
  Widget build(BuildContext context) {
    final color = Color(category.color);
    final bg = Color.alphaBlend(
      color.withValues(alpha: .15),
      Theme.of(context).colorScheme.surface,
    );
    final ink = ThemeData.estimateBrightnessForColor(bg) == Brightness.light
        ? Colors.black
        : Colors.white;
    var fg = color;
    for (var i = 0; i < 8; i++) {
      final a = fg.computeLuminance() + .05, b = bg.computeLuminance() + .05;
      if (a / b >= 3 || b / a >= 3) break;
      fg = Color.lerp(fg, ink, .2)!;
    }
    return CircleAvatar(
      backgroundColor: bg,
      foregroundColor: fg,
      child: Icon(symbols[category.icon]!.$1, size: 21),
    );
  }
}

class IconPicker extends StatefulWidget {
  final String selected;
  const IconPicker(this.selected, {super.key});
  @override
  State<IconPicker> createState() => _IconPickerState();
}

class _IconPickerState extends State<IconPicker> {
  String group = 'Tất cả', query = '';
  @override
  Widget build(BuildContext context) {
    final matches = symbols.entries
        .where(
          (e) =>
              (group == 'Tất cả' || group == e.value.$2) &&
              foldText('${e.value.$2} ${e.value.$3} ${e.key}').contains(query),
        )
        .toList();
    final theme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Chọn biểu tượng')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'Tìm biểu tượng',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (s) => setState(() => query = foldText(s)),
              ),
              const SizedBox(height: 8),
              DropdownButton<String>(
                isExpanded: true,
                value: group,
                items: [
                  for (final g in {
                    'Tất cả',
                    ...symbols.values.map((v) => v.$2),
                  })
                    DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: (v) => setState(() => group = v!),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: matches.isEmpty
                    ? const Center(child: Text('Không tìm thấy biểu tượng'))
                    : GridView.builder(
                        key: ValueKey((query, group)),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              (MediaQuery.sizeOf(context).width ~/ 58).clamp(
                                6,
                                8,
                              ),
                          mainAxisSpacing: 5,
                          crossAxisSpacing: 5,
                        ),
                        itemCount: matches.length,
                        itemBuilder: (_, i) {
                          final e = matches[i];
                          final active = e.key == widget.selected;
                          return Material(
                            color: active
                                ? theme.primaryContainer
                                : theme.surface,
                            borderRadius: BorderRadius.circular(12),
                            child: IconButton(
                              tooltip: e.value.$3,
                              onPressed: () => Navigator.pop(context, e.key),
                              icon: Icon(
                                e.value.$1,
                                color: active ? theme.onPrimaryContainer : null,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ColorPicker extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const ColorPicker(this.selected, this.onSelect, {super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final c in {...palette, selected})
            InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onSelect(c),
              child: CircleAvatar(
                radius: 18,
                backgroundColor: Color(c),
                child: c == selected
                    ? Icon(
                        Icons.check,
                        color:
                            ThemeData.estimateBrightnessForColor(Color(c)) ==
                                Brightness.light
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
            ),
        ],
      ),
      TextButton.icon(
        onPressed: () async {
          final result = await showDialog<int>(
            context: context,
            builder: (_) => _Mix(selected),
          );
          if (result != null && context.mounted) onSelect(result);
        },
        icon: const Icon(Icons.palette_outlined),
        label: const Text('Màu tùy chỉnh · HEX'),
      ),
    ],
  );
}

class _Mix extends StatefulWidget {
  final int start;
  const _Mix(this.start);
  @override
  State<_Mix> createState() => _MixState();
}

class _MixState extends State<_Mix> {
  late int value = widget.start;
  String get hex => '#${value.toRadixString(16).substring(2).toUpperCase()}';
  late final field = TextEditingController(text: hex);
  bool invalid = false;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Pha màu'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              color: Color(value),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: field,
            decoration: InputDecoration(
              labelText: 'HEX',
              errorText: invalid ? 'Dùng dạng #23634E' : null,
            ),
            onChanged: (v) => setState(() {
              invalid = !RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(v);
              if (!invalid) {
                value =
                    0xff000000 | int.parse(v.replaceAll('#', ''), radix: 16);
              }
            }),
          ),
          for (final shift in [16, 8, 0])
            Slider(
              activeColor: Color(0xff000000 | (255 << shift)),
              max: 255,
              value: ((value >> shift) & 255).toDouble(),
              onChanged: (v) => setState(() {
                value = (value & ~(255 << shift)) | (v.round() << shift);
                invalid = false;
                field.text = hex;
              }),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: invalid ? null : () => Navigator.pop(context, value),
        child: const Text('Chọn'),
      ),
    ],
  );
}
