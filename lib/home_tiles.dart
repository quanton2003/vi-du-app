import 'dart:convert';

import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'finance.dart';
import 'model.dart';

enum WalletAction { overview, income, expense }

WalletAction? walletAction(Uri uri) {
  if (uri.scheme != 'vidu' ||
      uri.host != 'widget' ||
      uri.pathSegments.length != 1) {
    return null;
  }
  return WalletAction.values
      .where((v) => v.name == uri.pathSegments.first)
      .firstOrNull;
}

const tileDefaults = <String, bool>{
  'hide': true,
  'assets': true,
  'debt': true,
  'net': true,
  'flows': true,
  'buttons': true,
};

Map<String, Object> tileSnapshot(
  Book b,
  DateTime now,
  Map<String, bool> options,
) {
  final prefs = {...tileDefaults, ...options};
  // Only the private app cache holds amounts. RemoteViews masks each instance.
  String value(int v) => money(v);
  return {
    ...prefs,
    'month': now.year * 100 + now.month,
    if (prefs['assets']!) 'balance': value(b.balance),
    if (prefs['debt']!) 'outstanding': value(b.outstanding),
    if (prefs['net']!) 'afterPayoff': value(b.afterPayoff),
    if (prefs['flows']!) ...{
      'income': value(b.sum(now, true)),
      'expense': value(b.sum(now, false)),
    },
  };
}

class HomeTiles {
  static const key = 'wallet_snapshot_v1';
  static const providers = ['BalanceWidget', 'TotalsWidget', 'OverviewWidget'];
  Map<String, bool> options = {...tileDefaults};
  Future<void> _queue = Future.value();
  String? _previous;
  int privacyRevision = 0;
  Future<void> load() async {
    final raw = await HomeWidget.getWidgetData<String>(key);
    if (raw == null) return;
    final obj = jsonDecode(raw) as Map<String, dynamic>;
    privacyRevision = obj['privacyRevision'] as int? ?? 0;
    for (final k in tileDefaults.keys) {
      if (obj[k] is bool) options[k] = obj[k] as bool;
    }
  }

  Future<void> sync(Book book, {bool force = false}) {
    final raw = jsonEncode({
      ...tileSnapshot(book, DateTime.now(), options),
      'privacyRevision': privacyRevision,
    });
    final task = _queue.then((_) async {
      if (!force && raw == _previous) return;
      if (await HomeWidget.saveWidgetData<String>(key, raw) != true) {
        throw StateError('Không lưu được tiện ích');
      }
      for (final name in providers) {
        if (await HomeWidget.updateWidget(androidName: name) != true) {
          throw StateError('Không làm mới được tiện ích');
        }
      }
      _previous = raw;
    });
    _queue = task.catchError((Object _) {});
    return task;
  }
}

class TilePreferences extends StatefulWidget {
  final HomeTiles tiles;
  final Book Function() current;
  const TilePreferences(this.tiles, this.current, {super.key});
  @override
  State<TilePreferences> createState() => _TilePreferencesState();
}

class _TilePreferencesState extends State<TilePreferences> {
  bool saving = false;
  Future<void> set(String key, bool value) async {
    if (saving) return;
    setState(() => saving = true);
    widget.tiles.options[key] = value;
    if (key == 'hide') widget.tiles.privacyRevision++;
    try {
      await widget.tiles.sync(widget.current(), force: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Chưa cập nhật được tiện ích. Hãy kiểm tra màn hình chính và thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> pin(int i) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      if (await HomeWidget.isRequestPinWidgetSupported() == true) {
        await widget.tiles.sync(widget.current(), force: true);
        if (mounted) {
          await HomeWidget.requestPinWidget(
            androidName: HomeTiles.providers[i],
          );
        }
        return;
      }
    } catch (_) {
      // The launcher can refuse a pin request even when it advertises support.
    } finally {
      if (mounted) setState(() => saving = false);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm từ màn hình chính'),
        content: const Text(
          'Máy chưa cho phép ghim trực tiếp. Chụm hai ngón trên màn hình chính → Tiện ích → Tiện ích Android. Tìm Ví Dư rồi kéo mẫu bạn muốn ra màn hình.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đã hiểu'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.tiles.options;
    Widget toggle(String k, String title, [String? desc]) => Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
        title: Text(title),
        subtitle: desc == null ? null : Text(desc),
        value: prefs[k]!,
        onChanged: saving ? null : (v) => set(k, v),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Tiện ích màn hình chính',
          style: TextStyle(fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Thêm vào màn hình chính',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
            Card(
              child: Column(
                children: [
                  for (final item in [
                    '2×2  ·  Số dư',
                    '4×1  ·  Thanh tài sản',
                    '4×2  ·  Tổng quan',
                  ].indexed)
                    Material(
                      type: MaterialType.transparency,
                      child: ListTile(
                        title: Text(item.$2),
                        trailing: const Icon(Icons.add_circle_outline),
                        onTap: saving ? null : () => pin(item.$1),
                      ),
                    ),
                ],
              ),
            ),
            Card(
              child: Column(
                children: [
                  toggle(
                    'hide',
                    'Ẩn số tiền mặc định',
                    'Đổi công tắc để áp dụng cho tất cả. Chạm mắt trên từng tiện ích để đổi riêng.',
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Tiện ích tự chuyển sáng hoặc tối theo điện thoại, kể cả khi Ví Dư đã đóng.',
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Thông tin hiển thị',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
            Card(
              child: Column(
                children: [
                  toggle(
                    'assets',
                    'Số dư / Tổng tài sản',
                    'Số dư hiện có trong Ví Dư.',
                  ),
                  toggle('debt', 'Tổng dư nợ', 'Khi mở rộng'),
                  toggle(
                    'net',
                    'Tài sản ròng',
                    'Khi mở rộng · Số dư trừ toàn bộ dư nợ',
                  ),
                  toggle('flows', 'Thu chi tháng này', 'Khi đủ chỗ'),
                  toggle('buttons', 'Nút Thêm thu và Thêm chi', '4×2'),
                ],
              ),
            ),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cách thêm tiện ích',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 10),
                    Text(
                      '1. Nhấn giữ chỗ trống trên màn hình chính hoặc chụm hai ngón tay trên Xiaomi.\n\n2. Chọn Tiện ích. Nếu cần, mở danh sách tiện ích Android và tìm Ví Dư.\n\n3. Giữ và kéo mẫu 2×2, 4×1 hoặc 4×2 ra màn hình. Nhấn giữ để chỉnh kích thước nếu trình khởi chạy hỗ trợ.\n\nChạm nền để mở Tổng quan. Nút thêm chỉ mở biểu mẫu, chưa ghi giao dịch.',
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
