import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/user_model.dart';

void main() {
  test('maps PHP login user fields without retaining the password', () {
    final user = UserModel.fromJson({
      'id_user': 42,
      'nama': 'Siswa Contoh',
      'username': 'siswa.contoh',
      'email': 'siswa@example.test',
      'role': 'siswa',
      'kelas_id': 7,
      'access_token': 'transient-admin-token',
      'password': 'must-not-be-retained',
    });

    expect(user.idUser, 42);
    expect(user.name, 'Siswa Contoh');
    expect(user.username, 'siswa.contoh');
    expect(user.email, 'siswa@example.test');
    expect(user.role, 'siswa');
    expect(user.classId, 7);
    expect(user.toJson(), isNot(contains('password')));
    expect(user.toJson(), isNot(contains('access_token')));
  });

  test('accepts a nullable class ID from the PHP response', () {
    final user = UserModel.fromJson({
      'id_user': '43',
      'nama': 'Guru Contoh',
      'username': 'guru.contoh',
      'email': 'guru@example.test',
      'role': 'GURU',
      'kelas_id': null,
    });

    expect(user.idUser, 43);
    expect(user.role, 'guru');
    expect(user.classId, isNull);
  });
}
