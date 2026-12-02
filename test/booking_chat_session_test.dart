// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/konsultasi_dokter_page.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/chat_notification_service.dart';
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
  final _InMemoryFirestore _db;
  @override
  final String path;

  @override
  String get id => path.split('/').last;

  String get _parentCollectionPath {
    final idx = path.lastIndexOf('/');
    return idx == -1 ? '' : path.substring(0, idx);
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(_db, '$path/$collectionPath');
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id, _db.docs[path]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _db._applyWrite(path, data, merge: options?.merge == true);
    _db._notify(_parentCollectionPath, docPath: path);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (!_db.docs.containsKey(path)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'not-found',
        message: 'Document $path does not exist',
      );
    }
    final converted = <String, dynamic>{};
    for (final entry in data.entries) {
      converted[entry.key.toString()] = entry.value;
    }
    _db._applyWrite(path, converted, merge: true);
    _db._notify(_parentCollectionPath, docPath: path);
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    yield _FakeDocSnapshot(id, _db.docs[path]);
    final ctrl = _db._docControllers.putIfAbsent(
      path,
      () => StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast(),
    );
    yield* ctrl.stream;
  }

  @override
  Future<void> delete() async {
    _db.docs.remove(path);
    _db._notify(_parentCollectionPath, docPath: path);
  }
}

class _FakeQuery extends Fake implements Query<Map<String, dynamic>> {
  _FakeQuery(this._db, this._collectionPath, this._filters);
  final _InMemoryFirestore _db;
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
  }) async* {
    yield _FakeQuerySnapshot(_matchingDocs());
    final ctrl = _db._colControllers.putIfAbsent(
      _collectionPath,
      () => StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(),
    );
    yield* ctrl.stream.map((_) => _FakeQuerySnapshot(_matchingDocs()));
  }
}

class _FakeCollectionRef extends _FakeQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(_InMemoryFirestore db, String path)
    : super(db, path, const []);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _FakeDocRef(_db, '$_collectionPath/${path ?? 'auto_id'}');
  }
}

class _FakeTransaction extends Fake implements Transaction {
  _FakeTransaction(this._db);
  final _InMemoryFirestore _db;
  final List<void Function()> _pendingWrites = [];
  final Set<String> _touchedDocPaths = {};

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
    _touchedDocPaths.add(path);
    _pendingWrites.add(() {
      _db._applyWrite(path, mapData, merge: options?.merge == true);
    });
    return this;
  }

  void commit() {
    for (final w in _pendingWrites) {
      w();
    }
    for (final path in _touchedDocPaths) {
      final idx = path.lastIndexOf('/');
      final col = idx == -1 ? '' : path.substring(0, idx);
      _db._notify(col, docPath: path);
    }
  }
}

