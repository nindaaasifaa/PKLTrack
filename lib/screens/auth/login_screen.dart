import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/user_model.dart';
import '../../services/api_exceptions.dart';
import '../../services/foto_profil_service.dart';
import '../../services/login_service.dart';
import '../../services/nama_profil_akun_service.dart';
import '../../services/nama_profil_siswa_service.dart';
import '../../services/offline_auth_service.dart';
import '../../theme/app_theme.dart';
import '../admin/dashboard_admin.dart';
import '../guru/dashboard_guru.dart';
import '../siswa/dashboard_siswa.dart';
import 'register_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController usernameController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  bool isPasswordVisible = false;
  bool _isLoggingIn = false;

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    final username = usernameController.text.trim();
    final password = passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Username dan password wajib diisi')),
      );
      return;
    }

    setState(() => _isLoggingIn = true);
    try {
      UserModel user;
      try {
        final authenticatedUser = await LoginService.login(
          username: username,
          password: password,
        );
        var offlineLoginPrepared = false;
        try {
          await OfflineAuthService.instance.rememberSuccessfulOnlineLogin(
            user: authenticatedUser,
            password: password,
          );
          offlineLoginPrepared = true;
        } on OfflineAuthStorageException catch (error) {
          if (mounted) _showLoginError(error.message);
        }
        try {
          user = await FotoProfilService.muatProfilTerbaru(authenticatedUser);
        } on ApiUnavailableException {
          user = authenticatedUser;
        }
        if (offlineLoginPrepared) {
          await OfflineAuthService.instance.updateCachedAccountProfile(user);
        }
      } on ApiUnavailableException {
        user = await OfflineAuthService.instance.loginOffline(
          username: username,
          password: password,
        );
      }
      if (!mounted) return;
      await FotoProfilService.bindUser(user);
      if (!mounted) return;

      switch (user.role) {
        case 'siswa':
          NamaProfilSiswaService.nama.value = user.name;
          NamaProfilSiswaService.username.value = user.username;
        case 'guru':
          NamaProfilAkunService.untukRole('guru').value = user.name;
          NamaProfilAkunService.usernameUntukRole('guru').value = user.username;
        case 'admin':
          NamaProfilAkunService.untukRole('admin').value = user.name;
          NamaProfilAkunService.usernameUntukRole('admin').value =
              user.username;
      }

      final dashboard = _dashboardForUser(user);
      if (dashboard == null) {
        _showLoginError('Dashboard untuk role ini belum tersedia');
        return;
      }

      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => dashboard),
      );
    } on ApiUnavailableException catch (error) {
      if (!mounted) return;
      _showLoginError(error.message);
    } on FormatException catch (error) {
      if (!mounted) return;
      _showLoginError(error.message);
    } on OfflineAuthStorageException catch (error) {
      if (!mounted) return;
      _showLoginError(error.message);
    } catch (_) {
      if (!mounted) return;
      _showLoginError('Login gagal. Periksa respons server.');
    } finally {
      if (mounted) setState(() => _isLoggingIn = false);
    }
  }

  void _showLoginError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openRegister() async {
    final username = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(builder: (_) => const RegisterScreen()),
    );
    if (username != null && mounted) {
      usernameController.text = username;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pendaftaran berhasil. Silakan masuk dengan akun baru.',
          ),
        ),
      );
    }
  }

  Widget? _dashboardForUser(UserModel user) {
    switch (user.role) {
      case 'siswa':
        return DashboardSiswa(user: user);
      case 'guru':
        return DashboardGuru(user: user);
      case 'admin':
        return DashboardAdmin(user: user);
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarIconBrightness: Brightness.dark,
          statusBarBrightness: Brightness.light,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  // Logo
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(
                      Icons.menu_book_rounded,
                      color: AppTheme.onPrimary,
                      size: 42,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Judul
                  const Text(
                    'PKLTrack',
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accent,
                    ),
                  ),

                  const SizedBox(height: 8),

                  const Text(
                    'Jurnal Kegiatan PKL Siswa',
                    style: TextStyle(fontSize: 15, color: AppTheme.muted),
                  ),

                  const SizedBox(height: 40),

                  // Username
                  TextField(
                    controller: usernameController,
                    decoration: InputDecoration(
                      labelText: 'Username',
                      hintText: 'Masukkan username',
                      prefixIcon: const Icon(Icons.person_outline),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      filled: true,
                      fillColor: AppTheme.surface,
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Password
                  TextField(
                    controller: passwordController,
                    obscureText: !isPasswordVisible,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      hintText: 'Masukkan password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(
                          isPasswordVisible
                              ? Icons.visibility
                              : Icons.visibility_off,
                        ),
                        onPressed: () {
                          setState(() {
                            isPasswordVisible = !isPasswordVisible;
                          });
                        },
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      filled: true,
                      fillColor: AppTheme.surface,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Tombol Login
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _isLoggingIn ? null : login,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: AppTheme.onPrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isLoggingIn
                          ? const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'LOGIN',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _openRegister,
                      icon: const Icon(Icons.person_add_alt_1_outlined),
                      label: const Text(
                        'Belum punya akun? Daftar di sini',
                        textAlign: TextAlign.center,
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.accent,
                        side: const BorderSide(color: AppTheme.outline),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  const Text(
                    'PKLTrack - Jurnal Kegiatan PKL Siswa',
                    style: TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
