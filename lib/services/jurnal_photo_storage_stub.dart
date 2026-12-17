import 'dart:typed_data';

import 'api_exceptions.dart';

class JurnalPhotoStorage {
  const JurnalPhotoStorage({Object? directoryProvider});

  static final JurnalPhotoStorage instance = JurnalPhotoStorage();

  Future<String> simpan({
    required String localId,
    required String fileName,
    required Uint8List bytes,
  }) => Future.error(
    UnsupportedError('Penyimpanan foto lokal tidak tersedia di platform ini.'),
  );

  Future<Uint8List> baca(String photoPath) => Future.error(
    const LocalJournalPhotoException(
      'Pembacaan foto lokal tidak tersedia di platform ini.',
    ),
  );

  Future<void> hapus(String photoPath) => Future.error(
    UnsupportedError('Penghapusan foto lokal tidak tersedia di platform ini.'),
  );
}
