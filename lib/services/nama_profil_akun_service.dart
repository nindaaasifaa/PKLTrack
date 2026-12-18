import 'package:flutter/foundation.dart';

import 'admin_data_service.dart';
import 'local_persistence_sqlite.dart';

class NamaProfilAkunService {
  NamaProfilAkunService._();

  static final ValueNotifier<String> namaGuru = ValueNotifier('Bapak/Ibu Guru');
  static final ValueNotifier<String> namaAdmin = ValueNotifier('Admin PKL');
  static final ValueNotifier<String> usernameGuru = ValueNotifier('guru');
  static final ValueNotifier<String> usernameAdmin = ValueNotifier('admin');

  static ValueNotifier<String> untukRole(String role) => switch (role) {
    'guru' => namaGuru,
    'admin' => namaAdmin,
    _ => throw ArgumentError.value(role, 'role', 'Role tidak didukung.'),
  };

  static ValueNotifier<String> usernameUntukRole(String role) => switch (role) {
    'guru' => usernameGuru,
    'admin' => usernameAdmin,
    _ => throw ArgumentError.value(role, 'role', 'Role tidak didukung.'),
  };

  static Future<void> inisialisasi() async {}

  static Future<void> ubahNama(String role, String value) async {
    final newName = value.trim();
    if (newName.isEmpty) throw ArgumentError('Nama wajib diisi.');
    final username = usernameUntukRole(role).value;
    final database = await LocalDatabase.instance.database;
    final count = await database.update(
      'offline_accounts',
      {'name': newName},
      where: 'username = ? COLLATE NOCASE AND role = ?',
      whereArgs: [username, role],
    );
    if (count != 1) throw StateError('Akun lokal tidak ditemukan.');
    untukRole(role).value = newName;
    await AdminDataService.initialize();
  }

  static Future<void> ubahUsername(String role, String value) async {
    final newUsername = value.trim();
    if (newUsername.isEmpty || newUsername.contains(RegExp(r'\s'))) {
      throw ArgumentError('Username tidak valid.');
    }

    final oldUsername = usernameUntukRole(role).value;
    final database = await LocalDatabase.instance.database;
    final duplicate = await database.query(
      'offline_accounts',
      columns: ['id_user', 'username'],
      where: 'username = ? COLLATE NOCASE',
      whereArgs: [newUsername],
      limit: 1,
    );
    if (duplicate.isNotEmpty &&
        (duplicate.single['username'] as String).toLowerCase() !=
            oldUsername.toLowerCase()) {
      throw ArgumentError('Username sudah digunakan.');
    }
    final count = await database.update(
      'offline_accounts',
      {'username': newUsername},
      where: 'username = ? COLLATE NOCASE AND role = ?',
      whereArgs: [oldUsername, role],
    );
    if (count != 1) throw StateError('Akun lokal tidak ditemukan.');
    usernameUntukRole(role).value = newUsername;
    await AdminDataService.initialize();
  }
}
