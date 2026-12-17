import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/foto_profil_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/login_service.dart';
import 'package:flutter_application_1/services/offline_profile_photo_repository.dart';
import 'package:flutter_application_1/services/profile_photo_storage.dart';
import 'package:flutter_application_1/services/profile_photo_sync_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_pkltrack_api.dart';

void main() {
  late FakePklTrackApi api;
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late ProfilePhotoSyncService syncService;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-profile-service-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    await database.database;
    final repository = OfflineProfilePhotoRepository(database: database);
    final storage = ProfilePhotoStorage(
      directoryProvider: () async => temporaryDirectory,
    );
    FotoProfilService.repositoryForTesting = repository;
    FotoProfilService.photoStorageForTesting = storage;
    syncService = ProfilePhotoSyncService(
      repository: repository,
      photoStorage: storage,
    );
    ProfilePhotoSyncService.instanceForTesting = syncService;
    api = FakePklTrackApi();
    ApiConfig.client = api.createClient();
  });

  tearDown(() async {
    await syncService.dispose();
    FotoProfilService.repositoryForTesting =
        OfflineProfilePhotoRepository.instance;
    FotoProfilService.photoStorageForTesting = ProfilePhotoStorage.instance;
    ProfilePhotoSyncService.instanceForTesting = ProfilePhotoSyncService();
    ApiConfig.resetClient();
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'profil terbaru memuat foto milik masing-masing role dari API',
    () async {
      const photoPaths = {
        'siswa': 'uploads/profil/siswa-test.jpg',
        'guru': 'uploads/profil/guru-test.jpg',
        'admin': 'uploads/profil/admin-test.jpg',
      };
      const passwords = {
        'siswa': '123456',
        'guru': 'guru123',
        'admin': 'admin123',
      };
      for (final entry in photoPaths.entries) {
        api.setProfilePhotoPath(entry.key, entry.value);
      }

      for (final entry in photoPaths.entries) {
        final authenticatedUser = await LoginService.login(
          username: entry.key,
          password: passwords[entry.key]!,
        );
        final refreshedUser = await FotoProfilService.muatProfilTerbaru(
          authenticatedUser,
        );

        expect(refreshedUser.profilePhotoPath, entry.value);
        expect(FotoProfilService.fotoPath.value, entry.value);
        expect(
          FotoProfilService.photoUri(entry.value).toString(),
          endsWith('/pkltrack_api/${entry.value}'),
        );
      }
    },
  );
}
