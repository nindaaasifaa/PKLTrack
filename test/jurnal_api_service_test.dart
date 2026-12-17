import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/services/api_config.dart';
import 'package:flutter_application_1/services/jurnal_api_service.dart';

import 'support/fake_pkltrack_api.dart';

void main() {
  setUp(() {
    ApiConfig.client = FakePklTrackApi().createClient();
  });
  tearDown(ApiConfig.resetClient);

  test('siswa memuat kelas yang ditetapkan pada akunnya dari API', () async {
    final classes = await JurnalApiService.listClasses(
      token: 'fake-siswa-token',
    );

    expect(classes, hasLength(1));
    expect(classes.single.id, 1);
    expect(classes.single.name, 'RPL');
  });

  test('siswa hanya dapat memuat jurnal miliknya dari API', () async {
    final journals = await JurnalApiService.listJournals(
      token: 'fake-siswa-token',
    );

    expect(journals, hasLength(1));
    expect(journals.single.studentName, 'Siswa RPL 1');
    expect(journals.single.className, 'RPL');
    expect(journals.single.status, 'Pending');
  });

  test(
    'respons HTTP 401 meminta siswa login ulang tanpa membocorkan token',
    () async {
      await expectLater(
        JurnalApiService.listJournals(token: 'expired-siswa-token'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            'Sesi login sudah tidak berlaku. Logout lalu login kembali.',
          ),
        ),
      );
    },
  );

  test('guru dapat memuat jurnal siswa untuk pemeriksaan', () async {
    final journals = await JurnalApiService.listJournals(
      token: 'fake-guru-token',
    );

    expect(journals, hasLength(3));
    expect(
      journals.map((journal) => journal.activity),
      contains('Membantu pemeriksaan perangkat komputer'),
    );
  });

  test(
    'validasi dikirim ke API dan dapat dimuat kembali tanpa duplikasi',
    () async {
      final api = FakePklTrackApi();
      ApiConfig.client = api.createClient();

      await JurnalApiService.saveValidation(
        token: 'fake-guru-token',
        journalId: 1,
        teacherId: 2,
        status: 'disetujui',
        comment: 'Kegiatan sudah sesuai.',
      );
      await JurnalApiService.saveValidation(
        token: 'fake-guru-token',
        journalId: 1,
        teacherId: 2,
        status: 'ditolak',
        comment: 'Mohon lengkapi dokumentasi.',
      );

      final journals = await JurnalApiService.listJournals(
        token: 'fake-guru-token',
      );
      expect(api.validationCount, 1);
      expect(journals.first.status, 'Ditolak');
      expect(journals.first.comment, 'Mohon lengkapi dokumentasi.');
    },
  );

  test(
    'pembuatan jurnal mengirim kelas dan foto melalui multipart API',
    () async {
      final journal = await JurnalApiService.createJournal(
        token: 'fake-siswa-token',
        clientRequestId: '00000000-0000-4000-8000-000000000001',
        date: DateTime(2026, 12, 6),
        activity: 'Jurnal dari API',
        classId: 1,
        photoBytes: Uint8List.fromList([1, 2, 3, 4]),
        photoName: 'dokumentasi.png',
      );

      expect(journal.status, 'Pending');
      expect(journal.className, 'RPL');
      expect(journal.imagePath, contains('/uploads/jurnal/jurnal-uji.jpg'));

      final refreshed = await JurnalApiService.listJournals(
        token: 'fake-siswa-token',
      );
      expect(refreshed.first.activity, 'Jurnal dari API');
    },
  );

  test(
    'foto kosong atau di atas batas ukuran ditolak sebelum request',
    () async {
      await expectLater(
        JurnalApiService.createJournal(
          token: 'fake-siswa-token',
          clientRequestId: '00000000-0000-4000-8000-000000000002',
          date: DateTime(2026, 12, 6),
          activity: 'Kegiatan',
          classId: 1,
          photoBytes: Uint8List(0),
          photoName: 'empty.jpg',
        ),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        JurnalApiService.createJournal(
          token: 'fake-siswa-token',
          clientRequestId: '00000000-0000-4000-8000-000000000003',
          date: DateTime(2026, 12, 6),
          activity: 'Kegiatan',
          classId: 1,
          photoBytes: Uint8List(JurnalApiService.maxPhotoBytes + 1),
          photoName: 'large.jpg',
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );
}
