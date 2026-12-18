import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'api_exceptions.dart';

class ProfilePhotoStorage {
  ProfilePhotoStorage({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider ?? getApplicationSupportDirectory;

  static final ProfilePhotoStorage instance = ProfilePhotoStorage();

  final Future<Directory> Function() _directoryProvider;

  static bool isLocalPath(String? value) =>
      value != null && value.isNotEmpty && path.isAbsolute(value);

  Future<String> save({
    required int userId,
    required String operationId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (userId < 1 || bytes.isEmpty) {
      throw const FormatException('Foto profil tidak valid.');
    }

    final extension = path.extension(fileName).toLowerCase();
    final safeExtension = const {'.jpg', '.jpeg', '.png'}.contains(extension)
        ? extension
        : '.jpg';
    final root = await _directoryProvider();
    final directory = Directory(
      path.join(root.path, 'pkltrack', 'profil', userId.toString()),
    );
    await directory.create(recursive: true);

    final photo = File(path.join(directory.path, '$operationId$safeExtension'));
    await photo.writeAsBytes(bytes, flush: true);
    return photo.path;
  }

  Future<Uint8List> read(String photoPath) async {
    final photo = File(photoPath);
    if (!await photo.exists()) {
      throw const LocalProfilePhotoException(
        'Foto profil lokal tidak ditemukan.',
      );
    }
    try {
      return await photo.readAsBytes();
    } on FileSystemException catch (error) {
      throw LocalProfilePhotoException(
        'Foto profil lokal tidak dapat dibaca: ${error.message}',
      );
    }
  }

  Future<void> delete(String photoPath) async {
    final photo = File(photoPath);
    if (await photo.exists()) await photo.delete();
  }
}
