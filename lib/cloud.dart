import 'database.dart';
import 'delta.dart';
import 'sync_remote.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'backup.dart' show LocalBackup, decodeBook;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show getDatabasesPath;

import 'cloud_data.dart';
import 'model.dart';

const sourceNames = {
  'current': 'Ví đồng bộ',
  'previous': 'Phiên bản trước',
  'backup': 'Bản sao lưu riêng',
};
typedef ChooseCopy = Future<(String, bool)?> Function(
  Map<String, WalletCopy>,
  List<String>,
);
typedef AskCloud = Future<bool> Function(String title, String description);

class CloudWallet extends ChangeNotifier {
  CloudWallet(
    this.current,
    this.apply,
    this.idle, {
    this.store,
    this.merge,
    this.profile,
  });
  final Store Function()? store;
  final Future<void> Function(String, String, int, int, List<Change>)? merge;
  final Future<void> Function(String?)? profile;
  String get summary => busy ? 'Đang đồng bộ' : status;
  final Book Function() current;
  final Future<void> Function(Book, Book) apply;
  final bool Function() idle;
  late final _prefs = SharedPreferencesAsync();
  static const _link = 'wallet.cloud.binding';
  late final google = GoogleSignIn.instance;
  Future<void>? _googleReady;
  FirebaseAuth? _auth;
  FirebaseFirestore? _db;
  User? get user => _auth?.currentUser;
  bool busy = false, automatic = false, disposed = false, paused = false;
  String status = 'Dữ liệu được lưu trên máy.';
  String? _owner;
  DateTime? last;
  Timer? _timer;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _subscription;
  bool _again = false;
  String? _undo;
  String get _undoKey => 'wallet.undo.${LocalBackup.profileId(user?.uid)}';
  bool get canUndo => _undo != null;
  String get email => user?.email ?? '';
  String describe(Book b) =>
      '${b.entries.length} giao dịch · ${b.categories.length} danh mục · ${b.loans.length} khoản nợ · ${b.loans.fold<int>(0, (n, l) => n + l.count)} kỳ trả';
  void _emit() {
    if (!disposed) notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    _timer?.cancel();
    _cancelListener();
    super.dispose();
  }

  Future<void> run(Future<void> Function() job) async {
    if (busy || disposed) return;
    busy = true;
    _emit();
    try {
      await job();
    } on GoogleSignInException catch (e) {
      status = e.code == GoogleSignInExceptionCode.canceled
          ? 'Đã hủy đăng nhập.'
          : 'Google chưa xác thực được. Kiểm tra mạng và cấu hình OAuth.';
    } on FirebaseException catch (e) {
      status = switch (e.code) {
        'permission-denied' => 'Đồng bộ thất bại. Firestore từ chối truy cập. Kiểm tra tài khoản và Security Rules.',
        'not-found' ||
        'failed-precondition' => 'Kiểm tra cơ sở dữ liệu Firestore (default).',
        'unavailable' ||
        'network-request-failed' ||
        'deadline-exceeded' => 'Chưa kết nối được. Thay đổi vẫn ở trên máy.',
        'unauthenticated' ||
        'user-token-expired' => 'Phiên hết hạn. Hãy đăng nhập lại.',
        _ => 'Firebase chưa hoàn tất thao tác (${e.code}).',
      };
      if (automatic &&
          [
            'unavailable',
            'network-request-failed',
            'deadline-exceeded',
          ].contains(e.code)) {
        retry();
      }
    } on TimeoutException {
      status = 'Mạng chậm. Dữ liệu trên máy được giữ nguyên.';
      retry();
    } on RevisionChanged {
      _serverTip = null;
      _seen = null;
      status = 'Có thay đổi chưa đồng bộ';
      schedule(2);
    } on FormatException catch (e) {
      status = 'Đồng bộ thất bại · ${e.message}';
    } catch (_) {
      status =
          'Không hoàn tất được thao tác. Hãy kiểm tra lại trước khi thử tiếp.';
    } finally {
      busy = false;
      _emit();
      if (_again) {
        _again = false;
        schedule();
      }
    }
  }

  Future<void> init() async {
    if (_auth != null) return;
    final app = await Firebase.initializeApp();
    if (app.options.projectId != 'vi-du-ebdc1') {
      throw const FormatException('Sai dự án Firebase.');
    }
    _auth = FirebaseAuth.instance;
  }

