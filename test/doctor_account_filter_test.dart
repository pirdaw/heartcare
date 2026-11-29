import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/doctor_service.dart';

void main() {
  group('DoctorService.isRealDoctorAccount', () {
    test('retains dr. Asya and registered doctors even without sip field', () {
      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Asya Catherine',
          'role': 'doctor',
          'spesialis': 'Spesialis Jantung',
        }, 'asya_uid_1'),
        isTrue,
      );

      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Asya',
          'email': 'dr.asya@gmail.com',
        }, 'asya_uid_2'),
        isTrue,
      );

      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
          'role': 'doctor',
          'sip': '123/SIP/2026',
        }, 'valent_uid_1'),
        isTrue,
      );
    });

    test('filters out explicit dummy/placeholder entries', () {
      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Dokter HeartCare',
          'role': 'doctor',
        }, 'uid_placeholder'),
        isFalse,
      );

      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Test',
          'role': 'doctor',
        }, 'dummy_doctor_1'),
        isFalse,
      );

      expect(
        DoctorService.isRealDoctorAccount({
          'nama': 'dr. Valent',
          'role': 'doctor',
        }, 'dr_valent_old'),
        isFalse,
      );
    });
  });
}

