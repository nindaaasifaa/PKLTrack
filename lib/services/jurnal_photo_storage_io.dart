import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'api_exceptions.dart';

class JurnalPhotoStorage {
  JurnalPhotoStorage({Future<Directory> Function()? directoryProvider})
    : _directoryProvider =
          directoryProvider ?? getApplicationSupportDirectory;

  static final JurnalPhotoStorage instance = JurnalPhotoStorage();

  final Future<Directory> Function() _directoryProvider;

  Future<String> simpan({
    required String localId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) throw const FormatException('Foto jurnal kosong.');

    final extension = path.extension(fileName).toLowerCase();
    final safeExtension = const {'.jpg', '.jpeg', '.png', '.webp'}.contains(
      extension,
    )
        ? extension
        : '.jpg';
    final root = await _directoryProvider();
    final directory = Directory(path.join(root.path, 'pkltrack', 'jurnal'));
    await directory.create(recursive: true);

    final photo = File(path.join(directory.path, '$localId$safeExtension'));
    await photo.writeAsBytes(bytes, flush: true);
    return photo.path;
  }

  Future<Uint8List> baca(String photoPath) async {
    final photo = File(photoPath);
    if (!await photo.exists()) {
      throw const LocalJournalPhotoException(
        'Foto jurnal lokal tidak ditemukan.',
      );
    }
    try {
      return await photo.readAsBytes();
    } on FileSystemException catch (error) {
      throw LocalJournalPhotoException(
        'Foto jurnal lokal tidak dapat dibaca: ${error.message}',
      );
    }
  }

  Future<void> hapus(String photoPath) async {
    final photo = File(photoPath);
    if (await photo.exists()) await photo.delete();
  }
}
