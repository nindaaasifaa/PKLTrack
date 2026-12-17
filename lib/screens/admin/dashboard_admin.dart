import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../services/admin_data_service.dart';
import '../../services/admin_user_service.dart';
import '../../services/foto_profil_service.dart';
import '../../services/jurnal_service.dart';
import '../../services/nama_profil_akun_service.dart';
import '../../theme/app_theme.dart';
import 'jurnal_admin.dart';
import 'kelola_kelas.dart';
import 'kelola_user.dart';
import 'laporan_admin.dart';
import 'profil_admin.dart';
import 'statistik_admin.dart';

class DashboardAdmin extends StatefulWidget {
  const DashboardAdmin({required this.user, super.key});

  final UserModel user;

  @override
  State<DashboardAdmin> createState() => _DashboardAdminState();
}

class _DashboardAdminState extends State<DashboardAdmin> {
  static const Color _blue = AppTheme.accent;
  late final Future<List<UserModel>> _usersFuture;

  @override
  void initState() {
    super.initState();
    unawaited(FotoProfilService.bindUser(widget.user));
    final token = widget.user.authToken;
    _usersFuture = token == null || token.isEmpty
        ? Future.error(
            const FormatException(
              'Sesi Admin tidak tersedia. Silakan login kembali.',
            ),
          )
        : AdminUserService.listUsers(token);
  }

  @override
  Widget build(BuildContext context) {
    final summary = [
      ('User', _userCountValue(), Icons.people_outline),
      ('Kelas', Text('${AdminDataService.kelas.length}'), Icons.class_outlined),
      (
        'Jurnal',
        Text('${JurnalService.semuaJurnal.length}'),
        Icons.menu_book_outlined,
      ),
    ];

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: const Text('Dashboard Admin'),
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.onPrimary,
        actions: [
          IconButton(
            tooltip: 'Profil',
            onPressed: () => _open(context, ProfilAdmin(user: widget.user)),
            icon: const Icon(Icons.person_outline),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ValueListenableBuilder<String>(
            valueListenable: NamaProfilAkunService.untukRole(widget.user.role),
            builder: (context, name, _) => Text(
              'Halo, $name',
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Admin / Staf TIK',
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 20),
          Row(
            children: summary
                .map(
                  (item) => Expanded(
                    child: Container(
                      margin: EdgeInsets.only(
                        right: item == summary.last ? 0 : 8,
                      ),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(item.$3, color: _blue),
                          const SizedBox(height: 10),
                          DefaultTextStyle(
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                            child: item.$2,
                          ),
                          Text(
                            item.$1,
                            style: const TextStyle(color: AppTheme.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 24),
          _MenuRow(
            icon: Icons.people_outline,
            title: 'Kelola User',
            onTap: () => _openUserManagement(context),
          ),
          _MenuRow(
            icon: Icons.class_outlined,
            title: 'Kelola Kelas',
            onTap: () => _open(
              context,
              KelolaKelas(adminToken: widget.user.authToken ?? ''),
            ),
          ),
          _MenuRow(
            icon: Icons.menu_book_outlined,
            title: 'Data Jurnal',
            onTap: () => _open(context, const JurnalAdmin()),
          ),
          _MenuRow(
            icon: Icons.bar_chart_outlined,
            title: 'Statistik',
            onTap: () => _open(context, const StatistikAdmin()),
          ),
          _MenuRow(
            icon: Icons.description_outlined,
            title: 'Laporan',
            onTap: () => _open(context, const LaporanAdmin()),
          ),
          _MenuRow(
            icon: Icons.person_outline,
            title: 'Profil',
            onTap: () => _open(context, ProfilAdmin(user: widget.user)),
          ),
          _MenuRow(
            icon: Icons.logout,
            title: 'Logout',
            onTap: () => ProfilAdmin.konfirmasiLogout(context),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }

  Widget _userCountValue() => FutureBuilder<List<UserModel>>(
    future: _usersFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Tooltip(
          message: snapshot.error.toString(),
          child: Text(
            '!',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      }
      return Text('${snapshot.data!.length}');
    },
  );

  void _openUserManagement(BuildContext context) {
    final token = widget.user.authToken;
    if (token == null || token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sesi Admin tidak tersedia. Silakan login kembali.'),
        ),
      );
      return;
    }
    _open(context, KelolaUser(adminToken: token));
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    color: AppTheme.surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
      side: const BorderSide(color: AppTheme.outline),
    ),
    child: ListTile(
      leading: Icon(icon, color: AppTheme.accent),
      title: Text(title),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}
