import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vi_du/cloud_data.dart';
import 'package:vi_du/database.dart';
import 'package:vi_du/finance.dart';
import 'package:vi_du/model.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final date = DateTime(2025);
  final wallet = Book(
    opening: 100000,
    entries: [
      Entry(1, 'Lương', 120000, date),
      Entry(2, 'Trả', -50000, date, 1, 0),
    ],
    loans: [Loan(1, 'Nợ', 100000, 0, 0, 2, date)],
  );
  test('Ví trống và hợp nhất nhiều lần giữ nguyên các kỳ đã trả', () {
    expect(emptyWallet(const Book()), isTrue);
    expect(emptyWallet(wallet), isFalse);
    final combined = combineWallets((wallet, wallet));
    expect(combined.entries.length, 2);
    expect(combined.balance, 170000);
    expect(combined.outstanding, 50000);
    expect(
      () => combineWallets((
        wallet,
        Book(entries: [Entry(1, 'Khác', 100, date)]),
      )),
      throwsFormatException,
    );
  });
  test('Lỗi ghi giữa chừng rollback cả ví và hàng đợi', () async {
    final store = await Store.open(path: inMemoryDatabasePath);
    addTearDown(store.db.close);
    await store.journal.bind('owner', 'epoch', 0);
    await store.settings({'opening': 999});
    await store.db.execute(
      "CREATE TRIGGER fail BEFORE INSERT ON entries BEGIN SELECT RAISE(ABORT,'interrupted'); END",
    );
    await expectLater(store.restore(wallet, detach: true), throwsA(anything));
    expect((await store.read(store.db)).opening, 999);
    expect(await store.journal.pending('owner'), isNotEmpty);
  });
  if (Platform.environment['TEST_LOCAL_FIRESTORE'] == 'yes') {
    test('Firestore emulator backup → ví trống, kiểm tra UID và mất mạng', () async {
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      const root = 'projects/demo-vi-du/databases/(default)/documents';
      const base = 'http://127.0.0.1:18773/v1/';
      const doc = '$root/users/restoreTest/wallet/backup';
      String encode(Object v) =>
          base64Url.encode(utf8.encode(jsonEncode(v))).replaceAll('=', '');
      Future<HttpClientResponse> request(String uid, {Object? payload}) async {
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final claims = {
          'aud': 'demo-vi-du',
          'iss': 'https://securetoken.google.com/demo-vi-du',
          'sub': uid,
          'user_id': uid,
          'iat': now,
          'exp': now + 3600,
          'auth_time': now,
          'firebase': {'sign_in_provider': 'google.com'},
        };
        final r = payload == null
            ? await client.getUrl(Uri.parse('$base$doc'))
            : await client.postUrl(Uri.parse('$base$root:commit'));
        r.headers.set(
          'Authorization',
          "Bearer ${encode({'alg': 'none', 'typ': 'JWT'})}.${encode(claims)}.",
        );
        if (payload != null) {
          r.headers.contentType = ContentType.json;
          r.write(jsonEncode(payload));
        }
        return r.close();
      }

      final packed = WalletCopy.pack(wallet);
      final uploaded = await request(
        'restoreTest',
        payload: {
          'writes': [
            {
              'update': {
                'name': doc,
                'fields': {
                  'schema': {'integerValue': '2'},
                  'hash': {'stringValue': packed.hash},
                  'body': {'bytesValue': base64Encode(packed.body)},
                },
              },
              'updateTransforms': [
                {'fieldPath': 'updatedAt', 'setToServerValue': 'REQUEST_TIME'},
              ],
            },
          ],
        },
      );
      expect(uploaded.statusCode, 200);
      expect((await request('other')).statusCode, 403);
      final store = await Store.open(path: inMemoryDatabasePath);
      addTearDown(store.db.close);
      final response = await request('restoreTest');
      final fields = jsonDecode(
        await response.transform(utf8.decoder).join(),
      )['fields'];
      final copy = WalletCopy.unpack((
        base64Decode(fields['body']['bytesValue']),
        fields['hash']['stringValue'],
        null,
        0,
      ));
      client.close(force: true);
      await expectLater(request('restoreTest'), throwsStateError);
      expect(emptyWallet(await store.read(store.db)), isTrue);
      final restored = await store.restore(copy.book, detach: true);
      expect(restored.balance, wallet.balance);
      expect(restored.outstanding, wallet.outstanding);
      expect(restored.categories.length, wallet.categories.length);
      expect(restored.entries.length, 2);
    });
  }
}
