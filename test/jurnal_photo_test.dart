import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/widgets/jurnal_photo.dart';

void main() {
  testWidgets('photo bytes use Image.memory', (tester) async {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    await tester.pumpWidget(
      MaterialApp(
        home: JurnalPhoto(
          imagePath: null,
          imageBytes: bytes,
          height: 100,
          width: 100,
          errorMessage: 'Foto tidak tersedia',
        ),
      ),
    );

    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
  });

  testWidgets('server photo URLs never issue network image requests', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: JurnalPhoto(
          imagePath: 'http://localhost/pkltrack_api/uploads/jurnal/foto.jpg',
          height: 100,
          width: 100,
          errorMessage: 'Foto tidak tersedia',
        ),
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.text('Foto tidak tersedia'), findsOneWidget);
  });

  testWidgets('local paths are not passed to Image.file on Web', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: JurnalPhoto(
          imagePath: r'C:\temp\foto.jpg',
          height: 100,
          width: 100,
          errorMessage: 'Foto tidak tersedia',
        ),
      ),
    );

    if (kIsWeb) {
      expect(find.byType(Image), findsNothing);
      expect(find.text('Foto tidak tersedia'), findsOneWidget);
    } else {
      expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
    }
  });
}
