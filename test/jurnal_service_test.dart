import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/jurnal_model.dart';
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
      'pkltrack-journal-test-',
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

  test('jurnal dan foto dimuat kembali dari SQLite', () async {
    final photo = Uint8List.fromList([1, 2, 3, 4]);
    await JurnalService.tambahJurnal(
      JurnalModel(
        date: '20 Oktober 2026',
        activity: 'Mencatat hasil pekerjaan',
        status: 'Pending',
        studentName: 'Siswa Uji',
        className: 'RPL',
        imageBytes: photo,
      ),
    );

    await database.close();
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    repository = OfflineJournalRepository(database: database);
    JurnalService.localRepositoryForTesting = repository;
    await JurnalService.initialize();

    final restored = JurnalService.semuaJurnal.single;
    expect(restored.activity, 'Mencatat hasil pekerjaan');
    expect(restored.studentName, 'Siswa Uji');
    expect(await File(restored.imagePath!).readAsBytes(), orderedEquals(photo));
  });
}
