import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class JurnalPhoto extends StatelessWidget {
  const JurnalPhoto({
    required this.imagePath,
    required this.height,
    required this.errorMessage,
    this.width,
    this.imageBytes,
    this.fit = BoxFit.cover,
    this.errorBuilder,
    super.key,
  });

  final String? imagePath;
  final Uint8List? imageBytes;
  final double height;
  final double? width;
  final BoxFit fit;
  final String errorMessage;
  final ImageErrorWidgetBuilder? errorBuilder;

  Widget _buildError(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) {
    return errorBuilder?.call(context, error, stackTrace) ?? Text(errorMessage);
  }

  @override
  Widget build(BuildContext context) {
    if (imageBytes != null) {
      return Image.memory(
        imageBytes!,
        height: height,
        width: width,
        fit: fit,
        errorBuilder: _buildError,
      );
    }

    final path = imagePath?.trim();
    if (path == null || path.isEmpty) {
      return _buildError(
        context,
        ArgumentError('Foto jurnal tidak tersedia'),
        null,
      );
    }

    final uri = Uri.tryParse(path);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.hasAuthority &&
        uri.host.isNotEmpty) {
      return Image.network(
        uri.toString(),
        height: height,
        width: width,
        fit: fit,
        errorBuilder: _buildError,
      );
    }

    if (kIsWeb) {
      return _buildError(
        context,
        FormatException('Foto lokal pada Web harus dimuat sebagai bytes.'),
        null,
      );
    }

    return Image.file(
      File(path),
      height: height,
      width: width,
      fit: fit,
      errorBuilder: _buildError,
    );
  }
}
