import 'symbols.dart';

import 'package:material_ui/material_ui.dart';

import 'catalog.dart';
import 'pickers.dart';
import 'model.dart';
import 'repository.dart';

Future<Category?> editCategory(
  BuildContext context,
  Book book,
  bool income, {
  Category? original,
  bool fixed = false,
}) => Navigator.push<Category>(
  context,
  MaterialPageRoute(
    builder: (_) => CategoryEditor(book, income, original, fixed),
  ),
);

class CategoryEditor extends StatefulWidget {
  final Book book;
  final bool income, fixed;
  final Category? original;
  const CategoryEditor(
    this.book,
    this.income,
    this.original,
    this.fixed, {
    super.key,
  });
  @override
  State<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<CategoryEditor> {
  late final c = widget.original;
  late String name = c?.name ?? '', icon = c?.icon ?? 'category';
  late int color = c?.color ?? palette.first;
  late bool income = widget.income;
  final form = GlobalKey<FormState>();
  bool get used =>
      c != null &&
      (c!.id == debtCategory ||
          widget.book.entries.any((e) => e.category == c!.id));
  Category get result => Category(
    c?.id ?? 0,
    income,
    name.trim(),
    icon,
    color,
    c?.position ??
        widget.book.categories.fold<int>(
          0,
          (n, c) => c.position >= n ? c.position + 1 : n,
        ),
    c?.hidden ?? false,
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(c == null ? 'Thêm danh mục' : 'Sửa danh mục')),
    body: SafeArea(
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Thu')),
                ButtonSegment(value: false, label: Text('Chi')),
              ],
              selected: {income},
              onSelectionChanged: widget.fixed || used
                  ? null
                  : (v) => setState(() => income = v.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: name,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Tên danh mục'),
              onChanged: (v) => setState(() => name = v),
              validator: (s) {
                if (s!.trim().isEmpty) return 'Nhập tên danh mục';
                if (widget.book.categories.any(
                  (x) =>
                      x.income == income &&
                      x.id != c?.id &&
                      x.name.toLowerCase() == s.trim().toLowerCase(),
                )) {
                  return 'Tên đã có trong nhóm này';
                }
                return null;
              },
            ),
            Card(
              elevation: 0,
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: BadgeIcon(result),
                  title: Text(name.trim().isEmpty ? 'Xem trước' : name.trim()),
                  subtitle: const Text('Chọn biểu tượng'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final key = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(builder: (_) => IconPicker(icon)),
                    );
                    if (key != null && mounted) setState(() => icon = key);
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Màu danh mục',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            ColorPicker(color, (v) => setState(() => color = v)),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, result);
                }
              },
              child: const Text('Lưu danh mục'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
          ],
        ),
      ),
    ),
  );
}

class CategoryManager extends StatefulWidget {
  final Book book;
  final CategoryRepository repo;
  final bool income;
  final ValueChanged<Book> update;
  const CategoryManager(
    this.book,
    this.repo,
    this.income,
    this.update, {
    super.key,
  });
  @override
  State<CategoryManager> createState() => _CategoryManagerState();
}

class _CategoryManagerState extends State<CategoryManager> {
  late Book b = widget.book;
  late bool income = widget.income;
  bool saving = false;
  Future<void> commit(Future<Book> Function() op) async {
    if (saving) return;
    saving = true;
    try {
      b = await op();
      widget.update(b);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Không thể cập nhật danh mục.')),
        );
      }
    } finally {
      saving = false;
    }
  }

  Future<void> edit([Category? c]) async {
    final item = await editCategory(context, b, income, original: c);
    if (item != null && mounted) {
      income = item.income;
      await commit(() => widget.repo.save(item));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = b.categories.where((c) => c.income == income).toList();
    final used = b.entries.map((e) => e.category).toSet();
    return Scaffold(
      appBar: AppBar(title: Text(income ? 'Danh mục thu' : 'Danh mục chi')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton.icon(
                onPressed: () => edit(),
                icon: const Icon(Icons.add),
                label: const Text('Thêm danh mục'),
              ),
            ),
            const Text('Kéo biểu tượng bên trái để sắp xếp.'),
            Expanded(
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorderItem: (a, z) {
                  final move = items.removeAt(a);
                  items.insert(z, move);
                  commit(() => widget.repo.reorder(items));
                },
                itemBuilder: (_, i) {
                  final c = items[i];
                  return Material(
                    key: ValueKey(c.id),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        leading: ReorderableDragStartListener(
                          index: i,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.drag_indicator),
                              BadgeIcon(c),
                            ],
                          ),
                        ),
                        title: Text(c.name),
                        subtitle: c.hidden ? const Text('Đã ẩn') : null,
                        onTap: () => edit(c),
                        trailing: PopupMenuButton<int>(
                          itemBuilder: (_) => [
                            const PopupMenuItem(value: 0, child: Text('Sửa')),
                            PopupMenuItem(
                              value: 1,
                              child: Text(c.hidden ? 'Hiện lại' : 'Ẩn'),
                            ),
                            if (!used.contains(c.id))
                              const PopupMenuItem(value: 2, child: Text('Xóa')),
                          ],
                          onSelected: (v) async {
                            if (v == 0) {
                              await edit(c);
                            } else if (v == 1) {
                              await commit(() => widget.repo.hide(c));
                            } else if (await showDialog<bool>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text('Xóa ${c.name}?'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Hủy'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Xóa'),
                                      ),
                                    ],
                                  ),
                                ) ==
                                true) {
                              await commit(() => widget.repo.remove(c));
                            }
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
