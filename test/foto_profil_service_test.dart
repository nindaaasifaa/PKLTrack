import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/foto_profil_service.dart';
import 'package:flutter_application_1/services/login_service.dart';

import 'support/fake_pkltrack_api.dart';

void main() {
  late FakePklTrackApi api;

  setUp(() {
    api = FakePklTrackApi();
    ApiConfig.client = api.createClient();
  });

  tearDown(ApiConfig.resetClient);

  test(
    'profil terbaru memuat foto milik masing-masing role dari API',
    () async {
      const photoPaths = {
        'siswa': 'uploads/profil/siswa-test.jpg',
        'guru': 'uploads/profil/guru-test.jpg',
        'admin': 'uploads/profil/admin-test.jpg',
      };
      const passwords = {
        'siswa': '123456',
        'guru': 'guru123',
        'admin': 'admin123',
      };
      for (final entry in photoPaths.entries) {
        api.setProfilePhotoPath(entry.key, entry.value);
      }

      for (final entry in photoPaths.entries) {
        final authenticatedUser = await LoginService.login(
          username: entry.key,
          password: passwords[entry.key]!,
        );
        final refreshedUser = await FotoProfilService.muatProfilTerbaru(
          authenticatedUser,
        );

        expect(refreshedUser.profilePhotoPath, entry.value);
        expect(FotoProfilService.fotoPath.value, entry.value);
        expect(
          FotoProfilService.photoUri(entry.value).toString(),
          endsWith('/pkltrack_api/${entry.value}'),
        );
      }
    },
  );
}
