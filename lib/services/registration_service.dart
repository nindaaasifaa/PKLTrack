import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_config.dart';

class RegistrationService {
  static const Duration _timeout = Duration(seconds: 15);

  static Future<void> register({
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
  }) async {
    try {
      final response = await ApiConfig.client
          .post(
            ApiConfig.endpoint('api/register.php'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {
              'nama': name.trim(),
              'username': username.trim(),
              'email': email.trim(),
              'password': password,
              'role': role,
            },
          )
          .timeout(_timeout);
      final body = _decodeResponse(response.body);
      final message = body['pesan']?.toString().trim();

      if (response.statusCode == 201 && body['status'] == true) return;

      throw FormatException(
        message == null || message.isEmpty
            ? 'Pendaftaran gagal (HTTP ${response.statusCode}).'
            : message,
      );
    } on FormatException {
      rethrow;
    } on TimeoutException {
      throw const FormatException(
        'Server tidak merespons. Periksa Apache/XAMPP.',
      );
    } on http.ClientException {
      throw const FormatException(
        'Tidak dapat terhubung ke API. Periksa Apache/XAMPP dan izin CORS.',
      );
    } catch (_) {
      throw const FormatException(
        'Pendaftaran gagal karena koneksi server bermasalah.',
      );
    }
  }

  static Map<String, dynamic> _decodeResponse(String responseBody) {
    dynamic decoded;
    try {
      decoded = jsonDecode(responseBody);
    } on FormatException {
      throw const FormatException('Respons server tidak valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Respons server tidak valid.');
    }
    return decoded;
  }
}
