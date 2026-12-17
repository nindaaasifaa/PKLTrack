import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/user_model.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/foto_profil_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_profile_photo_repository.dart';
import 'package:flutter_application_1/services/profile_photo_storage.dart';
import 'package:flutter_application_1/services/profile_photo_sync_service.dart';
import 'package:flutter_application_1/widgets/profile_widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late OfflineProfilePhotoRepository repository;
  late ProfilePhotoStorage photoStorage;
  late ProfilePhotoSyncService syncService;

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
      'pkltrack-profile-photo-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    await database.database;
    await _insertOfflineAccount(database);
    repository = OfflineProfilePhotoRepository(database: database);
    photoStorage = ProfilePhotoStorage(
      directoryProvider: () async => temporaryDirectory,
    );
    syncService = ProfilePhotoSyncService(
      repository: repository,
      photoStorage: photoStorage,
    );
    FotoProfilService.repositoryForTesting = repository;
    FotoProfilService.photoStorageForTesting = photoStorage;
    final galleryPhoto = File(path.join(temporaryDirectory.path, 'avatar.png'));
    await galleryPhoto.writeAsBytes(photoBytes, flush: true);
    FotoProfilService.galleryPickerForTesting = () =>
        Future.value(XFile(galleryPhoto.path, mimeType: 'image/png'));
    ProfilePhotoSyncService.instanceForTesting = syncService;
    ApiConfig.client = MockClient((request) async {
      fail('A network request is not expected in this test.');
    });
  });

  tearDown(() async {
    await syncService.dispose();
    FotoProfilService.galleryPickerForTesting = null;
    FotoProfilService.repositoryForTesting =
        OfflineProfilePhotoRepository.instance;
    FotoProfilService.photoStorageForTesting = ProfilePhotoStorage.instance;
    ProfilePhotoSyncService.instanceForTesting = ProfilePhotoSyncService();
    ApiConfig.resetClient();
    FotoProfilService.fotoBytes.value = null;
    FotoProfilService.fotoPath.value = null;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('offline photo is stored durably and restored', () async {
    await FotoProfilService.pilihDariGaleri(user: user);

    final accounts = await (await database.database).query(
      'offline_accounts',
      columns: ['foto_profil'],
      where: 'id_user = ?',
      whereArgs: [user.idUser],
    );
    final localPath = accounts.single['foto_profil']! as String;
    expect(await File(localPath).readAsBytes(), orderedEquals(photoBytes));
    expect(FotoProfilService.fotoBytes.value, orderedEquals(photoBytes));
    expect(FotoProfilService.photoUri(localPath), isNull);

    final outbox = await (await database.database).query(
      'sync_outbox',
      where: 'entity_type = ?',
      whereArgs: ['profile_photo'],
    );
    expect(outbox, hasLength(1));
    expect(outbox.single['status'], 'pending');

    await database.close();
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    repository = OfflineProfilePhotoRepository(database: database);
    FotoProfilService.repositoryForTesting = repository;
    syncService = ProfilePhotoSyncService(
      repository: repository,
      photoStorage: photoStorage,
    );
    ProfilePhotoSyncService.instanceForTesting = syncService;
    await FotoProfilService.bindUser(user);

    expect(FotoProfilService.fotoPath.value, localPath);
    expect(FotoProfilService.fotoBytes.value, orderedEquals(photoBytes));
    expect(await File(localPath).readAsBytes(), orderedEquals(photoBytes));
  });

  testWidgets('avatar renders an in-memory profile photo', (tester) async {
    FotoProfilService.fotoBytes.value = photoBytes;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProfilePhotoAvatar(
            radius: 24,
            fallbackColor: Colors.blue,
            iconSize: 24,
          ),
        ),
      ),
    );
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.backgroundImage, isA<MemoryImage>());
  });

  test('missing local photo falls back to its cached server path', () async {
    final missingPath = path.join(temporaryDirectory.path, 'missing.png');
    final db = await database.database;
    await db.update(
      'offline_accounts',
      {'foto_profil': missingPath},
      where: 'id_user = ?',
      whereArgs: [user.idUser],
    );
    await db.insert('sync_metadata', {
      'metadata_key': 'profile_photo_server_path:${user.idUser}',
      'metadata_value': 'uploads/profil/server-fallback.jpg',
    });

    await FotoProfilService.bindUser(user);

    expect(FotoProfilService.fotoBytes.value, isNull);
    expect(
      FotoProfilService.fotoPath.value,
      'uploads/profil/server-fallback.jpg',
    );
    expect(
      FotoProfilService.photoUri(FotoProfilService.fotoPath.value),
      isNotNull,
    );
  });

  test(
    'upload retries reuse operation id and retain the local photo',
    () async {
      await FotoProfilService.pilihDariGaleri(user: user);
      final outbox = await (await database.database).query(
        'sync_outbox',
        columns: ['operation_id'],
        where: 'entity_type = ?',
        whereArgs: ['profile_photo'],
      );
      final operationId = outbox.single['operation_id']! as String;
      final retryBodies = <String>[];

      ApiConfig.client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data;'),
        );
        retryBodies.add(String.fromCharCodes(request.bodyBytes));
        throw http.ClientException('simulated timeout', request.url);
      });
      expect(
        await syncService.syncOperation(
          userId: user.idUser!,
          token: 'test-token',
          operationId: operationId,
        ),
        ProfilePhotoSyncState.pending,
      );

      ApiConfig.client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test-token');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data;'),
        );
        retryBodies.add(String.fromCharCodes(request.bodyBytes));
        return http.Response(
          jsonEncode({
            'status': true,
            'pesan': 'Foto profil berhasil diperbarui.',
            'data': {'foto_profil': 'uploads/profil/operation-test.png'},
          }),
          200,
        );
      });
      expect(
        await syncService.syncOperation(
          userId: user.idUser!,
          token: 'test-token',
          operationId: operationId,
        ),
        ProfilePhotoSyncState.synced,
      );

      expect(retryBodies, hasLength(2));
      expect(_clientRequestId(retryBodies[0]), operationId);
      expect(_clientRequestId(retryBodies[1]), operationId);
      expect(retryBodies.first, contains('name="foto"'));
      expect(retryBodies.first, contains('filename="avatar.png"'));
      final rows = await (await database.database).query(
        'sync_outbox',
        columns: ['status'],
        where: 'operation_id = ?',
        whereArgs: [operationId],
      );
      expect(rows.single['status'], 'synced');

      final localPhoto = await repository.cachedPaths(userId: user.idUser!);
      expect(localPhoto.serverPath, 'uploads/profil/operation-test.png');
      expect(localPhoto.localPath, isNotNull);
      expect(await File(localPhoto.localPath!).exists(), isTrue);

      expect(
        await syncService.syncOperation(
          userId: user.idUser!,
          token: 'test-token',
          operationId: operationId,
        ),
        ProfilePhotoSyncState.synced,
      );
      expect(retryBodies, hasLength(2));
    },
  );

  test('server rejection marks failure without deleting local photo', () async {
    await FotoProfilService.pilihDariGaleri(user: user);
    final operations = await (await database.database).query(
      'sync_outbox',
      columns: ['operation_id', 'payload_json'],
      where: 'entity_type = ?',
      whereArgs: ['profile_photo'],
    );
    final operationId = operations.single['operation_id']! as String;
    final payload = jsonDecode(operations.single['payload_json']! as String);
    final localPath = payload['photo_path'] as String;

    ApiConfig.client = MockClient(
      (_) async => http.Response(
        jsonEncode({'status': false, 'pesan': 'Format foto tidak didukung.'}),
        422,
      ),
    );
    expect(
      await syncService.syncOperation(
        userId: user.idUser!,
        token: 'test-token',
        operationId: operationId,
      ),
      ProfilePhotoSyncState.failed,
    );

    final operation = await (await database.database).query(
      'sync_outbox',
      columns: ['status'],
      where: 'operation_id = ?',
      whereArgs: [operationId],
    );
    expect(operation.single['status'], 'failed');
    expect(await File(localPath).exists(), isTrue);
  });
}

Future<void> _insertOfflineAccount(LocalDatabase database) async {
  final db = await database.database;
  await db.insert('offline_accounts', {
    'id_user': 17,
    'username': 'siswa.uji',
    'name': 'Siswa Uji',
    'email': null,
    'role': 'siswa',
    'kelas_id': 1,
    'class_name': 'RPL',
    'foto_profil': null,
    'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
    'last_local_login_at': null,
    'token_expires_at': null,
  });
}

String _clientRequestId(String body) {
  final match = RegExp(r'name="client_request_id"\r\n\r\n([^\r\n]+)')
      .firstMatch(body);
  expect(match, isNotNull);
  return match!.group(1)!;
}
