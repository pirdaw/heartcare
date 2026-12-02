// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/chat_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthUser extends Fake implements User {
  _FakeAuthUser(this.uid);
  @override
  final String uid;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  User? _user;
  void setUser(User? user) => _user = user;
  @override
  User? get currentUser => _user;
}

class _FakeDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this._id, this._data);
  final String _id;
  final Map<String, dynamic>? _data;

  @override
  String get id => _id;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);
}

class _FakeQueryDocSnapshot extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocSnapshot(this._id, this._data);
  final String _id;
  final Map<String, dynamic> _data;

  @override
  String get id => _id;

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => Map<String, dynamic>.from(_data);
}

class _FakeQuerySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this._docs);
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => _docs;
}

class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this._db, this.path);
  final _FakeFirestore _db;
  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id, _db.docs[path]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (options?.merge == true && _db.docs[path] != null) {
      final next = Map<String, dynamic>.from(_db.docs[path]!);
      next.addAll(data);
      _db.docs[path] = next;
    } else {
      _db.docs[path] = Map<String, dynamic>.from(data);
    }
    _db._notifyCollectionListeners(path.split('/').first);
  }

  @override
  Future<void> delete() async {
    _db.docs.remove(path);
    _db._notifyCollectionListeners(path.split('/').first);
  }
}

class _FakeQuery extends Fake implements Query<Map<String, dynamic>> {
  _FakeQuery(this._db, this._collectionPath, this._filters);
  final _FakeFirestore _db;
  final String _collectionPath;
  final List<MapEntry<String, Object?>> _filters;

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return _FakeQuery(_db, _collectionPath, [
      ..._filters,
      MapEntry(field.toString(), isEqualTo),
    ]);
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _matchingDocs() {
    return _db.docs.entries
        .where(
          (e) =>
              e.key.startsWith('$_collectionPath/') &&
              !e.key.substring(_collectionPath.length + 1).contains('/'),
        )
        .where((e) => _filters.every((f) => e.value[f.key] == f.value))
        .map((e) => _FakeQueryDocSnapshot(e.key.split('/').last, e.value))
        .toList();
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    return _FakeQuerySnapshot(_matchingDocs());
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final ctrl = _db._controllers.putIfAbsent(
      _collectionPath,
      () => StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(),
    );
    Future.microtask(() {
      if (!ctrl.isClosed) {
        ctrl.add(_FakeQuerySnapshot(_matchingDocs()));
      }
    });
    return ctrl.stream;
  }
}

class _FakeCollectionRef extends _FakeQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(_FakeFirestore db, String path) : super(db, path, const []);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _FakeDocRef(_db, '$_collectionPath/${path ?? 'auto_id'}');
  }
}

