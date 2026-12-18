import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/foto_profil_service.dart';
import 'package:flutter_application_1/widgets/profile_widgets.dart';

void main() {
  testWidgets('avatar menampilkan foto lokal dari memori', (tester) async {
    FotoProfilService.fotoBytes.value = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jfS8AAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ProfilePhotoAvatar(
            radius: 24,
            fallbackColor: Colors.blue,
            iconSize: 24,
          ),
        ),
      ),
    );
    expect(
      tester.widget<CircleAvatar>(find.byType(CircleAvatar)).backgroundImage,
      isA<MemoryImage>(),
    );
    FotoProfilService.fotoBytes.value = null;
  });
}
