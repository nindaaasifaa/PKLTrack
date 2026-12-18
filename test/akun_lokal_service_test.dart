import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_application_1/screens/auth/login_screen.dart';
import 'package:flutter_application_1/services/akun_lokal_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_auth_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late OfflineAuthService originalAuth;
  late OfflineAuthService auth;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    originalAuth = OfflineAuthService.instance;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-local-accounts-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    auth = OfflineAuthService(
      database: database,
      secureStore: _MemorySecureStore(),
      platformSupportsOfflineLogin: () => true,
      passwordHasher: _testHasher,
    );
    OfflineAuthService.instance = auth;
    await database.database;
  });

  tearDown(() async {
    OfflineAuthService.instance = originalAuth;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('akun Guru dan Siswa di SQLite dapat login dengan hash', () async {
    for (final role in ['guru', 'siswa']) {
      final username = 'akun.$role';
      await AkunLokalService.daftar(
        nama: 'Pengguna ${role.toUpperCase()}',
        username: username,
        email: '$username@example.test',
        password: 'rahasia123',
        role: role,
      );
      final user = await AkunLokalService.autentikasi(
        username: username,
        password: 'rahasia123',
      );
      expect(user?.role, role);
      expect(
        await AkunLokalService.autentikasi(
          username: username,
          password: 'password-salah',
        ),
        isNull,
      );
    }

    final accounts = await (await database.database).query('offline_accounts');
    expect(accounts, hasLength(2));
    expect(accounts.every((item) => item['password_hash'] is String), isTrue);
    expect(accounts.any((item) => item.values.contains('rahasia123')), isFalse);
  });

  test(
    'username dan email duplikat ditolak tanpa membedakan kapital',
    () async {
      await AkunLokalService.daftar(
        nama: 'Pengguna Pertama',
        username: 'pengguna.pertama',
        email: 'sama@example.test',
        password: 'rahasia123',
        role: 'siswa',
      );

      await expectLater(
        AkunLokalService.daftar(
          nama: 'Nama Lain',
          username: 'PENGGUNA.PERTAMA',
          email: 'lain@example.test',
          password: 'rahasia123',
          role: 'guru',
        ),
        throwsArgumentError,
      );
      await expectLater(
        AkunLokalService.daftar(
          nama: 'Nama Lain',
          username: 'pengguna.lain',
          email: 'SAMA@example.test',
          password: 'rahasia123',
          role: 'guru',
        ),
        throwsArgumentError,
      );
    },
  );

  test('akun SharedPreferences lama diimpor ke SQLite dengan hash', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'akun_lokal',
      jsonEncode([
        {
          'name': 'Akun Lama',
          'username': 'akun.lama',
          'role': 'siswa',
          'password': 'password-lama',
        },
      ]),
    );
    await auth.importLegacyAccounts();

    final user = await AkunLokalService.autentikasi(
      username: 'akun.lama',
      password: 'password-lama',
    );
    expect(user?.name, 'Akun Lama');
    expect(preferences.getString('akun_lokal'), isNotNull);
  });

  test(
    'akun Admin lama tetap tersimpan dan bisa login setelah impor ulang',
    () async {
      final preferences = await SharedPreferences.getInstance();
      const rawAccounts = '''
      [
        {
          "name": "Admin Lama",
          "username": "admin.lama",
          "role": "admin",
          "password": "password-admin"
        }
      ]
    ''';
      await preferences.setString('akun_lokal', rawAccounts);
      await preferences.setString(
        'admin_managed_users',
        '[{"name":"Admin Lama","username":"ADMIN.LAMA","role":"admin"}]',
      );

      await auth.importLegacyAccounts();
      await auth.importLegacyAccounts();

      final admin = await AkunLokalService.autentikasi(
        username: 'admin.lama',
        password: 'password-admin',
      );
      final accounts = await auth.listLocalAccounts();
      expect(admin?.role, 'admin');
      expect(
        accounts.where((account) => account.username == 'admin.lama'),
        hasLength(1),
      );
      expect(preferences.getString('akun_lokal'), rawAccounts);
      expect(preferences.getString('admin_managed_users'), isNotNull);
    },
  );

  test('JSON akun lama rusak tidak menghentikan impor akun lainnya', () async {
    final preferences = await SharedPreferences.getInstance();
    const invalidAccounts = '{invalid';
    await preferences.setString('akun_lokal', invalidAccounts);
    await preferences.setString(
      'admin_managed_users',
      '[{"name":"Guru Lama","username":"guru.lama","role":"guru"}]',
    );

    await auth.importLegacyAccounts();

    expect(await auth.listLocalAccounts(), hasLength(1));
    expect(preferences.getString('akun_lokal'), invalidAccounts);
  });

  test(
    'kredensial legacy rusak tidak menghentikan impor dan Admin dapat disiapkan',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final legacyAccounts = jsonEncode([
        {
          'name': 'Admin Lama',
          'username': 'admin.lama',
          'role': 'admin',
          'passwordSalt': '%%%invalid%%%',
          'passwordHash': '%%%invalid%%%',
        },
        {
          'name': 'Siswa Lama',
          'username': 'siswa.lama',
          'role': 'siswa',
          'password': 'password-siswa',
        },
      ]);
      await preferences.setString('akun_lokal', legacyAccounts);

      await auth.importLegacyAccounts();

      final accounts = await auth.listLocalAccounts();
      expect(accounts, hasLength(2));
      expect(
        await AkunLokalService.autentikasi(
          username: 'siswa.lama',
          password: 'password-siswa',
        ),
        isNotNull,
      );
      expect(await auth.hasAdminCredentials(), isFalse);

      final admin = await auth.registerInitialAdmin(
        name: 'Admin Perangkat',
        username: 'admin.lama',
        email: 'admin.lama@example.test',
        password: 'password-admin',
      );
      expect(admin.role, 'admin');
      expect(await auth.listLocalAccounts(), hasLength(2));
      expect(preferences.getString('akun_lokal'), legacyAccounts);
    },
  );

  test('setup Admin melengkapi akun legacy tanpa membuat duplikat', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'admin_managed_users',
      '[{"name":"Admin Lama","username":"admin.lama",'
          '"email":"admin.lama@example.test","role":"admin"}]',
    );
    await auth.importLegacyAccounts();
    final legacyAdmin = (await auth.listLocalAccounts()).single;

    expect(await auth.hasAdminCredentials(), isFalse);
    final configuredAdmin = await auth.registerInitialAdmin(
      name: 'Admin Perangkat',
      username: 'admin.lama',
      email: 'admin.lama@example.test',
      password: 'rahasia123',
    );
    final loggedInAdmin = await auth.loginOffline(
      username: 'admin.lama',
      password: 'rahasia123',
    );
    final accounts = await auth.listLocalAccounts();

    expect(configuredAdmin.idUser, legacyAdmin.idUser);
    expect(loggedInAdmin.role, 'admin');
    expect(await auth.hasAdminCredentials(), isTrue);
    expect(accounts, hasLength(1));
    expect(preferences.getString('admin_managed_users'), isNotNull);
    await expectLater(
      auth.registerInitialAdmin(
        name: 'Admin Kedua',
        username: 'admin.kedua',
        email: 'admin.kedua@example.test',
        password: 'rahasia123',
      ),
      throwsA(isA<StateError>()),
    );
  });

  testWidgets('akun hasil registrasi lokal dapat langsung login', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.tap(find.text('Belum punya akun? Daftar di sini'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guru'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Guru Baru');
    await tester.enterText(find.byType(TextFormField).at(1), 'guru.baru');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'guru@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(3), 'rahasia123');
    await tester.enterText(find.byType(TextFormField).at(4), 'rahasia123');
    await tester.ensureVisible(find.text('DAFTAR'));
    await tester.tap(find.text('DAFTAR'));
    await _pumpUntilGone(tester, find.text('Sudah punya akun? Login di sini'));

    await tester.enterText(find.byType(TextField).first, 'guru.baru');
    await tester.enterText(find.byType(TextField).last, 'rahasia123');
    await tester.tap(find.text('LOGIN'));
    await _pumpUntilVisible(tester, find.text('Halo, Guru Baru!'));
    expect(find.text('Halo, Guru Baru!'), findsOneWidget);
  });
}

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  fail('Timed out waiting for $finder');
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  fail('Timed out waiting for $finder to disappear');
}

Future<List<int>> _testHasher(String password, List<int> salt) async =>
    utf8.encode('$password:${base64Encode(salt)}');

class _MemorySecureStore implements SecureKeyValueStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}
