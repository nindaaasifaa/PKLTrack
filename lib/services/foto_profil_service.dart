import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;

import '../models/user_model.dart';
import 'api_config.dart';

class FotoProfilService {
  FotoProfilService._();

  static const Duration _timeout = Duration(seconds: 20);
  static const int maxPhotoBytes = 5 * 1024 * 1024;
  static final ImagePicker _imagePicker = ImagePicker();
  static final ValueNotifier<Uint8List?> fotoBytes = ValueNotifier(null);
  static final ValueNotifier<String?> fotoPath = ValueNotifier(null);
  static final ValueNotifier<bool> sedangMemilih = ValueNotifier(false);
  static int? _boundUserId;

  static void bindUser(UserModel user) {
    if (_boundUserId != user.idUser) {
      _boundUserId = user.idUser;
      fotoBytes.value = null;
      fotoPath.value = user.profilePhotoPath;
      return;
    }

    if (fotoPath.value != user.profilePhotoPath) {
      fotoBytes.value = null;
      fotoPath.value = user.profilePhotoPath;
    }
  }

  static Future<UserModel> muatProfilTerbaru(UserModel user) async {
    final token = user.authToken;
    if (token == null || token.isEmpty || user.idUser == null) {
      throw const FormatException(
        'Sesi login tidak tersedia. Silakan login kembali.',
      );
    }

    final endpoint = ApiConfig.endpoint('api/profil.php');
    _log('GET $endpoint');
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
      final decoded = _decodeResponse(
        response,
        endpoint,
        method: 'GET',
      );
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) {
        throw const FormatException(
          'Respons profil tidak berisi data pengguna yang valid.',
        );
      }

      final profileId = int.tryParse(data['id_user']?.toString() ?? '');
      if (profileId != user.idUser || data['role'] != user.role) {
        throw const FormatException(
          'Data profil dari server tidak sesuai dengan akun yang login.',
        );
      }

      final refreshedUser = UserModel.fromJson({
        ...data,
        'access_token': token,
      });
      bindUser(refreshedUser);
      return refreshedUser;
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _log('GET $endpoint gagal: timeout');
      throw const FormatException(
        'Server tidak merespons saat memuat profil.',
      );
    } on http.ClientException catch (error) {
      _log('GET $endpoint gagal: ${error.message}');
      throw const FormatException(
        'Tidak dapat memuat profil dari server. Periksa koneksi.',
      );
    }
  }

  static Uri? photoUri(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    return ApiConfig.endpoint(path);
  }

  static Future<void> pilihDariGaleri({required UserModel user}) async {
    bindUser(user);
    if (sedangMemilih.value) return;

    final token = user.authToken;
    if (token == null || token.isEmpty) {
      throw const FormatException(
        'Sesi login tidak tersedia. Silakan login kembali.',
      );
    }
    if (user.idUser == null) {
      throw const FormatException('Identitas akun tidak tersedia.');
    }

    sedangMemilih.value = true;
    final previousBytes = fotoBytes.value;
    final previousPath = fotoPath.value;
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
      );
      if (image == null) return;

      final imageBytes = await image.readAsBytes();
      if (imageBytes.isEmpty || imageBytes.length > maxPhotoBytes) {
        throw const FormatException(
          'Foto harus berukuran maksimal 5 MB.',
        );
      }

      fotoBytes.value = imageBytes;
      final uploadedPath = await _upload(
        token: token,
        photoBytes: imageBytes,
        photoName: image.name,
      );
      if (_boundUserId == user.idUser) {
        fotoPath.value = uploadedPath;
        fotoBytes.value = null;
      }
    } catch (_) {
      fotoBytes.value = previousBytes;
      fotoPath.value = previousPath;
      rethrow;
    } finally {
      sedangMemilih.value = false;
    }
  }

  static Future<String> _upload({
    required String token,
    required Uint8List photoBytes,
    required String photoName,
  }) async {
    final endpoint = ApiConfig.endpoint('api/update_foto_profil.php');
    final request = http.MultipartRequest('POST', endpoint)
      ..headers.addAll({
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      })
      ..files.add(
        http.MultipartFile.fromBytes(
          'foto',
          photoBytes,
          filename: photoName,
        ),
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
      final path = data is Map<String, dynamic>
          ? data['foto_profil']?.toString()
          : null;
      if (path == null ||
          !path.startsWith('uploads/profil/') ||
          path.length <= 'uploads/profil/'.length) {
        throw const FormatException(
          'Respons upload foto profil tidak berisi path yang valid.',
        );
      }
      return path;
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _log('POST $endpoint gagal: timeout');
      throw const FormatException(
        'Server tidak merespons saat menyimpan foto profil.',
      );
    } on http.ClientException catch (error) {
      _log('POST $endpoint gagal: ${error.message}');
      throw const FormatException(
        'Tidak dapat mengunggah foto profil. Periksa koneksi server.',
      );
    }
  }

  static Map<String, dynamic> _decodeResponse(
    http.Response response,
    Uri endpoint, {
    String method = 'POST',
  }) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      _log(
        '$method $endpoint -> HTTP ${response.statusCode}; respons bukan JSON',
      );
      throw const FormatException('Respons server foto profil tidak valid.');
    }
    if (decoded is! Map<String, dynamic>) {
      _log(
        '$method $endpoint -> HTTP ${response.statusCode}; '
        'format JSON tidak valid',
      );
      throw const FormatException('Format respons server foto profil tidak valid.');
    }

    final message = decoded['pesan']?.toString().trim();
    _log(
      '$method $endpoint -> HTTP ${response.statusCode}; '
      'pesan=${message == null || message.isEmpty ? '(kosong)' : message}',
    );
    if (response.statusCode == 401) {
      throw const FormatException(
        'Sesi login sudah tidak berlaku. Logout lalu login kembali.',
      );
    }
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        decoded['status'] != true) {
      throw FormatException(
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
