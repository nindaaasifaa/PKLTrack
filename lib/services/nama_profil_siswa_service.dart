import 'package:flutter/foundation.dart';

import 'admin_data_service.dart';
import 'local_persistence_sqlite.dart';
import 'nama_profil_akun_service.dart';

class NamaProfilSiswaService {
  NamaProfilSiswaService._();

  static final ValueNotifier<String> nama = ValueNotifier('Siswa PKL');
  static final ValueNotifier<String> username = ValueNotifier('siswa');

  static Future<void> inisialisasi() async {}

  static Future<void> ubahNama(String value) async {
    final newName = value.trim();
    if (newName.isEmpty) throw ArgumentError('Nama wajib diisi.');
    final database = await LocalDatabase.instance.database;
    final count = await database.update(
      'offline_accounts',
      {'name': newName},
      where: 'username = ? COLLATE NOCASE AND role = ?',
      whereArgs: [username.value, 'siswa'],
    );
    if (count != 1) throw StateError('Akun lokal tidak ditemukan.');
    nama.value = newName;
    await AdminDataService.initialize();
  }

  static Future<void> ubahUsername(String value) async {
    final newUsername = value.trim();
    if (newUsername.isEmpty || newUsername.contains(RegExp(r'\s'))) {
      throw ArgumentError('Username tidak valid.');
    }
    if (newUsername.toLowerCase() ==
            NamaProfilAkunService.usernameGuru.value.toLowerCase() ||
        newUsername.toLowerCase() ==
            NamaProfilAkunService.usernameAdmin.value.toLowerCase()) {
      throw ArgumentError('Username sudah digunakan.');
    }

    final database = await LocalDatabase.instance.database;
    final duplicate = await database.query(
      'offline_accounts',
      columns: ['id_user'],
      where: 'username = ? COLLATE NOCASE',
      whereArgs: [newUsername],
      limit: 1,
    );
    if (duplicate.isNotEmpty &&
        newUsername.toLowerCase() != username.value.toLowerCase()) {
      throw ArgumentError('Username sudah digunakan.');
    }
    final count = await database.update(
      'offline_accounts',
      {'username': newUsername},
      where: 'username = ? COLLATE NOCASE AND role = ?',
      whereArgs: [username.value, 'siswa'],
    );
    if (count != 1) throw StateError('Akun lokal tidak ditemukan.');
    username.value = newUsername;
    await AdminDataService.initialize();
  }
}
