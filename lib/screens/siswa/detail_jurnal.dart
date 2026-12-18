import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/jurnal_model.dart';
import '../../models/user_model.dart';
import '../../services/jurnal_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/jurnal_photo.dart';
import 'tambah_jurnal.dart';

class DetailJurnal extends StatelessWidget {
  const DetailJurnal({
    required this.date,
    required this.activity,
    required this.status,
    this.imagePath,
    this.imageBytes,
    this.user,
    this.jurnal,
    super.key,
  });

  final String date;
  final String activity;
  final String status;
  final String? imagePath;
  final Uint8List? imageBytes;
  final UserModel? user;
  final JurnalModel? jurnal;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detail Jurnal'),
        actions: [
          if (user?.role == 'siswa' &&
              jurnal?.localId != null &&
              jurnal?.status != 'Disetujui')
            IconButton(
              tooltip: 'Ubah jurnal',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final currentUser = user!;
                final currentJournal = jurnal!;
                final updated = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute<bool>(
                    builder: (_) =>
                        TambahJurnal(user: currentUser, jurnal: currentJournal),
                  ),
                );
                if (updated == true && context.mounted) {
                  await JurnalService.muatSemuaLokal();
                  if (context.mounted) Navigator.pop(context, true);
                }
              },
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(date, style: const TextStyle(color: AppTheme.muted)),
            const SizedBox(height: 12),
            Text(
              activity,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Text('Status: $status'),
            if (imagePath != null || imageBytes != null) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: JurnalPhoto(
                  imagePath: imagePath,
                  imageBytes: imageBytes,
                  height: 220,
                  width: double.infinity,
                  errorMessage: 'Foto dokumentasi tidak dapat ditampilkan.',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
