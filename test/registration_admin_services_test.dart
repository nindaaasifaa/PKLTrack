import 'package:flutter_test/flutter_test.dart';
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
    );
    expect(created.role, 'guru');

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
  });
}
