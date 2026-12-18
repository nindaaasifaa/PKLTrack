import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/jurnal_model.dart';
import 'jurnal_photo_storage.dart';
import 'journal_operation_id.dart';
import 'offline_journal_repository.dart';

class JurnalService {
  JurnalService._();

  static const List<String> _monthNames = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];
  static final List<JurnalModel> _jurnals = [];
  static OfflineJournalRepository _localRepository =
      OfflineJournalRepository.instance;
  static JurnalPhotoStorage _photoStorage = JurnalPhotoStorage.instance;

  static List<JurnalModel> get semuaJurnal => List.unmodifiable(_jurnals);

  @visibleForTesting
  static set localRepositoryForTesting(OfflineJournalRepository value) {
    _localRepository = value;
  }

  @visibleForTesting
  static set photoStorageForTesting(JurnalPhotoStorage value) {
    _photoStorage = value;
  }

  static void clearCache() {
    _jurnals.clear();
  }

  static Future<List<JurnalModel>> muatDariApi({required String token}) async {
    return muatSemuaLokal();
  }

  static Future<List<JurnalModel>> muatSemuaLokal() async {
    final rows = await _localRepository.semuaJurnal();
    final journals = rows.map(_journalFromLocalRow).toList(growable: false);
    _jurnals
      ..clear()
      ..addAll(journals);
    return semuaJurnal;
  }

  static Future<List<JurnalModel>> muatJurnalSiswa({
    required int userId,
    String? token,
  }) => muatJurnalSiswaLokal(userId);

  static Future<List<JurnalModel>> muatJurnalSiswaLokal(int userId) async {
    if (kIsWeb) return const [];
    final rows = await _localRepository.jurnalSiswa(userId);
    return rows.map(_journalFromLocalRow).toList(growable: false);
  }

  static Future<String?> statusSinkronisasi({
    required int userId,
    required String localId,
  }) => _localRepository.statusLokal(userId: userId, localId: localId);

  static Future<JurnalModel> simpanLokal({
    required int userId,
    required String studentName,
    required int classId,
    required String? className,
    required DateTime date,
    required String activity,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    if (kIsWeb) {
      throw UnsupportedError(
        'Jurnal offline hanya tersedia pada aplikasi Android.',
      );
    }
    if (userId < 1 || classId < 1 || activity.trim().isEmpty) {
      throw const FormatException('Data jurnal belum lengkap.');
    }

    final operationId = newJournalOperationId();
    final photoPath = await _photoStorage.simpan(
      localId: operationId,
      fileName: photoName,
      bytes: photoBytes,
    );
    try {
      await _localRepository.tambahPending(
        operationId: operationId,
        userId: userId,
        studentName: studentName,
        classId: classId,
        className: className,
        date: _formatDateForStorage(date),
        activity: activity.trim(),
        photoPath: photoPath,
        photoName: photoName,
      );
    } catch (_) {
      await _photoStorage.hapus(photoPath);
      rethrow;
    }

    final journal = JurnalModel(
      localId: operationId,
      syncState: 'local',
      date: _formatDateForDisplay(date),
      activity: activity.trim(),
      status: 'Pending',
      studentName: studentName,
      className: className,
      imagePath: photoPath,
    );
    _jurnals.insert(0, journal);
    return journal;
  }

  static Future<void> initialize() async {
    await muatSemuaLokal();
  }

  static Future<void> tambahJurnal(JurnalModel jurnal) async {
    final id = jurnal.localId ?? newJournalOperationId();
    final photoPath = jurnal.imagePath;
    if (photoPath == null &&
        (jurnal.imageBytes == null || jurnal.imageBytes!.isEmpty)) {
      throw const FormatException('Foto jurnal tidak tersedia.');
    }
    final storedPath =
        photoPath ??
        await _photoStorage.simpan(
          localId: id,
          fileName: 'journal.jpg',
          bytes: jurnal.imageBytes!,
        );
    await _localRepository.tambahTanpaPemilik(
      localId: id,
      date: _storageDate(jurnal.date),
      activity: jurnal.activity,
      status: jurnal.status,
      studentName: jurnal.studentName,
      className: jurnal.className,
      imagePath: storedPath,
      comment: jurnal.comment,
    );
    await muatSemuaLokal();
  }

  static Future<void> ubahJurnal({
    required int userId,
    required JurnalModel jurnal,
    required DateTime date,
    required String activity,
    Uint8List? photoBytes,
    String photoName = 'journal.jpg',
  }) async {
    final localId = jurnal.localId;
    if (localId == null || activity.trim().isEmpty) {
      throw const FormatException('Data jurnal tidak valid untuk diperbarui.');
    }
    final photoPath = photoBytes == null
        ? jurnal.imagePath
        : await _photoStorage.simpan(
            localId: '$localId-edit-${DateTime.now().microsecondsSinceEpoch}',
            fileName: photoName,
            bytes: photoBytes,
          );
    if (photoPath == null) {
      throw const FormatException('Foto jurnal tidak tersedia.');
    }
    try {
      await _localRepository.perbaruiJurnal(
        userId: userId,
        localId: localId,
        date: _formatDateForStorage(date),
        activity: activity.trim(),
        photoPath: photoPath,
      );
    } catch (_) {
      if (photoBytes != null) await _photoStorage.hapus(photoPath);
      rethrow;
    }
    await muatJurnalSiswaLokal(userId);
  }

  static Future<void> validasiJurnal({
    required int index,
    required String token,
    required int teacherId,
    required String status,
    required String comment,
  }) async {
    if (index < 0 || index >= _jurnals.length) {
      throw RangeError.index(index, _jurnals, 'index');
    }
    final jurnal = _jurnals[index];
    final localId = jurnal.localId;
    if (localId == null || teacherId < 1) {
      throw const FormatException('Identitas jurnal atau Guru tidak valid.');
    }
    await _localRepository.validasiJurnal(
      localId: localId,
      teacherId: teacherId,
      status: status,
      comment: comment,
    );
    await muatSemuaLokal();
  }

  static JurnalModel _journalFromLocalRow(Map<String, Object?> row) {
    final serverId = row['server_id'];
    return JurnalModel(
      idJurnal: serverId is int ? serverId : null,
      localId: row['local_id'] as String?,
      syncState: row['sync_state'] as String?,
      date: _displayDate(row['tanggal'] as String),
      activity: row['kegiatan'] as String,
      status: row['status'] as String,
      studentName: row['student_name'] as String? ?? 'Siswa PKL',
      className: row['class_name'] as String?,
      imagePath: row['image_path'] as String?,
      imageBytes: row['image_bytes_base64'] is String
          ? Uint8List.fromList(
              base64Decode(row['image_bytes_base64']! as String),
            )
          : null,
      comment: row['komentar'] as String? ?? '',
    );
  }

  static DateTime? _parseDate(String value) {
    final parsed = DateTime.tryParse(value);
    if (parsed != null) return parsed;
    final parts = value.split(' ');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = _monthNames.indexOf(parts[1]) + 1;
    final year = int.tryParse(parts[2]);
    if (day == null || month < 1 || year == null) return null;
    return DateTime(year, month, day);
  }

  static String _displayDate(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) return value;
    return _formatDateForDisplay(date);
  }

  static String _formatDateForStorage(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _storageDate(String value) {
    final date = _parseDate(value);
    if (date == null) {
      throw const FormatException('Tanggal jurnal tidak valid.');
    }
    return _formatDateForStorage(date);
  }

  static String _formatDateForDisplay(DateTime date) =>
      '${date.day} ${_monthNames[date.month - 1]} ${date.year}';
}
