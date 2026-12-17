import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;

import '../models/user_model.dart';
import 'api_config.dart';
import 'api_exceptions.dart';
import 'journal_operation_id.dart';
import 'offline_profile_photo_repository.dart';
import 'profile_photo_api_service.dart';
import 'profile_photo_storage.dart';
import 'profile_photo_sync_service.dart';

class FotoProfilService {
  FotoProfilService._();

  static const Duration _timeout = Duration(seconds: 20);
  static const int maxPhotoBytes = 5 * 1024 * 1024;
  static ImagePicker _imagePicker = ImagePicker();
  static Future<XFile?> Function()? _galleryPickerForTesting;
  static OfflineProfilePhotoRepository _repository =
      OfflineProfilePhotoRepository.instance;
  static ProfilePhotoStorage _photoStorage = ProfilePhotoStorage.instance;
  static final ValueNotifier<Uint8List?> fotoBytes = ValueNotifier(null);
  static final ValueNotifier<String?> fotoPath = ValueNotifier(null);
  static final ValueNotifier<bool> sedangMemilih = ValueNotifier(false);
  static int? _boundUserId;

  @visibleForTesting
  static set imagePickerForTesting(ImagePicker value) => _imagePicker = value;

  @visibleForTesting
  static set galleryPickerForTesting(Future<XFile?> Function()? value) =>
      _galleryPickerForTesting = value;

  @visibleForTesting
  static set repositoryForTesting(OfflineProfilePhotoRepository value) =>
      _repository = value;

  @visibleForTesting
  static set photoStorageForTesting(ProfilePhotoStorage value) =>
      _photoStorage = value;

  static Future<void> bindUser(UserModel user) async {
    final userId = user.idUser;
    if (_boundUserId != userId) {
      _boundUserId = userId;
      fotoBytes.value = null;
      fotoPath.value = ProfilePhotoStorage.isLocalPath(user.profilePhotoPath)
          ? null
          : user.profilePhotoPath;
    }

    if (userId == null) return;
    final cached = await _repository.cachedPaths(
      userId: userId,
      serverFallback: user.profilePhotoPath,
    );
    if (_boundUserId != userId) return;

    final localPath = cached.localPath;
    if (localPath != null) {
      try {
        final bytes = await _photoStorage.read(localPath);
        if (_boundUserId == userId) {
          fotoPath.value = localPath;
          fotoBytes.value = bytes;
        }
      } on LocalProfilePhotoException catch (error) {
        _log('Tidak dapat membaca foto lokal: ${error.message}');
        if (_boundUserId == userId) {
          fotoBytes.value = null;
          fotoPath.value = cached.serverPath;
        }
      }
    } else {
      fotoBytes.value = null;
      fotoPath.value = cached.serverPath;
    }

    final token = user.authToken;
    if (token != null && token.isNotEmpty) {
      unawaited(
        ProfilePhotoSyncService.instance
            .syncForUser(userId: userId, token: token)
            .catchError((Object error, StackTrace stackTrace) {
              _log('Sinkronisasi foto profil gagal: $error');
              return 0;
            }),
      );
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
      final decoded = _decodeResponse(response, endpoint, method: 'GET');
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
      await bindUser(refreshedUser);
      return refreshedUser;
    } on FormatException {
      rethrow;
    } on TimeoutException {
      _log('GET $endpoint gagal: timeout');
      throw const ApiUnavailableException(
        'Server tidak merespons saat memuat profil.',
      );
    } on http.ClientException catch (error) {
      _log('GET $endpoint gagal: ${error.message}');
      throw const ApiUnavailableException(
        'Tidak dapat memuat profil dari server. Periksa koneksi.',
      );
    }
  }

  static Uri? photoUri(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    if (ProfilePhotoStorage.isLocalPath(path)) return null;
    return ApiConfig.endpoint(path);
  }

  static Future<void> pilihDariGaleri({required UserModel user}) async {
    await bindUser(user);
    if (sedangMemilih.value) return;

    final userId = user.idUser;
    if (userId == null) {
      throw const FormatException('Identitas akun tidak tersedia.');
    }

    sedangMemilih.value = true;
    try {
      final picker = _galleryPickerForTesting;
      final image = picker == null
          ? await _imagePicker.pickImage(source: ImageSource.gallery)
          : await picker();
      if (image == null) return;

      final imageBytes = await image.readAsBytes();
      if (imageBytes.isEmpty || imageBytes.length > maxPhotoBytes) {
        throw const FormatException('Foto harus berukuran maksimal 5 MB.');
      }

      if (kIsWeb) {
        final token = user.authToken;
        if (token == null || token.isEmpty) {
          throw const FormatException(
            'Sesi login tidak tersedia. Silakan login kembali.',
          );
        }
        final uploadedPath = await ProfilePhotoApiService.upload(
          token: token,
          operationId: newJournalOperationId(),
          photoBytes: imageBytes,
          photoName: image.name,
        );
        if (_boundUserId == userId) {
          fotoPath.value = uploadedPath;
          fotoBytes.value = null;
        }
        return;
      }

      final operationId = newJournalOperationId();
      final localPath = await _photoStorage.save(
        userId: userId,
        operationId: operationId,
        fileName: image.name,
        bytes: imageBytes,
      );
      await _repository.enqueue(
        user: user,
        userId: userId,
        operationId: operationId,
        localPath: localPath,
        photoName: image.name,
      );
      if (_boundUserId == userId) {
        fotoPath.value = localPath;
        fotoBytes.value = imageBytes;
      }

      final token = user.authToken;
      if (token != null && token.isNotEmpty) {
        final result = await ProfilePhotoSyncService.instance.syncOperation(
          userId: userId,
          token: token,
          operationId: operationId,
        );
        if (result == ProfilePhotoSyncState.failed) {
          throw const FormatException(
            'Foto profil tersimpan di perangkat, tetapi server menolak unggahan.',
          );
        }
      }
    } finally {
      sedangMemilih.value = false;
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
      throw const FormatException(
        'Format respons server foto profil tidak valid.',
      );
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
