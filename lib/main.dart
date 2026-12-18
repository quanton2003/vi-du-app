import 'delta.dart';
import 'storage_page.dart';
import 'cloud.dart';
import 'account.dart';
import 'categories.dart';
import 'home_tiles.dart';

import 'package:home_widget/home_widget.dart';

import 'backup.dart';
import 'catalog.dart';
import 'pickers.dart';
import 'repository.dart';
import 'settings.dart';
import 'statistics.dart';
import 'payoff_card.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';

import 'database.dart';
import 'calendar.dart';
import 'model.dart';
import 'finance.dart';
import 'editor.dart';

void main() => runApp(const Wallet());

class Wallet extends StatefulWidget {
  final Book? initial;
  const Wallet({super.key, this.initial});
  @override
  State<Wallet> createState() => _WalletState();
}

class _WalletState extends State<Wallet> {
  late int mode = widget.initial?.theme ?? 0;
  @override
  Widget build(BuildContext context) => MaterialApp(
    themeMode: [ThemeMode.light, ThemeMode.dark, ThemeMode.system][mode],
    darkTheme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        brightness: Brightness.dark,
        surface: const Color(0xff1c2924),
      ),
      scaffoldBackgroundColor: const Color(0xff101a16),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    title: 'Ví Dư',
    debugShowCheckedModeBanner: false,
    locale: const Locale('vi'),
    supportedLocales: const [Locale('vi')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        surface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xfff4f7f5),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfff4f7f5),
        foregroundColor: green,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    ),
    home: Home(
      initial: widget.initial,
      change: (value) {
        if (mounted && mode != value) setState(() => mode = value);
      },
    ),
  );
}

class Home extends StatefulWidget {
  final Book? initial;
  final ValueChanged<int> change;
  const Home({super.key, this.initial, required this.change});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final tiles = HomeTiles();
  StreamSubscription<WalletAction>? tileActions;
  WalletAction? waiting;
  Future<void> refreshTiles(Book book, {bool force = false}) async {
    try {
      await tiles.sync(book, force: force);
    } catch (_) {
      message('Chưa cập nhật được tiện ích màn hình chính.');
    }
  }