class _InMemoryFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final Map<String, StreamController<QuerySnapshot<Map<String, dynamic>>>>
  _colControllers = {};
  final Map<String, StreamController<DocumentSnapshot<Map<String, dynamic>>>>
  _docControllers = {};
  Future<void> _txQueue = Future.value();
  DateTime clockNow = DateTime(2026, 6, 15, 9, 0);

  dynamic _materializeValue(dynamic existing, dynamic incoming) {
    final serverTs = FieldValue.serverTimestamp();
    final incOne = FieldValue.increment(1);
    if (incoming == serverTs) {
      return Timestamp.fromDate(clockNow);
    }
    if (incoming == incOne) {
      return (existing is num ? existing.toInt() : 0) + 1;
    }
    return incoming;
  }

  void _applyWrite(
    String path,
    Map<String, dynamic> incoming, {
    required bool merge,
  }) {
    final base = merge && docs[path] != null
        ? Map<String, dynamic>.from(docs[path]!)
        : <String, dynamic>{};
    for (final entry in incoming.entries) {
      base[entry.key] = _materializeValue(base[entry.key], entry.value);
    }
    docs[path] = base;
  }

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

  void _notify(String collectionPath, {String? docPath}) {
    if (collectionPath.isNotEmpty) {
      final ctrl = _colControllers[collectionPath];
      if (ctrl != null && !ctrl.isClosed && ctrl.hasListener) {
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
    }
    if (docPath != null) {
      final dCtrl = _docControllers[docPath];
      if (dCtrl != null && !dCtrl.isClosed && dCtrl.hasListener) {
        dCtrl.add(_FakeDocSnapshot(docPath.split('/').last, docs[docPath]));
      }
    }
  }

  Future<void> dispose() async {
    for (final c in _colControllers.values) {
      await c.close();
    }
    for (final c in _docControllers.values) {
      await c.close();
    }
    _colControllers.clear();
    _docControllers.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const patientUid = 'pat_uid_100';
  const doctorUid = 'doc_uid_200';
  const outsiderUid = 'intruder_uid_999';
  const dateKey = '2026-06-15';
  const startMinutes = 540; // 09:00
  const endMinutes = 570; // 09:30
  final sessionStart = DateTime(2026, 6, 15, 9, 0);
  final sessionEnd = DateTime(2026, 6, 15, 9, 30);

  late _InMemoryFirestore fakeDb;
  late _FakeAuth fakeAuth;
  late BookingService bookingService;
  late DateTime testNow;
  late ChatService chatService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    bookingService = BookingService.instance;
    await bookingService.resetForTesting();
    await ChatNotificationService.instance.resetForTesting();
    fakeDb = _InMemoryFirestore();
    fakeAuth = _FakeAuth()..setUser(_FakeAuthUser(patientUid));
    testNow = DateTime(2026, 6, 15, 8, 50);

    fakeDb.docs['doctors/$doctorUid'] = {
      'uid': doctorUid,
      'role': 'doctor',
      'nama': 'dr. Asya Catherine',
      'isActive': true,
      'verifiedByAdmin': true,
    };

    // Jadwal praktik dokter aktif untuk 2026-06-15 (08:00 - 12:00)
    fakeDb.docs['doctor_schedules/${doctorUid}_$dateKey'] = DoctorPracticeSchedule(
      id: '${doctorUid}_$dateKey',
      doctorId: doctorUid,
      doctorName: 'dr. Asya Catherine',
      dateKey: dateKey,
      dateDisplay: 'Sen, 15 Jun 2026',
      dayName: 'Sen',
      dayNumber: '15',
      startMinutes: 480,
      endMinutes: 720,
      durationMinutes: 30,
      hasBreak: false,
      breakStartMinutes: 720,
      breakEndMinutes: 780,
      isActive: true,
    ).toMap();

    bookingService.configureForTesting(
      firestore: fakeDb,
      auth: fakeAuth,
      onNotify: (_, _) async {},
    );
    ChatNotificationService.instance.configureForTesting(
      firestore: fakeDb,
      auth: fakeAuth,
    );
    chatService = ChatService.forTesting(
      firestore: fakeDb,
      auth: fakeAuth,
      bookingService: bookingService,
      nowProvider: () => testNow,
    );
    await Future<void>.delayed(Duration.zero);
  });

  tearDown(() async {
    chatService.dispose();
    await ChatNotificationService.instance.resetForTesting();
    await bookingService.resetForTesting();
    await fakeDb.dispose();
  });

  Future<DoctorBooking> createConfirmedBooking() async {
    final ok = await bookingService.bookSlot(
      doctorId: doctorUid,
      doctorName: 'dr. Asya Catherine',
      doctorSpecialty: 'Spesialis Jantung',
      doctorPhoto: 'assets/images/dokter.png',
      dateKey: dateKey,
      dateDisplay: '15 Jun 2026',
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      durationMinutes: BookingService.requiredDurationMinutes,
      timeSlot: '09.00 – 09.30',
      patientId: patientUid,
      patientName: 'Pasien Budi',
      patientPhoto: '',
      patientPhone: '08123456789',
    );
    expect(ok, isTrue);
    return bookingService.bookings.firstWhere(
      (b) => b.doctorId == doctorUid && b.patientId == patientUid,
    );
  }

  group('Booking-scoped Shared Chat Room & 30-Minute Session Rules', () {
    test(
      '1 & 2. Booking otomatis confirmed, chatId pasien & dokter identik, dan dokumen chats/{chatId} dibuat di Firestore',
      () async {
        final booking = await createConfirmedBooking();

        // Status otomatis confirmed dan durasi tepat 30 menit
        expect(booking.status, equals('confirmed'));
        expect(booking.durationMinutes, equals(30));
        expect(booking.startAt, equals(sessionStart));
        expect(booking.endAt, equals(sessionEnd));

        // Identik antara BookingService dan ChatService (pasien vs dokter)
        final patientComputedId = BookingService.computeBookingChatId(
          patientId: patientUid,
          doctorId: doctorUid,
        );
        final doctorSideComputedId = chatService.computeChatId(
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(booking.chatId, equals(patientComputedId));
        expect(booking.chatId, equals(doctorSideComputedId));

        // Dokumen chats/{chatId} benar-benar ada di Firestore dengan field lengkap
        final chatDoc = fakeDb.docs['chats/${booking.chatId}'];
        expect(chatDoc, isNotNull);
        expect(chatDoc!['chatId'], equals(booking.chatId));
        expect(chatDoc['bookingId'], equals(booking.id));
        expect(chatDoc['patientId'], equals(patientUid));
        expect(chatDoc['doctorId'], equals(doctorUid));
        expect(chatDoc['status'], equals('confirmed'));
        expect(chatDoc['durationMinutes'], equals(30));
        expect(
          BookingService.parseDateTimeValue(chatDoc['startAt']),
          equals(sessionStart),
        );
        expect(
          BookingService.parseDateTimeValue(chatDoc['endAt']),
          equals(sessionEnd),
        );
      },
    );

    test(
      '3. Booking/pembukaan ulang ruang chat yang sama tidak membuat chat room duplikat',
      () async {
        final booking = await createConfirmedBooking();

        // Pasien dan dokter membuka ruang chat melalui getOrCreateChatRoom
        final roomIdFromPatient = await chatService.getOrCreateChatRoom(
          doctorName: 'dr. Asya Catherine',
          doctorPhoto: 'assets/images/dokter.png',
          doctorSpecialty: 'Spesialis Jantung',
          doctorId: doctorUid,
          patientId: patientUid,
          patientName: 'Pasien Budi',
        );
        fakeAuth.setUser(_FakeAuthUser(doctorUid));
        final roomIdFromDoctor = await chatService.getOrCreateChatRoom(
          doctorName: 'dr. Asya Catherine',
          doctorPhoto: 'assets/images/dokter.png',
          doctorSpecialty: 'Spesialis Jantung',
          doctorId: doctorUid,
          patientId: patientUid,
          patientName: 'Pasien Budi',
        );

        expect(roomIdFromPatient, equals(booking.chatId));
        expect(roomIdFromDoctor, equals(booking.chatId));

        final chatDocCount = fakeDb.docs.keys
            .where((k) => k.startsWith('chats/') && !k.contains('/messages/'))
            .length;
        expect(chatDocCount, equals(1));
        expect(
          fakeDb.docs['chats/${booking.chatId}']?['bookingId'],
          equals(booking.id),
        );
      },
    );

    test('4. Kirim pesan ditolak sebelum startAt', () async {
      final booking = await createConfirmedBooking();
      testNow = DateTime(2026, 6, 15, 8, 59, 59); // 1 detik sebelum 09:00
      fakeDb.clockNow = testNow;

      final patientSend = await chatService.sendMessage(
        chatId: booking.chatId,
        message: 'Halo dok, saya masuk lebih awal',
        senderRole: 'patient',
        senderName: 'Pasien Budi',
        patientId: patientUid,
        doctorId: doctorUid,
      );
      expect(patientSend, isFalse);

      fakeAuth.setUser(_FakeAuthUser(doctorUid));
      chatService.setActiveRole('doctor');
      final doctorSend = await chatService.sendMessage(
        chatId: booking.chatId,
        message: 'Halo pasien sebelum jam mulai',
        senderRole: 'doctor',
        senderName: 'dr. Asya Catherine',
        patientId: patientUid,
        doctorId: doctorUid,
      );
      expect(doctorSend, isFalse);

      final persistedMessages = fakeDb.docs.keys
          .where((k) => k.startsWith('chats/${booking.chatId}/messages/'))
          .toList();
      expect(persistedMessages, isEmpty);
      expect(chatService.getCachedMessages(booking.chatId), isEmpty);
    });

    test(
      '5, 6 & 7. Pesan berhasil pada rentang [startAt, endAt), keterlambatan tidak menggeser endAt, tepat di endAt ditolak, dan riwayat tetap bisa dibaca setelah endAt',
      () async {
        final booking = await createConfirmedBooking();

        // Pasien masuk telat 20 menit (09:20) — masih dalam [09:00, 09:30)
        testNow = DateTime(2026, 6, 15, 9, 20);
        fakeDb.clockNow = testNow;
        chatService.setActiveRole('patient');
        fakeAuth.setUser(_FakeAuthUser(patientUid));

        final patSent = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Maaf dok baru bergabung, dada saya agak nyeri.',
          senderRole: 'patient',
          senderName: 'Pasien Budi',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(patSent, isTrue);

        // Dokter membalas pada 09:25
        testNow = DateTime(2026, 6, 15, 9, 25);
        fakeDb.clockNow = testNow;
        chatService.setActiveRole('doctor');
        fakeAuth.setUser(_FakeAuthUser(doctorUid));

        final docSent = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Baik Pak Budi, sejak kapan nyeri dadanya terasa?',
          senderRole: 'doctor',
          senderName: 'dr. Asya Catherine',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(docSent, isTrue);

        // Pastikan startAt dan endAt tidak bergeser walau pasien masuk di menit ke-20
        expect(
          BookingService.parseDateTimeValue(
            fakeDb.docs['chats/${booking.chatId}']?['startAt'],
          ),
          equals(sessionStart),
        );
        expect(
          BookingService.parseDateTimeValue(
            fakeDb.docs['chats/${booking.chatId}']?['endAt'],
          ),
          equals(sessionEnd),
        );

        // Tepat pada endAt (09:30:00) -> eksklusif, harus ditolak!
        testNow = sessionEnd;
        fakeDb.clockNow = testNow;
        final rejectedAtEnd = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Pesan tepat saat sesi selesai',
          senderRole: 'doctor',
          senderName: 'dr. Asya Catherine',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(rejectedAtEnd, isFalse);

        // Setelah endAt (09:40:00) -> pasien & dokter tidak dapat mengirim pesan baru
        testNow = DateTime(2026, 6, 15, 9, 40);
        fakeDb.clockNow = testNow;
        chatService.setActiveRole('patient');
        fakeAuth.setUser(_FakeAuthUser(patientUid));
        final rejectedAfterEnd = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Pesan susulan setelah sesi berakhir',
          senderRole: 'patient',
          senderName: 'Pasien Budi',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(rejectedAfterEnd, isFalse);

        // Riwayat pesan yang terkirim pada [09:00, 09:30) tetap dapat dibaca (read-only)
        final historyEvents = await chatService
            .getMessagesStream(booking.chatId)
            .take(2)
            .toList();
        final latestHistory = historyEvents.last;
        expect(latestHistory.length, equals(2));
        expect(
          latestHistory.map((m) => m.message),
          containsAll([
            'Maaf dok baru bergabung, dada saya agak nyeri.',
            'Baik Pak Budi, sejak kapan nyeri dadanya terasa?',
          ]),
        );

        // Dokter juga tetap dapat membaca riwayat read-only setelah endAt
        fakeAuth.setUser(_FakeAuthUser(doctorUid));
        chatService.setActiveRole('doctor');
        final doctorReadEvents = await chatService
            .getMessagesStream(booking.chatId)
            .take(2)
            .toList();
        expect(doctorReadEvents.last.length, equals(2));
      },
    );

    test(
      '8. User non-peserta ditolak saat membaca maupun mengirim pesan',
      () async {
        final booking = await createConfirmedBooking();

        // Kirim 1 pesan valid saat sesi aktif
        testNow = DateTime(2026, 6, 15, 9, 10);
        fakeDb.clockNow = testNow;
        expect(
          await chatService.sendMessage(
            chatId: booking.chatId,
            message: 'Pesan rahasia medis pasien',
            senderRole: 'patient',
            senderName: 'Pasien Budi',
            patientId: patientUid,
            doctorId: doctorUid,
          ),
          isTrue,
        );

        // Pihak ketiga mencoba mengakses & mengirim pesan
        fakeAuth.setUser(_FakeAuthUser(outsiderUid));
        chatService.setActiveRole('patient');

        final validation = await chatService.fetchAndValidateChatSessionAccess(
          chatId: booking.chatId,
        );
        expect(validation.state, equals(ChatSessionAccessState.unauthorized));
        expect(validation.canRead, isFalse);
        expect(validation.canSend, isFalse);

        final outsiderSend = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Pesan penyusup',
          senderRole: 'patient',
          senderName: 'Penyusup',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(outsiderSend, isFalse);

        // Stream pesan tidak mengembalikan isi riwayat untuk non-peserta
        final outsiderMessages = await chatService
            .getMessagesStream(booking.chatId)
            .first;
        expect(outsiderMessages, isEmpty);
      },
    );

    test(
      '9. Konsistensi status booking: pembatalan mengupdate chats/{chatId} dan mengunci pengiriman pesan',
      () async {
        final booking = await createConfirmedBooking();
        testNow = DateTime(2026, 6, 15, 9, 10);
        fakeDb.clockNow = testNow;

        await bookingService.updateBookingStatus(booking.id, 'Dibatalkan');
        expect(
          fakeDb.docs['chats/${booking.chatId}']?['status'],
          equals('Dibatalkan'),
        );

        final sendAfterCancel = await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Coba chat setelah dibatalkan',
          senderRole: 'patient',
          senderName: 'Pasien Budi',
          patientId: patientUid,
          doctorId: doctorUid,
        );
        expect(sendAfterCancel, isFalse);
      },
    );

    testWidgets(
      '10. KonsultasiDokterPage menampilkan mode read-only sebelum startAt / sesudah endAt, aktif saat sesi, dan memblokir non-peserta',
      (WidgetTester tester) async {
        final booking = await createConfirmedBooking();

        // Kirim 1 pesan aktif pada 09:10 agar muncul di riwayat read-only
        testNow = DateTime(2026, 6, 15, 9, 10);
        fakeDb.clockNow = testNow;
        await chatService.sendMessage(
          chatId: booking.chatId,
          message: 'Riwayat konsultasi aktif',
          senderRole: 'patient',
          senderName: 'Pasien Budi',
          patientId: patientUid,
          doctorId: doctorUid,
        );

        // A. Sebelum startAt (08:50) -> read-only banner + TextField disabled
        testNow = DateTime(2026, 6, 15, 8, 50);
        await tester.pumpWidget(
          MaterialApp(
            home: KonsultasiDokterPage(
              chatId: booking.chatId,
              bookingId: booking.id,
              patientId: patientUid,
              patientName: 'Pasien Budi',
              doctorId: doctorUid,
              doctorName: 'dr. Asya Catherine',
              chatService: chatService,
              nowProvider: () => testNow,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('belum dimulai'), findsWidgets);
        final beforeField = tester.widget<TextField>(find.byType(TextField));
        expect(beforeField.enabled, isFalse);

        // B. Saat sesi aktif (09:15) -> TextField enabled
        testNow = DateTime(2026, 6, 15, 9, 15);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('active_session_view'),
            home: KonsultasiDokterPage(
              chatId: booking.chatId,
              bookingId: booking.id,
              patientId: patientUid,
              patientName: 'Pasien Budi',
              doctorId: doctorUid,
              doctorName: 'dr. Asya Catherine',
              chatService: chatService,
              nowProvider: () => testNow,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final activeField = tester.widget<TextField>(find.byType(TextField));
        expect(activeField.enabled, isTrue);

        // C. Setelah endAt (09:30) -> read-only, input disabled, riwayat tetap tampil
        testNow = DateTime(2026, 6, 15, 9, 30);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('ended_session_view'),
            home: KonsultasiDokterPage(
              chatId: booking.chatId,
              bookingId: booking.id,
              patientId: patientUid,
              patientName: 'Pasien Budi',
              doctorId: doctorUid,
              doctorName: 'dr. Asya Catherine',
              chatService: chatService,
              nowProvider: () => testNow,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('hanya-baca'), findsWidgets);
        expect(find.text('Riwayat konsultasi aktif'), findsOneWidget);
        final endedField = tester.widget<TextField>(find.byType(TextField));
        expect(endedField.enabled, isFalse);

        // D. Non-peserta -> Akses Ruang Chat Ditolak, input & pesan disembunyikan
        fakeAuth.setUser(_FakeAuthUser(outsiderUid));
        testNow = DateTime(2026, 6, 15, 9, 15);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('outsider_view'),
            home: KonsultasiDokterPage(
              chatId: booking.chatId,
              bookingId: booking.id,
              patientId: patientUid,
              patientName: 'Pasien Budi',
              doctorId: doctorUid,
              doctorName: 'dr. Asya Catherine',
              chatService: chatService,
              nowProvider: () => testNow,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('Akses Ruang Chat Ditolak'), findsOneWidget);
        expect(find.text('Riwayat konsultasi aktif'), findsNothing);
        expect(find.byType(TextField), findsNothing);
      },
    );
  });
}
