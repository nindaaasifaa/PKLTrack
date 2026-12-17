import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/jurnal_model.dart';
import 'api_config.dart';
import 'api_exceptions.dart';
import 'journal_operation_id.dart';

class JurnalClassOption {
  const JurnalClassOption({required this.id, required this.name});

  final int id;
  final String name;

  factory JurnalClassOption.fromJson(Map<String, dynamic> json) {
    final id = json['id_kelas'];
    final parsedId = id is int ? id : int.tryParse(id?.toString() ?? '');
    final name = json['nama']?.toString().trim() ?? '';
    if (parsedId == null || parsedId < 1 || name.isEmpty) {
      throw const FormatException('Data kelas dari server tidak valid.');
    }
    return JurnalClassOption(id: parsedId, name: name);
  }
}

class JurnalApiService {
  JurnalApiService._();

  static const Duration _timeout = Duration(seconds: 20);
  static const int maxPhotoBytes = 5 * 1024 * 1024;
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

  static Future<List<JurnalClassOption>> listClasses({
    required String token,
  }) async {
    final endpoint = ApiConfig.endpoint('api/kelas.php');
    _logRequest('GET', endpoint);
    try {
      final response = await ApiConfig.client
          .get(
            endpoint,
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(_timeout);
      final data = _decodeResponse(response, endpoint: endpoint, method: 'GET');
      if (data is! List<dynamic>) {
        throw const FormatException(
          'Respons daftar kelas dari server tidak valid.',
        );
      }
      return data
          .map((item) {
            if (item is! Map<String, dynamic>) {
              throw const FormatException(
                'Data kelas pada respons server tidak valid.',
              );
            }
            return JurnalClassOption.fromJson(item);
          })
          .toList(growable: false);
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _logTransportFailure('GET', endpoint, 'request timed out');
      throw const ApiUnavailableException(
        'Server kelas tidak merespons. Periksa Apache/XAMPP.',
      );
    } on http.ClientException catch (error) {
      _logTransportFailure('GET', endpoint, error.message);
      throw const ApiUnavailableException(
        'Tidak dapat memuat kelas dari server. Periksa koneksi dan CORS.',
      );
    }
  }

  static Future<List<JurnalModel>> listJournals({required String token}) async {
    final endpoint = ApiConfig.endpoint('api/jurnal.php');
    _logRequest('GET', endpoint);
    try {
      final response = await ApiConfig.client
          .get(
            endpoint,
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(_timeout);
      final data = _decodeResponse(response, endpoint: endpoint, method: 'GET');
      if (data is! List<dynamic>) {
        throw const FormatException(
          'Respons daftar jurnal dari server tidak valid.',
        );
      }
      return data.map(_journalFromApi).toList(growable: false);
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _logTransportFailure('GET', endpoint, 'request timed out');
      throw const ApiUnavailableException(
        'Server jurnal tidak merespons. Periksa Apache/XAMPP.',
      );
    } on http.ClientException catch (error) {
      _logTransportFailure('GET', endpoint, error.message);
      throw const ApiUnavailableException(
        'Tidak dapat memuat jurnal dari server. Periksa koneksi dan CORS.',
      );
    }
  }

  static Future<void> saveValidation({
    required String token,
    required int journalId,
    required int teacherId,
    required String status,
    required String comment,
  }) async {
    if (journalId < 1 || teacherId < 1) {
      throw const FormatException('Identitas jurnal atau Guru tidak valid.');
    }
    if (!const {'disetujui', 'ditolak'}.contains(status)) {
      throw const FormatException('Status validasi tidak valid.');
    }

    final endpoint = ApiConfig.endpoint('api/validasi.php');
    _logRequest('POST', endpoint);
    try {
      final response = await ApiConfig.client
          .post(
            endpoint,
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'id_jurnal': journalId,
              'id_guru': teacherId,
              'status': status,
              'komentar': comment,
            }),
          )
          .timeout(_timeout);
      final data = _decodeResponse(
        response,
        endpoint: endpoint,
        method: 'POST',
      );
      if (data is! Map<String, dynamic> ||
          _parseInt(data['id_jurnal']) != journalId ||
          _parseInt(data['id_guru']) != teacherId ||
          data['status'] != status ||
          data['komentar'] != comment) {
        throw const FormatException(
          'Respons penyimpanan validasi dari server tidak sesuai.',
        );
      }
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _logTransportFailure('POST', endpoint, 'request timed out');
      throw const FormatException(
        'Server tidak merespons saat menyimpan validasi.',
      );
    } on http.ClientException catch (error) {
      _logTransportFailure('POST', endpoint, error.message);
      throw const FormatException(
        'Tidak dapat mengirim validasi. Periksa koneksi server dan CORS.',
      );
    }
  }

