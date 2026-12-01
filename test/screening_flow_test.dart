import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/Skrining/screening_ai_analysis_page.dart';
import 'package:heartcare/pages/Skrining/screening_input_page.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:heartcare/pages/Skrining/screening_result_page.dart';
import 'package:heartcare/pages/Skrining/screening_review_page.dart';
import 'package:heartcare/pages/riwayat_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    RiwayatService().resetForTest();
    HeartModel.clearCacheForTest();
    HeartModel.assetLoaderForTest = null;
  });

  tearDown(() {
    RiwayatService().resetForTest();
    HeartModel.clearCacheForTest();
    HeartModel.assetLoaderForTest = null;
  });

  ScreeningData createValidData({
    String age = '25',
    String gender = 'Laki-laki',
    String chestPainType = 'Typical Angina',
    String bp = '120',
    String chol = '200',
    String fbs = 'Tidak',
    String ecg = 'Normal',
    String hr = '150',
    String exang = 'Tidak',
    String oldpeak = '1.0',
    String slope = 'Flat (Datar)',
    int? ca = 0,
    String thal = 'Normal',
  }) {
    return ScreeningData(
      age: age,
      gender: gender,
      chestPainType: chestPainType,
      restingBloodPressure: bp,
      cholesterol: chol,
      fastingBloodSugar: fbs,
      restingEcg: ecg,
      maxHeartRate: hr,
      exerciseAngina: exang,
      oldpeak: oldpeak,
      stSlope: slope,
      majorVessels: ca,
      thal: thal,
    );
  }

  group('Screening Model & Analyzer Tests', () {
    test('ScreeningData formatting displays correct strings', () {
      final data = createValidData();

      expect(data.displayAge, '25 tahun');
      expect(data.displayGender, 'Laki-laki');
      expect(data.displayChestPainType, 'Typical Angina');
      expect(data.displayBloodPressure, '120 mmHg');
      expect(data.displayCholesterol, '200 mg/dL');
      expect(data.displayFastingBloodSugar, 'Tidak (>120)');
      expect(data.displayEcg, 'Normal');
      expect(data.displayMaxHeartRate, '150 bpm');
      expect(data.displayExerciseAngina, 'Tidak');
      expect(data.displayOldpeak, '1,0');
      expect(data.displayStSlope, 'Datar');
      expect(data.displayMajorVessels, '0');
      expect(data.displayThal, 'Normal');
    });

    late String modelJsonRaw;
    late HeartModel model;
    setUpAll(() {
      modelJsonRaw = File('assets/model/heart_model.json').readAsStringSync();
      model = HeartModel.fromJson(
        jsonDecode(modelJsonRaw) as Map<String, dynamic>,
      );
    });

    test('JSON model memiliki 22 fitur sesuai urutan pelatihan & koefisien cocok',
        () {
      expect(model.features.length, 22);
      expect(model.mean.length, 22);
      expect(model.scale.length, 22);
      expect(model.coef.length, 22);
      expect(model.features, HeartModel.expectedFeatures);
      expect(model.version, HeartModel.defaultModelVersion);
    });

    test('toModelFeatures memakai kode dan one-hot yang sama dengan dataset',
        () {
      final f = createValidData(
        age: '60',
        chestPainType: 'Asymptomatic',
        bp: '150',
        chol: '260',
        fbs: 'Ya',
        ecg: 'Kemungkinan hipertrofi vertikal kiri',
        hr: '120',
        exang: 'Ya',
        oldpeak: '2.5',
        slope: 'Flat (Datar)',
        ca: 2,
        thal: 'Reversible defect (Kelainan dapat diperbaiki)',
      ).toModelFeatures();

      expect(f.length, 22);
      expect(f['sex'], 1.0);
      expect(f['fbs'], 1.0);
      expect(f['exang'], 1.0);
      expect(f['ca'], 2.0);
      expect(f['cp_0'], 1.0);
      expect(f['cp_1'], 0.0);
      expect(f['cp_2'], 0.0);
      expect(f['cp_3'], 0.0);
      expect(f['restecg_0'], 1.0);
      expect(f['restecg_1'], 0.0);
      expect(f['restecg_2'], 0.0);
      expect(f['slope_0'], 0.0);
      expect(f['slope_1'], 1.0);
      expect(f['slope_2'], 0.0);
      expect(f['thal_1'], 0.0);
      expect(f['thal_2'], 0.0);
      expect(f['thal_3'], 1.0);
    });

    test('Validasi ketat menolak NaN, Infinity, dan angka di luar rentang tanpa clamp diam-diam',
        () {
      expect(
        () => createValidData(bp: 'NaN').toModelFeatures(),
        throwsA(isA<ScreeningValidationException>()),
      );
      expect(
        () => createValidData(chol: 'Infinity').toModelFeatures(),
        throwsA(isA<ScreeningValidationException>()),
      );
      expect(
        () => createValidData(oldpeak: '-0.5').toModelFeatures(),
        throwsA(isA<ScreeningValidationException>()),
      );
      expect(
        () => createValidData(bp: '500').toModelFeatures(),
        throwsA(isA<ScreeningValidationException>()),
      );
      expect(
        () => createValidData(ca: 4).toModelFeatures(),
        throwsA(isA<ScreeningValidationException>()),
      );

      final features = createValidData().toModelFeatures();
      features['age'] = double.nan;
      expect(
        () => model.predictProbability(features),
        throwsA(isA<ScreeningValidationException>()),
      );
      features['age'] = double.infinity;
      expect(
        () => model.predictProbability(features),
        throwsA(isA<ScreeningValidationException>()),
      );
    });

    test('Kegagalan pemuatan / struktur model menghasilkan pesan error yang jelas',
        () async {
      expect(
        () => HeartModel.fromJson({
          'features': ['age', 'trestbps'],
          'mean': [50.0],
          'scale': [1.0, 1.0],
          'coef': [0.1, 0.2],
          'intercept': 0.0,
        }),
        throwsA(isA<ScreeningModelException>()),
      );

      HeartModel.assetLoaderForTest = (_) async => throw Exception('Asset missing');
      await expectLater(
        HeartModel.load(),
        throwsA(isA<ScreeningModelException>()),
      );
    });

    test('skenario risiko tinggi menghasilkan RISIKO TINGGI', () {
      final data = createValidData(
        age: '60',
        chestPainType: 'Asymptomatic',
        bp: '150',
        chol: '260',
        fbs: 'Ya',
        ecg: 'Kemungkinan hipertrofi vertikal kiri',
        hr: '120',
        exang: 'Ya',
        oldpeak: '2.5',
        slope: 'Flat (Datar)',
        ca: 2,
        thal: 'Reversible defect (Kelainan dapat diperbaiki)',
      );

      final result = HeartRiskAnalyzer.analyzeWith(model, data);
      expect(result.probability, closeTo(0.981579, 1e-4));
      expect(result.title, 'RISIKO TINGGI');
      expect(result.level, RiskLevel.high);
      expect(result.subtitle, 'Terindikasi risiko penyakit jantung');
    });

    test('skenario sehat menghasilkan RISIKO RENDAH', () {
      final data = createValidData(
        age: '35',
        gender: 'Perempuan',
        chestPainType: 'Atypical Angina',
        bp: '115',
        chol: '180',
        fbs: 'Tidak',
        ecg: 'Normal',
        hr: '185',
        exang: 'Tidak',
        oldpeak: '0.0',
        slope: 'Upsloping (Meningkat)',
        ca: 0,
        thal: 'Normal',
      );

      final result = HeartRiskAnalyzer.analyzeWith(model, data);
      expect(result.probability, closeTo(0.032898, 1e-4));
      expect(result.level, RiskLevel.low);
    });

    test('sampel Figma (25 th, Typical Angina) kini dinilai oleh model', () {
      final data = createValidData();

      final result = HeartRiskAnalyzer.analyzeWith(model, data);
      expect(result.probability, closeTo(0.199710, 1e-4));
      expect(result.level, RiskLevel.low);
    });

    test('batas ambang risiko tetap konsisten', () {
      expect(HeartRiskAnalyzer.resultFor(0.29).level, RiskLevel.low);
      expect(HeartRiskAnalyzer.resultFor(0.30).level, RiskLevel.moderate);
      expect(HeartRiskAnalyzer.resultFor(0.49).level, RiskLevel.moderate);
      expect(HeartRiskAnalyzer.resultFor(0.50).level, RiskLevel.high);
    });
  });

  group('Screening Widget Tests', () {
    testWidgets(
        'ScreeningInputPage validates required fields and rejects NaN / out-of-range',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ScreeningInputPage(),
        ),
      );

      expect(find.text('Skrining - Input Data (1/5)'), findsOneWidget);

      // Block when empty
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();
      expect(find.text('Mohon masukkan usia Anda terlebih dahulu.'),
          findsOneWidget);

      // Out-of-range age
      await tester.enterText(find.byType(TextField), '200');
      await tester.tap(find.text('Laki-laki'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();
      expect(find.text('Skrining - Input Data (1/5)'), findsOneWidget);

      // Valid step 1 -> step 2
      await tester.enterText(find.byType(TextField), '30');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();

      expect(find.text('Skrining - Input Data (2/5)'), findsOneWidget);
      expect(find.text('1. Bagaimana nyeri dada yang anda rasakan?'),
          findsOneWidget);
    });

    testWidgets(
        'ScreeningReviewPage renders all 11 fields, returns step on tap, and requires confirmation before running model',
        (WidgetTester tester) async {
      var modelLoadCalled = false;
      HeartModel.assetLoaderForTest = (_) async {
        modelLoadCalled = true;
        return File('assets/model/heart_model.json').readAsStringSync();
      };

      final data = createValidData();

      await tester.pumpWidget(
        MaterialApp(
          home: ScreeningReviewPage(data: data),
        ),
      );

      expect(find.text('Periksa kembali data Anda'), findsOneWidget);
      expect(find.text('Usia'), findsOneWidget);
      expect(find.text('25 tahun'), findsOneWidget);
      expect(find.text('Jenis Kelamin'), findsOneWidget);
      expect(find.text('Laki-laki'), findsOneWidget);
      expect(find.text('Jenis Nyeri Dada'), findsOneWidget);
      expect(find.text('Typical Angina'), findsOneWidget);
      expect(find.text('Tekanan Darah'), findsOneWidget);
      expect(find.text('120 mmHg'), findsOneWidget);
      expect(find.text('Kolestrol Total'), findsOneWidget);
      expect(find.text('200 mg/dL'), findsOneWidget);
      expect(find.text('Gula Darah Puasa'), findsOneWidget);
      expect(find.text('Tidak (>120)'), findsOneWidget);
      expect(find.text('EKG'), findsOneWidget);
      expect(find.text('Normal'), findsNWidgets(2));
      expect(find.text('Detak Jantung Maksimum'), findsOneWidget);
      expect(find.text('150 bpm'), findsOneWidget);
      expect(find.text('Nyeri Dada Saat Aktivitas'), findsOneWidget);
      expect(find.text('Oldpeak'), findsOneWidget);
      expect(find.text('1,0'), findsOneWidget);
      expect(find.text('Kemiringan ST'), findsOneWidget);
      expect(find.text('Datar'), findsOneWidget);
      expect(find.text('Pembuluh darah utama'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Hasil pemeriksaan thal'), findsOneWidget);

      // Pastikan model TIDAK dijalankan sebelum konfirmasi
      expect(modelLoadCalled, isFalse);

      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();

      expect(find.text('Konfirmasi Jawaban'), findsOneWidget);
      expect(find.text('Periksa Lagi'), findsOneWidget);
      expect(find.text('Ya, Analisis'), findsOneWidget);
      expect(modelLoadCalled, isFalse);
    });

    testWidgets(
        'ScreeningAiAnalysisPage menampilkan error & retry jika model gagal dimuat tanpa hasil palsu',
        (WidgetTester tester) async {
      var shouldFail = true;
      HeartModel.assetLoaderForTest = (_) async {
        if (shouldFail) {
          throw Exception('File model tidak tersedia');
        }
        return File('assets/model/heart_model.json').readAsStringSync();
      };

      await tester.pumpWidget(
        MaterialApp(
          home: ScreeningAiAnalysisPage(data: createValidData()),
        ),
      );

      await tester.pumpAndSettle();

      // Harus menampilkan error, TIDAK menampilkan ScreeningResultPage palsu
      expect(find.byType(ScreeningResultPage), findsNothing);
      expect(find.text('Analisis Tidak Dapat Diselesaikan'), findsOneWidget);
      expect(find.text('Coba Analisis Lagi'), findsOneWidget);
      expect(RiwayatService().items, isEmpty);

      // Coba lagi ketika model tersedia -> berhasil masuk ke halaman hasil
      shouldFail = false;
      await tester.tap(find.text('Coba Analisis Lagi'));
      await tester.pumpAndSettle();

      expect(find.byType(ScreeningResultPage), findsOneWidget);
      expect(find.text('RISIKO RENDAH'), findsOneWidget);
      expect(RiwayatService().items.length, 1);
    });

    testWidgets(
        'ScreeningResultPage renders result card, probability disclaimer, relevant factors, advice and actions',
        (WidgetTester tester) async {
      final data = createValidData(
        age: '58',
        bp: '160',
        chol: '280',
        chestPainType: 'Asymptomatic',
      );
      final result = HeartRiskResult(
        level: RiskLevel.high,
        title: 'RISIKO TINGGI',
        subtitle: 'Terindikasi risiko penyakit jantung',
        description:
            'Berdasarkan data yang anda telah masukkan, terdapat kemungkinan terindikasi penyakit jantung.',
        advice:
            'Disarankan untuk berkonsultasi dengan dokter untuk pemeriksaan lebih lanjut.',
        statusColor: const Color(0xFFDC2626),
        backgroundColor: const Color(0xFFFFD5D5),
        probability: 0.875,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ScreeningResultPage(result: result, data: data),
        ),
      );

      expect(find.text('Hasil Skrining'), findsOneWidget);
      expect(find.text('RISIKO TINGGI'), findsOneWidget);
      expect(find.text('Terindikasi risiko penyakit jantung'), findsOneWidget);
      expect(find.text('Estimasi Skor Model: 87.5%'), findsOneWidget);
      expect(find.text('Faktor Relevan Berdasarkan Data Anda:'), findsOneWidget);
      expect(
        find.text(
            'Berdasarkan data yang anda telah masukkan, terdapat kemungkinan terindikasi penyakit jantung.'),
        findsOneWidget,
      );
      expect(find.text('Saran'), findsOneWidget);
      expect(
        find.text(
            'Disarankan untuk berkonsultasi dengan dokter untuk pemeriksaan lebih lanjut.'),
        findsOneWidget,
      );
      expect(find.textContaining('bukan diagnosis medis'), findsOneWidget);
      expect(find.text('Konsultasi Dokter'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
    });
  });
}