  void openTile(WalletAction action) {
    if (!mounted) return;
    if (!ready) {
      waiting = action;
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => tab = 0);
    if (action != WalletAction.overview) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) entry(action == WalletAction.income);
      });
    }
  }

  final backup = LocalBackup();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ready &&
        widget.initial == null &&
        ModalRoute.of(context)?.isCurrent == true) {
      cloud.routeClosed();
    }
  }

  Timer? tileDelay;
  Future<void> setProfile(String? uid) async {
    try {
      await backup.load(uid);
      if (mounted && backup.enabled) backup.changed(b);
    } catch (_) {
      message('Chưa đọc được thư mục sao lưu.');
    }
  }

  Future<void> mergeChanges(
    String uid,
    String epoch,
    int old,
    int revision,
    List<Change> changes,
  ) async {
    if (busy || !mounted || cloud.user?.uid != uid) {
      throw const FormatException(conflict);
    }
    final result = await db.merge(uid, epoch, old, revision, changes);
    if (mounted) {
      publish(result);
      if (changes.any(
        (c) => c.table == 'loans' || c.row?['loan'] != null || c.row == null,
      )) {
        unawaited(syncReminders());
      }
    }
  }

  late Store db;
  late final cloud = CloudWallet(
    () => b,
    applyCloud,
    () =>
        mounted && ready && !busy && ModalRoute.of(context)?.isCurrent == true,
    store: () => db,
    merge: mergeChanges,
    profile: setProfile,
  );
  Future<void> applyCloud(Book before, Book next) async {
    if (!mounted || busy || !identical(b, before)) {
      throw const FormatException('Dữ liệu đã thay đổi. Hãy thử lại.');
    }
    busy = true;
    try {
      // CloudWallet has verified a separate undo copy. Keep the two SAF slots
      // untouched until the restored book has actually committed.
      final updated = await db.restore(next, detach: true);
      if (mounted) {
        publish(updated);
        unawaited(syncReminders());
      }
    } finally {
      busy = false;
    }
  }

  bool? flowType;
  int? categoryId;
  String search = '';
  void publish(Book next) {
    if (!mounted) return;
    widget.change(next.theme);
    b = next;
    if (!b.categories.any(
      (c) => c.id == categoryId && (flowType == null || flowType == c.income),
    )) {
      categoryId = null;
    }
    _version.value++;
  }

  void manage(bool income) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CategoryManager(b, CategoryRepository(db), income, publish),
      ),
    );
  }

  Future<Category?> addCategory(bool income) async {
    final item = await editCategory(context, b, income, fixed: true);
    if (item == null || !mounted) return null;
    final before = b;
    await save(() => CategoryRepository(db).save(item));
    return b.categories
        .where((c) => !before.categories.any((old) => old.id == c.id))
        .firstOrNull;
  }

  Color get positive => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xff87dbb1)
      : green;
  Color get negative => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xffffa28a)
      : red;
  Book b = const Book();
  int tab = 0;
  DateTime filter = month(DateTime.now());
  bool ready = false, failed = false, busy = false;
  static const files = MethodChannel('vidu/files');
  static const reminders = MethodChannel('vidu/reminders');
  DateTime calendarMonth = month(DateTime.now());
  bool blocked = false;
  AppLifecycleListener? lifecycle;
  Future<void> syncReminders() async {
    if (!ready || widget.initial != null) return;
    try {
      final dates = b.reminders(DateTime.now());
      final enabled = await reminders.invokeMethod<bool>('sync', dates);
      final status = dates.isNotEmpty && enabled != true;
      if (mounted && blocked != status) {
        setState(() => blocked = status);
      }
    } on PlatformException {
      message('Chưa đặt được thông báo nhắc nợ.');
    }
  }

  void openCalendar(String raw) {
    if (!mounted) return;
    final when = DateTime.tryParse(raw);
    if (when != null) {
      setState(() {
        tab = 2;
        calendarMonth = month(when);
      });
    }
  }

  @override
  void dispose() {
    tileDelay?.cancel();
    _version.dispose();
    backup.dispose();
    if (widget.initial == null) cloud.dispose();
    tileActions?.cancel();
    lifecycle?.dispose();
    reminders.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      b = widget.initial!;
      ready = true;
    } else {
      reminders.setMethodCallHandler((call) async {
        if (call.method == 'open') openCalendar(call.arguments as String);
      });
      tileActions = HomeWidget.launches<WalletAction>(walletAction).listen(
        openTile,
        onError: (Object _) {
          message('Không mở được tiện ích.');
        },
      );
      lifecycle = AppLifecycleListener(
        onPause: () {
          cloud.background();
          unawaited(backup.flush());
          if (ready) {
            tileDelay?.cancel();
            unawaited(refreshTiles(b));
          }
        },
        onResume: () {
          if (ready) cloud.foreground();
          syncReminders();
          if (ready) refreshTiles(b);
        },
      );
      load();
    }
  }

  Future<void> load() async {
    try {
      db = await Store.open();
      final book = await db.read(db.db);
      try {
        await tiles.load();
      } catch (_) {
        message('Không đọc được cài đặt tiện ích.');
      }
      db.afterCommit = (next) async {
        if (!db.remoteCommit) cloud.changed();
        backup.changed(next);
        tileDelay?.cancel();
        tileDelay = Timer(const Duration(milliseconds: 250), () {
          if (mounted) unawaited(refreshTiles(next));
        });
      };
      if (mounted) {
        setState(() {
          b = book;
          widget.change(book.theme);
          ready = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(cloud.start());
        });
        unawaited(refreshTiles(book, force: true));
        await syncReminders();
        final target = await reminders.invokeMethod<String>('target');
        if (target != null) openCalendar(target);
        final action = waiting;
        waiting = null;
        if (action != null) openTile(action);
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void message(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> save(
    Future<Book> Function() fn, {
    String? success,
    bool reschedule = false,
  }) async {
    if (busy) return;
    busy = true;
    try {
      final next = await fn();
      publish(next);
      if (reschedule) unawaited(syncReminders());
      if (success != null) message(success);
    } on FormatException catch (e) {
      message(e.message);
    } catch (_) {
      message('Không thể lưu. Vui lòng kiểm tra dữ liệu và thử lại.');
    } finally {
      busy = false;
    }
  }

  Future<DataRowMap?> form(Editor editor) => showModalBottomSheet<DataRowMap>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => editor,
  );
  Future<bool> confirm(String title, String detail) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(child: Text(detail)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Xác nhận'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> option(int action) async {
    if (action == 6) {
      await showRecovery(context, cloud, confirm);
      return;
    }
    if (action == 5) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AccountPage(cloud, (title, detail) async {
            if (!mounted || ModalRoute.of(context)?.isCurrent == true) {
              return false;
            }
            return confirm(title, detail);
          }),
        ),
      );
      return;
    }
    if (action == 4) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => TilePreferences(tiles, () => b)),
      );
      return;
    }
    if (action == 3) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => StoragePage(backup, () => b, confirm, restoreLocal),
        ),
      );
      return;
    }
    if (action == 0) {
      final x = await form(
        Editor('Số dư ban đầu', {
          'Số dư ban đầu': b.opening,
        }, note: 'Số tiền trước khi ghi nhận các giao dịch.'),
      );
      if (x != null) {
        await save(() => db.settings({'opening': x['Số dư ban đầu']}));
      }
      return;
    }
    try {
      if (action == 1) {
        if (await files.invokeMethod<String>(
              'save',
              await compute(encodeBook, b),
            ) !=
            null) {
          message('Đã sao lưu dữ liệu');
        }
      } else {
        final raw = await files.invokeMethod<String>('open');
        if (raw == null || !mounted) return;
        Book data;
        try {
          data = await backup.decode(raw);
        } catch (_) {
          if (!mounted || !raw.contains('"cipher"')) rethrow;
          final pass = await askPassword(context, restore: true);
          if (pass == null) return;
          data = await backup.decode(raw, pass);
        }
        await restoreLocal(data, 'tệp');
      }
    } catch (_) {
      message('Không thể đọc hoặc ghi tệp. Hãy kiểm tra bản sao lưu.');
    }
  }

  Future<void> restoreLocal(Book data, String source) async {
    if (!mounted ||
        !await confirm(
          'Khôi phục dữ liệu?',
          'Thay ví hiện tại bằng ${data.entries.length} giao dịch và ${data.loans.length} khoản nợ từ $source. Đồng bộ sẽ tắt.',
        )) {
      return;
    }
    if (cloud.busy || busy) {
      message('Đang đồng bộ. Hãy thử lại sau.');
      return;
    }
    await cloud.restoreLocal(data);
    message(cloud.status);
  }

  Future<void> entry(bool incoming, [Entry? e]) async {
    final x = await form(
      Editor(
        e == null ? 'Thêm giao dịch' : 'Sửa giao dịch',
        {'Số tiền': e?.amount.abs() ?? 0, 'Nội dung': e?.name ?? ''},
        categories: b.categories,
        category: e?.category,
        addCategory: addCategory,
        incoming: incoming,
        initial: e?.when ?? day(DateTime.now()),
      ),
    );
    if (x == null) return;
    final item = Entry(
      e?.id ?? 0,
      x['Nội dung'] as String,
      (x['Số tiền'] as int) * (x['in'] == true ? 1 : -1),
      x['date'] as DateTime,
      null,
      null,
      x['category'] as int,
    );
    await save(() => db.save('entries', item.row));
    if (mounted && filter != month(item.when)) {
      setState(() => filter = month(item.when));
    }
  }

  Future<void> loan([Loan? l]) async {
    final locked = l != null && b.schedule(l).any((d) => d.paid != null);
    final x = await form(
      Editor(
        l == null ? 'Thêm khoản nợ' : 'Sửa khoản nợ',
        {
          'Tên khoản nợ': l?.name ?? '',
          'Tiền gốc': l?.principal ?? 0,
          'Tổng lãi': l?.interest ?? 0,
          'Tổng phí': l?.fee ?? 0,
          'Số kỳ': l?.count ?? 1,
        },
        initial: l?.first ?? day(DateTime.now()),
        locked: locked,
        note: locked
            ? 'Giữ nguyên ngày và số kỳ. Phần còn nợ chia đều cho các kỳ chưa trả.'
            : 'Gốc, lãi và phí chia đều theo tháng. Ghi nhận nợ không làm tăng số dư.',
      ),
    );
    if (x == null) return;
    final item = Loan(
      l?.id ?? 0,
      x['Tên khoản nợ'] as String,
      x['Tiền gốc'] as int,
      x['Tổng lãi'] as int,
      x['Tổng phí'] as int,
      x['Số kỳ'] as int,
      x['date'] as DateTime,
    );
    await save(() => db.save('loans', item.row), reschedule: true);
  }

  Future<void> pay(Loan l, Due d) async {
    if (d.paid != null ||
        !await confirm(
          'Xác nhận đã trả?',
          'Ghi chi ${money(d.amount)} cho kỳ ${d.index + 1} của ${l.name} hôm nay.',
        )) {
      return;
    }
    final item = Entry(
      0,
      'Trả nợ kỳ ${d.index + 1} · ${l.name}',
      -d.amount,
      day(DateTime.now()),
      l.id,
      d.index,
    );
    await save(() => db.save('entries', item.row), reschedule: true);
  }

  Widget menu(
    VoidCallback? edit,
    String table,
    int id, {
    bool payment = false,
  }) => PopupMenuButton<int>(
    onSelected: (i) async {
      if (i == 0) {
        edit!();
        return;
      }
      if (await confirm(
        table == 'loans' ? 'Xóa khoản nợ?' : 'Xóa giao dịch?',
        payment
            ? 'Kỳ này sẽ trở về trạng thái chưa trả và tiền được cộng lại vào số dư.'
            : table == 'loans'
            ? 'Các khoản đã chi vẫn được giữ trong Thu chi.'
            : 'Số dư sẽ được tính lại.',
      )) {
        await save(
          () => db.remove(table, id),
          reschedule: payment || table == 'loans',
        );
      }
    },
    itemBuilder: (_) => [
      if (edit != null) const PopupMenuItem(value: 0, child: Text('Sửa')),
      PopupMenuItem(value: 1, child: Text(payment ? 'Hủy thanh toán' : 'Xóa')),
    ],
  );

  static const labels = [
    'Tổng quan',
    'Thu chi',
    'Dư nợ',
    'Thống kê',
    'Cài đặt',
  ];
  static const icons = [
    Icons.dashboard_outlined,
    Icons.swap_vert_rounded,
    Icons.credit_card_rounded,
    Icons.bar_chart_rounded,
    Icons.settings_outlined,
  ];
  static const bold = TextStyle(fontWeight: FontWeight.w700, fontSize: 17);
  Widget panel(List<Widget> children, {Color? color}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: color ?? Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
  Widget line(String label, int amount, {Color? color, IconData? icon}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            if (icon != null)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Icon(icon, color: color, size: 20),
              ),
            Expanded(child: Text(label)),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  money(amount),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
  Widget hero(String label, int value, String note) => panel([
    Text(label, style: const TextStyle(color: Colors.white70, fontSize: 16)),
    const SizedBox(height: 6),
    Align(
      alignment: Alignment.centerLeft,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          money(value),
          style: const TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
    ),
    const SizedBox(height: 12),
    Text(note, style: const TextStyle(color: Colors.white)),
  ], color: green);
  Widget flows(DateTime m, {List<Entry>? filtered}) {
    final plus =
        filtered?.fold<int>(0, (s, e) => s + (e.amount > 0 ? e.amount : 0)) ??
        b.sum(m, true);
    final minus =
        filtered?.fold<int>(0, (s, e) => s + (e.amount < 0 ? -e.amount : 0)) ??
        b.sum(m, false);
    return panel([
      Text('Tháng ${ym(m)}', style: bold),
      const SizedBox(height: 8),
      line('Tổng thu', plus, color: positive, icon: Icons.south_west),
      line('Tổng chi', minus, color: negative, icon: Icons.north_east),
      const Divider(),
      line(
        'Chênh lệch',
        plus - minus,
        color: plus >= minus ? positive : negative,
      ),
    ]);
  }

  Widget actions() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => entry(true),
            icon: const Icon(Icons.add),
            label: const Text('Thêm thu'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: () => entry(false),
            icon: const Icon(Icons.remove),
            label: const Text('Thêm chi'),
          ),
        ),
      ],
    ),
  );
  List<Widget> overview(DateTime now) => [
    hero(
      'Số dư hiện tại',
      b.balance,
      'Sau khi trả nợ đến hạn còn ${money(b.balance - b.due(now))}',
    ),
    actions(),
    flows(now),
    panel([
      const Text('Nghĩa vụ thanh toán', style: bold),
      const SizedBox(height: 8),
      line('Tổng dư nợ', b.outstanding),
      line('Cần trả tháng này', b.due(now), color: negative),
      const Divider(),
      line(
        'Sau khi trả hết nợ',
        b.afterPayoff,
        color: b.afterPayoff < 0 ? negative : positive,
      ),
      if (b.due(now) > b.due(now, overdue: false))
        const Text('Bao gồm các kỳ quá hạn chưa trả.'),
    ]),
    const Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: Text('Giao dịch gần đây', style: bold),
    ),
    if (b.entries.isEmpty) panel([const Text('Chưa có giao dịch.')]),
  ];
  List<Widget> ledger(DateTime now, List<Entry> list) {
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: filter == DateTime(1900)
                ? null
                : () => setState(() => filter = month(filter, -1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Text(ym(filter), style: bold),
          IconButton(
            onPressed: filter.isBefore(month(now))
                ? () => setState(() => filter = month(filter, 1))
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      actions(),
      panel([
        TextFormField(
          initialValue: search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Tìm theo nội dung hoặc danh mục',
          ),
          onChanged: (v) => setState(() => search = v),
        ),
        const SizedBox(height: 10),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 0, label: Text('Tất cả')),
            ButtonSegment(value: 1, label: Text('Thu')),
            ButtonSegment(value: 2, label: Text('Chi')),
          ],
          selected: {
            flowType == null
                ? 0
                : flowType!
                ? 1
                : 2,
          },
          onSelectionChanged: (v) => setState(() {
            flowType = v.first == 0 ? null : v.first == 1;
            categoryId = null;
          }),
        ),
        DropdownButton<int>(
          isExpanded: true,
          value: categoryId ?? 0,
          items: [
            const DropdownMenuItem(value: 0, child: Text('Tất cả danh mục')),
            for (final c in b.categories)
              if (flowType == null || c.income == flowType)
                DropdownMenuItem(
                  value: c.id,
                  child: Text(
                    '${c.name} · ${c.income ? 'Thu' : 'Chi'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: (v) => setState(() => categoryId = v == 0 ? null : v),
        ),
      ]),
      flows(filter, filtered: list),
      if (list.isEmpty) panel([const Text('Không có giao dịch phù hợp.')]),
    ];
  }

  final _version = ValueNotifier<int>(0);
  final _cards = Expando<(Category, Brightness, Widget)>();
  Widget entryCard(Entry e) {
    final category = b.category(e.category);
    final mode = Theme.of(context).brightness;
    final cached = _cards[e];
    if (cached != null && identical(cached.$1, category) && cached.$2 == mode) {
      return cached.$3;
    }
    final card = buildEntryCard(e);
    _cards[e] = (category, mode, card);
    return card;
  }

  Widget buildEntryCard(Entry e) => panel([
    Row(
      children: [
        BadgeIcon(b.category(e.category)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.name, style: bold),
              Text('${b.category(e.category).name} · ${dm(e.when)}'),
              Text(
                '${e.amount > 0 ? '+' : ''}${money(e.amount)}',
                style: bold.copyWith(color: e.amount > 0 ? positive : negative),
              ),
            ],
          ),
        ),
        menu(
          e.loan == null ? () => entry(e.amount > 0, e) : null,
          'entries',
          e.id,
          payment: e.loan != null,
        ),
      ],
    ),
  ]);
  List<Widget> debts(DateTime now) => [
    PayoffCard(b, dueThisMonth: b.due(now)),
    FilledButton.icon(
      onPressed: () => loan(),
      icon: const Icon(Icons.add),
      label: const Text('Thêm khoản nợ'),
    ),
    const SizedBox(height: 16),
    panel([
      DebtCalendar(
        book: b,
        visible: calendarMonth,
        onMonth: (m) => setState(() => calendarMonth = m),
        onPay: pay,
      ),
      const Divider(height: 24),
      if (blocked)
        TextButton.icon(
          onPressed: () => reminders.invokeMethod<void>('settings'),
          icon: const Icon(Icons.notifications_off_outlined),
          label: const Text('Bật thông báo nhắc nợ trước 1 ngày'),
        )
      else
        Row(
          children: [
            Icon(
              Icons.notifications_active_outlined,
              size: 18,
              color: positive,
            ),
            SizedBox(width: 7),
            Expanded(
              child: Text(
                'Nhắc trước 1 ngày, khoảng 8 giờ sáng.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
    ]),
    if (b.loans.isEmpty) panel([const Text('Chưa có khoản nợ.')]),
  ];
  Widget loanCard(Loan l, DateTime now) {
    final periods = b.schedule(l);
    final rest = periods.fold<int>(
      0,
      (s, d) => s + (d.paid == null ? d.amount : 0),
    );
    return panel([
      Row(
        children: [
          Expanded(child: Text(l.name, style: bold)),
          menu(() => loan(l), 'loans', l.id),
        ],
      ),
      line('Tiền gốc', l.principal),
      line('Lãi', l.interest),
      line('Phí', l.fee),
      const Divider(),
      line('Tổng phải trả', l.total),
      line('Đã thanh toán', l.total - rest),
      line('Còn nợ', rest, color: positive),
      LinearProgressIndicator(
        value: (l.total - rest) / l.total,
        minHeight: 7,
        borderRadius: BorderRadius.circular(6),
      ),
      ExpansionTile(
        key: PageStorageKey('loan-${l.id}'),
        tilePadding: EdgeInsets.zero,
        title: Text('Lịch thanh toán · ${l.count} kỳ'),
        children: [
          if (periods.length <= 5)
            for (final d in periods) installment(l, d, now)
          else
            SizedBox(
              height: 320,
              child: ListView.builder(
                primary: false,
                itemCount: periods.length,
                itemBuilder: (_, i) => installment(l, periods[i], now),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget installment(Loan l, Due d, DateTime now) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(money(d.amount)),
      subtitle: Text(
        'Kỳ ${d.index + 1} · ${dm(d.date)}${d.paid != null
            ? '\nĐã trả ${dm(d.paid!.when)}'
            : d.date.isBefore(day(now))
            ? '\nQuá hạn'
            : '\nChưa thanh toán'}',
      ),
      trailing: d.paid != null
          ? Icon(Icons.check_circle, color: positive)
          : TextButton(
              onPressed: () => pay(l, d),
              child: const Text('Đã trả?'),
            ),
    ),
  );
  List<Entry> recordsForTab() {
    if (tab == 0) return b.recent;
    if (tab != 1) return const [];
    final q = search.trim().toLowerCase();
    final list = b.history(filter);
    if (flowType == null && categoryId == null && q.isEmpty) return list;
    return list
        .where(
          (e) =>
              (flowType == null || flowType == (e.amount > 0)) &&
              (categoryId == null || e.category == categoryId) &&
              (q.isEmpty ||
                  e.name.toLowerCase().contains(q) ||
                  b.category(e.category).name.toLowerCase().contains(q)),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready && !failed) return const Startup();
    if (!ready) {
      return Scaffold(
        body: Center(
          child: failed
              ? FilledButton(
                  onPressed: load,
                  child: const Text('Thử mở lại dữ liệu'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tab == 0 ? 'Ví Dư' : labels[tab],
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: _version,
        builder: (_, _, child) {
          final now = DateTime.now();
          final records = recordsForTab();
          final header = switch (tab) {
            0 => overview(now),
            1 => ledger(now, records),
            2 => debts(now),
            _ => const <Widget>[],
          };
          return SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: tab == 3
                    ? Statistics(b)
                    : tab == 4
                    ? Preferences(
                        b.theme,
                        (v) => save(() => db.settings({'theme': v})),
                        option,
                        manage,
                        cloud: cloud,
                        backup: backup,
                      )
                    : ListView.builder(
                        key: PageStorageKey((tab, tab == 1 ? filter : null)),
                        padding: const EdgeInsets.all(16),
                        itemCount:
                            header.length +
                            records.length +
                            (tab == 2 ? b.loans.length : 0),
                        itemBuilder: (_, i) {
                          if (i < header.length) return header[i];
                          final index = i - header.length;
                          if (tab == 2) {
                            return loanCard(
                              b.loans[b.loans.length - index - 1],
                              now,
                            );
                          }
                          final e = records[index];
                          if (tab == 1 &&
                              (index == 0 ||
                                  records[index - 1].when != e.when)) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(dm(e.when), style: bold),
                                ),
                                entryCard(e),
                              ],
                            );
                          }
                          return entryCard(e);
                        },
                      ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          labelTextStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          indicatorColor: Theme.of(context).colorScheme.primaryContainer,
        ),
        child: NavigationBar(
          animationDuration: const Duration(milliseconds: 180),
          selectedIndex: tab,
          backgroundColor: Theme.of(context).colorScheme.surface,
          onDestinationSelected: (i) {
            if (i != tab) setState(() => tab = i);
          },
          destinations: [
            for (var i = 0; i < 5; i++)
              NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
          ],
        ),
      ),
    );
  }
}
