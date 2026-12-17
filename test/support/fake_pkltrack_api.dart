import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakePklTrackApi {
  int _nextId = 4;
  int _nextJournalId = 10;
  int _nextClassId = 3;
  final Map<int, Map<String, dynamic>> _validations = {};
  final List<Map<String, dynamic>> _classes = [
    {'id_kelas': 1, 'nama': 'X RPL 1'},
    {'id_kelas': 2, 'nama': 'XI RPL 1'},
  ];
  final List<Map<String, dynamic>> _journals = [
    {
      'id_jurnal': 1,
      'id_user': 1,
      'tanggal': '2026-09-30',
      'kegiatan': 'Membantu pemeriksaan perangkat komputer',
      'foto': null,
      'status': 'pending',
      'studentName': 'Siswa RPL 1',
      'kelas_id': 1,
      'className': 'RPL',
    },
    {
      'id_jurnal': 2,
      'id_user': 5,
      'tanggal': '2026-09-29',
      'kegiatan': 'Merapikan dokumentasi kegiatan kantor',
      'foto': null,
      'status': 'disetujui',
      'studentName': 'Siswa RPL 2',
      'kelas_id': 1,
      'className': 'RPL',
    },
    {
      'id_jurnal': 3,
      'id_user': 6,
      'tanggal': '2026-09-28',
      'kegiatan': 'Mempelajari prosedur pelayanan pelanggan',
      'foto': null,
      'status': 'ditolak',
      'studentName': 'Siswa TKJ 1',
      'kelas_id': 2,
      'className': 'TKJ',
    },
  ];
  final Map<String, _FakeAccount> _accounts = {
    'siswa': _FakeAccount(
      id: 1,
      name: 'Siswa',
      username: 'siswa',
      email: 'siswa@example.test',
      password: '123456',
      role: 'siswa',
      classId: 1,
      className: 'RPL',
    ),
    'guru': _FakeAccount(
      id: 2,
      name: 'Guru',
      username: 'guru',
      email: 'guru@example.test',
      password: 'guru123',
      role: 'guru',
    ),
    'admin': _FakeAccount(
      id: 3,
      name: 'Admin PKL',
      username: 'admin',
      email: 'admin@example.test',
      password: 'admin123',
      role: 'admin',
    ),
  };

  int get validationCount => _validations.length;

  http.Client createClient() => MockClient(_handle);

  Future<http.Response> _handle(http.Request request) async {
    switch (request.url.path) {
      case '/pkltrack_api/api/login.php':
        return _login(request);
      case '/pkltrack_api/api/profil.php':
        return _profile(request);
      case '/pkltrack_api/api/register.php':
        return _register(request);
      case '/pkltrack_api/api/jurnal.php':
        return _journalsApi(request);
      case '/pkltrack_api/api/validasi.php':
        return _validationApi(request);
      case '/pkltrack_api/api/kelas.php':
        return _classesApi(request);
      case '/pkltrack_api/api/admin/classes.php':
        return _adminClasses(request);
      case '/pkltrack_api/api/admin/users.php':
        return _adminUsers(request);
      default:
        return _failure(404, 'Endpoint tidak ditemukan.');
    }
  }

  http.Response _login(http.Request request) {
    final body = request.bodyFields;
    final username = body['username']?.trim().toLowerCase() ?? '';
    final password = body['password'] ?? '';
    final account = _accounts[username];
    if (account == null || account.password != password) {
      return _failure(401, 'Username atau password salah');
    }

    final data = account.toJson();
    data['access_token'] = 'fake-${account.role}-token-${account.id}';
    return _success(data);
  }

  http.Response _profile(http.Request request) {
    final account = _accountForToken(request);
    if (account == null) return _unauthorized();

    final data = account.toJson()..remove('password');
    return _success(data);
  }

  _FakeAccount? _accountForToken(http.Request request) {
    final authorization = request.headers['authorization'] ?? '';
    final token = authorization.startsWith('Bearer ')
        ? authorization.substring('Bearer '.length)
        : '';
    final accountRole = _roleFromToken(token);
    if (accountRole == null) return null;

    final tokenParts = token.split('-');
    final tokenId = tokenParts.length == 4
        ? int.tryParse(tokenParts.last)
        : null;
    if (tokenId != null) return _accountById(tokenId);

    for (final account in _accounts.values) {
      if (account.role == accountRole) return account;
    }
    return null;
  }

  String? _roleFromToken(String token) {
    for (final role in ['siswa', 'guru', 'admin']) {
      if (token == 'fake-$role-token' ||
          RegExp('^fake-$role-token-[0-9]+\$').hasMatch(token)) {
        return role;
      }
    }
    return null;
  }

  void setProfilePhotoPath(String username, String? path) {
    final account = _accounts[username.toLowerCase()];
    if (account == null) throw ArgumentError.value(username, 'username');
    account.profilePhotoPath = path;
  }

  http.Response _journalsApi(http.Request request) {
    final authorization = request.headers['authorization'] ?? '';
    final token = authorization.startsWith('Bearer ')
        ? authorization.substring('Bearer '.length)
        : '';
    final role = _roleFromToken(token);
    if (role == null) return _unauthorized();

    if (request.method == 'GET') {
      final journals = role == 'siswa'
          ? _journals.where((journal) => journal['id_user'] == 1).toList()
          : _journals;
      return _success(
        journals.map((journal) {
          final validation = _validations[journal['id_jurnal']];
          return {...journal, 'komentar': validation?['komentar']};
        }).toList(),
      );
    }

    if (request.method != 'POST' || role != 'siswa') {
      return _failure(403, 'Akses jurnal tidak diizinkan.');
    }
    if (!request.headers['content-type']!.startsWith('multipart/form-data;')) {
      return _failure(400, 'Request harus multipart/form-data.');
    }
    if (!request.body.contains('name="foto"') ||
        !request.body.contains('name="kelas_id"') ||
        !request.body.contains('name="client_request_id"')) {
      return _failure(400, 'Data multipart jurnal tidak lengkap.');
    }
    final created = {
      'id_jurnal': _nextJournalId++,
      'id_user': 1,
      'tanggal': '2026-12-06',
      'kegiatan': 'Jurnal dari API',
      'foto': 'jurnal-uji.jpg',
      'status': 'pending',
      'studentName': 'Siswa',
      'kelas_id': 1,
      'className': 'RPL',
    };
    _journals.insert(0, created);
    return _success(created, statusCode: 201);
  }

  http.Response _validationApi(http.Request request) {
    final account = _accountForToken(request);
    if (account == null || account.role != 'guru') return _unauthorized();
    if (request.method != 'POST') {
      return _failure(405, 'Metode request tidak diizinkan.');
    }

    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final journalId = body['id_jurnal'] as int?;
    final teacherId = body['id_guru'] as int?;
    final status = body['status'] as String?;
    final comment = body['komentar'] as String?;
    Map<String, dynamic>? journal;
    for (final candidate in _journals) {
      if (candidate['id_jurnal'] == journalId) {
        journal = candidate;
        break;
      }
    }
    if (journal == null ||
        teacherId != account.id ||
        !const {'disetujui', 'ditolak'}.contains(status) ||
        comment == null) {
      return _failure(400, 'Data validasi tidak valid.');
    }

    final validation = {
      'id_jurnal': journalId,
      'id_guru': teacherId,
      'status': status,
      'komentar': comment,
    };
    _validations[journalId!] = validation;
    journal['status'] = status;
    return _success(validation);
  }

  http.Response _classesApi(http.Request request) {
    final authorization = request.headers['authorization'] ?? '';
    final token = authorization.startsWith('Bearer ')
        ? authorization.substring('Bearer '.length)
        : '';
    if (token == 'fake-unassigned-siswa-token') return _success([]);
    return switch (_roleFromToken(token)) {
      'siswa' => _success([
        {'id_kelas': 1, 'nama': 'RPL'},
      ]),
      _ => _unauthorized(),
    };
  }

  http.Response _register(http.Request request) {
    final body = request.bodyFields;
    final role = body['role'] ?? '';
    if (role != 'siswa' && role != 'guru') {
      return _failure(403, 'Pendaftaran publik hanya untuk Siswa atau Guru.');
    }
    final username = body['username']?.trim() ?? '';
    final email = body['email']?.trim().toLowerCase() ?? '';
    if (_accounts.values.any(
      (account) =>
          account.username.toLowerCase() == username.toLowerCase() ||
          account.email.toLowerCase() == email,
    )) {
      return _failure(409, 'Username atau email sudah digunakan.');
    }

    final account = _FakeAccount(
      id: _nextId++,
      name: body['nama']?.trim() ?? '',
      username: username,
      email: email,
      password: body['password'] ?? '',
      role: role,
    );
    _accounts[username.toLowerCase()] = account;
    return _success(account.toJson()..remove('password'), statusCode: 201);
  }

  http.Response _adminUsers(http.Request request) {
    if (!_isAdmin(request)) return _unauthorized();
    switch (request.method) {
      case 'GET':
        return _success(
          _accounts.values.map((account) => account.toJson()).toList(),
        );
      case 'POST':
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (body['role'] != 'siswa' && body['role'] != 'guru') {
          return _failure(
            403,
            'Admin hanya dapat menambahkan akun Siswa atau Guru.',
          );
        }
        if (body['role'] == 'siswa' && body['kelas_id'] == null) {
          return _failure(400, 'Siswa wajib memilih kelas.');
        }
        final account = _fromBody(body);
        if (_isDuplicate(account)) {
          return _failure(409, 'Username atau email sudah digunakan.');
        }
        account.id = _nextId++;
        _accounts[account.username.toLowerCase()] = account;
        return _success(account.toJson()..remove('password'), statusCode: 201);
      case 'PATCH':
        final id = int.tryParse(request.url.queryParameters['id_user'] ?? '');
        final existing = _accountById(id);
        if (existing == null) return _failure(404, 'Pengguna tidak ditemukan.');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final updated = _fromBody(body);
        updated.id = existing.id;
        if (_isDuplicate(updated, exceptId: existing.id)) {
          return _failure(409, 'Username atau email sudah digunakan.');
        }
        _accounts.remove(existing.username.toLowerCase());
        _accounts[updated.username.toLowerCase()] = updated;
        return _success(updated.toJson()..remove('password'));
      case 'DELETE':
        final id = int.tryParse(request.url.queryParameters['id_user'] ?? '');
        final existing = _accountById(id);
        if (existing == null) return _failure(404, 'Pengguna tidak ditemukan.');
        _accounts.remove(existing.username.toLowerCase());
        return _success(null);
      default:
        return _failure(405, 'Metode request tidak diizinkan.');
    }
  }

  http.Response _adminClasses(http.Request request) {
    if (!_isAdmin(request)) return _unauthorized();
    if (request.method == 'GET') return _success(_classes);
    if (request.method != 'POST') {
      return _failure(405, 'Metode request tidak diizinkan.');
    }

    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final name = body['nama']?.toString().trim() ?? '';
    if (name.isEmpty || name.length > 100) {
      return _failure(400, 'Nama kelas tidak valid.');
    }
    if (_classes.any(
      (item) => item['nama'].toString().toLowerCase() == name.toLowerCase(),
    )) {
      return _failure(409, 'Nama kelas sudah tersedia.');
    }

    final created = {'id_kelas': _nextClassId++, 'nama': name};
    _classes.add(created);
    return _success(created, statusCode: 201);
  }

  _FakeAccount _fromBody(Map<String, dynamic> body) {
    final role = body['role']?.toString() ?? '';
    final classId = role == 'siswa' ? body['kelas_id'] as int? : null;
    return _FakeAccount(
      id: 0,
      name: body['nama']?.toString() ?? '',
      username: body['username']?.toString() ?? '',
      email: body['email']?.toString() ?? '',
      password: body['password']?.toString() ?? '',
      role: role,
      classId: classId,
      className: switch (classId) {
        1 => 'X RPL 1',
        2 => 'XI RPL 1',
        _ => null,
      },
    );
  }

  _FakeAccount? _accountById(int? id) {
    for (final account in _accounts.values) {
      if (account.id == id) return account;
    }
    return null;
  }

  bool _isDuplicate(_FakeAccount candidate, {int? exceptId}) =>
      _accounts.values.any(
        (account) =>
            account.id != exceptId &&
            (account.username.toLowerCase() ==
                    candidate.username.toLowerCase() ||
                account.email.toLowerCase() == candidate.email.toLowerCase()),
      );

  bool _isAdmin(http.Request request) {
    final authorization = request.headers['authorization'] ?? '';
    final token = authorization.startsWith('Bearer ')
        ? authorization.substring('Bearer '.length)
        : '';
    return _roleFromToken(token) == 'admin';
  }

  http.Response _unauthorized() => _failure(401, 'Token Admin diperlukan.');

  http.Response _success(dynamic data, {int statusCode = 200}) => http.Response(
    jsonEncode({'status': true, 'pesan': 'OK', 'data': data}),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );

  http.Response _failure(int statusCode, String message) => http.Response(
    jsonEncode({'status': false, 'pesan': message}),
    statusCode,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

class _FakeAccount {
  _FakeAccount({
    required this.id,
    required this.name,
    required this.username,
    required this.email,
    required this.password,
    required this.role,
    this.classId,
    this.className,
  });

  int id;
  final String name;
  final String username;
  final String email;
  final String password;
  final String role;
  final int? classId;
  final String? className;
  String? profilePhotoPath;

  Map<String, dynamic> toJson() => {
    'id_user': id,
    'nama': name,
    'username': username,
    'email': email,
    'role': role,
    'kelas_id': classId,
    'className': className,
    'password': password,
    'foto_profil': profilePhotoPath,
  };
}
