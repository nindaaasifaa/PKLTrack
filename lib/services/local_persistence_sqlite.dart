import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class LocalDatabase {
  LocalDatabase._({this._factory, this._databasePath});

  @visibleForTesting
  LocalDatabase.forTesting({
    required DatabaseFactory factory,
    required String databasePath,
  }) : this._(factory: factory, databasePath: databasePath);

  static final LocalDatabase instance = LocalDatabase._();

  static const String databaseName = 'pkltrack_local.db';
  static const int schemaVersion = 3;

  final DatabaseFactory? _factory;
  final String? _databasePath;
  Future<Database>? _opening;

  Future<Database> get database async {
    final opening = _opening ??= _open();
    try {
      return await opening;
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final databasePath =
        _databasePath ?? path.join(await getDatabasesPath(), databaseName);
    return (_factory ?? databaseFactory).openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _createSchema,
        onUpgrade: _upgradeSchema,
      ),
    );
  }

  Future<void> _createSchema(Database database, int version) async {
    await database.execute('''
      CREATE TABLE local_journals (
        local_id TEXT PRIMARY KEY NOT NULL,
        server_id INTEGER UNIQUE,
        owner_user_id INTEGER,
        validation_teacher_id INTEGER,
        tanggal TEXT NOT NULL,
        kegiatan TEXT NOT NULL,
        status TEXT NOT NULL,
        student_name TEXT NOT NULL DEFAULT 'Siswa PKL',
        class_name TEXT,
        image_path TEXT,
        image_bytes_base64 TEXT,
        komentar TEXT NOT NULL DEFAULT '',
        validated_at TEXT,
        source TEXT NOT NULL,
        sync_state TEXT NOT NULL,
        legacy_json TEXT
      )
    ''');
    await database.execute('''
      CREATE INDEX idx_local_journals_owner_date
      ON local_journals (owner_user_id, tanggal)
    ''');
    await database.execute('''
      CREATE INDEX idx_local_journals_status_date
      ON local_journals (status, tanggal)
    ''');
    await database.execute('''
      CREATE TABLE legacy_imports (
        source_key TEXT PRIMARY KEY NOT NULL,
        raw_value TEXT NOT NULL,
        import_status TEXT NOT NULL,
        imported_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE sync_outbox (
        operation_id TEXT PRIMARY KEY NOT NULL,
        account_user_id INTEGER,
        entity_type TEXT NOT NULL,
        entity_local_id TEXT NOT NULL,
        operation_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        attempt_count INTEGER NOT NULL DEFAULT 0,
        next_attempt_at TEXT,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE INDEX idx_sync_outbox_status_created
      ON sync_outbox (status, created_at)
    ''');
    await database.execute('''
      CREATE TABLE sync_metadata (
        metadata_key TEXT PRIMARY KEY NOT NULL,
        metadata_value TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE app_migrations (
        migration_key TEXT PRIMARY KEY NOT NULL,
        completed_at TEXT NOT NULL
      )
    ''');
    await _createOfflineAccounts(database);
  }

  Future<void> _upgradeSchema(
    Database database,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 1) {
      await _createSchema(database, newVersion);
      return;
    }
    if (oldVersion < 2) {
      await _createOfflineAccounts(database);
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(
        database,
        'local_journals',
        'validation_teacher_id',
        'INTEGER',
      );
      await _addColumnIfMissing(
        database,
        'local_journals',
        'validated_at',
        'TEXT',
      );
      await _addColumnIfMissing(
        database,
        'offline_accounts',
        'password_salt',
        'TEXT',
      );
      await _addColumnIfMissing(
        database,
        'offline_accounts',
        'password_hash',
        'TEXT',
      );
      final journalColumns = await database.rawQuery(
        'PRAGMA table_info(local_journals)',
      );
      final journalColumnNames = journalColumns
          .map((column) => column['name'])
          .toSet();
      if (journalColumnNames.containsAll({'status', 'tanggal'})) {
        await database.execute('''
          CREATE INDEX IF NOT EXISTS idx_local_journals_status_date
          ON local_journals (status, tanggal)
        ''');
      }
      await database.execute('''
        CREATE INDEX IF NOT EXISTS idx_offline_accounts_role_class
        ON offline_accounts (role, kelas_id)
      ''');
      await database.execute('''
        CREATE TABLE IF NOT EXISTS local_classes (
          id_kelas INTEGER PRIMARY KEY AUTOINCREMENT,
          nama TEXT NOT NULL COLLATE NOCASE UNIQUE
        )
      ''');
    }
  }

  Future<void> _addColumnIfMissing(
    Database database,
    String table,
    String column,
    String definition,
  ) async {
    final columns = await database.rawQuery('PRAGMA table_info($table)');
    if (columns.any((entry) => entry['name'] == column)) return;
    await database.execute('ALTER TABLE $table ADD COLUMN $column $definition');
  }

  Future<void> _createOfflineAccounts(Database database) async {
    await database.execute('''
      CREATE TABLE offline_accounts (
        id_user INTEGER PRIMARY KEY NOT NULL,
        username TEXT NOT NULL COLLATE NOCASE UNIQUE,
        name TEXT NOT NULL,
        email TEXT,
        role TEXT NOT NULL CHECK (role IN ('admin', 'guru', 'siswa')),
        kelas_id INTEGER,
        class_name TEXT,
        foto_profil TEXT,
        password_salt TEXT,
        password_hash TEXT,
        last_online_login_at TEXT NOT NULL,
        last_local_login_at TEXT,
        token_expires_at TEXT
      )
    ''');
    await database.execute('''
      CREATE TABLE local_classes (
        id_kelas INTEGER PRIMARY KEY AUTOINCREMENT,
        nama TEXT NOT NULL COLLATE NOCASE UNIQUE
      )
    ''');
    await database.execute('''
      CREATE INDEX idx_offline_accounts_role_class
      ON offline_accounts (role, kelas_id)
    ''');
  }

  @visibleForTesting
  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) {
      await (await opening).close();
    }
  }
}

