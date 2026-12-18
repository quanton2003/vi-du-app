import 'package:material_ui/material_ui.dart';

import 'backup.dart';
import 'cloud.dart';
import 'model.dart' show Book;

Future<String?> askPassword(
  BuildContext context, {
  bool restore = false,
}) async {
  String first = '', second = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: Text(restore ? 'Mở bản sao mã hóa' : 'Bảo vệ bản sao'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                restore ? 'Nhập mật khẩu đã dùng khi sao lưu.' : 'Nên đặt mật khẩu từ 10 ký tự. Cần mật khẩu này khi đổi máy hoặc cài lại. Không thể lấy lại nếu quên.',
              ),
              TextField(
                obscureText: true,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: 'Mật khẩu'),
                onChanged: (v) => refresh(() => first = v),
              ),
              if (!restore)
                TextField(
                  obscureText: true,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Nhập lại mật khẩu',
                  ),
                  onChanged: (v) => refresh(() => second = v),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          if (!restore)
            TextButton(
              onPressed: () => Navigator.pop(ctx, ''),
              child: const Text('Không mã hóa'),
            ),
          FilledButton(
            onPressed: first.length >= 10 && (restore || first == second)
                ? () => Navigator.pop(ctx, first)
                : null,
            child: Text(restore ? 'Mở' : 'Mã hóa'),
          ),
        ],
      ),
    ),
  );
}

String storageSize(int n) =>
    n < 1024 ? '$n B' : '${(n / 1024).toStringAsFixed(1)} KB';

class StoragePage extends StatefulWidget {
  final LocalBackup copies;
  final Book Function() current;
  final AskCloud ask;
  final Future<void> Function(Book, String) restore;
  const StoragePage(
    this.copies,
    this.current,
    this.ask,
    this.restore, {
    super.key,
  });
  @override
  State<StoragePage> createState() => _StorageState();
}

class _StorageState extends State<StoragePage> {
  LocalBackup get b => widget.copies;
  bool active = false;
  String note = '';
  Future<void> run(Future<void> Function() job) async {
    if (active) return;
    setState(() {
      active = true;
      note = '';
    });
    try {
      await job();
    } catch (_) {
      note = 'Không thể hoàn thành. Kiểm tra tệp, mật khẩu và quyền thư mục.';
    } finally {
      if (mounted) setState(() => active = false);
    }
  }

  Future<void> toggle() async {
    if (b.enabled) {
      if (await widget.ask(
        'Tắt sao lưu tự động?',
        'Giữ nguyên các tệp đã lưu trên thiết bị.',
      )) {
        await b.flush();
        await b.disable();
      }
      return;
    }
    final pass = b.encrypted ? '' : await askPassword(context);
    if (pass == null) return;
    if (!b.encrypted &&
        pass.isEmpty &&
        !await widget.ask(
          'Lưu tệp không mã hóa?',
          'Người có quyền truy cập thư mục có thể đọc được dữ liệu tài chính.',
        )) {
      return;
    }
    if (await b.enable(widget.current(), pass.isEmpty ? null : pass)) {
      note = 'Đã xác minh bản sao.';
    }
  }

  Future<void> cleanup() async {
    final report = await b.scan();
    final count = report.remove.length;
    note =
        '${count + report.keep.length} tệp cũ hợp lệ · ${storageSize(report.total)}. Giữ hai bản mới nhất nếu có.';
    if (count == 0 || !mounted) return;
    final chosen = <String>{};
    final names = report.remove.keys.toList();
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Chọn bản tự động cũ'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count tệp · ${storageSize(report.bytes)}. Hai bản hợp lệ mới nhất được giữ lại. Tệp cũ không có mã chủ sở hữu. Chỉ chọn tệp bạn nhận ra là bản tự động.',
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: count,
                    itemBuilder: (_, i) {
                      final name = names[i];
                      return Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          value: chosen.contains(name),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            name,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onChanged: (v) => refresh(() {
                            if (v == true) {
                              chosen.add(name);
                            } else {
                              chosen.remove(name);
                            }
                          }),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: Text('Chọn ${chosen.length} tệp'),
            ),
          ],
        ),
      ),
    );
    if (approved != true ||
        !mounted ||
        !await widget.ask(
          'Xóa ${chosen.length} bản đã chọn?',
          'Thao tác này không thể hoàn tác. Hai bản mới nhất và các tệp không được chọn sẽ được giữ nguyên.',
        )) {
      return;
    }
    final removed = await b.call<int>('cleanup', {
      'keep': report.keep,
      'files': {for (final name in chosen) name: report.remove[name]},
    });
    note = 'Đã dọn $removed tệp.';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: b,
    builder: (context, _) {
      final locked = active || b.writing;
      Widget action(IconData icon, String label, Future<void> Function() job) =>
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              leading: Icon(icon),
              title: Text(label),
              onTap: locked ? null : () => run(job),
            ),
          );
      return Scaffold(
        appBar: AppBar(title: const Text('Sao lưu trên máy')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        title: const Text('Sao lưu tự động'),
                        value: b.enabled,
                        onChanged: locked ? null : (_) => run(toggle),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Text(
                        [
                          b.profile == LocalBackup.profileId(null)
                              ? 'Hồ sơ khách'
                              : 'Hồ sơ Google · ${b.profile.substring(0, 8)}',
                          if (b.last != null)
                            '${stamp(b.last!)} · ${storageSize(b.size)}',
                          if (b.location.isNotEmpty) b.location,
                          if (b.enabled)
                            b.encrypted ? 'Đã mã hóa · AES-GCM' : 'Chưa mã hóa',
                          if (b.failed) 'Chưa ghi được bản sao. Hãy kiểm tra quyền thư mục.',
                          'Giữ bản mới nhất và một bản dự phòng. Ghi sau 40 giây hoặc khi ứng dụng xuống nền.',
                        ].join('\n'),
                      ),
                    ),
                  ],
                ),
              ),
              if (locked) const LinearProgressIndicator(),
              if (note.isNotEmpty)
                Padding(padding: const EdgeInsets.all(12), child: Text(note)),
              if (b.enabled)
                Card(
                  child: Column(
                    children: [
                      action(Icons.save_outlined, 'Sao lưu ngay', () async {
                        await b.write(widget.current());
                        note = 'Đã kiểm tra bản sao mới nhất.';
                      }),
                      action(Icons.restore, 'Khôi phục dữ liệu', () async {
                        final (book, name) = await b.recover();
                        if (mounted) await widget.restore(book, name);
                      }),
                      action(Icons.folder_open, 'Mở thư mục sao lưu', () async {
                        await b.call<bool>('openFolder');
                      }),
                      action(
                        Icons.cleaning_services_outlined,
                        'Dọn dẹp bản sao lưu tự động cũ',
                        cleanup,
                      ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Để chọn một tệp khác, dùng Khôi phục từ tệp trong Cài đặt. Tệp xuất thủ công được giữ riêng và không mã hóa. Sau khi đổi tài khoản, hãy xác nhận lại thư mục bằng cách bật sao lưu.',
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
