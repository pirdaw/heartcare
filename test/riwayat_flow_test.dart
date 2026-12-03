import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:heartcare/pages/Skrining/screening_result_page.dart';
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
      expect(res1.item.syncedToCloud, isTrue);

      // Panggil ulang dengan recordId sama -> tidak boleh menduplikasi dan tetap berstatus tersimpan di cloud
      final retryRes1 = await service.addScreeningRecord(
        data: sampleData(age: '35', bp: '115'),
        result: HeartRiskAnalyzer.resultFor(0.18),
        recordId: 'scr-1',
        timestamp: t1,
      );
      expect(retryRes1.savedToCloud, isTrue);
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
      expect(stored['uid'], 'user_A');
      expect(stored['riskLevel'], 'high');
      expect(stored['riskProbability'], 0.82);
      expect(stored['modelVersion'], HeartModel.defaultModelVersion);
      expect(stored['answers'], isA<Map<String, dynamic>>());
      expect(stored['screeningData'], isA<Map<String, dynamic>>());
      expect(stored['riskResult'], isA<Map<String, dynamic>>());
      expect(stored['screenedAt'], t2.toIso8601String());

      // Simulasikan aplikasi ditutup lalu dibuka ulang sebagai user_A -> tetap termuat
      service.clearSession();
      expect(service.items, isEmpty);
      await service.ensureLoadedForCurrentUser();
      expect(service.items.length, 2);
      expect(service.items.first.id, 'scr-2');

      // Simulasikan login di perangkat lain (SharedPreferences kosong total) -> pulih dari Firestore
      SharedPreferences.setMockInitialValues({});
      service.clearSession();
      await service.ensureLoadedForCurrentUser();
      expect(service.items.length, 2);
      expect(service.items.first.id, 'scr-2');
      expect(service.items.first.syncedToCloud, isTrue);

      // Beralih akun ke user_B -> TIDAK BOLEH ada kebocoran data dari user_A
      activeUid = 'user_B';
      await service.ensureLoadedForCurrentUser();
      expect(service.items, isEmpty);
      expect(service.latestScreeningData, isNull);
    });

    test('Kegagalan jaringan saat simpan ditandai jujur, fallback lokal berfungsi, dan retry mengunggah tanpa duplikasi',
        () async {
      var failCloudWrite = true;
      var failCloudRead = false;
      var cloudWriteCalls = 0;
      final cloudStore = <String, Map<String, Map<String, dynamic>>>{};

      final service = RiwayatService();
      service.currentUidProviderForTest = () => 'user_net';
      service.cloudWriteForTest = (uid, docId, payload) async {
        cloudWriteCalls++;
        if (failCloudWrite) {
          throw Exception('Network unreachable');
        }
        cloudStore.putIfAbsent(uid, () => {});
        cloudStore[uid]![docId] = payload;
      };
      service.cloudReadForTest = (uid) async {
        if (failCloudRead) {
          throw Exception('Firestore offline');
        }
        return (cloudStore[uid] ?? {}).values.toList();
      };

      final t1 = DateTime(2026, 7, 1, 11, 20);
      final data = sampleData(age: '50', bp: '148');
      final risk = HeartRiskAnalyzer.resultFor(0.65);

      // 1. Gagal jaringan saat simpan -> wajib laporkan savedToCloud: false + error jelas, lokal tetap tersimpan
      final failedSave = await service.addScreeningRecord(
        data: data,
        result: risk,
        recordId: 'scr-net-1',
        timestamp: t1,
      );
      expect(failedSave.savedToLocal, isTrue);
      expect(failedSave.savedToCloud, isFalse);
      expect(failedSave.cloudErrorMessage, isNotNull);
      expect(service.items.length, 1);
      expect(service.items.first.syncedToCloud, isFalse);
      expect(service.hasPendingCloudSync, isTrue);
      expect(cloudStore['user_net'], isNull);

      // 2. Simulasikan buka ulang aplikasi dalam kondisi masih offline -> fallback lokal tetap terbaca + syncWarning muncul
      failCloudRead = true;
      service.clearSession();
      await service.ensureLoadedForCurrentUser();
      expect(service.items.length, 1);
      expect(service.items.first.id, 'scr-net-1');
      expect(service.items.first.syncedToCloud, isFalse);
      expect(service.loadError, isNull);
      expect(service.syncWarning, isNotNull);

      // 3. Retry dengan recordId sama setelah jaringan pulih -> tersimpan ke cloud tanpa duplikasi
      failCloudWrite = false;
      failCloudRead = false;
      final retrySave = await service.addScreeningRecord(
        data: data,
        result: risk,
        recordId: 'scr-net-1',
        timestamp: t1,
      );
      expect(retrySave.savedToCloud, isTrue);
      expect(retrySave.cloudErrorMessage, isNull);
      expect(retrySave.item.syncedToCloud, isTrue);
      expect(service.items.length, 1);
      expect(cloudStore['user_net']!.keys.toList(), ['scr-net-1']);
      expect(cloudWriteCalls, 2);
    });

    test('Migrasi data lokal lama (pra-UID & cache per-UID belum sync) bersifat idempotent dan tidak bocor lintas user',
        () async {
      final legacyData = sampleData(age: '61', bp: '170');
      final legacyRisk = HeartRiskAnalyzer.resultFor(0.91);
      const legacyDateStr = '12 November 2025 • 10.59';

      final oldUidScopedItem = RiwayatItem.fromScreeningRecord(
        id: 'scr-old-local-1',
        data: sampleData(age: '40', bp: '125'),
        result: HeartRiskAnalyzer.resultFor(0.22),
        createdAt: DateTime(2026, 2, 10, 8, 15),
        userId: 'user_legacy',
      );

      SharedPreferences.setMockInitialValues({
        // Format legacy non-UID lama dari versi aplikasi sebelumnya
        'heartcare_latest_screening_data': legacyData.toJson(),
        'heartcare_latest_screening_result': legacyRisk.toJson(),
        'heartcare_latest_screening_date': legacyDateStr,
        // Format cache per-UID yang belum pernah ditandai syncedToCloud
        'heartcare_screenings_user_legacy':
            '[${RiwayatService().items.isEmpty ? '' : ''}'
                '{"id":"${oldUidScopedItem.id}","type":"skrining","userId":"user_legacy",'
                '"date":"${oldUidScopedItem.date}","screenedAt":"${oldUidScopedItem.createdAt!.toIso8601String()}",'
                '"screenedAtMillis":${oldUidScopedItem.createdAt!.millisecondsSinceEpoch},'
                '"status":"${oldUidScopedItem.status}","title":"${oldUidScopedItem.title}",'
                '"modelVersion":"${oldUidScopedItem.modelVersion}",'
                '"screeningData":${legacyData.toJson()},'
                '"riskResult":${HeartRiskAnalyzer.resultFor(0.22).toJson()}}]',
      });

      String? activeUid = 'user_legacy';
      final cloudStore = <String, Map<String, Map<String, dynamic>>>{};
      var writeAttempts = 0;

      final service = RiwayatService();
      service.currentUidProviderForTest = () => activeUid;
      service.cloudWriteForTest = (uid, docId, payload) async {
        writeAttempts++;
        cloudStore.putIfAbsent(uid, () => {});
        cloudStore[uid]![docId] = payload;
      };
      service.cloudReadForTest = (uid) async {
        return (cloudStore[uid] ?? {}).values.toList();
      };

      // Load pertama -> harus membaca keduanya, memigrasikan ke Firestore, & mempertahankan data lokal
      await service.ensureLoadedForCurrentUser();
      expect(service.items.length, 2);
      expect(service.items.every((e) => e.syncedToCloud), isTrue);
      expect(cloudStore['user_legacy']!.length, 2);
      expect(writeAttempts, 2);

      // Data legacy SharedPreferences TIDAK boleh dihapus
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('heartcare_latest_screening_data'), isNotNull);
      expect(prefs.getString('heartcare_screenings_user_legacy'), isNotNull);

      // Load ulang berkali-kali -> idempotent, tidak boleh menulis/menggandakan ulang
      await service.ensureLoadedForCurrentUser(forceRefresh: true);
      await service.ensureLoadedForCurrentUser(forceRefresh: true);
      expect(service.items.length, 2);
      expect(cloudStore['user_legacy']!.length, 2);
      expect(writeAttempts, 2);

      // Akun lain pada perangkat sama tidak boleh menerima migrasi data legacy user_legacy
      activeUid = 'user_other_device';
      await service.ensureLoadedForCurrentUser();
      expect(service.items, isEmpty);
      expect(cloudStore['user_other_device'], isNull);
    });

    test('RiwayatItem.fromStorageMap memprioritaskan screenedAt / screenedAtMillis daripada timestamp server',
        () {
      final originalTime = DateTime(2026, 5, 10, 8, 30);
      final delayedServerSyncTime = DateTime(2026, 5, 12, 21, 45);

      final fromIsoAndServer = RiwayatItem.fromStorageMap({
        'id': 'scr-ts-1',
        'userId': 'user_ts',
        'screenedAt': originalTime.toIso8601String(),
        'screenedAtMillis': originalTime.millisecondsSinceEpoch,
        'timestamp': delayedServerSyncTime,
        'screeningData': sampleData().toMap(),
        'riskResult': HeartRiskAnalyzer.resultFor(0.25).toMap(),
      });
      expect(fromIsoAndServer, isNotNull);
      expect(fromIsoAndServer!.createdAt, originalTime);

      final fromMillisAndServer = RiwayatItem.fromStorageMap({
        'id': 'scr-ts-2',
        'userId': 'user_ts',
        'screenedAtMillis': originalTime.millisecondsSinceEpoch,
        'timestamp': delayedServerSyncTime,
        'screeningData': sampleData().toMap(),
        'riskResult': HeartRiskAnalyzer.resultFor(0.25).toMap(),
      });
      expect(fromMillisAndServer, isNotNull);
      expect(
        fromMillisAndServer!.createdAt,
        DateTime.fromMillisecondsSinceEpoch(originalTime.millisecondsSinceEpoch),
      );

      // Fallback ke timestamp bila screenedAt dan screenedAtMillis tidak ada
      final fallbackToServer = RiwayatItem.fromStorageMap({
        'id': 'scr-ts-3',
        'userId': 'user_ts',
        'timestamp': delayedServerSyncTime,
        'screeningData': sampleData().toMap(),
        'riskResult': HeartRiskAnalyzer.resultFor(0.25).toMap(),
      });
      expect(fallbackToServer, isNotNull);
      expect(fallbackToServer!.createdAt, delayedServerSyncTime);
    });

    test('ensureLoadedForCurrentUser otomatis retry saat ada syncWarning/loadError/pending tanpa loop atau request ganda',
        () async {
      var failRead = true;
      var failWrite = true;
      var readCount = 0;
      var writeCount = 0;
      final cloudStore = <String, Map<String, Map<String, dynamic>>>{};

      final service = RiwayatService();
      service.currentUidProviderForTest = () => 'user_retry';
      service.cloudReadForTest = (uid) async {
        readCount++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (failRead) throw Exception('Read offline');
        return (cloudStore[uid] ?? {}).values.toList();
      };
      service.cloudWriteForTest = (uid, docId, payload) async {
        writeCount++;
        if (failWrite) throw Exception('Write offline');
        cloudStore.putIfAbsent(uid, () => {});
        cloudStore[uid]![docId] = payload;
      };

      // 1. Load awal gagal read -> loadError != null, memanggil lagi wajib retry
      await service.ensureLoadedForCurrentUser();
      expect(service.loadError, isNotNull);
      expect(readCount, 1);

      failRead = false;
      await service.ensureLoadedForCurrentUser();
      expect(service.loadError, isNull);
      expect(readCount, 2);

      // 2. Sudah sukses & bersih -> panggil lagi tidak melakukan request ulang
      await service.ensureLoadedForCurrentUser();
      expect(readCount, 2);

      // 3. Simpan saat offline -> hasPendingCloudSync == true & syncWarning != null
      await service.addScreeningRecord(
        data: sampleData(),
        result: HeartRiskAnalyzer.resultFor(0.35),
        recordId: 'scr-auto-retry',
        timestamp: DateTime(2026, 8, 1, 9, 15),
      );
      expect(service.hasPendingCloudSync, isTrue);
      expect(service.syncWarning, isNotNull);
      expect(writeCount, 1);

      // Panggil berbarengan saat jaringan pulih -> hanya 1 load/sync berjalan (tidak ganda)
      failWrite = false;
      await Future.wait([
        service.ensureLoadedForCurrentUser(),
        service.ensureLoadedForCurrentUser(),
      ]);
      expect(readCount, 3);
      expect(writeCount, 2);
      expect(service.hasPendingCloudSync, isFalse);
      expect(service.syncWarning, isNull);

      // 4. Setelah sinkron bersih -> pemanggilan ulang tetap no-op
      await service.ensureLoadedForCurrentUser();
      expect(readCount, 3);
      expect(writeCount, 2);

      // 5. Listener re-entrant selama notifyListeners() tidak memicu infinite loop
      var listenerInvocations = 0;
      void listener() {
        listenerInvocations++;
        service.ensureLoadedForCurrentUser();
      }
      service.addListener(listener);
      addTearDown(() => service.removeListener(listener));

      failRead = true;
      await service.ensureLoadedForCurrentUser(forceRefresh: true);
      expect(readCount, 4);
      expect(listenerInvocations, lessThanOrEqualTo(4));
    });
  });

  group('RiwayatPage & ScreeningResultPage Sync Status Widget Tests', () {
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
      expect(find.text('Tersimpan lokal • Belum sinkron ke cloud'), findsNothing);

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

    testWidgets('RiwayatPage menampilkan status belum sinkron saat offline dan pulih setelah tekan Sinkronkan',
        (WidgetTester tester) async {
      var offline = true;
      final cloudStore = <String, Map<String, Map<String, dynamic>>>{};

      final service = RiwayatService();
      service.currentUidProviderForTest = () => 'patient_sync_ui';
      service.cloudWriteForTest = (uid, docId, payload) async {
        if (offline) throw Exception('Offline');
        cloudStore.putIfAbsent(uid, () => {});
        cloudStore[uid]![docId] = payload;
      };
      service.cloudReadForTest = (uid) async {
        if (offline) throw Exception('Offline');
        return (cloudStore[uid] ?? {}).values.toList();
      };

      await service.addScreeningRecord(
        data: sampleData(age: '48', bp: '142'),
        result: HeartRiskAnalyzer.resultFor(0.38),
        recordId: 'scr-offline-ui',
        timestamp: DateTime(2026, 8, 5, 14, 0),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: RiwayatPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tersimpan lokal • Belum sinkron ke cloud'), findsOneWidget);
      expect(find.text('Sinkronkan'), findsOneWidget);

      offline = false;
      await tester.tap(find.text('Sinkronkan'));
      await tester.pumpAndSettle();

      expect(find.text('Tersimpan lokal • Belum sinkron ke cloud'), findsNothing);
      expect(find.text('Sinkronkan'), findsNothing);
      expect(cloudStore['patient_sync_ui']!.containsKey('scr-offline-ui'), isTrue);
    });

    testWidgets('ScreeningResultPage membedakan status berhasil cloud vs gagal cloud dengan jelas',
        (WidgetTester tester) async {
      final data = sampleData();
      final result = HeartRiskAnalyzer.resultFor(0.20);

      await tester.pumpWidget(
        MaterialApp(
          home: ScreeningResultPage(
            data: data,
            result: result,
            savedToCloud: false,
            cloudSaveWarning:
                'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di perangkat ini.',
          ),
        ),
      );
      expect(
        find.text(
          'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di perangkat ini.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Hasil skrining tersimpan permanen di akun cloud Anda.'),
        findsNothing,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ScreeningResultPage(
            data: data,
            result: result,
            savedToCloud: true,
          ),
        ),
      );
      expect(
        find.text('Hasil skrining tersimpan permanen di akun cloud Anda.'),
        findsOneWidget,
      );
    });
  });
}
