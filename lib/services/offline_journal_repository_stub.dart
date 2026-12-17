class OfflineJournalRepository {
  const OfflineJournalRepository({Object? database});

  static final OfflineJournalRepository instance = OfflineJournalRepository();

  Future<void> tambahPending({
    required String operationId,
    required int userId,
    required String studentName,
    required int classId,
    required String? className,
    required String date,
    required String activity,
    required String photoPath,
    required String photoName,
  }) => Future.error(
    UnsupportedError('Penyimpanan jurnal offline tidak tersedia di Web.'),
  );

  Future<List<Map<String, Object?>>> jurnalSiswa(int userId) async => [];

  Future<String?> statusLokal({
    required int userId,
    required String localId,
  }) async => null;

  Future<List<Map<String, Object?>>> antrean({int? userId}) async => [];

  Future<List<int>> akunDalamAntrean() async => [];

  Future<void> tandaiMengirim(String operationId) async {}

  Future<void> tandaiPending(String operationId, String error) async {}

  Future<void> tandaiGagal(String operationId, String error) async {}

  Future<void> tandaiTersinkron({
    required String operationId,
    required int serverId,
    required String status,
  }) async {}
}
