// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/reminder_notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  const doctorId = 'doc_cardio_1';
  const doctorName = 'dr. Budi Santoso, Sp.JP';
  const doctorSpecialty = 'Spesialis Jantung';
  const patientId = 'pat_user_1';
  const patientName = 'Siti Rahma';
  const dateKey = '2026-12-02';
  const dateDisplay = 'Rab, 2 Desember 2026';

  late _FakeFirestore fakeFirestore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fakeFirestore = _FakeFirestore();
    await ReminderNotificationService.instance.resetForTesting();
    await BookingService.instance.resetForTesting(clearPrefs: true);
    BookingService.instance.configureForTesting(firestore: fakeFirestore);
    await ReminderNotificationService.instance.init();
  });

  tearDown(() async {
    await ReminderNotificationService.instance.resetForTesting();
    await BookingService.instance.resetForTesting(clearPrefs: true);
    await fakeFirestore.dispose();
  });

  Future<DoctorBooking> createTestBooking({
    required DateTime startAt,
    String timeSlot = '10.00 - 10.30',
    int startMinutes = 600,
    int endMinutes = 630,
  }) async {
    final ok = await BookingService.instance.bookSlot(
      doctorId: doctorId,
      doctorName: doctorName,
      doctorSpecialty: doctorSpecialty,
      doctorPhoto: '',
      dateKey: dateKey,
      dateDisplay: dateDisplay,
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      durationMinutes: 30,
      timeSlot: timeSlot,
      patientId: patientId,
      patientName: patientName,
      startAt: startAt,
      endAt: startAt.add(const Duration(minutes: 30)),
    );
    expect(ok, isTrue);
    return BookingService.instance.bookings.first;
  }

  test('1. Pengingat 15 menit sebelum mulai & 5 menit sebelum berakhir dikirim ke pasien dan dokter secara idempoten', () async {
    final startAt = DateTime(2026, 12, 2, 10, 0);
    final endAt = startAt.add(const Duration(minutes: 30));
    final booking = await createTestBooking(startAt: startAt);

    expect(booking.status, equals('confirmed'));

    // Pada T-15 menit sebelum mulai -> pasien & dokter menerima pengingat
    final emitted15 = await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: startAt.subtract(const Duration(minutes: 15)),
    );

    expect(
      emitted15.where((r) => r.id == 'cons_${booking.id}_15m_start_patient'),
      hasLength(1),
    );
    expect(
      emitted15.where((r) => r.id == 'cons_${booking.id}_15m_start_doctor'),
      hasLength(1),
    );
    expect(emitted15.every((r) => r.bookingId == booking.id), isTrue);
    expect(emitted15.every((r) => r.chatId == booking.chatId), isTrue);

    // Pengecekan ulang di rentang T-10 menit tidak boleh memicu duplikasi
    final emitted10 = await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: startAt.subtract(const Duration(minutes: 10)),
    );
    expect(emitted10, isEmpty);

    // Pada saat sesi berjalan (T+25m, atau 5 menit sebelum berakhir) -> status in_progress & notif 5 menit berakhir dikirim ke pasien & dokter
    final emitted5End = await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: endAt.subtract(const Duration(minutes: 5)),
    );

    expect(
      emitted5End.where((r) => r.id == 'cons_${booking.id}_5m_end_patient'),
      hasLength(1),
    );
    expect(
      emitted5End.where((r) => r.id == 'cons_${booking.id}_5m_end_doctor'),
      hasLength(1),
    );

    // Cek idempotensi lintas re-pengecekan (key persisten di SharedPreferences)
    await ReminderNotificationService.instance.checkAutomaticRemindersForTesting(
      nowOverride: endAt.subtract(const Duration(minutes: 2)),
    );
    final matching5End = ReminderNotificationService.instance.activeReminders
        .where((r) => r.id.startsWith('cons_${booking.id}_5m_end_'))
        .toList();
    expect(matching5End, hasLength(2));
  });

  test('2. Pembatalan booking membersihkan pengingat aktif & mencegah trigger 15m/5m di masa depan', () async {
    final startAt = DateTime(2026, 12, 2, 11, 0);
    final endAt = startAt.add(const Duration(minutes: 30));
    final booking = await createTestBooking(
      startAt: startAt,
      timeSlot: '11.00 - 11.30',
      startMinutes: 660,
      endMinutes: 690,
    );

    // Pastikan pengingat awal saat booking berhasil terdaftar
    expect(
      ReminderNotificationService.instance.activeReminders
          .where((r) => r.bookingId == booking.id),
      isNotEmpty,
    );

    // Trigger pengingat 15 menit sebelum mulai
    await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: startAt.subtract(const Duration(minutes: 12)),
    );
    expect(
      ReminderNotificationService.instance.activeReminders
          .where((r) => r.bookingId == booking.id)
          .length,
      greaterThanOrEqualTo(2),
    );

    // Batalkan booking
    final cancelled = await BookingService.instance.cancelBooking(
      booking.id,
      reason: 'Pasien berhalangan',
      actorId: patientId,
    );
    expect(cancelled, isTrue);

    // Semua pengingat aktif terkait booking harus dibersihkan
    expect(
      ReminderNotificationService.instance.activeReminders
          .where((r) => r.bookingId == booking.id),
      isEmpty,
    );
    expect(
      ReminderNotificationService.instance.cancelledBookingIdsForTesting,
      contains(booking.id),
    );

    // Cek mendekati akhir sesi tidak boleh memicu pengingat apa pun lagi
    final afterCancel = await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: endAt.subtract(const Duration(minutes: 4)),
    );
    expect(afterCancel, isEmpty);
  });

  test('3. Siklus status otomatis confirmed -> in_progress -> completed tepat jadwal meski peserta terlambat atau tidak hadir', () async {
    final startAt = DateTime(2026, 12, 2, 13, 0);
    final endAt = startAt.add(const Duration(minutes: 30));
    final booking = await createTestBooking(
      startAt: startAt,
      timeSlot: '13.00 - 13.30',
      startMinutes: 780,
      endMinutes: 810,
    );

    // Sebelum startAt: tetap confirmed
    await BookingService.instance.syncScheduledBookingStatuses(
      now: startAt.subtract(const Duration(minutes: 1)),
    );
    expect(BookingService.instance.bookings.first.status, equals('confirmed'));

    // Saat tepat startAt (bahkan tanpa ada pesan chat / keterlambatan peserta): transisi ke in_progress
    await BookingService.instance.syncScheduledBookingStatuses(now: startAt);
    expect(BookingService.instance.bookings.first.status, equals('in_progress'));
    expect(
      BookingService.isConfirmedChatStatus(
        BookingService.instance.bookings.first.status,
      ),
      isTrue,
    );

    // Tepat saat endAt (bahkan jika peserta tidak pernah mengirim pesan atau terlambat): berakhir menjadi completed
    await BookingService.instance.syncScheduledBookingStatuses(now: endAt);
    final completedBooking = BookingService.instance.bookings.first;
    expect(completedBooking.id, equals(booking.id));
    expect(completedBooking.status, equals('completed'));

    // Sinkronisasi ke dokumen Firestore booking & chat juga tercatat
    final remoteBooking = await fakeFirestore
        .collection('consultation_bookings')
        .doc(booking.id)
        .get();
    expect(remoteBooking.data()?['status'], equals('completed'));

    final remoteChat = await fakeFirestore
        .collection('chats')
        .doc(booking.chatId)
        .get();
    expect(remoteChat.data()?['status'], equals('completed'));
    expect(remoteChat.data()?['bookingStatus'], equals('completed'));
  });

  test('4. Transisi langsung confirmed -> completed tetap terjadi saat endAt meskipun app sempat terlewat fase in_progress', () async {
    final startAt = DateTime(2026, 12, 2, 15, 0);
    final endAt = startAt.add(const Duration(minutes: 30));
    final booking = await createTestBooking(
      startAt: startAt,
      timeSlot: '15.00 - 15.30',
      startMinutes: 900,
      endMinutes: 930,
    );

    expect(booking.status, equals('confirmed'));

    await ReminderNotificationService.instance
        .checkAutomaticRemindersForTesting(
      nowOverride: endAt.add(const Duration(minutes: 5)),
    );

    expect(BookingService.instance.bookings.first.status, equals('completed'));
  });
}