  Future<void> start() => run(() async {
    try {
      await init();
    } finally {
      await profile?.call(user?.uid);
    }
    _undo = await _prefs.getString(_undoKey);
    final state = await store!().journal.state();
    if (user == null) return;
    if (state == null) {
      if (await _prefs.getString(_link) != null) {
        status = 'Cần xác nhận bản đồng bộ lần đầu sau nâng cấp.';
      }
      return;
    }
    if (state['uid'] != user!.uid) return;
    _owner = user!.uid;
    automatic = true;
    _seen = "${state['epoch']}_${state['revision']}";
    last = DateTime.fromMillisecondsSinceEpoch(state['confirmed'] as int);
    status = 'Đang kiểm tra đồng bộ';
    _listen();
    schedule(2);
  });
  Future<void> login() => run(() async {
    await init();
    if (user != null) return;
    await (_googleReady ??= google.initialize());
    final account = await google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw const FormatException('Google chưa cấp mã đăng nhập.');
    }
    await _auth!.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    _undo = await _prefs.getString(_undoKey);
    await profile?.call(user?.uid);
    status = 'Đang kiểm tra dữ liệu trên đám mây.';
  });
  Future<void> logout() => run(() async {
    await stop();
    await _auth!.signOut();
    _undo = await _prefs.getString(_undoKey);
    await profile?.call(null);
    status = 'Đã đăng xuất. Ví trên máy vẫn được giữ nguyên.';
    await (_googleReady ??= google.initialize());
    await google.signOut();
  });

  Future<void> stop() async {
    automatic = false;
    _timer?.cancel();
    _cancelListener();
    await _closing;
    await store!().journal.unlink();
    await _prefs.remove(_link);
    _owner = null;
    _seen = null;
    retries = 0;
    last = null;
    status = 'Đã tắt đồng bộ. Các bản trên đám mây vẫn được giữ.';
    _emit();
  }

  FirebaseFirestore get db {
    if (_db == null) {
      final instance = FirebaseFirestore.instance;
      instance.settings = const Settings(persistenceEnabled: false);
      _db = instance;
    }
    return _db!;
  }

  void check(String uid) {
    if (disposed || user?.uid != uid) {
      throw const FormatException('Tài khoản đã thay đổi.');
    }
  }

  DocumentReference<Map<String, dynamic>> ref(String uid, String slot) {
    check(uid);
    return db.collection('users').doc(uid).collection('wallet').doc(slot);
  }

  Future<WalletCopy?> read(String uid, String slot) async {
    final snap = await ref(uid, slot)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 16));
    check(uid);
    final d = snap.data();
    if (d == null) return null;
    if (d['schema'] != 2 ||
        d['body'] is! Blob ||
        d['updatedAt'] is! Timestamp) {
      throw const FormatException('Bản sao không hợp lệ.');
    }
    return compute(WalletCopy.unpack, (
      (d['body'] as Blob).bytes,
      d['hash'] as String,
      (d['updatedAt'] as Timestamp).toDate(),
      current().theme,
    ));
  }

  Future<void> write(
    String uid,
    String slot,
    WalletCopy local,
    String? expected,
  ) async {
    final doc = ref(uid, slot);
    final success = await db.runTransaction<bool>((tx) async {
      check(uid);
      final data = (await tx.get(doc)).data();
      if ((data == null) != (expected == null) || data?['hash'] != expected) {
        return false;
      }
      if (slot == 'current' && data != null && expected != local.hash) {
        tx.set(ref(uid, 'previous'), data);
      }
      tx.set(doc, {
        'schema': 2,
        'hash': local.hash,
        'body': Blob(local.body),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return true;
    }, timeout: const Duration(seconds: 20));
    if (!success) {
      throw const FormatException(
        'Bản trên mạng vừa thay đổi. Hãy kiểm tra lại trước khi tiếp tục.',
      );
    }
  }

  DeltaRemote remote(String uid) => DeltaRemote(ref(uid, 'head'));
  Future<WalletCopy?> materialize(String uid, String slot, Head? h) async {
    if (slot == 'backup' ||
        h == null ||
        (slot == 'previous' && h.revision == 0)) {
      return read(uid, slot);
    }
    final base = await read(uid, 'current');
    if (base == null) throw const FormatException(conflict);
    final end = slot == 'previous' ? Head(h.epoch, h.revision - 1) : h;
    if (end.revision == 0) return base;
    final rows = await remote(uid).changes(end, 0);
    return compute(replay, (base.book, rows, end.time));
  }

  Future<Head> resetHead(
    String uid,
    WalletCopy local,
    WalletCopy? prior,
    Head? expected,
  ) async {
    final doc = ref(uid, 'head');
    final fresh = Head(doc.parent.doc().id, 0);
    final base = ref(uid, 'current');
    Map<String, dynamic> snap(WalletCopy copy) => {
      'schema': 2,
      'hash': copy.hash,
      'body': Blob(copy.body),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final ok = await db.runTransaction<bool>((tx) async {
      check(uid);
      if ((await tx.get(doc)).data()?['tag'] != expected?.tag) return false;
      if (expected == null &&
          (await tx.get(base)).data()?['hash'] != prior?.hash) {
        return false;
      }
      if (prior != null) tx.set(ref(uid, 'previous'), snap(prior));
      tx.set(base, snap(local));
      tx.set(doc, fresh.data);
      return true;
    }, timeout: const Duration(seconds: 20));
    if (!ok) throw const FormatException(conflict);
    return fresh;
  }

  int retries = 0;
  int _generation = 0;
  String? _seen;
  Head? _serverTip;
  bool _waitingForRoute = false;
  void retry() {
    status = 'Đang ngoại tuyến · Sẽ tự thử lại';
    if (!automatic || paused) return;
    schedule(retrySeconds(retries++));
  }

  void schedule([int delay = 3]) {
    if (!automatic || disposed || paused) return;
    _timer?.cancel();
    _timer = Timer(Duration(seconds: delay), () {
      if (busy) {
        _again = true;
        return;
      }
      unawaited(sync());
    });
  }

  void changed() {
    if (!automatic) return;
    status = 'Có thay đổi chưa đồng bộ';
    if (retries == 0 || _timer?.isActive != true) schedule();
    _emit();
  }

  void background() {
    paused = true;
    _timer?.cancel();
    _cancelListener();
  }

  void routeClosed() {
    if (_waitingForRoute) {
      _waitingForRoute = false;
      schedule(2);
    }
  }

  void foreground() {
    paused = false;
    if (automatic) {
      _listen();
      schedule(2);
    }
  }

  Future<void> _closing = Future.value();
  void _cancelListener() {
    _generation++;
    _serverTip = null;
    final old = _subscription;
    _subscription = null;
    if (old != null) _closing = old.cancel();
  }

  Future<void> _listen() async {
    final gen = _generation;
    await _closing;
    if (gen != _generation ||
        disposed ||
        !automatic ||
        paused ||
        _subscription != null ||
        user?.uid != _owner) {
      return;
    }
    _subscription = ref(_owner!, 'head')
        .snapshots(includeMetadataChanges: true)
        .listen(
          (s) {
            if (gen == _generation && s.metadata.isFromCache) {
              _serverTip = null;
            }
            if (gen != _generation ||
                s.metadata.isFromCache ||
                s.metadata.hasPendingWrites) {
              return;
            }
            Head? observed;
            try {
              observed = Head.parse(s.data());
            } catch (_) {
              status = 'Đồng bộ thất bại · Sai phiên bản';
              _emit();
              return;
            }
            _serverTip = observed;
            final tag = observed?.tag;
            if (tag != _seen || retries > 0) {
              if (!busy) {
                _seen = null;
                schedule(2);
              } else if (tag != _sending) {
                _again = true;
              }
            }
          },
          onError: (Object e) {
            if (gen != _generation) return;
            if (e is FirebaseException &&
                ['unavailable', 'deadline-exceeded'].contains(e.code)) {
              retry();
            } else {
              status = 'Đồng bộ thất bại · Kiểm tra quyền Firestore';
            }
            _emit();
          },
          onDone: () {
            if (gen == _generation) _subscription = null;
          },
        );
  }

  String? _sending;
  Future<void> bind(String uid, Head h, Book snapshot) async {
    check(uid);
    if (!identical(current(), snapshot)) throw const FormatException(conflict);
    await store!().journal.bind(
      uid,
      h.epoch,
      h.revision,
      unchanged: () => identical(current(), snapshot),
    );
    _owner = uid;
    _serverTip = null;
    automatic = true;
    _seen = h.tag;
    last = DateTime.now();
    retries = 0;
    status = 'Đã đồng bộ';
    _listen();
  }

  Future<void> _replace(Book before, Book next, {String? uid}) async {
    if (!identical(current(), before)) {
      throw const FormatException('Ví vừa thay đổi. Vui lòng thử lại.');
    }
    final dir = await getDatabasesPath();
    final file = File(path.join(dir, '$_undoKey.json'));
    final temp = File('${file.path}.tmp');
    final json = await compute(_encodeUndo, before);
    await temp.writeAsString(json, flush: true);
    if (await temp.readAsString() != json || !identical(current(), before)) {
      throw const FormatException(
        'Ví đã thay đổi hoặc không ghi được bản dự phòng.',
      );
    }
    await temp.rename(file.path);
    await _prefs.setString(_undoKey, file.path);
    _undo = file.path;
    if (uid != null) check(uid);
    await apply(before, next);
  }

  Future<void> restoreLocal(Book next) => run(() async {
    final before = current();
    await stop();
    await _replace(before, next);
    status = 'Đã khôi phục dữ liệu.';
  });

  Future<void> undo(AskCloud ask) => run(() async {
    final before = current();
    final old = await compute(decodeBook, await File(_undo!).readAsString());
    if (!await ask(
      'Khôi phục bản trên máy?',
      '${describe(old)}. Đồng bộ sẽ tắt. Dữ liệu hiện tại được lưu dự phòng trước khi thay thế.',
    )) {
      return;
    }
    await stop();
    await _replace(before, old);
    status = 'Đã khôi phục ví trên máy.';
  });

  Future<void> sync({AskCloud? ask}) => run(() async {
    final uid = user?.uid;
    if (uid == null || !automatic || uid != _owner) return;
    if (_subscription == null && !paused) {
      unawaited(_listen());
    }
    final journal = store!().journal;
    final state = await journal.state();
    if (state == null || state['uid'] != uid) {
      throw const FormatException(conflict);
    }
    final epoch = state['epoch'] as String;
    final device = state['device'] as String;
    var rev = state['revision'] as int;
    var pending = await journal.pending(uid);
    final api = remote(uid);
    var h = Head(epoch, rev);
    // A push transaction reads the head itself. Never read it twice for a local-only batch.
    if (pending.isEmpty || ask != null || _seen != h.tag) {
      final observed = _serverTip;
      final tip =
          ask == null &&
              observed != null &&
              observed.revision >= rev &&
              retries == 0
          ? observed
          : await api.latest();
      if (tip == null || tip.epoch != epoch || tip.revision < rev) {
        throw const FormatException(conflict);
      }
      h = tip;
      if (h.revision > rev) {
        if (ask == null && (!idle() || paused)) {
          status = 'Có thay đổi chưa đồng bộ';
          _waitingForRoute = true;
          return;
        }
        final incoming = await api.changes(
          h,
          rev,
          device: device,
          pending: pending,
        );
        check(uid);
        if (ask == null && (!idle() || paused)) {
          _waitingForRoute = true;
          return;
        }
        if (ask != null &&
            !await ask(
              'Nhận thay đổi từ $email?',
              'Có ${incoming.length} thay đổi. Các chỉnh sửa xung đột sẽ được giữ lại để kiểm tra.',
            )) {
          return;
        }
        await merge!(uid, epoch, rev, h.revision, incoming);
        rev = h.revision;
        pending = await journal.pending(uid);
      }
    }
    if (pending.isNotEmpty) {
      check(uid);
      _sending = h.next.tag;
      try {
        h = await api.push(h, pending, device);
        await journal.ack(uid, epoch, rev, pending);
      } finally {
        _sending = null;
      }
    }
    _seen = h.tag;
    if (_serverTip != null && _serverTip!.revision < h.revision) {
      _serverTip = null;
    }
    retries = 0;
    last = DateTime.now();
    await journal.db.update(
      'sync_state',
      {'confirmed': last!.millisecondsSinceEpoch},
      where: 'uid=?',
      whereArgs: [uid],
    );
    if ((await journal.pending(uid)).isNotEmpty) {
      changed();
    } else {
      status = 'Đã đồng bộ';
    }
  });

  Future<void> recover(ChooseCopy choose, AskCloud ask) => run(() async {
    final uid = user?.uid;
    if (uid == null) {
      status = 'Đăng nhập Google để tìm ví.';
      return;
    }
    final before = current();
    final copies = <String, WalletCopy>{};
    final warnings = <String>[];
    Head? tip;
    bool legacy = false;
    Future<void> fetch(String slot) async {
      try {
        final copy = await materialize(uid, slot, tip);
        if (copy != null) copies[slot] = copy;
      } on FirebaseException catch (e) {
        warnings.add('${sourceNames[slot]} · ${e.code}');
      } on TimeoutException {
        warnings.add('${sourceNames[slot]} · Mất kết nối');
      } catch (_) {
        warnings.add('${sourceNames[slot]} · Không xác minh được dữ liệu');
      }
    }

    try {
      tip = await remote(uid).latest();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      legacy = true;
      warnings.add(
        'Không có quyền đọc nhật ký. Bản gốc có thể thiếu thay đổi mới. Kiểm tra Firestore Rules.',
      );
    } on FormatException {
      legacy = true;
      warnings.add('Nhật ký không hợp lệ. Chỉ xem bản gốc.');
    }
    await Future.wait([fetch('backup'), fetch('current'), fetch('previous')]);
    check(uid);
    if (copies.isEmpty) {
      status = warnings.isEmpty
          ? 'Chưa tìm thấy ví trên Firestore cho tài khoản này.'
          : warnings.join('\n');
      return;
    }
    status = 'Tìm thấy dữ liệu tài chính của tài khoản.';
    final choice = await choose(copies, warnings);
    if (choice == null) return;
    final (slot, combine) = choice;
    final copy = copies[slot]!;
    final next = combine
        ? await compute(combineWallets, (before, copy.book))
        : copy.book;
    final link = !combine && slot == 'current' && tip != null;
    check(uid);
    if (!await ask(
      combine ? 'Hợp nhất dữ liệu?' : 'Thay thế ví trên máy?',
      '$email\n${sourceNames[slot]}\n\nHiện tại · ${describe(before)}\nSau khi khôi phục · ${describe(next)}\n\nVí hiện tại sẽ được lưu dự phòng. ${link ? "Bật đồng bộ hai chiều." : "Tắt đồng bộ để giữ nguyên đám mây."}',
    )) {
      return;
    }
    check(uid);
    if (slot != 'backup' &&
        !legacy &&
        (await remote(uid).latest())?.tag != tip?.tag) {
      throw const FormatException(conflict);
    }
    if (slot == 'backup' || tip == null || tip.revision == 0) {
      if ((await read(uid, slot))?.hash != copy.hash) {
        throw const FormatException(conflict);
      }
    }
    check(uid);
    await _replace(before, next, uid: uid);
    // The SQLite restore detached the old queue in the same transaction.
    automatic = false;
    _timer?.cancel();
    _cancelListener();
    _owner = null;
    last = null;
    status = 'Đã khôi phục trên máy. Đồng bộ đang tắt.';
    if (link) {
      try {
        await bind(uid, tip, current());
      } catch (_) {
        status = 'Đã khôi phục. Cần bật lại đồng bộ.';
      }
    }
  });

  Future<void> transfer(String slot, AskCloud ask) => run(() async {
    final uid = user!.uid;
    final before = current();
    if (emptyWallet(before)) {
      throw const FormatException('Ví trống. Hãy khôi phục từ đám mây trước.');
    }
    final tip = slot == 'backup' ? null : await remote(uid).latest();
    final copy = await materialize(uid, slot, tip);
    check(uid);

    final live = slot == 'current';
    final info = copy == null
        ? 'Chưa có dữ liệu.'
        : '${describe(copy.book)} · ${copy.time == null ? 'Chưa rõ thời gian' : stamp(copy.time!)}';
    final note = live
        ? 'Bật đồng bộ hai chiều khi sử dụng ứng dụng.'
        : 'Bản sao lưu độc lập với bản đồng bộ.';
    final detail =
        'Tài khoản $email\n\nTrên máy · ${describe(before)}\nĐám mây · $info\n\nGửi toàn bộ ví trên máy. ${copy == null ? '' : 'Bản đích sẽ được thay thế.'} $note';
    if (!await ask(
      live ? 'Dùng bản trên máy?' : 'Sao lưu lên Firestore?',
      detail,
    )) {
      return;
    }
    check(uid);
    if (!identical(before, current())) {
      throw const FormatException('Ví vừa thay đổi. Vui lòng thử lại.');
    }
    {
      final local = await compute(WalletCopy.pack, before);
      if (live) {
        final h = await resetHead(uid, local, copy, tip);
        await bind(uid, h, before);
      } else {
        await write(uid, slot, local, copy?.hash);
        status = 'Đã sao lưu · ${stamp(DateTime.now())}';
      }
    }
    if (automatic && !live) schedule();
  });
}

String _encodeUndo(Book book) => jsonEncode(book.json);

String stamp(DateTime d) =>
    '${d.day}/${d.month}/${d.year} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

int retrySeconds(int n) => [3, 6, 12, 24, 48, 96, 192, 300][n.clamp(0, 7)];
