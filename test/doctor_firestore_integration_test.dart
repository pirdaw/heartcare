// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/doctor_management_screen.dart';
import 'package:heartcare/pages/detail_dokter_page.dart';
import 'package:heartcare/pages/dokter_page.dart';
import 'package:heartcare/pages/konfirmasi_jadwal_page.dart';
import 'package:heartcare/pages/pilih_jadwal_page.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/doctor_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'helpers/mock_firebase.dart';

class _FakeSnapshotMetadata extends Fake implements SnapshotMetadata {
  @override
  bool get isFromCache => false;

  @override
  bool get hasPendingWrites => false;
}

class _FakeQueryDocSnapshot extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocSnapshot(this.id, this._data);

  @override
  final String id;
  final Map<String, dynamic> _data;

  @override
  Map<String, dynamic> data() => Map<String, dynamic>.from(_data);

  @override
  bool get exists => true;
}

class _FakeQuerySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

  @override
  SnapshotMetadata get metadata => _FakeSnapshotMetadata();
}

class _FakeDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this.id, this._data);

  @override
  final String id;
  final Map<String, dynamic>? _data;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);
}

class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this._store, this.path);

  final _InMemoryFirestore _store;

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id, _store.docs[path]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    final next = <String, dynamic>{};
    if (options?.merge == true && _store.docs.containsKey(path)) {
      next.addAll(_store.docs[path]!);
    }
    data.forEach((key, value) {
      if (value is FieldValue) {
        next[key] = DateTime.now().toIso8601String();
      } else {
        next[key] = value;
      }
    });
    _store.setDoc(path, next);
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final ctrl = _store.docStreams.putIfAbsent(
      path,
      () => StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast(),
    );
    Future.microtask(() {
      if (!ctrl.isClosed) {
        ctrl.add(_FakeDocSnapshot(id, _store.docs[path]));
      }
    });
    return ctrl.stream;
  }
}

class _FakeCollectionRef extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(this._store, this.path);

  final _InMemoryFirestore _store;

  @override
  final String path;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? docPath]) {
    return _FakeDocRef(_store, '$path/${docPath ?? 'auto'}');
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    return _store.buildQuerySnapshot(path);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final ctrl = _store.colStreams.putIfAbsent(
      path,
      () => StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(),
    );
    Future.microtask(() {
      if (!ctrl.isClosed) {
        ctrl.add(_store.buildQuerySnapshot(path));
      }
    });
    return ctrl.stream;
  }
}

