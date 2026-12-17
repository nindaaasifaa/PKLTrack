import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

import '../models/user_model.dart';
import 'api_exceptions.dart';
import 'local_persistence_sqlite.dart';
import 'profile_photo_storage.dart';

abstract interface class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

class OfflineAuthService {
  OfflineAuthService({
    required this._database,
    required this._secureStore,
    bool Function()? platformSupportsOfflineLogin,
    Future<List<int>> Function(String password, List<int> salt)? passwordHasher,
  }) : _platformSupportsOfflineLogin =
           platformSupportsOfflineLogin ?? _isAndroid,
       _passwordHasher = passwordHasher ?? _hashPassword;

  static const int _hashIterations = 120000;
  static const int _hashBits = 256;
  static const String _credentialKeyPrefix = 'offline-credential-v1-';
  static const String _tokenKeyPrefix = 'access-token-v1-';

  static OfflineAuthService _instance = OfflineAuthService(
    database: LocalDatabase.instance,
    secureStore: FlutterSecureKeyValueStore(),
  );

  static OfflineAuthService get instance => _instance;

  @visibleForTesting
  static set instance(OfflineAuthService value) => _instance = value;

  final LocalDatabase _database;
  final SecureKeyValueStore _secureStore;
  final bool Function() _platformSupportsOfflineLogin;
  final Future<List<int>> Function(String password, List<int> salt)
  _passwordHasher;

  Future<void> rememberSuccessfulOnlineLogin({
    required UserModel user,
    required String password,
  }) async {
    if (!_platformSupportsOfflineLogin()) return;
    if (user.idUser == null ||
        user.username.isEmpty ||
        user.name.isEmpty ||
        user.authToken == null ||
        user.authToken!.isEmpty ||
        !const {'admin', 'guru', 'siswa'}.contains(user.role)) {
      throw const FormatException(
        'Data akun online tidak lengkap untuk disimpan di perangkat.',
      );
    }

    final salt = _newSalt();
    final passwordHash = await _passwordHasher(password, salt);
    final accountId = user.idUser!;
    final tokenExpiresAt = _tokenExpiry(user.authToken!);

    await _writeSecret(
      '$_credentialKeyPrefix$accountId',
      jsonEncode({
        'salt': base64Encode(salt),
        'hash': base64Encode(passwordHash),
      }),
    );
    await _writeSecret('$_tokenKeyPrefix$accountId', user.authToken!);
    await _saveAccount(
      user,
      lastOnlineLoginAt: DateTime.now().toUtc(),
      tokenExpiresAt: tokenExpiresAt,
    );
  }

  Future<void> updateCachedAccountProfile(UserModel user) async {
    if (!_platformSupportsOfflineLogin()) return;
    if (user.idUser == null ||
        user.username.isEmpty ||
        user.name.isEmpty ||
        !const {'admin', 'guru', 'siswa'}.contains(user.role)) {
      throw const FormatException('Data profil pengguna tidak valid.');
    }

    final db = await _database.database;
    await db.transaction((transaction) async {
      final existing = await transaction.query(
        'offline_accounts',
        columns: ['foto_profil'],
        where: 'id_user = ?',
        whereArgs: [user.idUser],
        limit: 1,
      );
      if (existing.isEmpty) {
        throw StateError('Akun offline belum tersimpan untuk diperbarui.');
      }

      final existingPhoto = existing.single['foto_profil'] as String?;
      final localPhoto = ProfilePhotoStorage.isLocalPath(existingPhoto)
          ? existingPhoto
          : null;
      final updated = await transaction.update(
        'offline_accounts',
        {
          'username': user.username,
          'name': user.name,
          'email': user.email,
          'role': user.role,
          'kelas_id': user.classId,
          'class_name': user.className,
          'foto_profil': localPhoto ?? user.profilePhotoPath,
        },
        where: 'id_user = ?',
        whereArgs: [user.idUser],
      );
      if (updated != 1) {
        throw StateError('Akun offline belum tersimpan untuk diperbarui.');
      }
      await _rememberServerPhotoPath(
        transaction,
        user.idUser!,
        user.profilePhotoPath,
      );
    });
  }

  Future<UserModel> loginOffline({
    required String username,
    required String password,
  }) async {
    if (!_platformSupportsOfflineLogin()) {
      throw const FormatException(
        'Login offline hanya tersedia di Android pada perangkat ini.',
      );
    }

    final normalizedUsername = username.trim();
    if (normalizedUsername.isEmpty || password.isEmpty) {
      throw const FormatException('Username dan password wajib diisi.');
    }

    final db = await _database.database;
    final accounts = await db.query(
      'offline_accounts',
      where: 'username = ? COLLATE NOCASE',
      whereArgs: [normalizedUsername],
      limit: 1,
    );
    if (accounts.isEmpty) {
      throw const FormatException(
        'Akun ini belum pernah berhasil login online di perangkat ini.',
      );
    }

    final account = accounts.single;
    final accountId = account['id_user'] as int;
    final encodedCredential = await _readSecret(
      '$_credentialKeyPrefix$accountId',
    );
    if (encodedCredential == null) {
      throw const FormatException(
        'Data login offline tidak tersedia. Login online diperlukan.',
      );
    }

    final storedCredential = _decodeCredential(encodedCredential);
    final actualHash = await _passwordHasher(password, storedCredential.salt);
    if (!_constantTimeEquals(actualHash, storedCredential.hash)) {
      throw const FormatException('Username atau password salah.');
    }

    final now = DateTime.now().toUtc();
    await db.update(
      'offline_accounts',
      {'last_local_login_at': now.toIso8601String()},
      where: 'id_user = ?',
      whereArgs: [accountId],
    );

    return UserModel(
      idUser: accountId,
      name: account['name']! as String,
      username: account['username']! as String,
      email: account['email'] as String?,
      role: account['role']! as String,
      classId: account['kelas_id'] as int?,
      className: account['class_name'] as String?,
      profilePhotoPath: account['foto_profil'] as String?,
    );
  }

