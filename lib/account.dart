import 'finance.dart';
import 'editor.dart' show money;

import 'package:material_ui/material_ui.dart';

import 'cloud.dart';

class AccountPage extends StatelessWidget {
  final CloudWallet cloud;
  final AskCloud ask;
  const AccountPage(this.cloud, this.ask, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cloud,
    builder: (context, _) {
      final user = cloud.user;
      final dark = Theme.of(context).brightness == Brightness.dark;
      final green = dark ? const Color(0xffbde6c5) : const Color(0xff23634e);
      final text = Theme.of(context).textTheme;
      Widget action(
        IconData icon,
        String title,
        String detail,
        VoidCallback onTap,
      ) => Material(
        type: MaterialType.transparency,
        child: ListTile(
          enabled: !cloud.busy,
          leading: Icon(icon, color: green),
          title: Text(title),
          subtitle: Text(detail),
          trailing: const Icon(Icons.chevron_right, size: 19),
          onTap: onTap,
        ),
      );
      Widget section(String label, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 22, 0, 8),
            child: Text(label, style: text.titleMedium),
          ),
          Card(
            elevation: 0,
            margin: EdgeInsets.zero,
            color: Theme.of(context).colorScheme.surface,
            child: Column(children: rows),
          ),
        ],
      );
      return Scaffold(
        appBar: AppBar(title: const Text('Tài khoản và dữ liệu')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: dark
                          ? const Color(0xff123c30)
                          : const Color(0xffe9f1e9),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'ví dư.',
                              style: text.titleLarge?.copyWith(
                                color: green,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            Icon(
                              cloud.automatic
                                  ? Icons.cloud_sync_outlined
                                  : Icons.phone_android,
                              color: green,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Text(
                          user == null
                              ? 'Ví trên thiết bị'
                              : user.displayName ?? 'Tài khoản Google',
                          style: text.titleLarge,
                        ),
                        if (user != null)
                          SelectableText("${cloud.email}\nUID · ${user.uid}"),
                        const SizedBox(height: 8),
                        Text(cloud.describe(cloud.current())),
                        const SizedBox(height: 12),
                        Text(
                          cloud.summary,
                          style: TextStyle(
                            color: green,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (cloud.last != null)
                          Text(
                            'Lần đồng bộ gần nhất · ${stamp(cloud.last!)}',
                            style: text.bodySmall,
                          ),
                        if (cloud.busy)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: LinearProgressIndicator(),
                          ),
                      ],
                    ),
                  ),
                  if (user == null) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        'Bạn có thể tiếp tục dùng Ví Dư ngoại tuyến. Đăng nhập chỉ liên kết tài khoản. Bạn tự chọn khi nào gửi dữ liệu lên Firestore.',
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: cloud.busy
                          ? null
                          : () => showRecovery(context, cloud, ask),
                      icon: const Icon(Icons.login),
                      label: const Text('Đăng nhập bằng Google'),
                    ),
                  ] else ...[
                    section('Đám mây Google', [
                      action(
                        Icons.cloud_download_outlined,
                        'Khôi phục từ đám mây',
                        'Xem trước, hợp nhất hoặc thay thế',
                        () => showRecovery(context, cloud, ask),
                      ),
                      action(
                        Icons.cloud_upload_outlined,
                        'Sao lưu lên đám mây',
                        'Lưu một bản riêng cho tài khoản này',
                        () => cloud.transfer('backup', ask),
                      ),
                      action(
                        Icons.sync,
                        'Đồng bộ ngay',
                        cloud.automatic
                            ? 'Kiểm tra thay đổi trên các thiết bị'
                            : 'Xác nhận nguồn dữ liệu để bắt đầu',
                        () => cloud.automatic
                            ? cloud.sync(ask: ask)
                            : startSync(context, cloud, ask),
                      ),
                      SwitchListTile(
                        title: const Text('Tự động đồng bộ'),
                        subtitle: const Text('Khi mở ứng dụng và có mạng'),
                        value: cloud.automatic,
                        onChanged: cloud.busy
                            ? null
                            : (on) async {
                                if (on) {
                                  await startSync(context, cloud, ask);
                                } else if (await ask(
                                  'Tắt đồng bộ?',
                                  'Ví trên máy được giữ lại. Thay đổi chưa gửi sẽ không được đồng bộ.',
                                )) {
                                  await cloud.run(cloud.stop);
                                }
                              },
                      ),
                    ]),
                    section('Tài khoản Google', [
                      action(
                        Icons.logout,
                        'Đăng xuất',
                        'Tắt đồng bộ và giữ ví trên thiết bị',
                        () async {
                          if (await ask(
                            'Đăng xuất khỏi Ví Dư?',
                            'Dữ liệu vẫn nằm trên máy và có thể được xem khi chưa đăng nhập. Các thay đổi đang chờ sẽ không được gửi. Khi đổi hồ sơ, bật lại sao lưu cục bộ để xác nhận nơi lưu.',
                          )) {
                            await cloud.logout();
                          }
                        },
                      ),
                    ]),
                  ],
                  if (cloud.canUndo)
                    section('Dự phòng trên máy', [
                      action(
                        Icons.undo,
                        'Quay lại trước khi khôi phục',
                        'Bản gần nhất trên thiết bị',
                        () => cloud.undo(ask),
                      ),
                    ]),
                  const SizedBox(height: 18),
                  Text(
                    'Ví trên máy dùng chung khi đổi tài khoản. Chỉ tải lên tài khoản của bạn. Đồng bộ hoạt động khi ứng dụng đang mở và có mạng. Thay đổi khác bản ghi được ghép tự động. Khi xung đột cùng bản ghi, bạn chọn bản cần giữ. Bản ghi đã xóa được ưu tiên.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> startSync(
  BuildContext context,
  CloudWallet cloud,
  AskCloud ask,
) async {
  final upload = await showDialog<bool>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Chọn nguồn đồng bộ'),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Xem ví trên đám mây'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Dùng ví trên máy làm bản chính'),
        ),
      ],
    ),
  );
  if (upload == null || !context.mounted) return;
  if (upload) {
    await cloud.transfer('current', ask);
  } else {
    await showRecovery(context, cloud, ask);
  }
}

