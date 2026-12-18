import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/user_model.dart';
import 'package:flutter_application_1/services/foto_profil_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_profile_photo_repository.dart';
import 'package:flutter_application_1/services/profile_photo_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late OfflineProfilePhotoRepository repository;
  late ProfilePhotoStorage storage;

  const user = UserModel(
    idUser: 17,
    name: 'Siswa Uji',
    username: 'siswa.uji',
    role: 'siswa',
  );
  final photoBytes = Uint8List.fromList(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
    ),
  );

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
    await (await database.database).insert('offline_accounts', {
      'id_user': user.idUser,
      'username': user.username,
      'name': user.name,
      'email': null,
      'role': user.role,
      'kelas_id': null,
      'class_name': null,
      'foto_profil': null,
      'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
    });
    repository = OfflineProfilePhotoRepository(database: database);
    storage = ProfilePhotoStorage(
      directoryProvider: () async => temporaryDirectory,
    );
    FotoProfilService.repositoryForTesting = repository;
    FotoProfilService.photoStorageForTesting = storage;
    final galleryPhoto = File(path.join(temporaryDirectory.path, 'avatar.png'));
    await galleryPhoto.writeAsBytes(photoBytes, flush: true);
    FotoProfilService.galleryPickerForTesting = () =>
        Future.value(XFile(galleryPhoto.path, mimeType: 'image/png'));
  });

  tearDown(() async {
    FotoProfilService.galleryPickerForTesting = null;
    FotoProfilService.repositoryForTesting =
        OfflineProfilePhotoRepository.instance;
    FotoProfilService.photoStorageForTesting = ProfilePhotoStorage.instance;
    FotoProfilService.fotoBytes.value = null;
    FotoProfilService.fotoPath.value = null;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'foto profil disimpan di file lokal dan dipulihkan dari SQLite',
    () async {
      await FotoProfilService.pilihDariGaleri(user: user);
      final accounts = await (await database.database).query(
        'offline_accounts',
        columns: ['foto_profil'],
        where: 'id_user = ?',
        whereArgs: [user.idUser],
      );
      final photoPath = accounts.single['foto_profil']! as String;
      expect(await File(photoPath).readAsBytes(), orderedEquals(photoBytes));
      expect(FotoProfilService.fotoPath.value, photoPath);
      expect(FotoProfilService.photoUri(photoPath), isNull);
      expect(await (await database.database).query('sync_outbox'), isEmpty);

      await database.close();
      database = LocalDatabase.forTesting(
        factory: databaseFactoryFfi,
        databasePath: path.join(temporaryDirectory.path, 'test.db'),
      );
      repository = OfflineProfilePhotoRepository(database: database);
      FotoProfilService.repositoryForTesting = repository;
      await FotoProfilService.bindUser(user);
      expect(FotoProfilService.fotoPath.value, photoPath);
      expect(FotoProfilService.fotoBytes.value, orderedEquals(photoBytes));
    },
  );

  test('foto yang hanya memiliki alamat server tidak menghasilkan URI', () {
    expect(FotoProfilService.photoUri('uploads/profil/avatar.png'), isNull);
    expect(
      FotoProfilService.photoUri('https://example.test/avatar.png'),
      isNull,
    );
  });
}
