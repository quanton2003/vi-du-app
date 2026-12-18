import 'catalog.dart';
import 'model.dart';
import 'database.dart';

class CategoryRepository {
  final Store store;
  CategoryRepository(this.store);
  Future<Book> save(Category c) => store.save('categories', c.row);
  Future<Book> hide(Category c) =>
      store.save('categories', {...c.row, 'hidden': c.hidden ? 0 : 1});
  Future<Book> remove(Category c) => store.change((tx) async {
    if ((await tx.query(
      'entries',
      where: 'category=?',
      whereArgs: [c.id],
      limit: 1,
    )).isNotEmpty) {
      throw const FormatException('Hãy ẩn danh mục này để giữ lịch sử.');
    }
    await tx.delete('categories', where: 'id=?', whereArgs: [c.id]);
  });
  Future<Book> reorder(List<Category> items) => store.change((tx) async {
    final b = tx.batch();
    for (var i = 0; i < items.length; i++) {
      b.update(
        'categories',
        {'position': i},
        where: 'id=?',
        whereArgs: [items[i].id],
      );
    }
    await b.commit(noResult: true);
  });
}
