import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../models/user_model.dart';
import 'api_exceptions.dart';
import 'journal_operation_id.dart';
import 'offline_profile_photo_repository.dart';
import 'profile_photo_storage.dart';

class FotoProfilService {
  FotoProfilService._();

  static const int maxPhotoBytes = 5 * 1024 * 1024;
  static final ImagePicker _imagePicker = ImagePicker();
  static Future<XFile?> Function()? _galleryPickerForTesting;
  static OfflineProfilePhotoRepository _repository =
      OfflineProfilePhotoRepository.instance;
  static ProfilePhotoStorage _photoStorage = ProfilePhotoStorage.instance;
  static final ValueNotifier<Uint8List?> fotoBytes = ValueNotifier(null);
  static final ValueNotifier<String?> fotoPath = ValueNotifier(null);
  static final ValueNotifier<bool> sedangMemilih = ValueNotifier(false);
  static int? _boundUserId;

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
      fotoPath.value = null;
    }
    if (userId == null) return;

    final cached = await _repository.cachedPaths(userId: userId);
    if (_boundUserId != userId) return;
    final localPath = cached.localPath;
    if (localPath == null) {
      fotoPath.value = null;
      fotoBytes.value = null;
      return;
    }

    try {
      final bytes = await _photoStorage.read(localPath);
      if (_boundUserId == userId) {
        fotoPath.value = localPath;
        fotoBytes.value = bytes;
      }
    } on LocalProfilePhotoException catch (error) {
      debugPrint('[PKLTrack foto profil] ${error.message}');
      if (_boundUserId == userId) {
        fotoPath.value = null;
        fotoBytes.value = null;
      }
    }
  }

  static Uri? photoUri(String? path) => null;

  static Future<void> pilihDariGaleri({required UserModel user}) async {
    await bindUser(user);
    if (sedangMemilih.value) return;

    final userId = user.idUser;
    if (userId == null || userId < 1) {
      throw const FormatException('Identitas akun tidak tersedia.');
    }

    sedangMemilih.value = true;
    String? savedPath;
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

      savedPath = await _photoStorage.save(
        userId: userId,
        operationId: newJournalOperationId(),
        fileName: image.name,
        bytes: imageBytes,
      );
      await _repository.setLocalPath(userId: userId, localPath: savedPath);
      if (_boundUserId == userId) {
        fotoPath.value = savedPath;
        fotoBytes.value = imageBytes;
      }
    } catch (_) {
      if (savedPath != null) {
        await _photoStorage.delete(savedPath);
      }
      rethrow;
    } finally {
      sedangMemilih.value = false;
    }
  }
}
