import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:heartcare/pages/detail_riwayat_skrining_page.dart';
import 'package:heartcare/pages/riwayat_model.dart';
import 'package:heartcare/pages/riwayat_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RiwayatService().resetForTest();
  });

  tearDown(() {
    RiwayatService().resetForTest();
  });

  ScreeningData sampleData({String age = '45', String bp = '135'}) =>
      ScreeningData(
        age: age,
        gender: 'Laki-laki',
        chestPainType: 'Atypical Angina',
        restingBloodPressure: bp,
        cholesterol: '220',
        fastingBloodSugar: 'Tidak',
        restingEcg: 'Normal',
        maxHeartRate: '150',
        exerciseAngina: 'Tidak',
        oldpeak: '1.0',
        stSlope: 'Flat (Datar)',
        majorVessels: 1,
        thal: 'Normal',
      );

  group('RiwayatService Persistance & User Isolation Tests', () {
    test('Tidak ada data contoh dummy saat awal inisialisasi', () {
      expect(RiwayatService().items, isEmpty);
      expect(RiwayatService().latestScreeningData, isNull);
      expect(RiwayatService().latestRiskResult, isNull);
    });

    test('Menyimpan payload Firestore lengkap, mencegah duplikasi ID, dan urut berdasarkan waktu',
        () async {
      String? activeUid = 'user_A';
      final cloudStore = <String, Map<String, Map<String, dynamic>>>{};

      final service = RiwayatService();
      service.currentUidProviderForTest = () => activeUid;
      service.cloudWriteForTest = (uid, docId, payload) async {
        cloudStore.putIfAbsent(uid, () => {});
        cloudStore[uid]![docId] = payload;
      };
      service.cloudReadForTest = (uid) async {
        return (cloudStore[uid] ?? {}).values.toList();
      };

      final t1 = DateTime(2026, 5, 1, 9, 0);
      final t2 = DateTime(2026, 5, 2, 14, 30);

      final res1 = await service.addScreeningRecord(
        data: sampleData(age: '35', bp: '115'),
        result: HeartRiskAnalyzer.resultFor(0.18),
        recordId: 'scr-1',
        timestamp: t1,
      );
      expect(res1.savedToCloud, isTrue);
      expect(res1.savedToLocal, isTrue);

      // Panggil ulang dengan recordId sama -> tidak boleh menduplikasi
      await service.addScreeningRecord(
        data: sampleData(age: '35', bp: '115'),
        result: HeartRiskAnalyzer.resultFor(0.18),
        recordId: 'scr-1',
        timestamp: t1,
      );
      expect(service.items.length, 1);

      await service.addScreeningRecord(
        data: sampleData(age: '58', bp: '160'),
        result: HeartRiskAnalyzer.resultFor(0.82),
        recordId: 'scr-2',
        timestamp: t2,
      );
      expect(service.items.length, 2);

      // Terbaru harus di posisi paling atas
      expect(service.items.first.id, 'scr-2');
      expect(service.items.last.id, 'scr-1');

      // Periksa struktur dokumen Firestore yang tersimpan
      final stored = cloudStore['user_A']!['scr-2']!;
      expect(stored['userId'], 'user_A');
      expect(stored['riskLevel'], 'high');
      expect(stored['riskProbability'], 0.82);
      expect(stored['modelVersion'], HeartModel.defaultModelVersion);
      expect(stored['answers'], isA<Map<String, dynamic>>());
      expect(stored['screenedAt'], t2.toIso8601String());

      // Simulasikan aplikasi ditutup lalu dibuka ulang sebagai user_A -> tetap termuat
      service.clearSession();
      expect(service.items, isEmpty);
      await service.ensureLoadedForCurrentUser();
      expect(service.items.length, 2);
      expect(service.items.first.id, 'scr-2');

      // Beralih akun ke user_B -> TIDAK BOLEH ada kebocoran data dari user_A
      activeUid = 'user_B';
      await service.ensureLoadedForCurrentUser();
      expect(service.items, isEmpty);
      expect(service.latestScreeningData, isNull);
    });
  });

  group('RiwayatPage Widget Tests', () {
    testWidgets('Menampilkan empty state yang sesuai saat belum ada riwayat nyata',
        (WidgetTester tester) async {
      final service = RiwayatService();
      service.currentUidProviderForTest = () => 'patient_empty';
      service.cloudReadForTest = (_) async => [];

      await tester.pumpWidget(
        const MaterialApp(
          home: RiwayatPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Belum Ada Riwayat Skrining'), findsOneWidget);
      expect(find.text('Mulai Skrining Sekarang'), findsOneWidget);
      expect(find.text('dr. Nurlitta Dwi'), findsNothing);
    });

    testWidgets('Menampilkan riwayat skrining pengguna dan membuka detail saat ditekan',
        (WidgetTester tester) async {
      final service = RiwayatService();
      service.currentUidProviderForTest = () => 'patient_1';
      service.cloudWriteForTest = (_, _, _) async {};
      service.cloudReadForTest = (_) async => [];

      await service.addScreeningRecord(
        data: sampleData(age: '52', bp: '160'),
        result: HeartRiskAnalyzer.resultFor(0.42),
        recordId: 'scr-mod',
        timestamp: DateTime(2026, 6, 10, 10, 15),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: RiwayatPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SEDANG'), findsOneWidget);
      expect(find.text('Hasil Skrining: Risiko Sedang'), findsOneWidget);
      expect(find.text('Skor Estimasi Model: 42.0%'), findsOneWidget);
      expect(find.text('Lihat Detail'), findsOneWidget);

      await tester.tap(find.text('Lihat Detail'));
      await tester.pumpAndSettle();

      expect(find.byType(DetailRiwayatSkriningPage), findsOneWidget);
      expect(find.text('Detail Riwayat Skrining'), findsOneWidget);
      expect(find.text('52 tahun'), findsOneWidget);
      expect(find.text('160 mmHg'), findsOneWidget);
      expect(find.textContaining('bukan diagnosis medis'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(RiwayatPage), findsOneWidget);
    });
  });
}
