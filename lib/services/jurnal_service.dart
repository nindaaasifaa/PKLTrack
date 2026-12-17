import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/jurnal_model.dart';
import 'jurnal_api_service.dart';
import 'jurnal_photo_storage.dart';
import 'journal_operation_id.dart';
import 'offline_journal_repository.dart';

class JurnalService {
  JurnalService._();

  static const String _jurnalsKey = 'jurnal_siswa';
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
  static final List<JurnalModel> _jurnals = [
    const JurnalModel(
      date: '30 September 2026',
      activity: 'Membantu pemeriksaan perangkat komputer',
      status: 'Pending',
      studentName: 'Siswa RPL 1',
      className: 'RPL',
    ),
    const JurnalModel(
      date: '29 September 2026',
      activity: 'Merapikan dokumentasi kegiatan kantor',
      status: 'Disetujui',
      studentName: 'Siswa RPL 2',
      className: 'RPL',
    ),
    const JurnalModel(
      date: '28 September 2026',
      activity: 'Mempelajari prosedur pelayanan pelanggan',
      status: 'Ditolak',
      studentName: 'Siswa TKJ 1',
      className: 'TKJ',
    ),
  ];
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
    final journals = await JurnalApiService.listJournals(token: token);
    _jurnals
      ..clear()
      ..addAll(journals);
    return semuaJurnal;
  }

  static Future<List<JurnalModel>> muatJurnalSiswa({
    required int userId,
    String? token,
  }) async {
    final remoteJournals = token == null || token.isEmpty
        ? const <JurnalModel>[]
        : await JurnalApiService.listJournals(token: token);
    final localJournals = await muatJurnalSiswaLokal(userId);
    final localServerIds = <int>{};
    final merged = <JurnalModel>[];

    for (final localJournal in localJournals) {
      final serverId = localJournal.idJurnal;
      final remoteJournal = serverId == null
          ? null
          : _findById(remoteJournals, serverId);
      if (remoteJournal == null) {
        merged.add(localJournal);
        continue;
      }

      if (serverId != null) localServerIds.add(serverId);
      merged.add(
        JurnalModel(
          idJurnal: remoteJournal.idJurnal,
          localId: localJournal.localId,
          syncState: localJournal.syncState,
          date: remoteJournal.date,
          activity: remoteJournal.activity,
          status: remoteJournal.status,
          studentName: remoteJournal.studentName,
          className: remoteJournal.className ?? localJournal.className,
          imagePath: localJournal.imagePath ?? remoteJournal.imagePath,
          imageBytes: localJournal.imageBytes ?? remoteJournal.imageBytes,
          comment: remoteJournal.comment,
        ),
      );
    }

    for (final remoteJournal in remoteJournals) {
      final serverId = remoteJournal.idJurnal;
      if (serverId == null || !localServerIds.contains(serverId)) {
        merged.add(
          JurnalModel(
            idJurnal: remoteJournal.idJurnal,
            localId: remoteJournal.localId,
            syncState: remoteJournal.syncState ?? 'synced',
            date: remoteJournal.date,
            activity: remoteJournal.activity,
            status: remoteJournal.status,
            studentName: remoteJournal.studentName,
            className: remoteJournal.className,
            imagePath: remoteJournal.imagePath,
            imageBytes: remoteJournal.imageBytes,
            comment: remoteJournal.comment,
          ),
        );
      }
    }

    merged.sort((first, second) {
      final firstDate = _dateForSort(first.date);
      final secondDate = _dateForSort(second.date);
      return secondDate.compareTo(firstDate);
    });
    _jurnals
      ..clear()
      ..addAll(merged);
    return semuaJurnal;
  }

  static Future<List<JurnalModel>> muatJurnalSiswaLokal(int userId) async {
    if (kIsWeb) return const [];
    final rows = await _localRepository.jurnalSiswa(userId);
    final journals = rows.map(_journalFromLocalRow).toList(growable: false);
    _jurnals
      ..clear()
      ..addAll(journals);
    return semuaJurnal;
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
      syncState: 'pending',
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

  static Future<JurnalModel> simpanKeApi({
    required String token,
    required String clientRequestId,
    required DateTime date,
    required String activity,
    required int classId,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    final journal = await JurnalApiService.createJournal(
      token: token,
      clientRequestId: clientRequestId,
      date: date,
      activity: activity,
      classId: classId,
      photoBytes: photoBytes,
      photoName: photoName,
    );
    _jurnals.insert(0, journal);
    return journal;
  }

  static Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    final savedJournals = preferences.getString(_jurnalsKey);
    if (savedJournals == null) return;

    final decoded = jsonDecode(savedJournals);
    if (decoded is! List<dynamic>) {
      throw const FormatException('Format data jurnal tidak valid.');
    }

    final journals = decoded.map((value) {
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Format data jurnal tidak valid.');
      }
      return JurnalModel.fromJson(value);
    }).toList();

    _jurnals
      ..clear()
      ..addAll(journals);
  }

  static Future<void> tambahJurnal(JurnalModel jurnal) async {
    final updatedJournals = [jurnal, ..._jurnals];
    await _saveJournals(updatedJournals);
    _jurnals
      ..clear()
      ..addAll(updatedJournals);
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
    final journalId = jurnal.idJurnal;
    if (journalId == null) {
      throw StateError('ID jurnal tidak tersedia dari server.');
    }

    final normalizedStatus = status.toLowerCase();
    await JurnalApiService.saveValidation(
      token: token,
      journalId: journalId,
      teacherId: teacherId,
      status: normalizedStatus,
      comment: comment,
    );

    final updatedJournals = List<JurnalModel>.of(_jurnals);
    updatedJournals[index] = JurnalModel(
      date: jurnal.date,
      activity: jurnal.activity,
      status: normalizedStatus[0].toUpperCase() + normalizedStatus.substring(1),
      studentName: jurnal.studentName,
      className: jurnal.className,
      imagePath: jurnal.imagePath,
      imageBytes: jurnal.imageBytes,
      comment: comment,
    );
    _jurnals
      ..clear()
      ..addAll(updatedJournals);
  }

  static Future<void> _saveJournals(List<JurnalModel> journals) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _jurnalsKey,
      jsonEncode(journals.map((journal) => journal.toJson()).toList()),
    );
    if (!saved) throw StateError('Data jurnal gagal disimpan.');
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
      comment: row['komentar'] as String? ?? '',
    );
  }

  static JurnalModel? _findById(List<JurnalModel> journals, int id) {
    for (final journal in journals) {
      if (journal.idJurnal == id) return journal;
    }
    return null;
  }

  static DateTime _dateForSort(String value) =>
      _parseDate(value) ?? DateTime.fromMillisecondsSinceEpoch(0);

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

  static String _formatDateForDisplay(DateTime date) =>
      '${date.day} ${_monthNames[date.month - 1]} ${date.year}';
}
