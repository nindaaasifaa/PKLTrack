import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'local_persistence_sqlite.dart';

class OfflineJournalRepository {
  OfflineJournalRepository({LocalDatabase? database})
    : _database = database ?? LocalDatabase.instance;

  static final OfflineJournalRepository instance = OfflineJournalRepository();

  final LocalDatabase _database;

  Future<void> tambahPending({
    required String operationId,
    required int userId,
    required String studentName,
    required int classId,
    required String? className,
    required String date,
    required String activity,
    required String photoPath,
    required String photoName,
  }) async {
    final db = await _database.database;
    final createdAt = DateTime.now().toUtc().toIso8601String();
    final payload = jsonEncode({
      'operationId': operationId,
      'tanggal': date,
      'kegiatan': activity,
      'kelas_id': classId,
      'photo_path': photoPath,
      'photo_name': photoName,
    });

    await db.transaction((transaction) async {
      await transaction.insert('local_journals', {
        'local_id': operationId,
        'server_id': null,
        'owner_user_id': userId,
        'tanggal': date,
        'kegiatan': activity,
        'status': 'Pending',
        'student_name': studentName,
        'class_name': className,
        'image_path': photoPath,
        'image_bytes_base64': null,
        'komentar': '',
        'source': 'device',
        'sync_state': 'pending',
        'legacy_json': null,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      await transaction.insert('sync_outbox', {
        'operation_id': operationId,
        'account_user_id': userId,
        'entity_type': 'journal',
        'entity_local_id': operationId,
        'operation_type': 'create',
        'payload_json': payload,
        'status': 'pending',
        'attempt_count': 0,
        'next_attempt_at': null,
        'last_error': null,
        'created_at': createdAt,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
  }

  Future<List<Map<String, Object?>>> jurnalSiswa(int userId) async {
    final db = await _database.database;
    return db.query(
      'local_journals',
      where: 'owner_user_id = ? AND source = ?',
      whereArgs: [userId, 'device'],
      orderBy: 'tanggal DESC, local_id DESC',
    );
  }

  Future<String?> statusLokal({
    required int userId,
    required String localId,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'local_journals',
      columns: ['sync_state'],
      where: 'owner_user_id = ? AND local_id = ?',
      whereArgs: [userId, localId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single['sync_state'] as String?;
  }

  Future<List<Map<String, Object?>>> antrean({int? userId}) async {
    final db = await _database.database;
    return db.query(
      'sync_outbox',
      where: userId == null
          ? 'entity_type = ? AND status IN (?, ?)'
          : 'entity_type = ? AND account_user_id = ? AND status IN (?, ?)',
      whereArgs: userId == null
          ? ['journal', 'pending', 'sending']
          : ['journal', userId, 'pending', 'sending'],
      orderBy: 'created_at ASC',
    );
  }

  Future<List<int>> akunDalamAntrean() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT account_user_id FROM sync_outbox '
      'WHERE entity_type = ? AND status IN (?, ?)',
      ['journal', 'pending', 'sending'],
    );
    return rows
        .map((row) => row['account_user_id'])
        .whereType<int>()
        .toList(growable: false);
  }

  Future<void> tandaiMengirim(String operationId) async {
    final db = await _database.database;
    final count = await db.rawUpdate(
      'UPDATE sync_outbox SET status = ?, attempt_count = attempt_count + 1 '
      'WHERE operation_id = ? AND entity_type = ?',
      ['sending', operationId, 'journal'],
    );
    if (count != 1) {
      throw StateError('Operasi jurnal tidak ditemukan di antrean.');
    }
  }

  Future<void> tandaiPending(String operationId, String error) async {
    final db = await _database.database;
    final count = await db.update(
      'sync_outbox',
      {'status': 'pending', 'last_error': error},
      where: 'operation_id = ? AND entity_type = ?',
      whereArgs: [operationId, 'journal'],
    );
    if (count != 1) {
      throw StateError('Operasi jurnal tidak ditemukan di antrean.');
    }
  }

  Future<void> tandaiGagal(String operationId, String error) async {
    final db = await _database.database;
    await db.transaction((transaction) async {
      final outboxCount = await transaction.update(
        'sync_outbox',
        {'status': 'failed', 'last_error': error},
        where: 'operation_id = ? AND entity_type = ?',
        whereArgs: [operationId, 'journal'],
      );
      if (outboxCount != 1) {
        throw StateError('Operasi jurnal tidak ditemukan di antrean.');
      }
      final journalCount = await transaction.update(
        'local_journals',
        {'sync_state': 'failed'},
        where: 'local_id = ?',
        whereArgs: [operationId],
      );
      if (journalCount != 1) {
        throw StateError('Jurnal lokal untuk operasi tidak ditemukan.');
      }
    });
  }

  Future<void> tandaiTersinkron({
    required String operationId,
    required int serverId,
    required String status,
  }) async {
    final db = await _database.database;
    await db.transaction((transaction) async {
      final journalCount = await transaction.update(
        'local_journals',
        {'server_id': serverId, 'status': status, 'sync_state': 'synced'},
        where: 'local_id = ?',
        whereArgs: [operationId],
      );
      if (journalCount != 1) {
        throw StateError('Jurnal lokal untuk operasi tidak ditemukan.');
      }
      final outboxCount = await transaction.update(
        'sync_outbox',
        {'status': 'synced', 'last_error': null},
        where: 'operation_id = ? AND entity_type = ?',
        whereArgs: [operationId, 'journal'],
      );
      if (outboxCount != 1) {
        throw StateError('Operasi jurnal tidak ditemukan di antrean.');
      }
    });
  }
}
