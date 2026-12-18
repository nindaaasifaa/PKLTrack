import 'dart:typed_data';

import 'api_exceptions.dart';

class ProfilePhotoStorage {
  ProfilePhotoStorage({Object? directoryProvider});

  static final ProfilePhotoStorage instance = ProfilePhotoStorage();

  static bool isLocalPath(String? value) => false;

  Future<String> save({
    required int userId,
    required String operationId,
    required String fileName,
    required Uint8List bytes,
  }) => Future.error(
    UnsupportedError('Penyimpanan foto profil lokal tidak tersedia.'),
  );

  Future<Uint8List> read(String photoPath) => Future.error(
    const LocalProfilePhotoException(
      'Pembacaan foto profil lokal tidak tersedia.',
    ),
  );

  Future<void> delete(String photoPath) async {}
}
