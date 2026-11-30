import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/login_page.dart';
import 'package:heartcare/services/auth_service.dart';

import 'helpers/mock_firebase.dart';

void main() {
  setUpAll(() async {
    await setupMockFirebase();
  });

  tearDown(() {
    AuthService.mockFindAccountRoleByEmail = null;
  });

  testWidgets('LoginPage hides doctor sign-up link in Masuk Dokter tab',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));

    // Tab Masuk Pasien menampilkan link daftar
    expect(find.text('Daftar di sini'), findsOneWidget);
    expect(find.text('Daftar Akun Dokter'), findsNothing);

    // Beralih ke tab Masuk Dokter: akses daftar tidak tersedia
    await tester.tap(find.text('Masuk Dokter'));
    await tester.pumpAndSettle();

    expect(find.text('Masuk sebagai Dokter'), findsOneWidget);
    expect(find.text('Belum punya akun dokter? '), findsNothing);
    expect(find.text('Daftar Akun Dokter'), findsNothing);
    expect(find.text('Daftar di sini'), findsNothing);

    // Kembali ke tab Masuk Pasien: link daftar kembali muncul
    await tester.tap(find.text('Masuk Pasien'));
    await tester.pumpAndSettle();
    expect(find.text('Daftar di sini'), findsOneWidget);
  });

  test('Patient email cannot register as Doctor and Doctor email cannot register as Patient',
      () async {
    AuthService.mockFindAccountRoleByEmail = (email) async {
      if (email == 'pasien@heartcare.com') return 'patient';
      if (email == 'dokter@heartcare.com') return 'doctor';
      return null;
    };

    final doctorErr = await AuthService.instance.signUpDoctor(
      name: 'dr. Budi',
      email: 'pasien@heartcare.com',
      password: 'password123',
      foto: 'base64data',
      jenisKelamin: 'Laki-laki',
    );
    expect(
      doctorErr,
      contains('sudah terdaftar sebagai akun Pasien dan tidak dapat didaftarkan sebagai Dokter'),
    );

    final patientErr = await AuthService.instance.signUp(
      name: 'Budi Pasien',
      email: 'dokter@heartcare.com',
      password: 'password123',
      role: 'patient',
    );
    expect(
      patientErr,
      contains('sudah terdaftar sebagai akun Dokter dan tidak dapat didaftarkan sebagai Pasien'),
    );
  });
}

