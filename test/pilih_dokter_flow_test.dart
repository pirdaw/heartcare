import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/dokter_page.dart';
import 'package:heartcare/pages/detail_dokter_page.dart';
import 'package:heartcare/services/doctor_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/mock_firebase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  final doctor1 = DoctorService.normalizeDoctorData(
    id: 'doc_kavalera_valent_1',
    data: {
      'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
      'spesialis': 'Spesialis Jantung & Pembuluh Darah',
      'sip': '1823/SIP/2026',
      'lokasi': 'RS Jantung HeartCare, Jakarta',
      'pengalaman': '10 tahun',
      'role': 'doctor',
      'isOnline': true,
      'isActive': true,
    },
  );

  final doctor2 = DoctorService.normalizeDoctorData(
    id: 'doc_amanda_clarissa_2',
    data: {
      'nama': 'dr. Amanda Clarissa, Sp.JP',
      'spesialis': 'Spesialis Aritmia Jantung',
      'sip': '2105/SIP/2026',
      'lokasi': 'Klinik Kardio Sejahtera, Surabaya',
      'pengalaman': '8 tahun',
      'role': 'doctor',
      'isOnline': true,
      'isActive': true,
    },
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'heartcare_registered_doctors_v2': [
        jsonEncode(doctor1),
        jsonEncode(doctor2),
      ],
    });
  });

  testWidgets('PilihDokterPage renders active registered doctors without ratings', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PilihDokterPage(),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Title Konsultasi Dokter
    expect(find.text('Konsultasi Dokter'), findsOneWidget);

    // Verify Subtitle Ringkasan
    expect(find.text('Dokter Terdaftar (Real-Time)'), findsOneWidget);

    // Verify No Ratings clutter the list
    expect(find.byIcon(Icons.star_rounded), findsNothing);
    expect(find.textContaining('⭐'), findsNothing);

    // Verify active doctors are rendered in ListView
    expect(find.text('dr. Kavalera Valent, S.T., Sp.JP'), findsOneWidget);
    expect(find.text('dr. Amanda Clarissa, Sp.JP'), findsOneWidget);
  });

  testWidgets('Tapping dr. Kavalera Valent opens DetailDokterPage with his specific data', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PilihDokterPage(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('dr. Kavalera Valent, S.T., Sp.JP'));
    await tester.pumpAndSettle();

    // Verify DetailDokterPage shows dr. Kavalera Valent and his specific info
    expect(find.byType(DetailDokterPage), findsOneWidget);
    expect(find.text('dr. Kavalera Valent, S.T., Sp.JP'), findsOneWidget);
    expect(find.text('1823/SIP/2026'), findsOneWidget);
    expect(find.text('RS Jantung HeartCare, Jakarta'), findsOneWidget);
    expect(find.text('10 tahun'), findsOneWidget);
    expect(find.text('Informasi Dokter'), findsOneWidget);

    // Scroll to and verify button
    await tester.ensureVisible(find.text('Pilih Jadwal Temu'));
    expect(find.text('Pilih Jadwal Temu'), findsOneWidget);

    // Go back
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(PilihDokterPage), findsOneWidget);
  });

  testWidgets('Tapping dr. Amanda Clarissa opens DetailDokterPage with her specific data', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PilihDokterPage(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('dr. Amanda Clarissa, Sp.JP'));
    await tester.pumpAndSettle();

    // Verify DetailDokterPage shows dr. Amanda Clarissa and her specific info
    expect(find.byType(DetailDokterPage), findsOneWidget);
    expect(find.text('dr. Amanda Clarissa, Sp.JP'), findsOneWidget);
    expect(find.text('2105/SIP/2026'), findsOneWidget);
    expect(find.text('Klinik Kardio Sejahtera, Surabaya'), findsOneWidget);
    expect(find.text('8 tahun'), findsOneWidget);
  });

  testWidgets('Search query filters doctors correctly', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PilihDokterPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('dr. Kavalera Valent, S.T., Sp.JP'), findsOneWidget);
    expect(find.text('dr. Amanda Clarissa, Sp.JP'), findsOneWidget);

    // Search for Amanda
    await tester.enterText(find.byType(TextField), 'Amanda');
    await tester.pumpAndSettle();

    expect(find.text('dr. Amanda Clarissa, Sp.JP'), findsOneWidget);
    expect(find.text('dr. Kavalera Valent, S.T., Sp.JP'), findsNothing);
  });
}
