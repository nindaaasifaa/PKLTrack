import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/models/user_model.dart';
import 'package:flutter_application_1/screens/admin/dashboard_admin.dart';
import 'package:flutter_application_1/screens/auth/login_screen.dart';
import 'package:flutter_application_1/screens/guru/dashboard_guru.dart';
import 'package:flutter_application_1/screens/siswa/dashboard_siswa.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/local_persistence_sqlite.dart';
import 'package:flutter_application_1/services/offline_auth_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temporaryDirectory;
  late LocalDatabase database;
  late _MemorySecureStore secureStore;
  late OfflineAuthService originalOfflineAuthService;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    originalOfflineAuthService = OfflineAuthService.instance;
  });

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'pkltrack-offline-login-widget-',
    );
    database = LocalDatabase.forTesting(
      factory: databaseFactoryFfi,
      databasePath: path.join(temporaryDirectory.path, 'test.db'),
    );
    secureStore = _MemorySecureStore();
    OfflineAuthService.instance = OfflineAuthService(
      database: database,
      secureStore: secureStore,
      platformSupportsOfflineLogin: () => true,
      passwordHasher: _testPasswordHasher,
    );
    ApiConfig.client = MockClient(
      (_) async => throw http.ClientException('offline'),
    );
  });

  tearDown(() async {
    OfflineAuthService.instance = originalOfflineAuthService;
    ApiConfig.resetClient();
    await database.close();
    await temporaryDirectory.delete(recursive: true);
  });

  for (final account in [
    (
      id: 41,
      username: 'siswa.offline',
      role: 'siswa',
      dashboardType: DashboardSiswa,
    ),
    (
      id: 42,
      username: 'guru.offline',
      role: 'guru',
      dashboardType: DashboardGuru,
    ),
    (
      id: 43,
      username: 'admin.offline',
      role: 'admin',
      dashboardType: DashboardAdmin,
    ),
  ]) {
    testWidgets('login offline membuka dashboard ${account.role}', (
      tester,
    ) async {
      await tester.runAsync(
        () => _rememberAccount(account.id, account.username, account.role),
      );
      await _enterLogin(
        tester,
        account.username,
        'password-${account.role}',
        completion: find.byType(account.dashboardType),
      );

      expect(find.byType(account.dashboardType), findsOneWidget);
    });
  }

  testWidgets(
    'kredensial server yang ditolak tidak menggunakan fallback offline',
    (tester) async {
      await tester.runAsync(() => _rememberAccount(44, 'guru.ditolak', 'guru'));
      ApiConfig.client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'status': false,
            'pesan': 'Username atau password salah.',
          }),
          401,
        ),
      );

      await _enterLogin(
        tester,
        'guru.ditolak',
        'password-guru',
        completion: find.text('Username atau password salah.'),
      );

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(DashboardGuru), findsNothing);
      expect(find.text('Username atau password salah.'), findsOneWidget);
    },
  );
}

Future<void> _rememberAccount(int id, String username, String role) async {
  await OfflineAuthService.instance.rememberSuccessfulOnlineLogin(
    user: UserModel(
      idUser: id,
      name: 'Pengguna ${role.toUpperCase()}',
      username: username,
      role: role,
      authToken: _tokenWithExpiry(
        DateTime.now().toUtc().add(const Duration(minutes: 20)),
      ),
    ),
    password: 'password-$role',
  );
}

Future<void> _enterLogin(
  WidgetTester tester,
  String username,
  String password, {
  required Finder completion,
}) async {
  await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, username);
  await tester.enterText(find.byType(TextField).last, password);
  await tester.tap(find.text('LOGIN'));
  await tester.pump();
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (completion.evaluate().isNotEmpty) return;
  }
  fail('Login flow did not reach the expected state.');
}

String _tokenWithExpiry(DateTime expiry) {
  String encode(Map<String, Object> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');

  return '${encode({'alg': 'HS256'})}.'
      '${encode({'exp': expiry.millisecondsSinceEpoch ~/ 1000})}.signature';
}

class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

Future<List<int>> _testPasswordHasher(String password, List<int> salt) async =>
    utf8.encode('$password:${base64Encode(salt)}');
