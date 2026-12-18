import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/screens/admin/kelola_kelas.dart';
import 'package:flutter_application_1/screens/admin/kelola_user.dart';
import 'package:flutter_application_1/screens/auth/admin_setup_screen.dart';
import 'package:flutter_application_1/screens/auth/login_screen.dart';
import 'package:flutter_application_1/services/admin_user_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_auth_service.dart';
import 'package:flutter_application_1/services/registration_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late OfflineAuthService originalAuth;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    originalAuth = OfflineAuthService.instance;
  });

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-registration-test-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    OfflineAuthService.instance = OfflineAuthService(
      database: database,
      secureStore: _MemorySecureStore(),
      platformSupportsOfflineLogin: () => true,
      passwordHasher: _testPasswordHasher,
    );
    await database.database;
  });

  tearDown(() async {
    OfflineAuthService.instance = originalAuth;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('registrasi lokal menyimpan akun dan menolak duplikat/Admin', () async {
    final user = await RegistrationService.register(
      name: 'Siswa Uji',
      username: 'siswa.uji',
      email: 'siswa.uji@example.test',
      password: 'rahasia123',
      role: 'siswa',
    );
    expect(user.role, 'siswa');

    await expectLater(
      RegistrationService.register(
        name: 'Nama Lain',
        username: 'SISWA.UJI',
        email: 'lain@example.test',
        password: 'rahasia123',
        role: 'guru',
      ),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      RegistrationService.register(
        name: 'Nama Lain',
        username: 'guru.uji',
        email: 'SISWA.UJI@example.test',
        password: 'rahasia123',
        role: 'guru',
      ),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      RegistrationService.register(
        name: 'Admin Publik',
        username: 'admin.publik',
        email: 'admin@example.test',
        password: 'rahasia123',
        role: 'admin',
      ),
      throwsA(isA<FormatException>()),
    );

    final db = await database.database;
    final saved = (await db.query('offline_accounts')).single;
    expect(saved['password_hash'], isNot('rahasia123'));
    expect(saved['password_salt'], isA<String>());
  });

  test('admin mengelola kelas dan akun secara lokal', () async {
    final classItem = await AdminUserService.createClass(
      token: '',
      name: 'X RPL 1',
    );
    final student = await AdminUserService.createUser(
      token: '',
      name: 'Siswa Kelas',
      username: 'siswa.kelas',
      email: 'siswa.kelas@example.test',
      password: 'rahasia123',
      role: 'siswa',
      classId: classItem.id,
    );
    expect(student.className, 'X RPL 1');
    expect(
      (await AdminUserService.listUsers('')).single.username,
      'siswa.kelas',
    );

    final updated = await AdminUserService.updateUser(
      token: '',
      userId: student.idUser!,
      name: 'Siswa Diperbarui',
      username: 'siswa.kelas',
      email: 'siswa.kelas@example.test',
      password: '',
      role: 'siswa',
      classId: classItem.id,
    );
    expect(updated.name, 'Siswa Diperbarui');

    await AdminUserService.deleteUser(token: '', userId: student.idUser!);
    await AdminUserService.updateClass(
      token: '',
      classId: classItem.id,
      name: 'XI RPL 1',
    );
    expect((await AdminUserService.listClasses('')).single.name, 'XI RPL 1');
    await AdminUserService.deleteClass(token: '', classId: classItem.id);
    expect(await AdminUserService.listClasses(''), isEmpty);
  });

  testWidgets('form pendaftaran tetap dapat digunakan tanpa API', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.tap(find.text('Belum punya akun? Daftar di sini'));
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

    expect(find.text('LOGIN'), findsOneWidget);
    final account = await tester.runAsync(() async {
      final db = await database.database;
      return db.query(
        'offline_accounts',
        where: 'username = ?',
        whereArgs: ['guru.baru'],
      );
    });
    expect(account, hasLength(1));
  });

  testWidgets('wizard setup Admin menyiapkan akun untuk login offline', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AdminSetupScreen()));
    await tester.enterText(find.byType(TextFormField).at(0), 'Admin Lokal');
    await tester.enterText(find.byType(TextFormField).at(1), 'admin.lokal');
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'admin.lokal@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(3), 'rahasia123');
    await tester.enterText(find.byType(TextFormField).at(4), 'rahasia123');
    await tester.ensureVisible(find.text('SIMPAN ADMIN'));
    await tester.tap(find.text('SIMPAN ADMIN'));
    await _pumpUntilVisible(tester, find.byType(LoginScreen));

    final loginFields = find.descendant(
      of: find.byType(LoginScreen),
      matching: find.byType(TextField),
    );
    expect(
      tester.widget<TextField>(loginFields.first).controller!.text,
      'admin.lokal',
    );
    await tester.enterText(loginFields.last, 'rahasia123');
    await tester.tap(find.text('LOGIN'));
    await _pumpUntilVisible(tester, find.text('Halo, Admin Lokal'));
    final hasAdminCredentials = await tester.runAsync(
      OfflineAuthService.instance.hasAdminCredentials,
    );
    expect(hasAdminCredentials, isTrue);
  });

  testWidgets('Kelola Kelas memuat database lokal dan menambah kelas', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: KelolaKelas(adminToken: '')),
    );
    await _pumpUntilVisible(tester, find.text('Belum ada kelas di database.'));
    await tester.tap(find.text('Tambah Kelas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'X DKV 1');
    await tester.tap(find.text('Simpan'));
    await _pumpUntilVisible(tester, find.text('Kelas berhasil ditambahkan.'));

    expect(find.text('Kelas berhasil ditambahkan.'), findsOneWidget);
    expect(find.text('X DKV 1'), findsOneWidget);
  });

  testWidgets('form Admin tidak menawarkan pembuatan akun Admin', (
    tester,
  ) async {
    await tester.runAsync(
      () => AdminUserService.createClass(token: '', name: 'RPL'),
    );
    await tester.pumpWidget(
      const MaterialApp(home: KelolaUser(adminToken: '')),
    );
    await _pumpUntilVisible(tester, find.text('Belum ada user.'));
    await tester.tap(find.text('Tambah User'));
    await _pumpUntilVisible(tester, find.byType(AlertDialog));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Admin'), findsNothing);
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

Future<List<int>> _testPasswordHasher(String password, List<int> salt) async =>
    utf8.encode('$password:${base64Encode(salt)}');

class _MemorySecureStore implements SecureKeyValueStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}
