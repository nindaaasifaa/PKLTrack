import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
      passwordSalt: salt,
      passwordHash: passwordHash,
      lastOnlineLoginAt: DateTime.now().toUtc(),
      tokenExpiresAt: tokenExpiresAt,
    );
  }

  Future<void> importLegacyAccounts() async {
    final preferences = await SharedPreferences.getInstance();
    final rawAccounts = preferences.getString('akun_lokal');
    final rawManaged = preferences.getString('admin_managed_users');
    if (rawAccounts == null && rawManaged == null) return;

    List<dynamic>? decodeLegacyList(String rawValue, String source) {
      try {
        final decoded = jsonDecode(rawValue);
        if (decoded is List<dynamic>) return decoded;
      } on FormatException catch (error) {
        debugPrint('[PKLTrack migration] $source tidak valid: $error');
        return null;
      }
      debugPrint('[PKLTrack migration] $source bukan daftar akun.');
      return null;
    }

    final legacyAccounts = rawAccounts == null
        ? null
        : decodeLegacyList(rawAccounts, 'akun_lokal');
    final managedAccounts = rawManaged == null
        ? null
        : decodeLegacyList(rawManaged, 'admin_managed_users');
    final db = await _database.database;
    await db.transaction((transaction) async {
      if (legacyAccounts != null) {
        for (final entry in legacyAccounts) {
          if (entry is! Map<String, dynamic>) {
            debugPrint(
              '[PKLTrack migration] Entri akun_lokal diabaikan; '
              'salinan asal tetap dipertahankan.',
            );
            continue;
          }
          final username = entry['username'];
          final name = entry['name'] ?? entry['nama'];
          final role = entry['role'];
          if (username is! String ||
              name is! String ||
              role is! String ||
              username.trim().isEmpty ||
              name.trim().isEmpty ||
              !const {'admin', 'guru', 'siswa'}.contains(role)) {
            debugPrint(
              '[PKLTrack migration] Data akun_lokal tidak lengkap; '
              'salinan asal tetap dipertahankan.',
            );
            continue;
          }
          final duplicate = await transaction.query(
            'offline_accounts',
            columns: ['id_user'],
            where: 'username = ? COLLATE NOCASE',
            whereArgs: [username.trim()],
            limit: 1,
          );
          if (duplicate.isNotEmpty) continue;

          final oldSalt = entry['passwordSalt'];
          final oldHash = entry['passwordHash'];
          final oldPassword = entry['password'];
          List<int>? salt;
          List<int>? hash;
          if (oldSalt is String && oldHash is String) {
            try {
              salt = base64Decode(oldSalt);
              hash = base64Decode(oldHash);
            } on FormatException catch (error) {
              debugPrint(
                '[PKLTrack migration] Kredensial ${username.trim()} '
                'tidak valid; akun diimpor tanpa kredensial: $error',
              );
            }
          } else if (oldPassword is String) {
            salt = _newSalt();
            hash = await _passwordHasher(oldPassword, salt);
          }
          await transaction.insert('offline_accounts', {
            'username': username.trim(),
            'name': name.trim(),
            'email': entry['email']?.toString(),
            'role': role,
            'kelas_id': entry['kelas_id'] is int ? entry['kelas_id'] : null,
            'class_name': entry['className']?.toString(),
            'foto_profil': entry['foto_profil']?.toString(),
            'password_salt': salt == null ? null : base64Encode(salt),
            'password_hash': hash == null ? null : base64Encode(hash),
            'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
            'last_local_login_at': null,
            'token_expires_at': null,
          });
        }
      }

      if (managedAccounts != null) {
        for (final entry in managedAccounts) {
          if (entry is! Map<String, dynamic>) continue;
          final username = entry['username'];
          final name = entry['name'] ?? entry['nama'];
          final role = entry['role'];
          if (username is! String ||
              name is! String ||
              role is! String ||
              username.trim().isEmpty ||
              name.trim().isEmpty ||
              !const {'admin', 'guru', 'siswa'}.contains(role)) {
            continue;
          }
          final duplicate = await transaction.query(
            'offline_accounts',
            columns: ['id_user'],
            where: 'username = ? COLLATE NOCASE',
            whereArgs: [username.trim()],
            limit: 1,
          );
          if (duplicate.isNotEmpty) continue;
          await transaction.insert('offline_accounts', {
            'username': username.trim(),
            'name': name.trim(),
            'email': entry['email']?.toString(),
            'role': role,
            'kelas_id': entry['kelas_id'] is int ? entry['kelas_id'] : null,
            'class_name': entry['className']?.toString(),
            'foto_profil': entry['foto_profil']?.toString(),
            'password_salt': null,
            'password_hash': null,
            'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
            'last_local_login_at': null,
            'token_expires_at': null,
          });
        }
      }
    });
  }

  Future<UserModel> registerLocalAccount({
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
    int? classId,
    bool allowAdmin = false,
  }) => _registerLocalAccount(
    name: name,
    username: username,
    email: email,
    password: password,
    role: role,
    classId: classId,
    allowAdmin: allowAdmin,
  );

  Future<UserModel> registerInitialAdmin({
    required String name,
    required String username,
    required String email,
    required String password,
  }) => _registerLocalAccount(
    name: name,
    username: username,
    email: email,
    password: password,
    role: 'admin',
    allowAdmin: true,
    initialAdminOnly: true,
  );

  Future<bool> hasAdminCredentials() async {
    final db = await _database.database;
    final admins = await db.query(
      'offline_accounts',
      columns: ['id_user'],
      where: 'role = ? AND password_salt IS NOT NULL AND password_hash IS NOT NULL',
      whereArgs: ['admin'],
      limit: 1,
    );
    return admins.isNotEmpty;
  }

  Future<UserModel> _registerLocalAccount({
    required String name,
    required String username,
    required String email,
    required String password,
    required String role,
    int? classId,
    bool allowAdmin = false,
    bool initialAdminOnly = false,
  }) async {
    final trimmedName = name.trim();
    final trimmedUsername = username.trim();
    final trimmedEmail = email.trim().toLowerCase();
    if (trimmedName.isEmpty) {
      throw const FormatException('Nama wajib diisi.');
    }
    if (trimmedUsername.isEmpty || trimmedUsername.contains(RegExp(r'\s'))) {
      throw const FormatException('Username tidak valid.');
    }
    if (!_isValidEmail(trimmedEmail)) {
      throw const FormatException('Format email tidak valid.');
    }
    if (password.length < 6) {
      throw const FormatException('Password minimal 6 karakter.');
    }
    if (!const {'guru', 'siswa'}.contains(role) &&
        !(allowAdmin && role == 'admin')) {
      throw const FormatException(
        'Pendaftaran hanya tersedia untuk akun Siswa dan Guru.',
      );
    }

    final salt = _newSalt();
    final passwordHash = await _passwordHasher(password, salt);
    final db = await _database.database;
    return db.transaction((transaction) async {
      if (initialAdminOnly) {
        final configuredAdmins = await transaction.query(
          'offline_accounts',
          columns: ['id_user'],
          where:
              'role = ? AND password_salt IS NOT NULL '
              'AND password_hash IS NOT NULL',
          whereArgs: ['admin'],
          limit: 1,
        );
        if (configuredAdmins.isNotEmpty) {
          throw StateError('Admin perangkat ini sudah disiapkan.');
        }
      }

      final matchingAccounts = await transaction.query(
        'offline_accounts',
        where: 'username = ? COLLATE NOCASE',
        whereArgs: [trimmedUsername],
        limit: 1,
      );
      final legacyAdmin =
          initialAdminOnly &&
          matchingAccounts.isNotEmpty &&
          matchingAccounts.single['role'] == 'admin' &&
          matchingAccounts.single['password_salt'] == null &&
          matchingAccounts.single['password_hash'] == null;
      if (matchingAccounts.isNotEmpty && !legacyAdmin) {
        throw const FormatException('Username sudah digunakan.');
      }
      final existingAdminId = legacyAdmin
          ? matchingAccounts.single['id_user']! as int
          : null;
      await _ensureUniqueAccount(
        transaction,
        username: trimmedUsername,
        email: trimmedEmail,
        exceptUserId: existingAdminId,
      );
      final className = await _className(transaction, classId);
      final values = <String, Object?>{
        'username': trimmedUsername,
        'name': trimmedName,
        'email': trimmedEmail,
        'role': role,
        'kelas_id': role == 'siswa' ? classId : null,
        'class_name': role == 'siswa' ? className : null,
        'foto_profil': null,
        'password_salt': base64Encode(salt),
        'password_hash': base64Encode(passwordHash),
        'last_online_login_at': DateTime.now().toUtc().toIso8601String(),
        'last_local_login_at': null,
        'token_expires_at': null,
      };
      final id =
          existingAdminId ??
          await transaction.insert('offline_accounts', values);
      if (existingAdminId != null) {
        await transaction.update(
          'offline_accounts',
          values,
          where: 'id_user = ?',
          whereArgs: [existingAdminId],
        );
      }
      return UserModel(
        idUser: id,
        name: trimmedName,
        username: trimmedUsername,
        email: trimmedEmail,
        role: role,
        classId: role == 'siswa' ? classId : null,
        className: role == 'siswa' ? className : null,
      );
    });
  }

  Future<List<UserModel>> listLocalAccounts() async {
    final db = await _database.database;
    final rows = await db.query(
      'offline_accounts',
      orderBy: 'name COLLATE NOCASE',
    );
    return rows
        .map(
          (row) => UserModel(
            idUser: row['id_user'] as int,
            name: row['name'] as String,
            username: row['username'] as String,
            email: row['email'] as String?,
            role: row['role'] as String,
            classId: row['kelas_id'] as int?,
            className: row['class_name'] as String?,
            profilePhotoPath: row['foto_profil'] as String?,
          ),
        )
        .toList(growable: false);
  }

  Future<UserModel> updateLocalAccount({
    required int userId,
    required String name,
    required String username,
    required String email,
    required String role,
    required int? classId,
    String? password,
  }) async {
    final trimmedName = name.trim();
    final trimmedUsername = username.trim();
    final trimmedEmail = email.trim().toLowerCase();
    if (userId < 1 ||
        trimmedName.isEmpty ||
        trimmedUsername.isEmpty ||
        trimmedUsername.contains(RegExp(r'\s')) ||
        !_isValidEmail(trimmedEmail) ||
        !const {'guru', 'siswa'}.contains(role)) {
      throw const FormatException('Data pengguna tidak valid.');
    }
    if (password != null && password.isNotEmpty && password.length < 6) {
      throw const FormatException('Password minimal 6 karakter.');
    }

    final salt = password == null || password.isEmpty ? null : _newSalt();
    final passwordHash = salt == null
        ? null
        : await _passwordHasher(password ?? '', salt);
    final db = await _database.database;
    return db.transaction((transaction) async {
      final existing = await transaction.query(
        'offline_accounts',
        where: 'id_user = ?',
        whereArgs: [userId],
        limit: 1,
      );
      if (existing.isEmpty) {
        throw const FormatException('Pengguna tidak ditemukan.');
      }
      await _ensureUniqueAccount(
        transaction,
        username: trimmedUsername,
        email: trimmedEmail,
        exceptUserId: userId,
      );
      final className = await _className(transaction, classId);
      final values = <String, Object?>{
        'name': trimmedName,
        'username': trimmedUsername,
        'email': trimmedEmail,
        'role': role,
        'kelas_id': role == 'siswa' ? classId : null,
        'class_name': role == 'siswa' ? className : null,
      };
      if (salt != null && passwordHash != null) {
        values['password_salt'] = base64Encode(salt);
        values['password_hash'] = base64Encode(passwordHash);
      }
      await transaction.update(
        'offline_accounts',
        values,
        where: 'id_user = ?',
        whereArgs: [userId],
      );
      return UserModel(
        idUser: userId,
        name: trimmedName,
        username: trimmedUsername,
        email: trimmedEmail,
        role: role,
        classId: role == 'siswa' ? classId : null,
        className: role == 'siswa' ? className : null,
        profilePhotoPath: existing.single['foto_profil'] as String?,
      );
    });
  }

  Future<void> deleteLocalAccount(int userId) async {
    final db = await _database.database;
    final count = await db.delete(
      'offline_accounts',
      where: 'id_user = ? AND role != ?',
      whereArgs: [userId, 'admin'],
    );
    if (count != 1) {
      throw const FormatException(
        'Akun tidak ditemukan atau akun Admin tidak dapat dihapus.',
      );
    }
  }

  Future<List<Map<String, Object?>>> listLocalClasses() async {
    final db = await _database.database;
    return db.query('local_classes', orderBy: 'nama COLLATE NOCASE');
  }

  Future<int> createLocalClass(String name) async {
    final normalizedName = name.trim();
    if (normalizedName.isEmpty || normalizedName.length > 100) {
      throw const FormatException(
        'Nama kelas wajib diisi dan maksimal 100 karakter.',
      );
    }
    final db = await _database.database;
    try {
      return await db.insert('local_classes', {'nama': normalizedName});
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const FormatException('Nama kelas sudah tersedia.');
      }
      rethrow;
    }
  }

  Future<void> updateLocalClass({
    required int classId,
    required String name,
  }) async {
    final normalizedName = name.trim();
    if (normalizedName.isEmpty || normalizedName.length > 100) {
      throw const FormatException(
        'Nama kelas wajib diisi dan maksimal 100 karakter.',
      );
    }
    final db = await _database.database;
    try {
      final count = await db.update(
        'local_classes',
        {'nama': normalizedName},
        where: 'id_kelas = ?',
        whereArgs: [classId],
      );
      if (count != 1) throw const FormatException('Kelas tidak ditemukan.');
      await db.update(
        'offline_accounts',
        {'class_name': normalizedName},
        where: 'kelas_id = ?',
        whereArgs: [classId],
      );
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const FormatException('Nama kelas sudah tersedia.');
      }
      rethrow;
    }
  }

  Future<void> deleteLocalClass(int classId) async {
    final db = await _database.database;
    final accounts = await db.query(
      'offline_accounts',
      columns: ['id_user'],
      where: 'kelas_id = ?',
      whereArgs: [classId],
      limit: 1,
    );
    if (accounts.isNotEmpty) {
      throw const FormatException(
        'Kelas tidak dapat dihapus karena masih digunakan siswa.',
      );
    }
    final count = await db.delete(
      'local_classes',
      where: 'id_kelas = ?',
      whereArgs: [classId],
    );
    if (count != 1) throw const FormatException('Kelas tidak ditemukan.');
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
      throw const FormatException('Username atau password salah.');
    }

    final account = accounts.single;
    final accountId = account['id_user'] as int;
    final savedSalt = account['password_salt'] as String?;
    final savedHash = account['password_hash'] as String?;
    var validPassword = false;
    if (savedSalt != null && savedHash != null) {
      validPassword = await _matchesPassword(password, savedSalt, savedHash);
    } else {
      final encodedCredential = await _readSecret(
        '$_credentialKeyPrefix$accountId',
      );
      if (encodedCredential != null) {
        final legacyCredential = _decodeCredential(encodedCredential);
        validPassword = _constantTimeEquals(
          await _passwordHasher(password, legacyCredential.salt),
          legacyCredential.hash,
        );
        if (validPassword) {
          await db.update(
            'offline_accounts',
            {
              'password_salt': base64Encode(legacyCredential.salt),
              'password_hash': base64Encode(legacyCredential.hash),
            },
            where: 'id_user = ?',
            whereArgs: [accountId],
          );
        }
      }
    }
    if (!validPassword) {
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
    required List<int> passwordSalt,
    required List<int> passwordHash,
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
      'password_salt': base64Encode(passwordSalt),
      'password_hash': base64Encode(passwordHash),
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

  static bool _isValidEmail(String email) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

  static Future<void> _ensureUniqueAccount(
    DatabaseExecutor database, {
    required String username,
    required String email,
    int? exceptUserId,
  }) async {
    final excludeCurrentAccount = exceptUserId == null
        ? ''
        : ' AND id_user != ?';
    final usernameRows = await database.query(
      'offline_accounts',
      columns: ['id_user'],
      where: 'username = ? COLLATE NOCASE$excludeCurrentAccount',
      whereArgs: [username, ?exceptUserId],
      limit: 1,
    );
    if (usernameRows.isNotEmpty) {
      throw const FormatException('Username sudah digunakan.');
    }
    final emailRows = await database.query(
      'offline_accounts',
      columns: ['id_user'],
      where: 'email = ? COLLATE NOCASE$excludeCurrentAccount',
      whereArgs: [email, ?exceptUserId],
      limit: 1,
    );
    if (emailRows.isNotEmpty) {
      throw const FormatException('Email sudah digunakan.');
    }
  }

  static Future<String?> _className(
    DatabaseExecutor database,
    int? classId,
  ) async {
    if (classId == null) return null;
    final classes = await database.query(
      'local_classes',
      columns: ['nama'],
      where: 'id_kelas = ?',
      whereArgs: [classId],
      limit: 1,
    );
    if (classes.isEmpty) {
      throw const FormatException('Kelas yang dipilih tidak ditemukan.');
    }
    return classes.single['nama'] as String;
  }

  Future<bool> _matchesPassword(
    String password,
    String encodedSalt,
    String encodedHash,
  ) async {
    try {
      return _constantTimeEquals(
        await _passwordHasher(password, base64Decode(encodedSalt)),
        base64Decode(encodedHash),
      );
    } on FormatException {
      return false;
    }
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
