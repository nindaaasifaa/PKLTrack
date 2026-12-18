import '../models/user_model.dart';

class CachedProfilePhotoPaths {
  const CachedProfilePhotoPaths({
    required this.localPath,
    required this.serverPath,
  });

  final String? localPath;
  final String? serverPath;
}

class OfflineProfilePhotoRepository {
  OfflineProfilePhotoRepository({Object? database});

  static final OfflineProfilePhotoRepository instance =
      OfflineProfilePhotoRepository();

  Future<CachedProfilePhotoPaths> cachedPaths({
    required int userId,
    String? serverFallback,
  }) async =>
      CachedProfilePhotoPaths(localPath: null, serverPath: serverFallback);

  Future<void> setLocalPath({required int userId, required String localPath}) =>
      Future.error(
        UnsupportedError('Penyimpanan foto profil lokal tidak tersedia.'),
      );

  Future<void> enqueue({
    required UserModel user,
    required int userId,
    required String operationId,
    required String localPath,
    required String photoName,
  }) => Future.error(
    UnsupportedError('Antrean foto profil tidak tersedia pada platform ini.'),
  );

  Future<List<int>> usersWithPendingPhotos() async => [];

  Future<List<Map<String, Object?>>> pendingPhotos(int userId) async => [];

  Future<void> markSending(String operationId) async {}

  Future<void> markPending(String operationId, String error) async {}

  Future<void> markFailed(String operationId, String error) async {}

  Future<String?> status(String operationId) async => null;

  Future<void> markSynced({
    required String operationId,
    required int userId,
    required String serverPath,
  }) async {}
}
