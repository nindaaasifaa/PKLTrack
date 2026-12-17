import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-sqlite-test-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
  });

  tearDown(() async {
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  test('legacy jurnal tersalin tanpa menghapus SharedPreferences', () async {
    final photoBytes = Uint8List.fromList([1, 2, 3, 4]);
    final legacyJournals = jsonEncode([
      {
        'idJurnal': 42,
        'date': '20 Oktober 2026',
        'activity': 'Mencatat hasil pekerjaan',
        'status': 'Pending',
        'studentName': 'Siswa Uji',
        'className': 'RPL',
        'imageBytes': base64Encode(photoBytes),
        'comment': '',
      },
    ]);
    SharedPreferences.setMockInitialValues({
      'jurnal_siswa': legacyJournals,
      'nama_profil_siswa': 'Nama Lama',
      'akun_lokal': '[{"passwordHash":"legacy-secret-hash"}]',
    });
    final preferences = await SharedPreferences.getInstance();

    await LegacyDataMigration.run(database: database, preferences: preferences);

    final db = await database.database;
    final journals = await db.query('local_journals');
    final snapshots = await db.query('legacy_imports');
    final outbox = await db.query('sync_outbox');

    expect(journals, hasLength(1));
    expect(journals.single['server_id'], 42);
    expect(journals.single['owner_user_id'], isNull);
    expect(journals.single['sync_state'], 'needs_review');
    expect(journals.single['image_bytes_base64'], base64Encode(photoBytes));
    expect(snapshots, hasLength(2));
    expect(outbox, isEmpty);
    expect(preferences.getString('jurnal_siswa'), legacyJournals);
    expect(preferences.getString('nama_profil_siswa'), 'Nama Lama');
    expect(
      preferences.getString('akun_lokal'),
      '[{"passwordHash":"legacy-secret-hash"}]',
    );
  });

  test(
    'migrasi aman dijalankan ulang dan tidak membuat jurnal ganda',
    () async {
      SharedPreferences.setMockInitialValues({
        'jurnal_siswa': jsonEncode([
          {
            'date': '20 Oktober 2026',
            'activity': 'Kegiatan',
            'status': 'Pending',
          },
        ]),
      });
      final preferences = await SharedPreferences.getInstance();

      await LegacyDataMigration.run(
        database: database,
        preferences: preferences,
      );
      await LegacyDataMigration.run(
        database: database,
        preferences: preferences,
      );

      final db = await database.database;
      expect(await db.query('local_journals'), hasLength(1));
      expect(await db.query('legacy_imports'), hasLength(1));
    },
  );

  test(
    'JSON lama yang rusak tetap diarsipkan dan tidak menghentikan migrasi',
    () async {
      const invalidJson = '{invalid';
      SharedPreferences.setMockInitialValues({'jurnal_siswa': invalidJson});
      final preferences = await SharedPreferences.getInstance();

      await LegacyDataMigration.run(
        database: database,
        preferences: preferences,
      );

      final db = await database.database;
      final snapshot = await db.query('legacy_imports');
      expect(snapshot.single['raw_value'], invalidJson);
      expect(snapshot.single['import_status'], 'invalid_json');
      expect(preferences.getString('jurnal_siswa'), invalidJson);
    },
  );

  test(
    'upgrade SQLite menambah tabel akun tanpa menghapus data versi lama',
    () async {
      final databasePath = path.join(temporaryDirectory.path, 'test.db');
      final oldDatabase = await databaseFactoryFfi.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute(
              'CREATE TABLE local_journals (local_id TEXT PRIMARY KEY)',
            );
            await db.insert('local_journals', {'local_id': 'old-journal'});
          },
        ),
      );
      await oldDatabase.close();

      final upgradedDatabase = await database.database;
      expect(await upgradedDatabase.query('local_journals'), hasLength(1));
      expect(await upgradedDatabase.query('offline_accounts'), isEmpty);
    },
  );
}
