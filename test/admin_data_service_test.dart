import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/admin_data_service.dart';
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
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-admin-data-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    auth = OfflineAuthService(
      database: database,
      secureStore: _MemorySecureStore(),
      platformSupportsOfflineLogin: () => true,
    );
    OfflineAuthService.instance = auth;
    await database.database;
  });

  tearDown(() async {
    OfflineAuthService.instance = originalAuth;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('akun dan kelas admin dimuat kembali dari SQLite', () async {
    final classId = await auth.createLocalClass('RPL');
    final user = await auth.registerLocalAccount(
      name: 'User Uji',
      username: 'user.uji',
      email: 'user@example.test',
      password: 'rahasia123',
      role: 'siswa',
      classId: classId,
    );

    await AdminDataService.initialize(database: database);
    expect(AdminDataService.users.single.username, user.username);
    expect(AdminDataService.users.single.className, 'RPL');
    expect(AdminDataService.kelas, ['RPL']);

    await database.close();
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    OfflineAuthService.instance = OfflineAuthService(
      database: database,
      secureStore: _MemorySecureStore(),
      platformSupportsOfflineLogin: () => true,
    );
    await AdminDataService.initialize(database: database);
    expect(AdminDataService.users.single.username, user.username);
    expect(AdminDataService.kelas, ['RPL']);
  });
}

class _MemorySecureStore implements SecureKeyValueStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}