class _FakeTransaction extends Fake implements Transaction {
  _FakeTransaction(this._db);
  final _FakeFirestore _db;
  final List<void Function()> _pendingWrites = [];

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) async {
    final path = documentReference.path;
    final data = _db.docs[path];
    return _FakeDocSnapshot(documentReference.id, data)
        as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    final mapData = Map<String, dynamic>.from(data as Map);
    final path = documentReference.path;
    _pendingWrites.add(() {
      if (options?.merge == true && _db.docs[path] != null) {
        final next = Map<String, dynamic>.from(_db.docs[path]!);
        next.addAll(mapData);
        _db.docs[path] = next;
      } else {
        _db.docs[path] = mapData;
      }
    });
    return this;
  }

  void commit() {
    final touchedCollections = <String>{};
    for (final w in _pendingWrites) {
      w();
    }
    for (final key in _db.docs.keys) {
      touchedCollections.add(key.split('/').first);
    }
    for (final col in touchedCollections) {
      _db._notifyCollectionListeners(col);
    }
  }
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final Map<String, StreamController<QuerySnapshot<Map<String, dynamic>>>>
  _controllers = {};
  Future<void> _txQueue = Future.value();
  int transactionCount = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(this, collectionPath);
  }

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) {
    final prev = _txQueue;
    final completer = Completer<void>();
    _txQueue = completer.future;

    return prev.then((_) async {
      try {
        transactionCount++;
        final tx = _FakeTransaction(this);
        final result = await transactionHandler(tx);
        tx.commit();
        return result;
      } finally {
        completer.complete();
      }
    });
  }

  void _notifyCollectionListeners(String collectionPath) {
    final ctrl = _controllers[collectionPath];
    if (ctrl == null || ctrl.isClosed) return;
    final matching = docs.entries
        .where(
          (e) =>
              e.key.startsWith('$collectionPath/') &&
              !e.key.substring(collectionPath.length + 1).contains('/'),
        )
        .map((e) => _FakeQueryDocSnapshot(e.key.split('/').last, e.value))
        .toList();
    ctrl.add(_FakeQuerySnapshot(matching));
  }

  Future<void> dispose() async {
    for (final ctrl in _controllers.values) {
      await ctrl.close();
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Doctor Practice Schedule & Booking Unit Tests', () {
    final bookingService = BookingService.instance;

    test('DoctorPracticeSchedule model toJson and fromJson', () {
      final schedule = DoctorPracticeSchedule(
        id: 'sched_doc1_2026-09-02',
        doctorId: 'doc1',
        doctorName: 'dr. Nurlitta Dwi',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        dayName: 'Selasa',
        dayNumber: '2',
        startMinutes: 480, // 08:00
        endMinutes: 720, // 12:00
        durationMinutes: 30,
        hasBreak: true,
        breakStartMinutes: 600, // 10:00
        breakEndMinutes: 630, // 10:30
        isActive: true,
      );

      final json = schedule.toJson();
      expect(json['id'], 'sched_doc1_2026-09-02');
      expect(json['startMinutes'], 480);
      expect(json['endMinutes'], 720);
      expect(json['hasBreak'], true);

      final reconstructed = DoctorPracticeSchedule.fromJson(json);
      expect(reconstructed.id, schedule.id);
      expect(reconstructed.doctorId, schedule.doctorId);
      expect(reconstructed.startMinutes, 480);
      expect(reconstructed.endMinutes, 720);
      expect(reconstructed.durationMinutes, 30);
      expect(reconstructed.hasBreak, true);
      expect(reconstructed.breakStartMinutes, 600);
      expect(reconstructed.breakEndMinutes, 630);
      expect(reconstructed.isActive, true);
    });

    test('DoctorBooking status serialization and updates', () {
      final booking = DoctorBooking(
        id: 'booking_123',
        doctorId: 'doc1',
        doctorName: 'dr. Nurlitta Dwi',
        doctorSpecialty: 'Spesialis Jantung & Konsultan Aritmia',
        doctorPhoto: 'assets/images/doctor.png',
        dateDisplay: 'Sel, 2 September 2026',
        dateKey: '2026-09-02',
        timeSlot: '08.00–08.30',
        durationMinutes: 30,
        patientName: 'Nadea Fieldzah Putri',
        patientPhoto: 'https://example.com/nadea.jpg',
        patientPhone: '081234567890',
        status: 'Menunggu Konfirmasi',
        startMinutes: 480,
        endMinutes: 510,
      );

      final json = booking.toJson();
      expect(json['status'], 'Menunggu Konfirmasi');
      expect(json['patientName'], 'Nadea Fieldzah Putri');

      final reconstructed = DoctorBooking.fromJson(json);
      expect(reconstructed.status, 'Menunggu Konfirmasi');
      expect(reconstructed.patientName, 'Nadea Fieldzah Putri');

      final accepted = reconstructed.copyWith(status: 'Diterima');
      expect(accepted.status, 'Diterima');

      final rejected = reconstructed.copyWith(
        status: 'Ditolak',
        rejectionReason: 'Ada tindakan operasi darurat',
      );
      expect(rejected.status, 'Ditolak');
      expect(rejected.rejectionReason, 'Ada tindakan operasi darurat');
    });

    test('generateSlots generates accurate slots based on doctor practice schedule', () {
      final schedule = DoctorPracticeSchedule(
        id: 'sched_doc1_2026-09-02',
        doctorId: 'doc1',
        doctorName: 'dr. Nurlitta Dwi',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        dayName: 'Selasa',
        dayNumber: '2',
        startMinutes: 480, // 08:00
        endMinutes: 720, // 12:00
        durationMinutes: 30,
        hasBreak: true,
        breakStartMinutes: 600, // 10:00
        breakEndMinutes: 630, // 10:30 (jeda 30 menit)
        isActive: true,
      );

      bookingService.simulateScheduleForTesting(schedule);

      final slots = bookingService.generateSlots(
        durationMinutes: 30,
        doctorId: 'doc1',
        dateKey: '2026-09-02',
      );

      // Harusnya ada slot dari 08:00 sampai 12:00 kecuali jeda 10:00-10:30:
      // 08.00–08.30, 08.30–09.00, 09.00–09.30, 09.30–10.00,
      // (10.00-10.30 jeda di-skip),
      // 10.30–11.00, 11.00–11.30, 11.30–12.00
      // Total = 7 slot aktif!
      expect(slots.length, 7);
      expect(slots.first.label, '08.00–08.30');
      expect(slots.last.label, '11.30–12.00');

      final slotStrings = slots.map((s) => s.label).toList();
      expect(slotStrings.contains('10.00–10.30'), isFalse);
      expect(slotStrings.contains('10.30–11.00'), isTrue);
    });

    test('Inactive schedule produces zero slots for patients', () {
      final inactiveSchedule = DoctorPracticeSchedule(
        id: 'sched_doc1_2026-09-03',
        doctorId: 'doc1',
        doctorName: 'dr. Nurlitta Dwi',
        dateKey: '2026-09-03',
        dateDisplay: 'Rab, 3 September 2026',
        dayName: 'Rabu',
        dayNumber: '3',
        startMinutes: 480,
        endMinutes: 720,
        durationMinutes: 30,
        isActive: false, // Dokter libur / nonaktif
      );

      bookingService.simulateScheduleForTesting(inactiveSchedule);

      final slots = bookingService.generateSlots(
        durationMinutes: 30,
        doctorId: 'doc1',
        dateKey: '2026-09-03',
      );

      expect(slots.isEmpty, isTrue);
    });

    test('Booking status affects slot availability: Menunggu Konfirmasi & Diterima locks, Ditolak unlocks', () {
      final testBooking = DoctorBooking(
        id: 'booking_slot_1',
        doctorId: 'doc1',
        doctorName: 'dr. Nurlitta Dwi',
        doctorSpecialty: 'Spesialis Jantung & Konsultan Aritmia',
        doctorPhoto: 'assets/images/doctor.png',
        dateDisplay: 'Sel, 2 September 2026',
        dateKey: '2026-09-02',
        timeSlot: '08.00–08.30',
        durationMinutes: 30,
        patientName: 'Ahmad Pasien',
        status: 'Menunggu Konfirmasi',
        startMinutes: 480,
        endMinutes: 510,
      );

      bookingService.simulateBookingForTesting(testBooking);

      // Slot harus terdeteksi booked
      expect(
        bookingService.isSlotBooked(
          doctorId: 'doc1',
          dateKey: '2026-09-02',
          startMinutes: 480,
          endMinutes: 510,
        ),
        isTrue,
      );

      // Dokter menerima booking -> slot tetap terkunci
      final acceptedBooking = testBooking.copyWith(status: 'Diterima');
      bookingService.simulateBookingForTesting(acceptedBooking);
      expect(
        bookingService.isSlotBooked(
          doctorId: 'doc1',
          dateKey: '2026-09-02',
          startMinutes: 480,
          endMinutes: 510,
        ),
        isTrue,
      );

      // Dokter menolak booking -> slot harus kembali tersedia
      final rejectedBooking = testBooking.copyWith(status: 'Ditolak');
      bookingService.simulateBookingForTesting(rejectedBooking);
      expect(
        bookingService.isSlotBooked(
          doctorId: 'doc1',
          dateKey: '2026-09-02',
          startMinutes: 480,
          endMinutes: 510,
        ),
        isFalse,
      );
    });
  });

  group('Booking Integration Requirements (Firestore, Atomic, 30m, Chat, Notifications)', () {
    late _FakeFirestore db;
    late _FakeAuth auth;
    final bookingService = BookingService.instance;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await bookingService.resetForTesting();
      db = _FakeFirestore();
      auth = _FakeAuth();
      db.docs['doctors/doc_asya'] = {
        'uid': 'doc_asya',
        'role': 'doctor',
        'nama': 'dr. Asya Catherine',
        'isActive': true,
        'verifiedByAdmin': true,
      };
      db.docs['doctor_schedules/sched_doc_asya_2026-09-02'] = DoctorPracticeSchedule(
        id: 'sched_doc_asya_2026-09-02',
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        dayName: 'Sel',
        dayNumber: '2',
        startMinutes: 480, // 08.00
        endMinutes: 600, // 10.00
        durationMinutes: 30,
        hasBreak: true,
        breakStartMinutes: 540, // 09.00
        breakEndMinutes: 570, // 09.30
        isActive: true,
      ).toMap();
    });

    tearDown(() async {
      await bookingService.resetForTesting();
      await db.dispose();
    });

    test('Booking berhasil dengan transaksi atomik, durasi 30 menit, dan chatId deterministik', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      final dispatchedEvents = <String>[];
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (booking, eventType) async {
          dispatchedEvents.add('${booking.id}:$eventType');
        },
      );

      final ok = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: 'assets/images/dokter_asya.jpg',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );

      expect(ok, isTrue);
      expect(db.transactionCount, 1);
      final saved = bookingService.bookings.first;
      expect(saved.durationMinutes, 30);
      expect(
        saved.chatId,
        ChatService.instance.computeChatId(
          patientId: 'pat_1',
          doctorId: 'doc_asya',
        ),
      );
      expect(
        db.docs['consultation_bookings/${saved.id}']?['chatId'],
        saved.chatId,
      );
      expect(
        db.docs['consultation_slot_locks/${BookingService.buildSlotLockId(doctorId: 'doc_asya', dateKey: '2026-09-02', startMinutes: 480)}']?['isBlocked'],
        isTrue,
      );
      expect(dispatchedEvents.length, 1);
    });

    test('Durasi selain 30 menit ditolak dan generateSlots selalu 30 menit', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (_, _) async {},
      );

      final res60 = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 540,
        durationMinutes: 60,
        timeSlot: '08.00–09.00',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(res60, isFalse);

      final resMismatchRange = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 525,
        durationMinutes: 30,
        timeSlot: '08.00–08.45',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(resMismatchRange, isFalse);

      await bookingService.fetchSlotsFromFirestore(
        doctorId: 'doc_asya',
        dateKey: '2026-09-02',
      );
      final slotsEvenIfCalled60 = bookingService.generateSlots(
        durationMinutes: 60,
        doctorId: 'doc_asya',
        dateKey: '2026-09-02',
      );
      expect(slotsEvenIfCalled60.isNotEmpty, isTrue);
      expect(
        slotsEvenIfCalled60.every((s) => s.endMinutes - s.startMinutes == 30),
        isTrue,
      );
    });

    test('Booking pada slot terisi ditolak dan dua booking bersamaan tidak double booking', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (_, _) async {},
      );

      final f1 = bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      final f2 = bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );

      final results = await Future.wait([f1, f2]);
      expect(results.where((r) => r == true).length, 1);
      expect(results.where((r) => r == false).length, 1);

      // Pasien lain mencoba slot yang sama setelahnya -> ditolak
      auth.setUser(_FakeAuthUser('pat_2'));
      final thirdAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_2',
        patientName: 'Siti',
      );
      expect(thirdAttempt, isFalse);

      // Pasien hanya melihat slot tersedia via getAvailableSlots
      final available = bookingService.getAvailableSlots(
        doctorId: 'doc_asya',
        dateKey: '2026-09-02',
      );
      expect(available.any((s) => s.label == '08.00–08.30'), isFalse);
      expect(available.any((s) => s.label == '08.30–09.00'), isTrue);
    });

    test('Pembatalan melepaskan slot namun mempertahankan riwayat booking', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (_, _) async {},
      );

      final booked = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(booked, isTrue);
      final firstBooking = bookingService.bookings.first;

      final cancelled = await bookingService.cancelBooking(
        firstBooking.id,
        reason: 'Berhalangan hadir',
      );
      expect(cancelled, isTrue);

      // Riwayat booking tetap ada dengan status Dibatalkan
      final historyRecord = bookingService.getBookingById(firstBooking.id);
      expect(historyRecord, isNotNull);
      expect(historyRecord!.status, 'Dibatalkan');

      // Slot 08.00–08.30 kembali terbuka untuk pasien kedua
      auth.setUser(_FakeAuthUser('pat_2'));
      final rebooked = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_2',
        patientName: 'Siti',
      );
      expect(rebooked, isTrue);
      expect(bookingService.bookings.length, 2);
    });

    test('Jadwal praktik dinamis dari Firestore menghormati jam, istirahat, dan status libur', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (_, _) async {},
      );

      final slots = await bookingService.fetchSlotsFromFirestore(
        doctorId: 'doc_asya',
        dateKey: '2026-09-02',
      );
      // 08.00-10.00 dengan istirahat 09.00-09.30 => 08.00-08.30, 08.30-09.00, 09.30-10.00
      expect(slots.map((s) => s.label).toList(), [
        '08.00–08.30',
        '08.30–09.00',
        '09.30–10.00',
      ]);

      // Booking di jam istirahat (09.00-09.30) ditolak
      final breakAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        timeSlot: '09.00–09.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(breakAttempt, isFalse);

      // Dokter menonaktifkan jadwal di Firestore -> slot kosong & booking ditolak
      await bookingService.toggleScheduleActive(
        'sched_doc_asya_2026-09-02',
        false,
      );
      final inactiveSlots = await bookingService.fetchSlotsFromFirestore(
        doctorId: 'doc_asya',
        dateKey: '2026-09-02',
      );
      expect(inactiveSlots, isEmpty);

      final inactiveAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(inactiveAttempt, isFalse);
    });

    test('Validasi peserta booking menolak pengguna tidak berhak, spoofing UID, dan self-booking', () async {
      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (_, _) async {},
      );

      // 1. Unauthenticated ditolak
      auth.setUser(null);
      final unauthAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(unauthAttempt, isFalse);

      // 2. Spoofing patientId berbeda dari auth.uid ditolak
      auth.setUser(_FakeAuthUser('pat_1'));
      final spoofAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_other',
        patientName: 'Budi',
      );
      expect(spoofAttempt, isFalse);

      // 3. Self-booking (dokter memesan dirinya sendiri) ditolak
      auth.setUser(_FakeAuthUser('doc_asya'));
      final selfAttempt = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'doc_asya',
        patientName: 'dr. Asya',
      );
      expect(selfAttempt, isFalse);

      // 4. Booking sah oleh pat_1
      auth.setUser(_FakeAuthUser('pat_1'));
      final valid = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );
      expect(valid, isTrue);
      final booking = bookingService.bookings.first;

      // 5. Orang luar tidak boleh membatalkan booking pat_1
      auth.setUser(_FakeAuthUser('intruder_99'));
      expect(await bookingService.cancelBooking(booking.id), isFalse);

      // 6. Pasien tidak boleh menerima/menyetujui booking (hanya dokter)
      auth.setUser(_FakeAuthUser('pat_1'));
      expect(
        await bookingService.updateBookingStatus(booking.id, 'Diterima'),
        isFalse,
      );

      // 7. Dokter pemilik sah boleh menerima booking
      auth.setUser(_FakeAuthUser('doc_asya'));
      expect(
        await bookingService.updateBookingStatus(booking.id, 'Diterima'),
        isTrue,
      );
      expect(bookingService.isParticipantOfBooking(booking: booking, userId: 'pat_1'), isTrue);
      expect(bookingService.isParticipantOfBooking(booking: booking, userId: 'doc_asya'), isTrue);
      expect(bookingService.isParticipantOfBooking(booking: booking, userId: 'intruder_99'), isFalse);
    });

    test('Kegagalan notifikasi tidak membatalkan booking dan notifikasi tidak terkirim berulang', () async {
      auth.setUser(_FakeAuthUser('pat_1'));
      int notifyAttempts = 0;

      bookingService.configureForTesting(
        firestore: db,
        auth: auth,
        onNotify: (booking, eventType) async {
          notifyAttempts++;
          throw StateError('Notification plugin failed');
        },
      );

      final ok = await bookingService.bookSlot(
        doctorId: 'doc_asya',
        doctorName: 'dr. Asya Catherine',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 480,
        endMinutes: 510,
        durationMinutes: 30,
        timeSlot: '08.00–08.30',
        patientId: 'pat_1',
        patientName: 'Budi',
      );

      expect(ok, isTrue);
      expect(notifyAttempts, 1);
      expect(bookingService.bookings.length, 1);
      expect(
        db.docs.containsKey('consultation_bookings/${bookingService.bookings.first.id}'),
        isTrue,
      );
      expect(
        bookingService.dispatchedNotificationKeys.contains(
          'booking_${bookingService.bookings.first.id}_created',
        ),
        isTrue,
      );
    });
  });
}
