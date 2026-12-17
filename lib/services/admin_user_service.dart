import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/user_model.dart';
import 'api_config.dart';

class AdminClassOption {
  const AdminClassOption({required this.id, required this.name});

  final int id;
  final String name;

  factory AdminClassOption.fromJson(Map<String, dynamic> json) {
    final id = json['id_kelas'];
    final parsedId = id is int ? id : int.tryParse(id?.toString() ?? '');
    final name = json['nama']?.toString().trim() ?? '';
    if (parsedId == null || parsedId < 1 || name.isEmpty) {
      throw const FormatException('Data kelas dari server tidak valid.');
    }
    return AdminClassOption(id: parsedId, name: name);
  }
}

class AdminUserService {
  AdminUserService._();

  static const Duration _timeout = Duration(seconds: 15);

  static Future<List<UserModel>> listUsers(String token) async {
    final data = await _request(method: 'GET', token: token);
    if (data is! List<dynamic>) {
      throw const FormatException('Daftar pengguna dari server tidak valid.');
    }
    return data
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException(
              'Data pengguna dari server tidak valid.',
            );
          }
          return UserModel.fromJson(item);
        })
        .toList(growable: false);
  }

  static Future<List<AdminClassOption>> listClasses(String token) async {
    final data = await _request(
      method: 'GET',
      token: token,
      path: 'api/admin/classes.php',
    );
    if (data is! List<dynamic>) {
      throw const FormatException('Daftar kelas dari server tidak valid.');
    }
    return data
        .map((item) {
          if (item is! Map<String, dynamic>) {
            throw const FormatException('Data kelas dari server tidak valid.');
          }
          return AdminClassOption.fromJson(item);
        })
        .toList(growable: false);
  }

  static Future<AdminClassOption> createClass({
    required String token,
    required String name,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 100) {
      throw const FormatException(
        'Nama kelas wajib diisi dan maksimal 100 karakter.',
      );
    }

    final data = await _request(
      method: 'POST',
      token: token,
      path: 'api/admin/classes.php',
      body: {'nama': trimmedName},
    );
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Data kelas dari server tidak valid.');
    }
    return AdminClassOption.fromJson(data);
  }

  static Future<UserModel> createUser({
    required String token,
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
    int? classId,
  }) async {
    if (role != 'siswa' && role != 'guru') {
      throw const FormatException(
        'Admin hanya dapat menambahkan akun Siswa atau Guru.',
      );
    }
    if (role == 'siswa' && classId == null) {
      throw const FormatException('Siswa wajib memilih kelas.');
    }

    final data = await _request(
      method: 'POST',
      token: token,
      body: {
        'nama': name.trim(),
        'username': username.trim(),
        'email': email.trim(),
        'password': password,
        'role': role,
        'kelas_id': role == 'siswa' ? classId : null,
      },
    );
    return _userFromResponse(data);
  }

  static Future<UserModel> updateUser({
    required String token,
    required int userId,
    required String name,
    required String username,
    required String email,
    required String role,
    required String password,
    int? classId,
  }) async {
    final data = await _request(
      method: 'PATCH',
      token: token,
      path: 'api/admin/users.php?id_user=$userId',
      body: {
        'nama': name.trim(),
        'username': username.trim(),
        'email': email.trim(),
        'role': role,
        'password': password,
        'kelas_id': classId,
      },
    );
    return _userFromResponse(data);
  }

  static Future<void> deleteUser({
    required String token,
    required int userId,
  }) async {
    await _request(
      method: 'DELETE',
      token: token,
      path: 'api/admin/users.php?id_user=$userId',
      expectData: false,
    );
  }

  static UserModel _userFromResponse(dynamic data) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Data pengguna dari server tidak valid.');
    }
    final user = UserModel.fromJson(data);
    if (user.idUser == null || user.username.isEmpty || user.role.isEmpty) {
      throw const FormatException('Data pengguna dari server tidak lengkap.');
    }
    return user;
  }

  static Future<dynamic> _request({
    required String method,
    required String token,
    String path = 'api/admin/users.php',
    Map<String, dynamic>? body,
    bool expectData = true,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
    if (body != null) headers['Content-Type'] = 'application/json';
    final uri = ApiConfig.endpoint(path);

    try {
      final response = switch (method) {
        'GET' =>
          await ApiConfig.client.get(uri, headers: headers).timeout(_timeout),
        'POST' =>
          await ApiConfig.client
              .post(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout),
        'PATCH' =>
          await ApiConfig.client
              .patch(uri, headers: headers, body: jsonEncode(body))
              .timeout(_timeout),
        'DELETE' =>
          await ApiConfig.client
              .delete(uri, headers: headers)
              .timeout(_timeout),
        _ => throw ArgumentError.value(method, 'method'),
      };
      final result = _decodeResponse(response.body);
      final message = result['pesan']?.toString().trim();

      if (response.statusCode == 401) {
        throw const FormatException(
          'Sesi Admin tidak valid atau kedaluwarsa. Silakan login kembali.',
        );
      }
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          result['status'] != true) {
        throw FormatException(
          message == null || message.isEmpty
              ? 'Permintaan gagal (HTTP ${response.statusCode}).'
              : message,
        );
      }
      if (!expectData) return null;
      if (!result.containsKey('data')) {
        throw const FormatException('Respons server tidak berisi data.');
      }
      return result['data'];
    } on FormatException {
      rethrow;
    } on TimeoutException {
      throw const FormatException(
        'Server tidak merespons. Periksa Apache/XAMPP.',
      );
    } on http.ClientException {
      throw const FormatException(
        'Tidak dapat terhubung ke API Admin. Periksa Apache/XAMPP dan CORS.',
      );
    } catch (error) {
      if (error is ArgumentError) rethrow;
      throw const FormatException(
        'Permintaan ke server gagal karena koneksi bermasalah.',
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
