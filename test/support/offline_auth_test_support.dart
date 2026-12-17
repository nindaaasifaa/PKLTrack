import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_auth_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

OfflineAuthService createApiOnlyOfflineAuthService() => OfflineAuthService(
  database: LocalDatabase.forTesting(
    factory: databaseFactoryFfi,
    databasePath: 'unused-api-only-test.db',
  ),
  secureStore: _NoopSecureStore(),
  platformSupportsOfflineLogin: () => false,
);

class _NoopSecureStore implements SecureKeyValueStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}