Future<void> showRecovery(
  BuildContext context,
  CloudWallet cloud,
  AskCloud ask,
) async {
  bool visible() =>
      context.mounted && ModalRoute.of(context)?.isCurrent == true;
  if (cloud.busy) return;
  if (cloud.user == null) await cloud.login();
  if (!visible()) return;
  if (cloud.user != null) {
    await cloud.recover((copies, warnings) async {
      if (!visible()) return null;
      final slots = copies.keys.toList()
        ..sort(
          (a, b) => (copies[b]!.time?.millisecondsSinceEpoch ?? 0).compareTo(
            copies[a]!.time?.millisecondsSinceEpoch ?? 0,
          ),
        );
      return showDialog<(String, bool)>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Tìm thấy dữ liệu tài chính'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(cloud.email),
              for (final warning in warnings)
                Text(
                  warning,
                  style: TextStyle(color: Theme.of(c).colorScheme.error),
                ),
              for (final slot in slots)
                Builder(
                  builder: (_) {
                    final copy = copies[slot]!, book = copy.book;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Divider(height: 28),
                        Text(
                          sourceNames[slot]!,
                          style: Theme.of(c).textTheme.titleMedium,
                        ),
                        if (copy.time != null) Text(stamp(copy.time!)),
                        Text(cloud.describe(book)),
                        Text(
                          'Số dư · ${money(book.balance)}\nDư nợ · ${money(book.outstanding)}',
                        ),
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, (slot, true)),
                              child: const Text('Hợp nhất'),
                            ),
                            FilledButton.tonal(
                              onPressed: () => Navigator.pop(c, (slot, false)),
                              child: const Text('Thay thế'),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              const Text(
                'Hợp nhất giữ các thiết lập tài chính khác 0 trên máy, thêm bản ghi còn thiếu và dừng nếu cùng mã nhưng khác nội dung. Bản ghi từng xóa có thể xuất hiện lại.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
    }, ask);
  }
  if (context.mounted && visible()) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(cloud.status)));
  }
}
