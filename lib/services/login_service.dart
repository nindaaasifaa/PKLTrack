import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/user_model.dart';

class LoginService {
  static const Duration timeout = Duration(seconds: 15);

  static Uri get _endpoint {
    final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : 'localhost';
    return Uri.parse('http://$host/pkltrack_api/api/login.php');
  }

  static Future<UserModel> login({
    required String username,
    required String password,
  }) async {
    try {
      final response = await http
          .post(
            _endpoint,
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
        final user = UserModel.fromJson(data);
        if (user.idUser == null ||
            user.name.isEmpty ||
            user.username.isEmpty ||
            !const {'admin', 'guru', 'siswa'}.contains(user.role)) {
          throw const FormatException(
            'Data pengguna pada respons server tidak lengkap atau tidak valid.',
          );
        }
        return user;
      }

      if (response.statusCode == 401) {
        throw FormatException(
          message == null || message.isEmpty
              ? 'Username atau password salah.'
              : message,
        );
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
        'Tidak dapat terhubung ke API. Periksa Apache/XAMPP dan izin CORS.',
      );
    } catch (_) {
      throw const FormatException(
        'Tidak dapat terhubung ke server. Periksa XAMPP.',
      );
    }
  }
}
