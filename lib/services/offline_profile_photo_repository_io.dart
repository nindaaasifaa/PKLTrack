import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/user_model.dart';
import 'local_persistence_sqlite.dart';
import 'profile_photo_storage.dart';

class CachedProfilePhotoPaths {
  const CachedProfilePhotoPaths({
    required this.localPath,
    required this.serverPath,
  });

  final String? localPath;
  final String? serverPath;
}

class OfflineProfilePhotoRepository {
  OfflineProfilePhotoRepository({LocalDatabase? database})
    : _database = database ?? LocalDatabase.instance;

  static final OfflineProfilePhotoRepository instance =
      OfflineProfilePhotoRepository();

  final LocalDatabase _database;

  Future<CachedProfilePhotoPaths> cachedPaths({
    required int userId,
    String? serverFallback,
  }) async {
    final db = await _database.database;
    final accounts = await db.query(
      'offline_accounts',
      columns: ['foto_profil'],
      where: 'id_user = ?',
      whereArgs: [userId],
      limit: 1,
    );
    final accountPath = accounts.isEmpty
        ? null
        : accounts.single['foto_profil'] as String?;
    final serverPath = await _metadata(db, 'profile_photo_server_path:$userId');
    return CachedProfilePhotoPaths(
      localPath: ProfilePhotoStorage.isLocalPath(accountPath)
          ? accountPath
          : null,
      serverPath:
          serverPath ??
          (ProfilePhotoStorage.isLocalPath(accountPath)
              ? serverFallback
              : accountPath ?? serverFallback),
    );
  }

  Future<void> enqueue({
    required UserModel user,
    required int userId,
    required String operationId,
    required String localPath,
    required String photoName,
  }) async {
    if (user.idUser != userId ||
        user.username.isEmpty ||
        user.name.isEmpty ||
        !const {'admin', 'guru', 'siswa'}.contains(user.role)) {
      throw const FormatException('Data akun untuk antrean foto tidak valid.');
    }

    final db = await _database.database;
    await db.transaction((transaction) async {
      final accounts = await transaction.query(
        'offline_accounts',
        columns: ['foto_profil'],
        where: 'id_user = ?',
        whereArgs: [userId],
        limit: 1,
      );
      var currentPath = accounts.isEmpty
          ? user.profilePhotoPath
          : accounts.single['foto_profil'] as String?;
      if (accounts.isEmpty) {
        await transaction.insert('offline_accounts', {
          'id_user': userId,
          'username': user.username,
          'name': user.name,
          'email': user.email,
          'role': user.role,
          'kelas_id': user.classId,
          'class_name': user.className,
          'foto_profil': currentPath,
          'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
          'last_local_login_at': null,
          'token_expires_at': null,
        });
      }

      if (!ProfilePhotoStorage.isLocalPath(currentPath) &&
          currentPath != null &&
          currentPath.isNotEmpty) {
        await _setMetadata(
          transaction,
          'profile_photo_server_path:$userId',
          currentPath,
        );
      }

      await transaction.update(
        'offline_accounts',
        {'foto_profil': localPath},
        where: 'id_user = ?',
        whereArgs: [userId],
      );
      await transaction.insert('sync_outbox', {
        'operation_id': operationId,
        'account_user_id': userId,
        'entity_type': 'profile_photo',
        'entity_local_id': userId.toString(),
        'operation_type': 'update',
        'payload_json': jsonEncode({
          'photo_path': localPath,
          'photo_name': photoName,
        }),
        'status': 'pending',
        'attempt_count': 0,
        'next_attempt_at': null,
        'last_error': null,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
  }

  Future<List<int>> usersWithPendingPhotos() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT account_user_id FROM sync_outbox '
      'WHERE entity_type = ? AND status IN (?, ?)',
      ['profile_photo', 'pending', 'sending'],
    );
    return rows
        .map((row) => row['account_user_id'])
        .whereType<int>()
        .toList(growable: false);
  }

  Future<List<Map<String, Object?>>> pendingPhotos(int userId) async {
    final db = await _database.database;
    return db.query(
      'sync_outbox',
      where: 'entity_type = ? AND account_user_id = ? AND status IN (?, ?)',
      whereArgs: ['profile_photo', userId, 'pending', 'sending'],
      orderBy: 'created_at ASC',
    );
  }

  Future<void> markSending(String operationId) async {
    final db = await _database.database;
    final count = await db.rawUpdate(
      'UPDATE sync_outbox '
      'SET status = ?, attempt_count = attempt_count + 1 '
      'WHERE operation_id = ? AND entity_type = ?',
      ['sending', operationId, 'profile_photo'],
    );
    if (count != 1) {
      throw StateError('Antrean foto profil tidak ditemukan.');
    }
  }

  Future<void> markPending(String operationId, String error) async {
    final db = await _database.database;
    final count = await db.update(
      'sync_outbox',
      {'status': 'pending', 'last_error': error},
      where: 'operation_id = ? AND entity_type = ?',
      whereArgs: [operationId, 'profile_photo'],
    );
    if (count != 1) {
      throw StateError('Antrean foto profil tidak ditemukan.');
    }
  }

  Future<void> markFailed(String operationId, String error) async {
    final db = await _database.database;
    final count = await db.update(
      'sync_outbox',
      {'status': 'failed', 'last_error': error},
      where: 'operation_id = ? AND entity_type = ?',
      whereArgs: [operationId, 'profile_photo'],
    );
    if (count != 1) {
      throw StateError('Antrean foto profil tidak ditemukan.');
    }
  }

  Future<String?> status(String operationId) async {
    final db = await _database.database;
    final rows = await db.query(
      'sync_outbox',
      columns: ['status'],
      where: 'operation_id = ? AND entity_type = ?',
      whereArgs: [operationId, 'profile_photo'],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['status'] as String?;
  }

  Future<void> markSynced({
    required String operationId,
    required int userId,
    required String serverPath,
  }) async {
    final db = await _database.database;
    await db.transaction((transaction) async {
      final count = await transaction.update(
        'sync_outbox',
        {'status': 'synced', 'last_error': null},
        where: 'operation_id = ? AND entity_type = ?',
        whereArgs: [operationId, 'profile_photo'],
      );
      if (count != 1) {
        throw StateError('Antrean foto profil tidak ditemukan.');
      }
      await _setMetadata(
        transaction,
        'profile_photo_server_path:$userId',
        serverPath,
      );
    });
  }

  static Future<String?> _metadata(
    DatabaseExecutor database,
    String key,
  ) async {
    final rows = await database.query(
      'sync_metadata',
      columns: ['metadata_value'],
      where: 'metadata_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['metadata_value'] as String?;
  }

  static Future<void> _setMetadata(
    DatabaseExecutor database,
    String key,
    String value,
  ) async {
    await database.insert('sync_metadata', {
      'metadata_key': key,
      'metadata_value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
