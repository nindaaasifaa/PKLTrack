import 'package:flutter/material.dart';

import '../../models/jurnal_model.dart';
import '../../models/user_model.dart';
import '../../services/api_exceptions.dart';
import '../../services/jurnal_service.dart';
import '../../services/jurnal_sync_service.dart';
import '../../theme/app_theme.dart';
import 'detail_jurnal.dart';

class RiwayatJurnal extends StatefulWidget {
  const RiwayatJurnal({required this.user, super.key});

  final UserModel user;

  @override
  State<RiwayatJurnal> createState() => _RiwayatJurnalState();
}

class _RiwayatJurnalState extends State<RiwayatJurnal> {
  late Future<List<JurnalModel>> _journalsFuture;

  @override
  void initState() {
    super.initState();
    _journalsFuture = _loadJournals();
  }

  Future<List<JurnalModel>> _loadJournals() async {
    final userId = widget.user.idUser;
    if (userId == null) {
      throw const FormatException('Identitas akun tidak tersedia.');
    }
    final token = widget.user.authToken;
    try {
      if (token != null && token.isNotEmpty) {
        await JurnalSyncService.instance.syncForUser(
          userId: userId,
          token: token,
        );
      }
      return await JurnalService.muatJurnalSiswa(userId: userId, token: token);
    } on ApiUnavailableException catch (error) {
      _showOfflineMessage(error.message);
      return JurnalService.muatJurnalSiswaLokal(userId);
    } on FormatException catch (error) {
      _showOfflineMessage(error.message);
      return JurnalService.muatJurnalSiswaLokal(userId);
    }
  }

  void _showOfflineMessage(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Menampilkan jurnal tersimpan pada perangkat. $message',
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.primary,
        foregroundColor: AppTheme.onPrimary,
        title: const Text('Riwayat Jurnal'),
      ),
      body: FutureBuilder<List<JurnalModel>>(
        future: _journalsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Riwayat jurnal gagal dimuat: ${snapshot.error}'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final journals = snapshot.data!;
          if (journals.isEmpty) {
            return const Center(child: Text('Belum ada jurnal.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: journals.length,
            itemBuilder: (context, index) =>
                _buildJournalCard(context, journals[index]),
          );
        },
      ),
    );
  }

  Widget _buildJournalCard(BuildContext context, JurnalModel journal) {
    final statusColor = switch (journal.status) {
      'Disetujui' => Colors.green.shade700,
      'Ditolak' => Colors.red.shade700,
      _ => Colors.orange.shade800,
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: AppTheme.surface,
      elevation: 0,
      child: ListTile(
        title: Text(journal.activity),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${journal.date}  •  ${journal.status}'),
        ),
        trailing: Icon(Icons.chevron_right, color: statusColor),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => DetailJurnal(
                date: journal.date,
                activity: journal.activity,
                status: journal.status,
                imagePath: journal.imagePath,
                imageBytes: journal.imageBytes,
              ),
            ),
          );
        },
      ),
    );
  }
}
