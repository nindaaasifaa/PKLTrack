import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'api_exceptions.dart';

class ProfilePhotoApiService {
  const ProfilePhotoApiService._();

  static const Duration _timeout = Duration(seconds: 25);
  static final RegExp _serverPathPattern = RegExp(
    r'^uploads/profil/[A-Za-z0-9._-]+$',
  );

  static Future<String> upload({
    required String token,
    required String operationId,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    final endpoint = ApiConfig.endpoint('api/update_foto_profil.php');
    final request = http.MultipartRequest('POST', endpoint)
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      })
      ..fields['client_request_id'] = operationId
      ..files.add(
        http.MultipartFile.fromBytes('foto', photoBytes, filename: photoName),
      );

    _log('POST multipart/form-data $endpoint');
    try {
      final streamedResponse = await ApiConfig.client
          .send(request)
          .timeout(_timeout);
      final response = await http.Response.fromStream(streamedResponse)
          .timeout(_timeout);
      final decoded = _decodeResponse(response, endpoint);
      final data = decoded['data'];
      final photoPath = data is Map<String, dynamic>
          ? data['foto_profil']?.toString()
          : null;
      if (photoPath == null || !_serverPathPattern.hasMatch(photoPath)) {
        throw const FormatException(
          'Respons upload foto profil tidak berisi path yang valid.',
        );
      }
      return photoPath;
    } on TimeoutException {
      _log('POST $endpoint gagal: timeout');
      throw const ApiUnavailableException(
        'Server tidak merespons saat menyimpan foto profil.',
      );
    } on http.ClientException catch (error) {
      _log('POST $endpoint gagal: ${error.message}');
      throw const ApiUnavailableException(
        'Tidak dapat mengunggah foto profil. Periksa koneksi server.',
      );
    }
  }

  static Map<String, dynamic> _decodeResponse(
    http.Response response,
    Uri endpoint,
  ) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      _log('POST $endpoint -> HTTP ${response.statusCode}; respons bukan JSON');
      throw const FormatException('Respons server foto profil tidak valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException(
        'Format respons server foto profil tidak valid.',
      );
    }

    final message = decoded['pesan']?.toString().trim();
    _log(
      'POST $endpoint -> HTTP ${response.statusCode}; '
      'pesan=${message == null || message.isEmpty ? '(kosong)' : message}',
    );
    if (response.statusCode >= 500) {
      throw ApiUnavailableException(
        message == null || message.isEmpty
            ? 'Server gagal menyimpan foto profil (HTTP ${response.statusCode}).'
            : message,
      );
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        decoded['status'] != true) {
      throw ApiResponseException(
        response.statusCode,
        message == null || message.isEmpty
            ? 'Upload foto profil gagal (HTTP ${response.statusCode}).'
            : message,
      );
    }
    return decoded;
  }

  static void _log(String message) {
    if (kDebugMode) debugPrint('[PKLTrack foto profil] $message');
  }
}
