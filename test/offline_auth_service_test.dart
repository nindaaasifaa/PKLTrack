import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/user_model.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_auth_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late _MemorySecureStore secureStore;
  late OfflineAuthService offlineAuthService;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-offline-auth-test-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    secureStore = _MemorySecureStore();
    offlineAuthService = OfflineAuthService(
      database: database,
      secureStore: secureStore,
      platformSupportsOfflineLogin: () => true,
    );
    await database.database;
  });

  tearDown(() async {
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'akun yang lolos login online dapat login offline dengan role yang sama',
    () async {
      const accounts = [
        (id: 11, name: 'Siswa Uji', username: 'siswa.uji', role: 'siswa'),
        (id: 12, name: 'Guru Uji', username: 'guru.uji', role: 'guru'),
        (id: 13, name: 'Admin Uji', username: 'admin.uji', role: 'admin'),
      ];

      for (final account in accounts) {
        final token = _tokenExpiringAt(
          DateTime.now().toUtc().add(const Duration(minutes: 20)),
        );
        final onlineUser = UserModel(
          idUser: account.id,
          name: account.name,
          username: account.username,
          role: account.role,
          classId: account.role == 'siswa' ? 7 : null,
          className: account.role == 'siswa' ? 'XI RPL 1' : null,
          authToken: token,
        );

        await offlineAuthService.rememberSuccessfulOnlineLogin(
          user: onlineUser,
          password: 'pass-${account.role}-123',
        );
        final offlineUser = await offlineAuthService.loginOffline(
          username: account.username.toUpperCase(),
          password: 'pass-${account.role}-123',
        );

        expect(offlineUser.idUser, account.id);
        expect(offlineUser.role, account.role);
        expect(offlineUser.authToken, isNull);
        if (account.role == 'siswa') {
          expect(offlineUser.classId, 7);
          expect(offlineUser.className, 'XI RPL 1');
        }
        expect(await offlineAuthService.validAccessToken(account.id), token);
      }

      final db = await database.database;
      final accountsInSqlite = await db.query('offline_accounts');
      final columns = await db.rawQuery('PRAGMA table_info(offline_accounts)');
      final columnNames = columns.map((column) => column['name']).toSet();
      expect(accountsInSqlite, hasLength(3));
      expect(columnNames, isNot(contains('password')));
      expect(columnNames, contains('password_hash'));
      expect(columnNames, isNot(contains('access_token')));
      expect(
        accountsInSqlite.every((account) {
          return account['password_hash'] is String &&
              account['password_salt'] is String;
        }),
        isTrue,
      );
      expect(
        secureStore.values.values.any((value) => value.contains('pass-siswa')),
        isFalse,
      );
    },
  );

  test(
    'login online berikutnya mempertahankan foto lokal dan cache server baru',
    () async {
      const userId = 41;
      final token = _tokenExpiringAt(
        DateTime.now().toUtc().add(const Duration(minutes: 20)),
      );
      final user = UserModel(
        idUser: userId,
        name: 'Siswa Uji',
        username: 'siswa.foto',
        role: 'siswa',
        profilePhotoPath: 'uploads/profil/server-lama.jpg',
        authToken: token,
      );
      await offlineAuthService.rememberSuccessfulOnlineLogin(
        user: user,
        password: 'password-foto',
      );

      final localPath = path.join(temporaryDirectory.path, 'profile.jpg');
      final db = await database.database;
      await db.update(
        'offline_accounts',
        {'foto_profil': localPath},
        where: 'id_user = ?',
        whereArgs: [userId],
      );
      await offlineAuthService.rememberSuccessfulOnlineLogin(
        user: UserModel(
          idUser: userId,
          name: user.name,
          username: user.username,
          role: user.role,
          profilePhotoPath: 'uploads/profil/server-baru.jpg',
          authToken: token,
        ),
        password: 'password-foto',
      );

      final offlineUser = await offlineAuthService.loginOffline(
        username: user.username,
        password: 'password-foto',
      );
      final serverPhoto = await db.query(
        'sync_metadata',
        columns: ['metadata_value'],
        where: 'metadata_key = ?',
        whereArgs: ['profile_photo_server_path:$userId'],
      );
      expect(offlineUser.profilePhotoPath, localPath);
      expect(
        serverPhoto.single['metadata_value'],
        'uploads/profil/server-baru.jpg',
      );
    },
  );

  test('password yang salah tidak membuka akun offline', () async {
    await offlineAuthService.rememberSuccessfulOnlineLogin(
      user: _user(id: 21, username: 'guru.satu', role: 'guru'),
      password: 'password-benar',
    );

    await expectLater(
      offlineAuthService.loginOffline(
        username: 'guru.satu',
        password: 'password-salah',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Username atau password salah.',
        ),
      ),
    );
  });

  test(
    'akun yang belum diverifikasi login online tidak dapat login offline',
    () async {
      await expectLater(
        offlineAuthService.loginOffline(
          username: 'belum.pernah.login',
          password: 'password',
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'token kedaluwarsa tidak dikembalikan sebagai sesi API yang valid',
    () async {
      const userId = 31;
      await offlineAuthService.rememberSuccessfulOnlineLogin(
        user: _user(
          id: userId,
          username: 'admin.expired',
          role: 'admin',
          token: _tokenExpiringAt(
            DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
          ),
        ),
        password: 'password-admin',
      );

      expect(await offlineAuthService.validAccessToken(userId), isNull);
      final offlineUser = await offlineAuthService.loginOffline(
        username: 'admin.expired',
        password: 'password-admin',
      );
      expect(offlineUser.role, 'admin');
      expect(offlineUser.authToken, isNull);
    },
  );
}

UserModel _user({
  required int id,
  required String username,
  required String role,
  String? token,
}) => UserModel(
  idUser: id,
  name: 'Pengguna Uji',
  username: username,
  role: role,
  authToken:
      token ??
      _tokenExpiringAt(DateTime.now().toUtc().add(const Duration(minutes: 20))),
);

String _tokenExpiringAt(DateTime expiry) {
  String encode(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

  return '${encode({'alg': 'HS256'})}.'
      '${encode({'exp': expiry.millisecondsSinceEpoch ~/ 1000})}.signature';
}

class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}