  Future<String?> validAccessToken(int userId) async {
    if (!_platformSupportsOfflineLogin()) return null;

    final db = await _database.database;
    final accounts = await db.query(
      'offline_accounts',
      columns: ['token_expires_at'],
      where: 'id_user = ?',
      whereArgs: [userId],
      limit: 1,
    );
    if (accounts.isEmpty) return null;

    final expiryValue = accounts.single['token_expires_at'];
    if (expiryValue is! String) return null;
    final storedExpiry = DateTime.tryParse(expiryValue);
    if (storedExpiry == null ||
        !storedExpiry.isAfter(
          DateTime.now().toUtc().add(const Duration(minutes: 1)),
        )) {
      return null;
    }

    final token = await _readSecret('$_tokenKeyPrefix$userId');
    final tokenExpiry = token == null ? null : _tokenExpiry(token);
    if (tokenExpiry == null ||
        !tokenExpiry.isAfter(
          DateTime.now().toUtc().add(const Duration(minutes: 1)),
        )) {
      return null;
    }
    return token;
  }

  Future<void> _saveAccount(
    UserModel user, {
    DateTime? lastOnlineLoginAt,
    DateTime? tokenExpiresAt,
  }) async {
    final now = DateTime.now().toUtc();
    final values = <String, Object?>{
      'id_user': user.idUser,
      'username': user.username,
      'name': user.name,
      'email': user.email,
      'role': user.role,
      'kelas_id': user.classId,
      'class_name': user.className,
      'last_online_login_at': (lastOnlineLoginAt ?? now).toIso8601String(),
      'last_local_login_at': null,
      'token_expires_at': tokenExpiresAt?.toIso8601String(),
    };

    final db = await _database.database;
    await db.transaction((transaction) async {
      final existing = await transaction.query(
        'offline_accounts',
        columns: ['foto_profil'],
        where: 'id_user = ?',
        whereArgs: [user.idUser],
        limit: 1,
      );
      final existingPhoto = existing.isEmpty
          ? null
          : existing.single['foto_profil'] as String?;
      final localPhoto = ProfilePhotoStorage.isLocalPath(existingPhoto)
          ? existingPhoto
          : null;
      values['foto_profil'] = localPhoto ?? user.profilePhotoPath;

      final updated = await transaction.update(
        'offline_accounts',
        values,
        where: 'id_user = ?',
        whereArgs: [user.idUser],
      );
      if (updated == 0) {
        await transaction.insert(
          'offline_accounts',
          values,
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }
      await _rememberServerPhotoPath(
        transaction,
        user.idUser!,
        user.profilePhotoPath,
      );
    });
  }

  static Future<void> _rememberServerPhotoPath(
    Transaction transaction,
    int userId,
    String? photoPath,
  ) async {
    if (photoPath == null ||
        photoPath.isEmpty ||
        ProfilePhotoStorage.isLocalPath(photoPath)) {
      return;
    }
    await transaction.insert('sync_metadata', {
      'metadata_key': 'profile_photo_server_path:$userId',
      'metadata_value': photoPath,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> _writeSecret(String key, String value) async {
    try {
      await _secureStore.write(key, value);
    } on PlatformException {
      throw const OfflineAuthStorageException(
        'Penyimpanan aman Android gagal. Akun belum disiapkan untuk login offline.',
      );
    } on MissingPluginException {
      throw const OfflineAuthStorageException(
        'Penyimpanan aman tidak tersedia pada perangkat ini.',
      );
    }
  }

  Future<String?> _readSecret(String key) async {
    try {
      return await _secureStore.read(key);
    } on PlatformException {
      throw const OfflineAuthStorageException(
        'Penyimpanan aman Android tidak dapat dibaca.',
      );
    } on MissingPluginException {
      throw const OfflineAuthStorageException(
        'Penyimpanan aman tidak tersedia pada perangkat ini.',
      );
    }
  }

  static List<int> _newSalt() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256));
  }

  static Future<List<int>> _hashPassword(
    String password,
    List<int> salt,
  ) async {
    final derivation = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _hashIterations,
      bits: _hashBits,
    );
    final key = await derivation.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  static _StoredCredential _decodeCredential(String encoded) {
    try {
      final value = jsonDecode(encoded);
      if (value is! Map<String, dynamic> ||
          value['salt'] is! String ||
          value['hash'] is! String) {
        throw const FormatException();
      }
      return _StoredCredential(
        salt: base64Decode(value['salt'] as String),
        hash: base64Decode(value['hash'] as String),
      );
    } on FormatException {
      throw const FormatException(
        'Data login offline rusak. Login online diperlukan.',
      );
    }
  }

  static bool _constantTimeEquals(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    var difference = 0;
    for (var index = 0; index < first.length; index++) {
      difference |= first[index] ^ second[index];
    }
    return difference == 0;
  }

  static DateTime? _tokenExpiry(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload is! Map<String, dynamic>) return null;
      final expiresAt = payload['exp'];
      final seconds = expiresAt is int
          ? expiresAt
          : int.tryParse(expiresAt?.toString() ?? '');
      if (seconds == null || seconds < 1) return null;
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    } on FormatException {
      return null;
    }
  }

  static bool _isAndroid() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
}

class _StoredCredential {
  const _StoredCredential({required this.salt, required this.hash});

  final List<int> salt;
  final List<int> hash;
}
