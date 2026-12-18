import 'package:flutter/material.dart';

import 'services/local_persistence.dart';
import 'services/admin_data_service.dart';
import 'services/jurnal_service.dart';
import 'services/nama_profil_akun_service.dart';
import 'services/nama_profil_siswa_service.dart';
import 'services/offline_auth_service.dart';
import 'screens/auth/admin_setup_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/splash_screen.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeLocalPersistence();
  await OfflineAuthService.instance.importLegacyAccounts();
  await AdminDataService.initialize();
  await JurnalService.initialize();
  await NamaProfilSiswaService.inisialisasi();
  await NamaProfilAkunService.inisialisasi();
  final initialRoute = await OfflineAuthService.instance.hasAdminCredentials()
      ? '/login'
      : '/admin-setup';
  runApp(PKLTrackApp(initialRoute: initialRoute));
}

class PKLTrackApp extends StatelessWidget {
  const PKLTrackApp({this.initialRoute = '/login', super.key});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'PKLTrack',
      theme: AppTheme.lightTheme,
      initialRoute: initialRoute,
      routes: {
        '/login': (context) => const LoginScreen(),
        '/admin-setup': (context) => const AdminSetupScreen(),
        '/splash': (context) => const SplashScreen(),
      },
    );
  }
}
