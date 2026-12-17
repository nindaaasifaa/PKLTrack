import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/screens/admin/kelola_kelas.dart';
import 'package:flutter_application_1/screens/admin/kelola_user.dart';
import 'package:flutter_application_1/services/admin_user_service.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/registration_service.dart';

import 'support/fake_pkltrack_api.dart';

void main() {
  setUp(() {
    ApiConfig.client = FakePklTrackApi().createClient();
  });
  tearDown(ApiConfig.resetClient);

  test(
    'public registration accepts Siswa/Guru and rejects duplicates/Admin',
    () async {
      await RegistrationService.register(
        name: 'Siswa Uji',
        username: 'siswa.uji',
        email: 'siswa.uji@example.test',
        password: 'rahasia123',
        role: 'siswa',
      );

      await expectLater(
        RegistrationService.register(
          name: 'User Duplikat',
          username: 'siswa.uji',
          email: 'alamat.lain@example.test',
          password: 'rahasia123',
          role: 'guru',
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        RegistrationService.register(
          name: 'User Duplikat Email',
          username: 'user.lain',
          email: 'siswa.uji@example.test',
          password: 'rahasia123',
          role: 'guru',
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        RegistrationService.register(
          name: 'Admin Publik',
          username: 'admin.publik',
          email: 'admin.publik@example.test',
          password: 'rahasia123',
          role: 'admin',
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('Admin CRUD uses protected API and database class IDs', () async {
    const token = 'fake-admin-token';
    final classes = await AdminUserService.listClasses(token);
    expect(classes.map((item) => item.name), ['X RPL 1', 'XI RPL 1']);

    final created = await AdminUserService.createUser(
      token: token,
      name: 'Guru CRUD',
      username: 'guru.crud',
      email: 'guru.crud@example.test',
      password: 'rahasia123',
      role: 'guru',
      classId: classes.first.id,
    );
    expect(created.role, 'guru');
    expect(created.classId, isNull);

    final student = await AdminUserService.createUser(
      token: token,
      name: 'Siswa Kelas',
      username: 'siswa.kelas',
      email: 'siswa.kelas@example.test',
      password: 'rahasia123',
      role: 'siswa',
      classId: classes.first.id,
    );
    expect(student.classId, classes.first.id);
    expect(student.className, classes.first.name);

    final updated = await AdminUserService.updateUser(
      token: token,
      userId: student.idUser!,
      name: 'Siswa Kelas Ubah',
      username: 'siswa.kelas',
      email: 'siswa.kelas@example.test',
      password: '',
      role: 'siswa',
      classId: classes.last.id,
    );
    expect(updated.name, 'Siswa Kelas Ubah');
    expect(updated.classId, classes.last.id);
    expect(updated.className, classes.last.name);

    await AdminUserService.deleteUser(token: token, userId: student.idUser!);
    final users = await AdminUserService.listUsers(token);
    expect(users.any((user) => user.username == 'siswa.kelas'), isFalse);

    await expectLater(
      AdminUserService.listUsers('invalid-token'),
      throwsA(isA<FormatException>()),
    );

    await expectLater(
      AdminUserService.createUser(
        token: token,
        name: 'Admin Baru',
        username: 'admin.baru',
        email: 'admin.baru@example.test',
        password: 'rahasia123',
        role: 'admin',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'Admin hanya dapat menambahkan akun Siswa atau Guru.',
        ),
      ),
    );
    await expectLater(
      AdminUserService.createUser(
        token: token,
        name: 'Siswa Tanpa Kelas',
        username: 'siswa.tanpa.kelas',
        email: 'siswa.tanpa.kelas@example.test',
        password: 'rahasia123',
        role: 'siswa',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'Admin creates classes through the classes API without duplicates',
    () async {
      const token = 'fake-admin-token';

      final created = await AdminUserService.createClass(
        token: token,
        name: 'X DKV 1',
      );
      expect(created.name, 'X DKV 1');
      expect(created.id, 3);
      expect(
        (await AdminUserService.listClasses(token)).map((item) => item.name),
        contains('X DKV 1'),
      );

      await expectLater(
        AdminUserService.createClass(token: token, name: 'x dkv 1'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Nama kelas sudah tersedia.',
          ),
        ),
      );
    },
  );

  testWidgets('Kelola Kelas menampilkan data API dan menyimpan kelas baru', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: KelolaKelas(adminToken: 'fake-admin-token')),
    );
    await tester.pumpAndSettle();

    expect(find.text('X RPL 1'), findsOneWidget);
    await tester.tap(find.text('Tambah Kelas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'X DKV 1');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    expect(find.text('Kelas berhasil ditambahkan.'), findsOneWidget);
    expect(find.text('X DKV 1'), findsOneWidget);
  });

  testWidgets('form Admin menolak username dan email duplikat', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: KelolaUser(adminToken: 'fake-admin-token')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah User'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Siswa'), findsWidgets);
    expect(find.text('Guru'), findsWidgets);
    expect(find.text('Admin'), findsNothing);
    await tester.tap(find.text('Siswa').last);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Pengguna Baru');
    await tester.enterText(fields.at(1), 'guru');
    await tester.enterText(fields.at(2), 'baru@example.test');
    await tester.enterText(fields.at(3), 'rahasia123');
    await tester.enterText(fields.at(4), 'rahasia123');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Username sudah digunakan.'), findsOneWidget);

    await tester.enterText(fields.at(1), 'pengguna.baru');
    await tester.enterText(fields.at(2), 'guru@example.test');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Email sudah digunakan.'), findsOneWidget);
  });
}
