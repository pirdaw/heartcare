// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/konfirmasi_jadwal_page.dart';
import 'package:heartcare/pages/konsultasi_dokter_page.dart';
import 'package:heartcare/pages/pilih_jadwal_page.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/call_service.dart';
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
  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(_user);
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
    if (_db.rejectPermissionPaths.any((p) => path.startsWith(p))) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Simulated server permission-denied',
      );
    }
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
  Future<void> update(Map<Object, Object?> data) async {
    final map = <String, dynamic>{};
    data.forEach((k, v) => map[k.toString()] = v);
    await set(map, SetOptions(merge: true));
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

  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => this;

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
    final data = _db.docs[documentReference.path];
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
  final Set<String> rejectPermissionPaths = {};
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

  const patientUid = 'pat_uid_stage4';
  const doctorUid = 'doc_uid_stage4';

  late _FakeFirestore fakeDb;
  late _FakeAuth fakeAuth;
  late DateTime testNow;
  late ChatService chatService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    fakeDb = _FakeFirestore();
    fakeAuth = _FakeAuth()..setUser(_FakeAuthUser(patientUid));
    testNow = DateTime(2026, 12, 2, 10, 0);

    await BookingService.instance.resetForTesting(clearPrefs: true);
    await ChatNotificationService.instance.resetForTesting();

    BookingService.instance.configureForTesting(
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
      bookingService: BookingService.instance,
      nowProvider: () => testNow,
    );
  });

  tearDown(() async {
    chatService.dispose();
    await ChatNotificationService.instance.resetForTesting();
    await BookingService.instance.resetForTesting(clearPrefs: true);
    await fakeDb.dispose();
  });

  test('1. Booking confirmed -> tutup & buka ulang app setelah endAt otomatis menyinkronkan status completed & mempertahankan riwayat read-only', () async {
    final pastStart = DateTime.now().subtract(const Duration(minutes: 45));
    final pastEnd = pastStart.add(const Duration(minutes: 30));
    final dateKey =
        '${pastStart.year}-${pastStart.month.toString().padLeft(2, '0')}-${pastStart.day.toString().padLeft(2, '0')}';

    final ok = await BookingService.instance.bookSlot(
      doctorId: doctorUid,
      doctorName: 'dr. Andini, Sp.JP',
      doctorSpecialty: 'Spesialis Jantung',
      doctorPhoto: '',
      dateKey: dateKey,
      dateDisplay: dateKey,
      startMinutes: pastStart.hour * 60 + pastStart.minute,
      endMinutes: pastStart.hour * 60 + pastStart.minute + 30,
      durationMinutes: 30,
      timeSlot: '09.00 - 09.30',
      patientId: patientUid,
      patientName: 'Pasien Stage 4',
      startAt: pastStart,
      endAt: pastEnd,
    );
    expect(ok, isTrue);

    final created = BookingService.instance.bookings.first;
    expect(created.status, equals('confirmed'));
    expect(
      created.chatId,
      equals(
        chatService.computeChatId(
          patientId: patientUid,
          doctorId: doctorUid,
        ),
      ),
    );

    // Simulasi aplikasi ditutup lalu dibuka kembali (tanpa clearPrefs) setelah endAt lewat
    await BookingService.instance.resetForTesting(clearPrefs: false);
    BookingService.instance.configureForTesting(
      firestore: fakeDb,
      auth: fakeAuth,
      onNotify: (_, _) async {},
    );
    await BookingService.instance.init();

    final reloaded = BookingService.instance.getBookingById(created.id);
    expect(reloaded, isNotNull);
    expect(reloaded!.status, equals('completed'));

    // Setelah selesai, kirim pesan ditolak sementara riwayat tetap bisa dibaca
    final sessionCheck = chatService.validateChatSessionAccess(
      chatId: created.chatId,
      senderRole: 'patient',
      patientId: patientUid,
      doctorId: doctorUid,
      bookingId: created.id,
      now: pastEnd.add(const Duration(minutes: 1)),
    );
    expect(sessionCheck.canRead, isTrue);
    expect(sessionCheck.canSend, isFalse);
    expect(sessionCheck.state, equals(ChatSessionAccessState.ended));
  });

  test('2. Penolakan Firestore Rules (permission-denied) saat sendMessage membatalkan pesan phantom di cache lokal', () async {
    final activeStart = DateTime(2026, 12, 2, 10, 0);
    final activeEnd = activeStart.add(const Duration(minutes: 30));

    final ok = await BookingService.instance.bookSlot(
      doctorId: doctorUid,
      doctorName: 'dr. Andini, Sp.JP',
      doctorSpecialty: 'Spesialis Jantung',
      doctorPhoto: '',
      dateKey: '2026-12-02',
      dateDisplay: '2 Des 2026',
      startMinutes: 600,
      endMinutes: 630,
      durationMinutes: 30,
      timeSlot: '10.00 - 10.30',
      patientId: patientUid,
      patientName: 'Pasien Stage 4',
      startAt: activeStart,
      endAt: activeEnd,
    );
    expect(ok, isTrue);
    final booking = BookingService.instance.bookings.first;

    // Kirim 1 pesan sukses di tengah sesi
    testNow = activeStart.add(const Duration(minutes: 10));
    final firstSent = await chatService.sendMessage(
      chatId: booking.chatId,
      message: 'Halo dok, ini keluhan saya',
      senderRole: 'patient',
      senderName: 'Pasien Stage 4',
      patientId: patientUid,
      doctorId: doctorUid,
      bookingId: booking.id,
      nowOverride: testNow,
    );
    expect(firstSent, isTrue);
    expect(chatService.getCachedMessages(booking.chatId), hasLength(1));

    // Simulasi selisih jam klien vs server Rules menolak write dengan permission-denied
    fakeDb.rejectPermissionPaths.add('chats/${booking.chatId}');
    final rejectedSent = await chatService.sendMessage(
      chatId: booking.chatId,
      message: 'Pesan ditolak server',
      senderRole: 'patient',
      senderName: 'Pasien Stage 4',
      patientId: patientUid,
      doctorId: doctorUid,
      bookingId: booking.id,
      nowOverride: testNow,
    );

    expect(rejectedSent, isFalse);
    // Pesan yang ditolak server tidak boleh tersisa di cache lokal
    final cached = chatService.getCachedMessages(booking.chatId);
    expect(cached, hasLength(1));
    expect(cached.first.message, equals('Halo dok, ini keluhan saya'));
  });

  testWidgets('3. PilihJadwalPage & KonfirmasiJadwalPage memakai tanggal aktif hari ini, mode chat, dan menyembunyikan tombol Video Call', (WidgetTester tester) async {
    expect(CallService.videoCallUiEnabled, isFalse);

    final now = DateTime.now();
    final todayOptions = BookingService.buildUpcomingDateOptions();
    expect(todayOptions, hasLength(7));
    expect(
      todayOptions.first['key'],
      equals(
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PilihJadwalPage(
          doctorId: doctorUid,
          doctorName: 'dr. Andini, Sp.JP',
          doctorSpecialty: 'Spesialis Jantung',
          isOnline: true,
          firestore: fakeDb,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(todayOptions.first['monthYear']!), findsOneWidget);
    expect(find.text('Chat Online'), findsOneWidget);
    expect(find.byIcon(Icons.videocam_rounded), findsNothing);
    expect(find.text('Video Call'), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: KonfirmasiJadwalPage(
          doctorName: 'dr. Andini, Sp.JP',
          doctorSpecialty: 'Spesialis Jantung',
          selectedDate: 'Rab, 2 Desember 2026',
          selectedTime: '10.00–10.30',
          consultationType: 'video',
          durationMinutes: 30,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.videocam_rounded), findsNothing);
    expect(find.text('Mulai Video Call Langsung'), findsNothing);
    expect(find.text('Konsultasi Dokter Lewat Chat'), findsOneWidget);
    expect(find.text('Konsultasi Online via Chat'), findsOneWidget);
  });

  testWidgets('4. KonsultasiDokterPage menyembunyikan entry point Video Call sementara chat tetap utuh', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: KonsultasiDokterPage(
          chatId: 'chat_pat_uid_stage4_doc_uid_stage4',
          patientId: patientUid,
          patientName: 'Pasien Stage 4',
          doctorId: doctorUid,
          doctorName: 'dr. Andini, Sp.JP',
          chatService: chatService,
          nowProvider: () => testNow,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byIcon(Icons.videocam_rounded), findsNothing);
    expect(find.byTooltip('Mulai Video Call Langsung'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });
}
