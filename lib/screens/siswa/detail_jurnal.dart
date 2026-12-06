import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class DetailJurnal extends StatelessWidget {
  const DetailJurnal({
    required this.date,
    required this.activity,
    required this.status,
    this.imagePath,
    super.key,
  });

  final String date;
  final String activity;
  final String status;
  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Jurnal')),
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
            if (imagePath != null) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: kIsWeb || imagePath!.startsWith('http')
                    ? Image.network(
                        imagePath!,
                        height: 220,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Text(
                          'Foto dokumentasi tidak dapat ditampilkan.',
                        ),
                      )
                    : Image.file(
                        File(imagePath!),
                        height: 220,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Text(
                          'Foto dokumentasi tidak dapat ditampilkan.',
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