  static Future<JurnalModel> createJournal({
    required String token,
    required String clientRequestId,
    required DateTime date,
    required String activity,
    required int classId,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    if (photoBytes.isEmpty || photoBytes.length > maxPhotoBytes) {
      throw const FormatException('Foto harus berukuran maksimal 5 MB.');
    }
    if (activity.trim().isEmpty) {
      throw const FormatException('Kegiatan PKL wajib diisi.');
    }
    if (!isJournalOperationId(clientRequestId)) {
      throw const FormatException('ID operasi jurnal tidak valid.');
    }

    final endpoint = ApiConfig.endpoint('api/jurnal.php');
    final request = http.MultipartRequest('POST', endpoint)
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      })
      ..fields.addAll({
        'tanggal': _formatDateForApi(date),
        'kegiatan': activity.trim(),
        'kelas_id': classId.toString(),
        'client_request_id': clientRequestId,
      })
      ..files.add(
        http.MultipartFile.fromBytes('foto', photoBytes, filename: photoName),
      );

    _logRequest('POST multipart/form-data', endpoint);
    try {
      final streamedResponse = await ApiConfig.client
          .send(request)
          .timeout(_timeout);
      final response = await http.Response.fromStream(streamedResponse)
          .timeout(_timeout);
      if (response.statusCode >= 400 && response.statusCode < 500) {
        throw ApiResponseException(
          response.statusCode,
          _responseMessage(response.body) ??
              'Permintaan jurnal ditolak (${response.statusCode}).',
        );
      }
      if (response.statusCode >= 500) {
        throw const ApiUnavailableException(
          'Server jurnal sementara tidak tersedia.',
        );
      }
      final data = _decodeResponse(
        response,
        endpoint: endpoint,
        method: 'POST',
      );
      if (data is! Map<String, dynamic>) {
        throw const FormatException(
          'Respons penyimpanan jurnal dari server tidak valid.',
        );
      }
      return _journalFromApi(data);
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _logTransportFailure('POST', endpoint, 'request timed out');
      throw const ApiUnavailableException(
        'Server tidak merespons saat menyimpan jurnal.',
      );
    } on http.ClientException catch (error) {
      _logTransportFailure('POST', endpoint, error.message);
      throw const ApiUnavailableException(
        'Tidak dapat mengirim jurnal. Periksa koneksi server dan CORS.',
      );
    }
  }

  static dynamic _decodeResponse(
    http.Response response, {
    required Uri endpoint,
    required String method,
  }) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      _logResponse(method, endpoint, response.statusCode, 'invalid JSON');
      throw const FormatException(
        'Respons server jurnal bukan JSON yang valid.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      _logResponse(method, endpoint, response.statusCode, 'invalid JSON shape');
      throw const FormatException('Format respons server jurnal tidak valid.');
    }

    final success = decoded['status'] == true;
    final message = decoded['pesan']?.toString().trim();
    _logResponse(
      method,
      endpoint,
      response.statusCode,
      message == null || message.isEmpty ? '(no message)' : message,
    );
    if (response.statusCode == 401) {
      throw const FormatException(
        'Sesi login sudah tidak berlaku. Logout lalu login kembali.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300 || !success) {
      throw FormatException(
        message == null || message.isEmpty
            ? 'Permintaan jurnal gagal (${response.statusCode}).'
            : message,
      );
    }
    if (!decoded.containsKey('data')) {
      throw const FormatException('Respons server tidak berisi data jurnal.');
    }
    return decoded['data'];
  }

  static void _logRequest(String method, Uri endpoint) {
    if (kDebugMode) {
      debugPrint('[PKLTrack API] $method $endpoint');
    }
  }

  static void _logResponse(
    String method,
    Uri endpoint,
    int statusCode,
    String message,
  ) {
    if (kDebugMode) {
      debugPrint(
        '[PKLTrack API] $method $endpoint -> HTTP $statusCode; '
        'message=$message',
      );
    }
  }

  static void _logTransportFailure(String method, Uri endpoint, String reason) {
    if (kDebugMode) {
      debugPrint(
        '[PKLTrack API] $method $endpoint -> transport failure: $reason',
      );
    }
  }

  static JurnalModel _journalFromApi(dynamic value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException(
        'Data jurnal pada respons server tidak valid.',
      );
    }
    final photo = value['foto']?.toString();
    final photoPath = photo == null || photo.isEmpty
        ? null
        : ApiConfig.endpoint('uploads/jurnal/${Uri.encodeComponent(photo)}')
              .toString();

    return JurnalModel(
      idJurnal: _parseInt(value['id_jurnal']),
      date: _formatDateForDisplay(value['tanggal']?.toString() ?? ''),
      activity: value['kegiatan']?.toString() ?? '',
      status: _displayStatus(value['status']?.toString() ?? ''),
      studentName: value['studentName']?.toString() ?? 'Siswa PKL',
      className: value['className']?.toString(),
      imagePath: photoPath,
      comment: value['komentar']?.toString() ?? '',
    );
  }

  static int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static String? _responseMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final message = decoded['pesan']?.toString().trim();
        return message == null || message.isEmpty ? null : message;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static String _displayStatus(String status) {
    if (status.isEmpty) return 'Pending';
    return '${status[0].toUpperCase()}${status.substring(1).toLowerCase()}';
  }

  static String _formatDateForApi(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _formatDateForDisplay(String value) {
    final date = DateTime.tryParse(value);
    if (date == null) {
      throw const FormatException('Tanggal jurnal dari server tidak valid.');
    }
    return '${date.day} ${_monthNames[date.month - 1]} ${date.year}';
  }
}