class LegacyDataMigration {
  LegacyDataMigration._();

  static const String _migrationKey = 'legacy_shared_preferences_v1';
  static const String _journalsKey = 'jurnal_siswa';

  static const List<String> _legacyKeys = [
    _journalsKey,
    'admin_managed_users',
    'nama_profil_siswa',
    'username_profil_siswa',
    'nama_profil_guru',
    'nama_profil_admin',
    'username_profil_guru',
    'username_profil_admin',
  ];

  static Future<void> run({
    required LocalDatabase database,
    required SharedPreferences preferences,
  }) async {
    final db = await database.database;
    await db.transaction((transaction) async {
      final completed = await transaction.query(
        'app_migrations',
        columns: ['migration_key'],
        where: 'migration_key = ?',
        whereArgs: [_migrationKey],
        limit: 1,
      );
      if (completed.isNotEmpty) return;

      for (final key in _legacyKeys) {
        final value = preferences.get(key);
        if (value == null) continue;

        final rawValue = value is String ? value : jsonEncode(value);
        await transaction.insert('legacy_imports', {
          'source_key': key,
          'raw_value': rawValue,
          'import_status': 'captured',
          'imported_at': DateTime.now().toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.ignore);

        if (key == _journalsKey) {
          final status = await _importLegacyJournals(transaction, rawValue);
          await transaction.update(
            'legacy_imports',
            {'import_status': status},
            where: 'source_key = ?',
            whereArgs: [key],
          );
        }
      }

      await transaction.insert('app_migrations', {
        'migration_key': _migrationKey,
        'completed_at': DateTime.now().toUtc().toIso8601String(),
      });
    });
  }

  static Future<String> _importLegacyJournals(
    Transaction transaction,
    String rawValue,
  ) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawValue);
    } on FormatException {
      debugPrint(
        '[PKLTrack migration] jurnal_siswa tidak valid; '
        'data asli tetap dipertahankan.',
      );
      return 'invalid_json';
    }

    if (decoded is! List<dynamic>) {
      debugPrint(
        '[PKLTrack migration] jurnal_siswa bukan daftar; '
        'data asli tetap dipertahankan.',
      );
      return 'invalid_shape';
    }

    var skipped = 0;
    for (var index = 0; index < decoded.length; index++) {
      final value = decoded[index];
      if (value is! Map<String, dynamic> ||
          value['date'] is! String ||
          value['activity'] is! String ||
          value['status'] is! String) {
        skipped++;
        continue;
      }

      await transaction.insert('local_journals', {
        'local_id': 'legacy:jurnal_siswa:$index',
        'server_id': _parseId(value['idJurnal']),
        'owner_user_id': null,
        'tanggal': value['date'],
        'kegiatan': value['activity'],
        'status': value['status'],
        'student_name': value['studentName'] is String
            ? value['studentName']
            : 'Siswa PKL',
        'class_name': value['className'] is String ? value['className'] : null,
        'image_path': value['imagePath'] is String ? value['imagePath'] : null,
        'image_bytes_base64': value['imageBytes'] is String
            ? value['imageBytes']
            : null,
        'komentar': value['comment'] is String ? value['comment'] : '',
        'source': 'legacy_import',
        'sync_state': 'needs_review',
        'legacy_json': jsonEncode(value),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      final imported = await transaction.query(
        'local_journals',
        columns: ['local_id'],
        where: 'local_id = ?',
        whereArgs: ['legacy:jurnal_siswa:$index'],
        limit: 1,
      );
      if (imported.isEmpty) skipped++;
    }

    if (skipped > 0) {
      debugPrint(
        '[PKLTrack migration] $skipped data jurnal lama perlu ditinjau; '
        'salinan asal tetap dipertahankan.',
      );
      return 'partial_import';
    }
    return 'imported';
  }

  static int? _parseId(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}

Future<void> initializeLocalPersistence() async {
  final database = LocalDatabase.instance;
  await database.database;
  await LegacyDataMigration.run(
    database: database,
    preferences: await SharedPreferences.getInstance(),
  );
}
