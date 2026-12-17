import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'api_exceptions.dart';
import 'journal_operation_id.dart';
import 'offline_auth_service.dart';
import 'offline_profile_photo_repository.dart';
import 'profile_photo_api_service.dart';
import 'profile_photo_storage.dart';

enum ProfilePhotoSyncState { pending, synced, failed }

class ProfilePhotoSyncService {
  ProfilePhotoSyncService({
    OfflineProfilePhotoRepository? repository,
    ProfilePhotoStorage? photoStorage,
    Connectivity? connectivity,
    this.connectivityChanges,
    this.checkConnectivity,
  }) : _repository = repository ?? OfflineProfilePhotoRepository.instance,
       _photoStorage = photoStorage ?? ProfilePhotoStorage.instance,
       _connectivity = connectivity ?? Connectivity();

  static ProfilePhotoSyncService _instance = ProfilePhotoSyncService();

  static ProfilePhotoSyncService get instance => _instance;

  @visibleForTesting
  static set instanceForTesting(ProfilePhotoSyncService value) =>
      _instance = value;

  final OfflineProfilePhotoRepository _repository;
  final ProfilePhotoStorage _photoStorage;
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
                if (_hasConnection(results)) _scheduleSyncPending();
              },
              onError: (Object error, StackTrace stackTrace) {
                debugPrint(
                  '[PKLTrack profile photo sync] Connectivity stream failed: '
                  '$error',
                );
              },
            );

    try {
      final result =
          await (checkConnectivity?.call() ??
              _connectivity.checkConnectivity());
      if (_hasConnection(result)) _scheduleSyncPending();
    } on PlatformException catch (error) {
      debugPrint(
        '[PKLTrack profile photo sync] Connectivity check failed: $error',
      );
    } on MissingPluginException catch (error) {
      debugPrint(
        '[PKLTrack profile photo sync] Connectivity plugin unavailable: '
        '$error',
      );
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<ProfilePhotoSyncState> syncOperation({
    required int userId,
    required String token,
    required String operationId,
  }) async {
    await _syncUser(userId: userId, token: token, onlyOperation: operationId);
    final status = await _repository.status(operationId);
    return switch (status) {
      'synced' => ProfilePhotoSyncState.synced,
      'failed' => ProfilePhotoSyncState.failed,
      _ => ProfilePhotoSyncState.pending,
    };
  }

  Future<int> syncForUser({required int userId, required String token}) =>
      _syncUser(userId: userId, token: token);

  Future<void> syncPending() async {
    final userIds = await _repository.usersWithPendingPhotos();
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
      final operations = await _repository.pendingPhotos(userId);
      var syncedCount = 0;
      for (final operation in operations) {
        final operationId = operation['operation_id'] as String?;
        if (operationId == null ||
            (onlyOperation != null && operationId != onlyOperation)) {
          continue;
        }
        if (!isJournalOperationId(operationId)) {
          await _repository.markFailed(
            operationId,
            'ID operasi foto profil tidak valid.',
          );
          continue;
        }

        final payload = _decodePayload(operation['payload_json']);
        if (payload == null) {
          await _repository.markFailed(
            operationId,
            'Data antrean foto profil tidak valid.',
          );
          continue;
        }

        await _repository.markSending(operationId);
        try {
          final photoPath = payload['photo_path'] as String;
          final photoName = payload['photo_name'] as String;
          final photoBytes = await _photoStorage.read(photoPath);
          final serverPath = await ProfilePhotoApiService.upload(
            token: token,
            operationId: operationId,
            photoBytes: photoBytes,
            photoName: photoName,
          );
          await _repository.markSynced(
            operationId: operationId,
            userId: userId,
            serverPath: serverPath,
          );
          syncedCount++;
        } on ApiUnavailableException catch (error) {
          await _repository.markPending(operationId, error.message);
          break;
        } on ApiResponseException catch (error) {
          if (error.statusCode == 401) {
            await _repository.markPending(operationId, error.message);
            break;
          }
          await _repository.markFailed(operationId, error.message);
        } on LocalProfilePhotoException catch (error) {
          await _repository.markFailed(operationId, error.message);
        } on FormatException catch (error) {
          await _repository.markPending(operationId, error.message);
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

  void _scheduleSyncPending() {
    unawaited(
      syncPending().catchError((Object error, StackTrace stackTrace) {
        debugPrint('[PKLTrack profile photo sync] Sync failed: $error');
      }),
    );
  }
}
