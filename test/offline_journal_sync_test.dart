import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/jurnal_photo_storage.dart';
import 'package:flutter_application_1/services/jurnal_service.dart';
import 'package:flutter_application_1/services/jurnal_sync_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_journal_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late OfflineJournalRepository repository;
  late JurnalPhotoStorage photoStorage;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-offline-journal-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    repository = OfflineJournalRepository(database: database);
    photoStorage = JurnalPhotoStorage(
      directoryProvider: () async => temporaryDirectory,
    );
    JurnalService.localRepositoryForTesting = repository;
    JurnalService.photoStorageForTesting = photoStorage;
  });

  tearDown(() async {
    ApiConfig.resetClient();
    JurnalService.localRepositoryForTesting = OfflineJournalRepository.instance;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'jurnal offline dan foto tetap tersedia setelah database dibuka ulang',
    () async {
      final photoBytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
      final journal = await JurnalService.simpanLokal(
        userId: 7,
        studentName: 'Siswa Uji',
        classId: 3,
        className: 'RPL',
        date: DateTime(2026, 10, 20),
        activity: 'Mencatat hasil pekerjaan',
        photoBytes: photoBytes,
        photoName: 'kegiatan.jpg',
      );
      final photoPath = journal.imagePath!;
      expect(await File(photoPath).readAsBytes(), orderedEquals(photoBytes));

      await database.close();
      database = LocalDatabase.forTesting(
        factory: databaseFactoryFfi,
        databasePath: path.join(temporaryDirectory.path, 'test.db'),
      );
      repository = OfflineJournalRepository(database: database);
      JurnalService.localRepositoryForTesting = repository;

      final localJournals = await repository.jurnalSiswa(7);
      final outbox = await repository.antrean(userId: 7);
      expect(localJournals, hasLength(1));
      expect(localJournals.single['sync_state'], 'pending');
      expect(outbox, hasLength(1));
      expect(outbox.single['status'], 'pending');
      expect(await File(photoPath).readAsBytes(), orderedEquals(photoBytes));
      final visibleJournals = await JurnalService.muatJurnalSiswa(userId: 7);
      expect(visibleJournals, hasLength(1));
      expect(visibleJournals.single.activity, 'Mencatat hasil pekerjaan');
      expect(visibleJournals.single.imagePath, photoPath);
    },
  );

  test(
    'retry setelah timeout mengirim UUID yang sama tanpa membuang antrean',
    () async {
      final journal = await JurnalService.simpanLokal(
        userId: 7,
        studentName: 'Siswa Uji',
        classId: 3,
        className: 'RPL',
        date: DateTime(2026, 10, 20),
        activity: 'Mencatat hasil pekerjaan',
        photoBytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
        photoName: 'kegiatan.jpg',
      );
      final operationId = journal.localId!;
      final syncService = JurnalSyncService(
        repository: repository,
        photoStorage: photoStorage,
      );

      ApiConfig.client = MockClient((request) async {
        throw http.ClientException('simulated timeout', request.url);
      });
      expect(await syncService.syncForUser(userId: 7, token: 'test-token'), 0);
      expect(
        await JurnalService.statusSinkronisasi(userId: 7, localId: operationId),
        'pending',
      );

      final retriedBodies = <String>[];
      ApiConfig.client = MockClient((request) async {
        retriedBodies.add(String.fromCharCodes(request.bodyBytes));
        return http.Response(
          jsonEncode({
            'status': true,
            'pesan': 'Jurnal berhasil disimpan.',
            'data': {
              'id_jurnal': 42,
              'id_user': 7,
              'tanggal': '2026-10-20',
              'kegiatan': 'Mencatat hasil pekerjaan',
              'foto': 'operation-test.jpg',
              'status': 'pending',
              'kelas_id': 3,
            },
          }),
          201,
        );
      });

      expect(await syncService.syncForUser(userId: 7, token: 'test-token'), 1);
      expect(retriedBodies, hasLength(1));
      expect(retriedBodies.single, contains('client_request_id'));
      expect(retriedBodies.single, contains(operationId));
      expect(
        await JurnalService.statusSinkronisasi(userId: 7, localId: operationId),
        'synced',
      );
      final localJournals = await repository.jurnalSiswa(7);
      expect(localJournals.single['server_id'], 42);
      expect(await repository.antrean(userId: 7), isEmpty);
    },
  );

  test('penolakan server menandai jurnal gagal tanpa menghapusnya', () async {
    final journal = await JurnalService.simpanLokal(
      userId: 7,
      studentName: 'Siswa Uji',
      classId: 3,
      className: 'RPL',
      date: DateTime(2026, 10, 20),
      activity: 'Mencatat hasil pekerjaan',
      photoBytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
      photoName: 'kegiatan.jpg',
    );
    ApiConfig.client = MockClient(
      (_) async => http.Response(
        jsonEncode({'status': false, 'pesan': 'Kelas tidak valid.'}),
        400,
      ),
    );

    final syncService = JurnalSyncService(
      repository: repository,
      photoStorage: photoStorage,
    );
    expect(await syncService.syncForUser(userId: 7, token: 'test-token'), 0);

    expect(
      await JurnalService.statusSinkronisasi(
        userId: 7,
        localId: journal.localId!,
      ),
      'failed',
    );
    final localJournals = await repository.jurnalSiswa(7);
    final db = await database.database;
    final outbox = await db.query(
      'sync_outbox',
      where: 'operation_id = ?',
      whereArgs: [journal.localId],
    );
    expect(localJournals, hasLength(1));
    expect(await File(journal.imagePath!).exists(), isTrue);
    expect(outbox.single['status'], 'failed');
  });
}