class _InMemoryFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final Map<String, StreamController<QuerySnapshot<Map<String, dynamic>>>>
      colStreams = {};
  final Map<String, StreamController<DocumentSnapshot<Map<String, dynamic>>>>
      docStreams = {};

  void setDoc(String path, Map<String, dynamic> data) {
    docs[path] = Map<String, dynamic>.from(data);
    final parts = path.split('/');
    if (parts.length == 2) {
      final col = parts[0];
      final id = parts[1];
      colStreams[col]?.add(buildQuerySnapshot(col));
      docStreams[path]?.add(_FakeDocSnapshot(id, docs[path]));
    }
  }

  QuerySnapshot<Map<String, dynamic>> buildQuerySnapshot(String col) {
    final matching = docs.entries
        .where(
          (e) =>
              e.key.startsWith('$col/') &&
              !e.key.substring(col.length + 1).contains('/'),
        )
        .map((e) => _FakeQueryDocSnapshot(e.key.split('/').last, e.value))
        .toList();
    return _FakeQuerySnapshot(matching);
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(this, collectionPath);
  }

  Future<void> dispose() async {
    for (final c in colStreams.values) {
      await c.close();
    }
    for (final c in docStreams.values) {
      await c.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await BookingService.instance.init();
  });

  group('Doctor Firestore Integration & Identity Validation', () {
    test(
      'deduplicateAndBuildDoctors merges doctors & users without duplicates and rejects dummy/deactivated',
      () {
        final result = DoctorService.deduplicateAndBuildDoctors([
          {
            'id': 'uid_asya_real',
            'uid': 'uid_asya_real',
            'nama': 'dr. Asya Catherine',
            'email': 'asya@heartcare.id',
            'role': 'doctor',
            'isOnline': true,
          },
          {
            'id': 'uid_asya_real',
            'uid': 'uid_asya_real',
            'nama': 'dr. Asya Catherine',
            'email': 'asya@heartcare.id',
            'role': 'doctor',
            'sip': '2037/SIP/2024',
            'lokasi': 'RS Baladhika Husada, Jember',
            'isOnline': false,
          },
          {
            'id': 'dummy_999',
            'nama': 'dr. Dummy Tester',
            'role': 'doctor',
          },
          {
            'id': 'uid_inactive',
            'nama': 'dr. Nonaktif',
            'role': 'doctor',
            'isActive': false,
          },
        ]);

        expect(result.length, 1);
        expect(result.single['id'], 'uid_asya_real');
        expect(result.single['uid'], 'uid_asya_real');
        expect(result.single['sip'], '2037/SIP/2024');
        expect(result.single['lokasi'], 'RS Baladhika Husada, Jember');
        expect(result.single['isOnline'], isFalse);
      },
    );

    testWidgets(
      'PilihDokterPage streams live Firestore doctors without duplicates and navigates with real doc ID to DetailDokterPage & PilihJadwalPage',
      (WidgetTester tester) async {
        final db = _InMemoryFirestore();
        addTearDown(db.dispose);

        db.setDoc('doctors/doc_uid_real_01', {
          'nama': 'dr. Asya Catherine',
          'spesialis': 'Spesialis Jantung',
          'sip': '2037/SIP/2024',
          'lokasi': 'RS Baladhika Husada, Jember',
          'pengalaman': '5 tahun',
          'telepon': '082134659784',
          'email': 'asya@heartcare.id',
          'role': 'doctor',
          'isActive': true,
          'isOnline': true,
        });
        // Same doctor also present in users/{uid} must NOT duplicate
        db.setDoc('users/doc_uid_real_01', {
          'nama': 'dr. Asya Catherine',
          'email': 'asya@heartcare.id',
          'role': 'doctor',
          'isActive': true,
        });

        await tester.pumpWidget(
          MaterialApp(home: PilihDokterPage(firestore: db)),
        );
        await tester.pumpAndSettle();

        expect(find.text('dr. Asya Catherine'), findsOneWidget);
        expect(find.text('Online • Siap Konsultasi'), findsOneWidget);

        // Live update in Firestore updates PilihDokterPage immediately
        db.setDoc('doctors/doc_uid_real_01', {
          'nama': 'dr. Asya Catherine',
          'spesialis': 'Spesialis Jantung Intervensi',
          'sip': '2037/SIP/2024',
          'lokasi': 'RS Baladhika Husada, Jember',
          'pengalaman': '6 tahun',
          'telepon': '082134659784',
          'email': 'asya@heartcare.id',
          'role': 'doctor',
          'isActive': true,
          'isOnline': false,
        });
        await tester.pumpAndSettle();
        expect(find.text('Spesialis Jantung Intervensi'), findsOneWidget);
        expect(find.text('Offline • Tinggalkan Pesan'), findsOneWidget);

        // Tap card -> opens DetailDokterPage with real doc ID
        await tester.tap(find.text('dr. Asya Catherine'));
        await tester.pumpAndSettle();

        final detailWidget = tester.widget<DetailDokterPage>(
          find.byType(DetailDokterPage),
        );
        expect(detailWidget.doctorId, 'doc_uid_real_01');
        expect(find.text('2037/SIP/2024'), findsOneWidget);
        expect(find.text('6 tahun'), findsOneWidget);

        // Live Firestore update while on DetailDokterPage reflects dynamically
        db.setDoc('doctors/doc_uid_real_01', {
          'nama': 'dr. Asya Catherine',
          'spesialis': 'Spesialis Jantung Intervensi',
          'sip': '2037/SIP/2024',
          'lokasi': 'RS Jantung Utama',
          'pengalaman': '7 tahun',
          'email': 'asya@heartcare.id',
          'role': 'doctor',
          'isActive': true,
          'isOnline': true,
        });
        await tester.pumpAndSettle();
        expect(find.text('RS Jantung Utama'), findsOneWidget);
        expect(find.text('7 tahun'), findsOneWidget);

        // Tap Pilih Jadwal Temu -> opens PilihJadwalPage with real doctorId
        await tester.ensureVisible(find.text('Pilih Jadwal Temu'));
        await tester.tap(find.text('Pilih Jadwal Temu'));
        await tester.pumpAndSettle();

        final jadwalWidget = tester.widget<PilihJadwalPage>(
          find.byType(PilihJadwalPage),
        );
        expect(jadwalWidget.doctorId, 'doc_uid_real_01');
        expect(find.text('dr. Asya Catherine'), findsOneWidget);
      },
    );

    testWidgets(
      'DetailDokterPage opened with only doctorId dynamically loads doctor data from Firestore',
      (WidgetTester tester) async {
        final db = _InMemoryFirestore();
        addTearDown(db.dispose);

        db.setDoc('doctors/doc_uid_only_id', {
          'nama': 'dr. Dinamis Firestore',
          'spesialis': 'Konsultan Aritmia',
          'sip': '9912/SIP/2026',
          'lokasi': 'RS Siloam, Surabaya',
          'pengalaman': '9 tahun',
          'role': 'doctor',
          'isActive': true,
          'isOnline': true,
        });

        await tester.pumpWidget(
          MaterialApp(
            home: DetailDokterPage(
              doctorId: 'doc_uid_only_id',
              firestore: db,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('dr. Dinamis Firestore'), findsOneWidget);
        expect(find.text('Konsultan Aritmia'), findsOneWidget);
        expect(find.text('9912/SIP/2026'), findsOneWidget);
        expect(find.text('RS Siloam, Surabaya'), findsOneWidget);
      },
    );

    testWidgets(
      'PilihJadwalPage and BookingService reject empty or dummy doctorId on booking',
      (WidgetTester tester) async {
        // 1. BookingService.bookSlot rejects empty or dummy doctor IDs
        final emptyOk = await BookingService.instance.bookSlot(
          doctorId: '',
          doctorName: 'dr. Tanpa ID',
          doctorSpecialty: 'Jantung',
          doctorPhoto: '',
          dateKey: '2026-09-02',
          dateDisplay: 'Sel, 2 September 2026',
          startMinutes: 480,
          endMinutes: 510,
          durationMinutes: 30,
          timeSlot: '08.00–08.30',
        );
        expect(emptyOk, isFalse);

        final dummyOk = await BookingService.instance.bookSlot(
          doctorId: 'dummy_doctor_123',
          doctorName: 'dr. Dummy',
          doctorSpecialty: 'Jantung',
          doctorPhoto: '',
          dateKey: '2026-09-02',
          dateDisplay: 'Sel, 2 September 2026',
          startMinutes: 480,
          endMinutes: 510,
          durationMinutes: 30,
          timeSlot: '08.00–08.30',
        );
        expect(dummyOk, isFalse);

        // 2. PilihJadwalPage prevents confirmation navigation when doctorId is dummy/empty
        await tester.pumpWidget(
          const MaterialApp(
            home: PilihJadwalPage(
              doctorId: '',
              doctorName: 'dr. Tanpa ID',
              doctorSpecialty: 'Spesialis Jantung',
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('13.00–13.30'));
        await tester.tap(find.text('13.00–13.30'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Konfirmasi Jadwal'));
        await tester.tap(find.text('Konfirmasi Jadwal'));
        await tester.pumpAndSettle();

        expect(find.byType(KonfirmasiJadwalPage), findsNothing);
        expect(
          find.textContaining('Identitas dokter tidak valid'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Admin real-time doctor changes (add, verify, deactivate/activate) propagate directly to Patient PilihDokterPage and exclude dummy doctors',
      (WidgetTester tester) async {
        final db = _InMemoryFirestore();
        addTearDown(db.dispose);

        // Dummy doctor docs in Firestore must NOT appear on either Patient or Admin
        db.setDoc('doctors/doc_mock_ignored', {
          'nama': 'dr. Mock Lama',
          'role': 'doctor',
          'isActive': true,
          'verifiedByAdmin': true,
        });

        // Admin creates a verified active doctor in Firestore
        final created = await DoctorService.instance.createDoctorFromAdmin(
          AdminDoctorModel(
            uid: '',
            nama: 'dr. Admin RealTime, Sp.JP',
            email: 'realtime.admin@heartcare.id',
            sip: 'SIP.440/888/2026',
            sipExpiry: '31 Desember 2029',
            spesialis: 'Spesialis Jantung & Pembuluh Darah',
            lokasi: 'RS HeartCare Terpadu',
            telepon: '081234567899',
            isActive: true,
            verifiedByAdmin: true,
          ),
          firestore: db,
        );

        expect(created.uid.startsWith('doc_mock_'), isFalse);

        // 1. Verify Admin DoctorManagementScreen renders real Firestore doctor without mocks
        await tester.pumpWidget(
          MaterialApp(home: DoctorManagementScreen(firestore: db)),
        );
        await tester.pumpAndSettle();

        expect(find.text('dr. Admin RealTime, Sp.JP'), findsOneWidget);
        expect(find.text('dr. Mock Lama'), findsNothing);
        expect(find.text('dr. Siti Rahma, Sp.JP'), findsNothing);

        // 2. Verify Patient PilihDokterPage immediately shows the Admin-created doctor
        await tester.pumpWidget(
          MaterialApp(home: PilihDokterPage(firestore: db)),
        );
        await tester.pumpAndSettle();

        expect(find.text('dr. Admin RealTime, Sp.JP'), findsOneWidget);
        expect(find.text('dr. Mock Lama'), findsNothing);
        expect(find.text('dr. Nurlitta Dwi'), findsNothing);

        // 3. Admin revokes SIP verification -> disappears in real time from Patient page
        await DoctorService.instance.setDoctorVerifiedFromAdmin(
          created.uid,
          false,
          firestore: db,
        );
        await tester.pumpAndSettle();
        expect(find.text('dr. Admin RealTime, Sp.JP'), findsNothing);

        // 4. Admin re-verifies SIP -> reappears in real time on Patient page
        await DoctorService.instance.setDoctorVerifiedFromAdmin(
          created.uid,
          true,
          firestore: db,
        );
        await tester.pumpAndSettle();
        expect(find.text('dr. Admin RealTime, Sp.JP'), findsOneWidget);

        // 5. Admin deactivates doctor -> disappears in real time from Patient page
        await DoctorService.instance.setDoctorActiveFromAdmin(
          created.uid,
          false,
          firestore: db,
        );
        await tester.pumpAndSettle();
        expect(find.text('dr. Admin RealTime, Sp.JP'), findsNothing);
      },
    );
  });
}

