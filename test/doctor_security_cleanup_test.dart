import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/doctor_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/mock_firebase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  group('Keamanan Data Dokter & Pasien - Stage 0', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    group('A. Proteksi Dokumen Pasien (isDoctorDocument)', () {
      test('Pasien biasa dengan role patient TIDAK teridentifikasi sebagai dokter', () {
        final patientData = {
          'nama': 'Ahmad Fauzi',
          'email': 'ahmad@gmail.com',
          'role': 'patient',
          'telepon': '08123456789',
        };

        expect(DoctorService.isDoctorDocument(patientData), isFalse);
      });

      test('Pasien dengan nama berawalan "dr." TIDAK teridentifikasi sebagai dokter', () {
        final patientWithDrName = {
          'nama': 'dr. Subroto PhD',
          'email': 'subroto@ac.id',
          'role': 'patient',
        };

        expect(DoctorService.isDoctorDocument(patientWithDrName), isFalse);
      });

      test('Pasien dengan email mengandung "dokter" TIDAK teridentifikasi sebagai dokter', () {
        final patientWithDoctorEmail = {
          'nama': 'Budi Santoso',
          'email': 'anak.dokter.jantung@gmail.com',
          'role': 'patient',
        };

        expect(DoctorService.isDoctorDocument(patientWithDoctorEmail), isFalse);
      });

      test('User tanpa field role dan tanpa kredensial medis BUKAN dokter meski nama berawalan dr.', () {
        final ambiguousUser = {
          'nama': 'dr. Hendra Kusuma',
          'email': 'hendra@gmail.com',
        };

        expect(DoctorService.isDoctorDocument(ambiguousUser), isFalse);
      });

      test('Pasien dengan nama serupa dokter legacy "dr. Kavalera Valent, S.T." tetap BUKAN dokter jika role patient', () {
        final patientNamedValent = {
          'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
          'email': 'valent.pasien@gmail.com',
          'role': 'patient',
        };

        expect(DoctorService.isDoctorDocument(patientNamedValent), isFalse);
      });

      test('User tanpa role bernama mirip Valent S.T. tanpa gelar dr. BUKAN dokter', () {
        final engineerUser = {
          'nama': 'Kavalera Valent, S.T.',
          'email': 'valent.engineer@gmail.com',
        };

        expect(DoctorService.isDoctorDocument(engineerUser), isFalse);
      });
    });

    group('B. Identifikasi Akun Dokter Valid (isDoctorDocument)', () {
      test('Akun dengan role "doctor" atau "dokter" teridentifikasi sebagai dokter', () {
        final doc1 = {'nama': 'dr. Budi, Sp.JP', 'role': 'doctor'};
        final doc2 = {'nama': 'dr. Ani, Sp.JP', 'role': 'dokter'};

        expect(DoctorService.isDoctorDocument(doc1), isTrue);
        expect(DoctorService.isDoctorDocument(doc2), isTrue);
      });

      test('Dokter yang baru dibuat Admin tanpa SIP tetap teridentifikasi sebagai dokumen dokter', () {
        final pendingSipDoc = {
          'nama': 'dr. Baru Mendaftar',
          'email': 'dr.baru@hospital.id',
          'role': 'doctor',
          'sip': '',
        };

        expect(DoctorService.isDoctorDocument(pendingSipDoc), isTrue);
      });

      test('Legacy dokter utama dr. Kavalera Valent, S.T. tetap teridentifikasi', () {
        final valentDoc = {
          'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
          'role': '',
        };

        expect(DoctorService.isDoctorDocument(valentDoc), isTrue);
      });

      test('Dokter legacy tanpa role tetapi memiliki SIP & Spesialisasi valid diakui', () {
        final legacyDoc = {
          'nama': 'dr. Senior Jantung',
          'sip': 'SIP-1234/2026',
          'spesialis': 'Spesialis Jantung & Pembuluh Darah',
        };

        expect(DoctorService.isDoctorDocument(legacyDoc), isTrue);
      });
    });

    group('C. Evaluasi Akun Dokter Aktif (isTargetActiveDoctor & isRealDoctorAccount)', () {
      test('Dokter aktif yang valid dapat ditampilkan ke pasien', () {
        final validDoctor = {
          'nama': 'dr. Siti Rahma, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP-7890/2026',
          'isActive': true,
        };

        expect(DoctorService.isTargetActiveDoctor(validDoctor, 'doc_siti_123'), isTrue);
        expect(DoctorService.isRealDoctorAccount(validDoctor, 'doc_siti_123'), isTrue);
      });

      test('Dokter baru tanpa SIP tetap aktif jika role doctor dan isActive true / default', () {
        final docWithoutSip = {
          'nama': 'dr. Pratama',
          'role': 'doctor',
          'sip': '',
        };

        expect(DoctorService.isTargetActiveDoctor(docWithoutSip, 'doc_pratama_01'), isTrue);
        expect(DoctorService.isRealDoctorAccount(docWithoutSip, 'doc_pratama_01'), isTrue);
      });

      test('Dokter nonaktif (isActive: false) TIDAK ditampilkan ke pasien tetapi datanya utuh', () {
        final deactivatedDoctor = {
          'nama': 'dr. Siti Rahma, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP-7890/2026',
          'isActive': false,
        };

        // isDoctorDocument tetap true (dokumen dokter yang sah)
        expect(DoctorService.isDoctorDocument(deactivatedDoctor), isTrue);
        // Namun tidak aktif untuk listing pasien
        expect(DoctorService.isTargetActiveDoctor(deactivatedDoctor, 'doc_siti_123'), isFalse);
        expect(DoctorService.isRealDoctorAccount(deactivatedDoctor, 'doc_siti_123'), isFalse);
      });

      test('Dokter dummy dengan prefix ID dummy_ atau dr_valent_ ditolak dari listing aktif', () {
        final dummyDoctor = {
          'nama': 'dr. Dummy Test',
          'role': 'doctor',
          'sip': 'SIP-0000',
        };

        expect(DoctorService.isTargetActiveDoctor(dummyDoctor, 'dummy_doctor_99'), isFalse);
        expect(DoctorService.isTargetActiveDoctor(dummyDoctor, 'dr_valent_clone'), isFalse);
      });

      test('Dokter lama Valent tanpa gelar S.T. ditolak, sedangkan yang bergelar S.T. diterima', () {
        final valentWithoutDegree = {
          'nama': 'dr. Valent',
          'role': 'doctor',
        };
        final valentWithDegree = {
          'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
          'role': 'doctor',
        };

        expect(DoctorService.isTargetActiveDoctor(valentWithoutDegree, 'valent_legacy'), isFalse);
        expect(DoctorService.isTargetActiveDoctor(valentWithDegree, 'valent_active_123'), isTrue);
      });

      test('Pasien sama sekali TIDAK lolos sebagai dokter aktif', () {
        final patientDoc = {
          'nama': 'dr. Pasien Spesial',
          'role': 'patient',
          'email': 'dr.pasien@gmail.com',
        };

        expect(DoctorService.isTargetActiveDoctor(patientDoc, 'user_pasien_1'), isFalse);
        expect(DoctorService.isRealDoctorAccount(patientDoc, 'user_pasien_1'), isFalse);
      });
    });

    group('D. Pembersihan Cache Lokal (cleanupDummyDoctors)', () {
      test('cleanupDummyDoctors hanya membersihkan cache lokal dan menyaring dokter nonaktif/dummy', () async {
        final doctorActive = {
          'id': 'doc_active_1',
          'nama': 'dr. Dokter Aktif, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP-1111/2026',
          'isActive': true,
        };

        final doctorInactive = {
          'id': 'doc_inactive_2',
          'nama': 'dr. Dokter Nonaktif',
          'role': 'doctor',
          'sip': 'SIP-2222/2026',
          'isActive': false,
        };

        final doctorDummy = {
          'id': 'dummy_doc_3',
          'nama': 'dr. Dummy',
          'role': 'doctor',
          'sip': 'SIP-3333/2026',
        };

        final patientEntry = {
          'id': 'patient_4',
          'nama': 'dr. Pasien Akun',
          'role': 'patient',
          'email': 'dr.pasien@gmail.com',
        };

        SharedPreferences.setMockInitialValues({
          'heartcare_registered_doctors_v2': [
            jsonEncode(doctorActive),
            jsonEncode(doctorInactive),
            jsonEncode(doctorDummy),
            jsonEncode(patientEntry),
          ],
        });

        // Jalankan cleanup lokal
        await DoctorService.instance.cleanupDummyDoctors();

        // Ambil dokter yang tersisa di cache
        final cached = await DoctorService.instance.getCachedDoctors();

        // Hanya dokter aktif yang tersisa di cache
        expect(cached.length, 1);
        expect(cached.first['id'], 'doc_active_1');
        expect(cached.first['nama'], 'dr. Dokter Aktif, Sp.JP');
      });
    });

    group('E. Integritas Data Normalisasi (normalizeDoctorData)', () {
      test('normalizeDoctorData mempertahankan status isActive dan data profil penting', () {
        final rawData = {
          'nama': 'dr. Amanda Clarissa',
          'email': 'amanda@heartcare.id',
          'role': 'doctor',
          'isActive': false,
          'spesialis': 'Spesialis Aritmia Jantung',
        };

        final normalized = DoctorService.normalizeDoctorData(
          id: 'doc_amanda_99',
          data: rawData,
        );

        expect(normalized['id'], 'doc_amanda_99');
        expect(normalized['nama'], 'dr. Amanda Clarissa');
        expect(normalized['isActive'], isFalse);
        expect(normalized['spesialis'], 'Spesialis Aritmia Jantung');
        expect(normalized['role'], 'doctor');
        expect(normalized['sip'], isNotEmpty); // default SIP terisi
      });
    });
  });
}
