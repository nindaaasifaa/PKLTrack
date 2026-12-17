import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/jurnal_model.dart';
import 'jurnal_api_service.dart';

class JurnalService {
  JurnalService._();

  static const String _jurnalsKey = 'jurnal_siswa';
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

  static List<JurnalModel> get semuaJurnal => List.unmodifiable(_jurnals);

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

  static Future<JurnalModel> simpanKeApi({
    required String token,
    required DateTime date,
    required String activity,
    required int classId,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    final journal = await JurnalApiService.createJournal(
      token: token,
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
}
