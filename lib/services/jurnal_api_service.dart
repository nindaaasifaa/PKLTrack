import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/jurnal_model.dart';
import 'api_config.dart';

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

  static Future<List<JurnalModel>> listJournals({required String token}) async {
    try {
      final response = await ApiConfig.client
          .get(
            ApiConfig.endpoint('api/jurnal.php'),
            headers: {
              'Accept': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(_timeout);
      final data = _decodeResponse(response);
      if (data is! List<dynamic>) {
        throw const FormatException(
          'Respons daftar jurnal dari server tidak valid.',
        );
      }
      return data.map(_journalFromApi).toList(growable: false);
    } on FormatException {
      rethrow;
    } on TimeoutException {
      throw const FormatException(
        'Server jurnal tidak merespons. Periksa Apache/XAMPP.',
      );
    } on http.ClientException {
      throw const FormatException(
        'Tidak dapat memuat jurnal dari server. Periksa koneksi dan CORS.',
      );
    }
  }

  static Future<JurnalModel> createJournal({
    required String token,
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

    final request =
        http.MultipartRequest('POST', ApiConfig.endpoint('api/jurnal.php'))
          ..headers.addAll({
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          })
          ..fields.addAll({
            'tanggal': _formatDateForApi(date),
            'kegiatan': activity.trim(),
            'kelas_id': classId.toString(),
          })
          ..files.add(
            http.MultipartFile.fromBytes(
              'foto',
              photoBytes,
              filename: photoName,
            ),
          );

    try {
      final streamedResponse = await ApiConfig.client
          .send(request)
          .timeout(_timeout);
      final response = await http.Response.fromStream(streamedResponse)
          .timeout(_timeout);
      final data = _decodeResponse(response);
      if (data is! Map<String, dynamic>) {
        throw const FormatException(
          'Respons penyimpanan jurnal dari server tidak valid.',
        );
      }
      return _journalFromApi(data);
    } on FormatException {
      rethrow;
    } on TimeoutException {
      throw const FormatException(
        'Server tidak merespons saat menyimpan jurnal.',
      );
    } on http.ClientException {
      throw const FormatException(
        'Tidak dapat mengirim jurnal. Periksa koneksi server dan CORS.',
      );
    }
  }

  static dynamic _decodeResponse(http.Response response) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw const FormatException(
        'Respons server jurnal bukan JSON yang valid.',
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Format respons server jurnal tidak valid.');
    }

    final success = decoded['status'] == true;
    final message = decoded['pesan']?.toString().trim();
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
