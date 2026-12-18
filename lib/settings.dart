import 'backup.dart';
import 'cloud.dart';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

class Logo extends StatelessWidget {
  final double size;
  const Logo({super.key, this.size = 76});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .23),
    child: CustomPaint(size: Size.square(size), painter: _WalletMark()),
  );
}

class _WalletMark extends CustomPainter {
  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 108);
    final p = Paint()..color = const Color(0xff23634e);
    c.drawRect(const Rect.fromLTWH(0, 0, 108, 108), p);
    c.drawPath(
      Path()
        ..moveTo(27, 40)
        ..lineTo(67, 24)
        ..quadraticBezierTo(71, 23, 72, 27)
        ..lineTo(76, 42)
        ..close(),
      p..color = const Color(0xffacdfb4),
    );
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(25, 36, 83, 78),
        const Radius.circular(8),
      ),
      p..color = Colors.white,
    );
    c.drawPath(
      Path()
        ..moveTo(70, 48)
        ..lineTo(84, 48)
        ..lineTo(84, 66)
        ..lineTo(70, 66)
        ..arcToPoint(const Offset(70, 48), radius: const Radius.circular(9))
        ..close(),
      p..color = const Color(0xff23634e),
    );
    for (var i = 0; i < 3; i++) {
      c.drawRect(Rect.fromLTWH(34 + i * 7, 59 - i * 5, 4, 8 + i * 5), p);
    }
    c.drawCircle(const Offset(71, 57), 3, p..color = const Color(0xffacdfb4));
  }

  @override
  bool shouldRepaint(_WalletMark old) => false;
}

class Startup extends StatelessWidget {
  const Startup({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Color(0xfff3f8f5),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Logo(size: 94),
          SizedBox(height: 20),
          Text(
            'Ví Dư',
            style: TextStyle(
              color: Color(0xff23634e),
              fontWeight: FontWeight.bold,
              fontSize: 30,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Hiểu dòng tiền, làm chủ tài chính.',
            style: TextStyle(color: Color(0xff385849)),
          ),
        ],
      ),
    ),
  );
}

class Preferences extends StatelessWidget {
  final CloudWallet? cloud;
  final LocalBackup? backup;
  final int theme;
  final ValueChanged<int> change, option;
  final ValueChanged<bool> manage;
  const Preferences(
    this.theme,
    this.change,
    this.option,
    this.manage, {
    this.cloud,
    this.backup,
    super.key,
  });
  static final _info = PackageInfo.fromPlatform();
  @override
  Widget build(BuildContext context) {
    Widget group(String title, List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surface,
            child: Column(children: rows),
          ),
        ],
      ),
    );
    Widget action(IconData icon, String label, VoidCallback tap) => Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.chevron_right),
        onTap: tap,
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        group('Quản lý tài chính', [
          action(Icons.south_west, 'Danh mục thu', () => manage(true)),
          action(Icons.north_east, 'Danh mục chi', () => manage(false)),
          action(
            Icons.account_balance_wallet_outlined,
            'Số dư ban đầu',
            () => option(0),
          ),
        ]),
        group('Đám mây Google', [
          if (cloud != null)
            ListenableBuilder(
              listenable: cloud!,
              builder: (context, _) => Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: const Icon(Icons.cloud_outlined),
                  title: const Text('Tài khoản và đồng bộ'),
                  subtitle: Text(
                    [
                      if (cloud!.email.isNotEmpty) cloud!.email,
                      cloud!.summary,
                      if (cloud!.last != null)
                        'Lần cuối · ${stamp(cloud!.last!)}',
                    ].join('\n'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => option(5),
                ),
              ),
            ),
          if (cloud != null)
            action(
              Icons.cloud_download_outlined,
              'Khôi phục từ đám mây',
              () => option(6),
            ),
        ]),
        group('Bộ nhớ điện thoại', [
          if (backup != null)
            ListenableBuilder(
              listenable: backup!,
              builder: (context, _) => Material(
                type: MaterialType.transparency,
                child: ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('Sao lưu tự động'),
                  subtitle: Text(
                    backup!.failed
                        ? 'Cần kiểm tra thư mục'
                        : backup!.enabled
                        ? '${backup!.location}\n${backup!.last == null ? "Chưa sao lưu" : stamp(backup!.last!)}'
                        : 'Tắt · Chọn thư mục trên máy',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => option(3),
                ),
              ),
            ),
          action(
            Icons.file_upload_outlined,
            'Sao lưu vào máy',
            () => option(1),
          ),
          action(
            Icons.file_download_outlined,
            'Khôi phục từ máy',
            () => option(2),
          ),
        ]),
        group('Giao diện', [
          action(
            Icons.widgets_outlined,
            'Tiện ích màn hình chính',
            () => option(4),
          ),
          for (var i = 0; i < 3; i++)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: Icon(
                  [
                    Icons.light_mode_outlined,
                    Icons.dark_mode_outlined,
                    Icons.brightness_auto_outlined,
                  ][i],
                ),
                title: Text(['Sáng', 'Tối', 'Theo hệ thống'][i]),
                trailing: theme == i
                    ? Icon(
                        Icons.check_circle,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
                onTap: () => change(i),
              ),
            ),
        ]),
        group('Thông tin ứng dụng', [
          const Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              children: [
                Logo(),
                SizedBox(height: 10),
                Text(
                  'Ví Dư',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                Text('Hiểu dòng tiền, làm chủ tài chính.'),
                SizedBox(height: 12),
                Text(
                  'Quản lý thu chi và lịch trả nợ ngay trên thiết bị. Ví Dư không gửi dữ liệu tài chính ra ngoài. Tệp sao lưu chứa dữ liệu riêng tư, hãy lưu ở nơi an toàn.',
                ),
              ],
            ),
          ),
        ]),
        FutureBuilder<PackageInfo>(
          future: _info,
          builder: (_, s) => Text(
            s.hasData
                ? 'Phiên bản ${s.data!.version} · Build ${s.data!.buildNumber}'
                : s.hasError
                ? 'Chưa đọc được phiên bản'
                : '',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}
