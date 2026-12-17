import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_exceptions.dart';
import 'jurnal_api_service.dart';
import 'jurnal_photo_storage.dart';
import 'journal_operation_id.dart';
import 'offline_auth_service.dart';
import 'offline_journal_repository.dart';

class JurnalSyncService {
  JurnalSyncService({
    OfflineJournalRepository? repository,
    JurnalPhotoStorage? photoStorage,
    Connectivity? connectivity,
    this.connectivityChanges,
    this.checkConnectivity,
  }) : _repository = repository ?? OfflineJournalRepository.instance,
       _photoStorage = photoStorage ?? JurnalPhotoStorage.instance,
       _connectivity = connectivity ?? Connectivity();

  static JurnalSyncService _instance = JurnalSyncService();

  static JurnalSyncService get instance => _instance;

  @visibleForTesting
  static set instanceForTesting(JurnalSyncService value) => _instance = value;

  final OfflineJournalRepository _repository;
  final JurnalPhotoStorage _photoStorage;
  final Connectivity _connectivity;
  final Stream<List<ConnectivityResult>> Function()? connectivityChanges;
  final Future<List<ConnectivityResult>> Function()? checkConnectivity;
  final Set<int> _syncingUsers = {};
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  Future<void> start() async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _subscription != null) {
      return;
    }

    _subscription =
        (connectivityChanges?.call() ?? _connectivity.onConnectivityChanged)
            .listen(
              (results) {
                if (_hasConnection(results)) unawaited(syncPending());
              },
              onError: (Object error, StackTrace stackTrace) {
                debugPrint(
                  '[PKLTrack journal sync] Connectivity stream failed: $error',
                );
              },
            );

    try {
      final result =
          await (checkConnectivity?.call() ??
              _connectivity.checkConnectivity());
      if (_hasConnection(result)) unawaited(syncPending());
    } on PlatformException catch (error) {
      debugPrint('[PKLTrack journal sync] Connectivity check failed: $error');
    } on MissingPluginException catch (error) {
      debugPrint(
        '[PKLTrack journal sync] Connectivity plugin unavailable: $error',
      );
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<bool> syncOperation({
    required int userId,
    required String token,
    required String operationId,
  }) async {
    await _syncUser(userId: userId, token: token, onlyOperation: operationId);
    final journals = await _repository.jurnalSiswa(userId);
    return journals.any(
      (row) => row['local_id'] == operationId && row['sync_state'] == 'synced',
    );
  }

  Future<int> syncForUser({required int userId, required String token}) =>
      _syncUser(userId: userId, token: token);

  Future<void> syncPending() async {
    final userIds = await _repository.akunDalamAntrean();
    for (final userId in userIds) {
      final token = await OfflineAuthService.instance.validAccessToken(userId);
      if (token != null) await _syncUser(userId: userId, token: token);
    }
  }

  Future<int> _syncUser({
    required int userId,
    required String token,
    String? onlyOperation,
  }) async {
    if (userId < 1 || token.isEmpty || !_syncingUsers.add(userId)) return 0;

    try {
      final operations = await _repository.antrean(userId: userId);
      var syncedCount = 0;
      for (final operation in operations) {
        final operationId = operation['operation_id'] as String?;
        if (operationId == null ||
            (onlyOperation != null && operationId != onlyOperation)) {
          continue;
        }
        if (!isJournalOperationId(operationId)) {
          await _repository.tandaiGagal(
            operationId,
            'ID operasi jurnal tidak valid.',
          );
          continue;
        }

        final payload = _decodePayload(operation['payload_json']);
        if (payload == null) {
          await _repository.tandaiGagal(
            operationId,
            'Data antrean jurnal tidak valid.',
          );
          continue;
        }

        await _repository.tandaiMengirim(operationId);
        try {
          final photoPath = payload['photo_path'] as String;
          final photoName = payload['photo_name'] as String;
          final photoBytes = await _photoStorage.baca(photoPath);
          final date = DateTime.parse(payload['tanggal'] as String);
          final journal = await JurnalApiService.createJournal(
            token: token,
            clientRequestId: operationId,
            date: date,
            activity: payload['kegiatan'] as String,
            classId: payload['kelas_id'] as int,
            photoBytes: photoBytes,
            photoName: photoName,
          );
          final serverId = journal.idJurnal;
          if (serverId == null || serverId < 1) {
            await _repository.tandaiPending(
              operationId,
              'Server tidak mengembalikan ID jurnal; operasi akan dicoba ulang.',
            );
            break;
          }
          await _repository.tandaiTersinkron(
            operationId: operationId,
            serverId: serverId,
            status: journal.status,
          );
          syncedCount++;
        } on ApiUnavailableException catch (error) {
          await _repository.tandaiPending(operationId, error.message);
          break;
        } on ApiResponseException catch (error) {
          if (error.statusCode == 401) {
            await _repository.tandaiPending(operationId, error.message);
            break;
          }
          await _repository.tandaiGagal(operationId, error.message);
        } on LocalJournalPhotoException catch (error) {
          await _repository.tandaiGagal(operationId, error.message);
        } on FormatException catch (error) {
          await _repository.tandaiPending(operationId, error.message);
          break;
        }
      }
      return syncedCount;
    } finally {
      _syncingUsers.remove(userId);
    }
  }

  static Map<String, dynamic>? _decodePayload(Object? rawPayload) {
    if (rawPayload is! String) return null;
    try {
      final decoded = jsonDecode(rawPayload);
      if (decoded is! Map<String, dynamic> ||
          decoded['tanggal'] is! String ||
          decoded['kegiatan'] is! String ||
          decoded['kelas_id'] is! int ||
          decoded['photo_path'] is! String ||
          decoded['photo_name'] is! String) {
        return null;
      }
      return decoded;
    } on FormatException {
      return null;
    }
  }

  static bool _hasConnection(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}
