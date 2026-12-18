import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/jurnal_photo_storage.dart';
import 'package:flutter_application_1/services/jurnal_service.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_journal_repository.dart';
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
      'pkltrack-local-journal-',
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
    await database.database;
  });

  tearDown(() async {
    JurnalService.localRepositoryForTesting = OfflineJournalRepository.instance;
    JurnalService.photoStorageForTesting = JurnalPhotoStorage.instance;
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test(
    'jurnal dan foto lokal tetap tersedia setelah database dibuka ulang',
    () async {
      final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]);
      final journal = await JurnalService.simpanLokal(
        userId: 7,
        studentName: 'Siswa Uji',
        classId: 3,
        className: 'RPL',
        date: DateTime(2026, 10, 20),
        activity: 'Mencatat hasil pekerjaan',
        photoBytes: photo,
        photoName: 'kegiatan.jpg',
      );

      expect(
        await File(journal.imagePath!).readAsBytes(),
        orderedEquals(photo),
      );
      expect(await repository.antrean(userId: 7), isEmpty);

      await database.close();
      database = LocalDatabase.forTesting(
        factory: databaseFactoryFfi,
        databasePath: path.join(temporaryDirectory.path, 'test.db'),
      );
      repository = OfflineJournalRepository(database: database);
      JurnalService.localRepositoryForTesting = repository;

      final journals = await JurnalService.muatJurnalSiswaLokal(7);
      expect(journals, hasLength(1));
      expect(journals.single.activity, 'Mencatat hasil pekerjaan');
      expect(journals.single.syncState, 'local');
      expect(
        await File(journal.imagePath!).readAsBytes(),
        orderedEquals(photo),
      );
    },
  );

  test(
    'pemeriksaan guru tersimpan dan riwayat lokal ikut diperbarui',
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
      await JurnalService.muatSemuaLokal();
      await JurnalService.validasiJurnal(
        index: 0,
        token: '',
        teacherId: 21,
        status: 'Disetujui',
        comment: 'Sudah sesuai.',
      );

      final saved = (await repository.semuaJurnal()).single;
      expect(saved['status'], 'Disetujui');
      expect(saved['komentar'], 'Sudah sesuai.');
      expect(saved['validation_teacher_id'], 21);
      expect(saved['validated_at'], isA<String>());
      expect(JurnalService.semuaJurnal.single.localId, journal.localId);
    },
  );

  test('siswa dapat memperbarui jurnal lokal dan mengulang validasi', () async {
    final journal = await JurnalService.simpanLokal(
      userId: 7,
      studentName: 'Siswa Uji',
      classId: 3,
      className: 'RPL',
      date: DateTime(2026, 10, 20),
      activity: 'Catatan lama',
      photoBytes: Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9]),
      photoName: 'lama.jpg',
    );
    await JurnalService.ubahJurnal(
      userId: 7,
      jurnal: journal,
      date: DateTime(2026, 10, 21),
      activity: 'Catatan diperbarui',
    );

    final updated = (await JurnalService.muatJurnalSiswaLokal(7)).single;
    expect(updated.activity, 'Catatan diperbarui');
    expect(updated.date, '21 Oktober 2026');
    expect(updated.status, 'Pending');
    expect(await File(updated.imagePath!).exists(), isTrue);
  });
}
