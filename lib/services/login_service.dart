import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/user_model.dart';

class LoginService {
  static const String baseUrl = 'http://localhost/pkltrack_api';
  static const Duration timeout = Duration(seconds: 15);

  static Future<UserModel> login({
    required String username,
    required String password,
  }) async {
    final url = Uri.parse('$baseUrl/login.php');

    try {
      final response = await http
          .post(
            url,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: {'username': username, 'password': password},
          )
          .timeout(timeout);

      dynamic decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        throw FormatException(
          'Respons server tidak valid. Periksa konfigurasi login.php.',
        );
      }

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Respons server tidak valid.');
      }

      final success =
          decoded['status'] == true ||
          decoded['status'] == 1 ||
          decoded['status'] == '1' ||
          decoded['status'] == 'true';
      final message = decoded['pesan']?.toString().trim();

      if (response.statusCode == 200 && success) {
        final data = decoded['data'];
        if (data is! Map<String, dynamic>) {
          throw const FormatException(
            'Respons login tidak memiliki data pengguna yang valid.',
          );
        }
        return UserModel.fromJson(data);
      }

      if (response.statusCode != 200) {
        throw FormatException(
          message == null || message.isEmpty
              ? 'Server login gagal merespons (${response.statusCode}).'
              : message,
        );
      }

      throw FormatException(
        message == null || message.isEmpty
            ? 'Username atau password salah.'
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
        'Tidak dapat terhubung ke server. Periksa XAMPP dan koneksi.',
      );
    } catch (_) {
      throw const FormatException(
        'Tidak dapat terhubung ke server. Periksa XAMPP.',
      );
    }
  }
}
