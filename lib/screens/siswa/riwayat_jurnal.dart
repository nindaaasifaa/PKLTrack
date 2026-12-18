import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/jurnal_model.dart';
import '../../models/user_model.dart';
import '../../services/jurnal_service.dart';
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
    return JurnalService.muatJurnalSiswaLokal(userId);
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
        onTap: () => unawaited(_openJournal(journal)),
      ),
    );
  }

  Future<void> _openJournal(JurnalModel journal) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => DetailJurnal(
          date: journal.date,
          activity: journal.activity,
          status: journal.status,
          imagePath: journal.imagePath,
          imageBytes: journal.imageBytes,
          user: widget.user,
          jurnal: journal,
        ),
      ),
    );
    if (updated == true && mounted) {
      setState(() => _journalsFuture = _loadJournals());
    }
  }
}
