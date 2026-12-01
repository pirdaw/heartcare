// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/chat_notification_service.dart';
import 'package:heartcare/services/chat_service.dart';
import 'package:heartcare/services/doctor_service.dart';
import 'package:heartcare/services/profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid, {this.email, this.displayName});

  @override
  final String uid;

  @override
  final String? email;

  @override
  final String? displayName;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  final StreamController<User?> _ctrl = StreamController<User?>.broadcast();
  User? _user;

  void setUser(User? user) {
    _user = user;
    if (!_ctrl.isClosed) _ctrl.add(user);
  }

  @override
  User? get currentUser => _user;

  @override
  Stream<User?> authStateChanges() async* {
    yield _user;
    yield* _ctrl.stream;
  }

  Future<void> dispose() async {
    await _ctrl.close();
  }
}

class _RecordedQueryFilter {
  _RecordedQueryFilter(this.field, this.isEqualTo);
  final String field;
  final Object? isEqualTo;
}

class _RecordedFirestoreQuery {
  _RecordedFirestoreQuery(this.collectionPath, this.filters);
  final String collectionPath;
  final List<_RecordedQueryFilter> filters;
}

class _RecordedFirestoreWrite {
  _RecordedFirestoreWrite(this.op, this.path, this.data);
  final String op;
  final String path;
  final Map<String, dynamic>? data;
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
  Map<String, dynamic>? data() => _data;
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
  Map<String, dynamic> data() => _data;
}

class _FakeQuerySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this._docs);
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => _docs;

  @override
  List<DocumentChange<Map<String, dynamic>>> get docChanges => const [];
}

class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this._store, this._path);
  final _SpyFirestore _store;
  final String _path;

  @override
  String get id => _path.split('/').last;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(_store, '$_path/$collectionPath');
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    _store.readDocPaths.add(_path);
    return _FakeDocSnapshot(id, _store.docs[_path]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _store.writes.add(_RecordedFirestoreWrite('set', _path, data));
    _store.docs[_path] = Map<String, dynamic>.from(data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final mapped = data.map((k, v) => MapEntry(k.toString(), v));
    _store.writes.add(_RecordedFirestoreWrite('update', _path, mapped));
    final existing = Map<String, dynamic>.from(_store.docs[_path] ?? {});
    existing.addAll(mapped);
    _store.docs[_path] = existing;
  }
}

class _FakeQuery extends Fake implements Query<Map<String, dynamic>> {
  _FakeQuery(this._store, this._collectionPath, this._filters);
  final _SpyFirestore _store;
  final String _collectionPath;
  final List<_RecordedQueryFilter> _filters;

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
    return _FakeQuery(_store, _collectionPath, [
      ..._filters,
      _RecordedQueryFilter(field.toString(), isEqualTo),
    ]);
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    _store.queries.add(_RecordedFirestoreQuery(_collectionPath, _filters));
    final matching = _store.docs.entries
        .where(
          (e) =>
              e.key.startsWith('$_collectionPath/') &&
              !e.key.substring(_collectionPath.length + 1).contains('/'),
        )
        .where((e) => _filters.every((f) => e.value[f.field] == f.isEqualTo))
        .map((e) => _FakeQueryDocSnapshot(e.key.split('/').last, e.value))
        .toList();
    return _FakeQuerySnapshot(matching);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    _store.queries.add(_RecordedFirestoreQuery(_collectionPath, _filters));
    final key =
        '$_collectionPath:${_filters.map((f) => '${f.field}=${f.isEqualTo}').join(',')}';
    final ctrl = _store._streamControllers.putIfAbsent(
      key,
      () => StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(
        onListen: () => _store.activeListenerCount++,
        onCancel: () => _store.activeListenerCount--,
      ),
    );
    return ctrl.stream;
  }
}

class _FakeCollectionRef extends _FakeQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(_SpyFirestore store, String collectionPath)
    : super(store, collectionPath, const []);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _FakeDocRef(_store, '$_collectionPath/${path ?? 'auto_doc'}');
  }
}

class _SpyFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> docs = {};
  final List<_RecordedFirestoreQuery> queries = [];
  final List<_RecordedFirestoreWrite> writes = [];
  final List<String> readDocPaths = [];
  final Map<String, StreamController<QuerySnapshot<Map<String, dynamic>>>>
  _streamControllers = {};
  int activeListenerCount = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(this, collectionPath);
  }

  Future<void> dispose() async {
    for (final c in _streamControllers.values) {
      await c.close();
    }
  }

  void emitChatsSnapshot(
    String filterField,
    String filterValue,
    List<Map<String, dynamic>> docsData,
  ) {
    final key = 'chats:$filterField=$filterValue';
    final ctrl = _streamControllers[key];
    if (ctrl == null) return;
    final queryDocs = docsData
        .map(
          (d) =>
              _FakeQueryDocSnapshot((d['chatId'] as String? ?? 'chat_doc'), d),
        )
        .toList();
    ctrl.add(_FakeQuerySnapshot(queryDocs));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ProfileService.patientPhotosNotifier.value = {};
  });

  group('Stage 1B-2d Compatibility — Doctor Directory & Role Escalation', () {
    test('verifiedActiveDoctorsQuery queries /doctors with role, isActive, verifiedByAdmin (not /users)', () async {
      final db = _SpyFirestore();
      db.docs['doctors/doc_1'] = {
        'nama': 'dr. Terverifikasi',
        'role': 'doctor',
        'isActive': true,
        'verifiedByAdmin': true,
      };
      db.docs['doctors/doc_unverified'] = {
        'nama': 'dr. Belum Verifikasi',
        'role': 'doctor',
        'isActive': true,
        'verifiedByAdmin': false,
      };

      final snap = await DoctorService.verifiedActiveDoctorsQuery(db).get();

      expect(db.queries, hasLength(1));
      expect(db.queries.single.collectionPath, 'doctors');
      expect(
        db.queries.single.filters.map((f) => '${f.field}=${f.isEqualTo}'),
        unorderedEquals([
          'role=doctor',
          'isActive=true',
          'verifiedByAdmin=true',
        ]),
      );
      expect(snap.docs.map((d) => d.id), ['doc_1']);
    });

    test('promoteCurrentUserToDoctor & ensureUserIsDoctor cannot escalate role or write to Firestore', () async {
      final db = _SpyFirestore();
      db.docs['users/pat_1'] = {'nama': 'Budi', 'role': 'patient'};
      final auth = _FakeAuth()
        ..setUser(_FakeUser('pat_1', email: 'dr.budi@gmail.com'));
      addTearDown(() async {
        await db.dispose();
        await auth.dispose();
      });

      final service = DoctorService.forTesting(firestore: db, auth: auth);

      expect(await service.promoteCurrentUserToDoctor(), isFalse);
      expect(
        await service.ensureUserIsDoctor(
          uid: 'pat_1',
          email: 'dr.budi@gmail.com',
        ),
        isFalse,
      );
      expect(db.writes, isEmpty);

      db.docs['users/doc_valid'] = {
        'nama': 'dr. Sah',
        'role': 'doctor',
        'isActive': true,
      };
      expect(
        await service.ensureUserIsDoctor(uid: 'doc_valid', email: 'sah@hc.id'),
        isTrue,
      );
      expect(db.writes, isEmpty);
    });

    test('registerOrUpdateDoctorInFirestore never creates /doctors or writes protected keys', () async {
      final db = _SpyFirestore();
      final auth = _FakeAuth()..setUser(_FakeUser('doc_2'));
      addTearDown(() async {
        await db.dispose();
        await auth.dispose();
      });
      final service = DoctorService.forTesting(firestore: db, auth: auth);

      // Dokumen belum ada -> tidak boleh create dari client
      await service.registerOrUpdateDoctorInFirestore({
        'nama': 'dr. Baru',
      }, uid: 'doc_2');
      expect(db.writes, isEmpty);

      // Dokumen dokter sudah ada -> hanya update field yang diizinkan tanpa 'role'/'isActive'
      db.docs['users/doc_2'] = {
        'nama': 'dr. Lama',
        'role': 'doctor',
        'isActive': true,
      };
      db.docs['doctors/doc_2'] = {
        'nama': 'dr. Lama',
        'role': 'doctor',
        'isActive': true,
      };
      await service.registerOrUpdateDoctorInFirestore({
        'nama': 'dr. Update',
        'role': 'admin',
      }, uid: 'doc_2');

      expect(db.writes, hasLength(2));
      for (final w in db.writes) {
        expect(w.op, 'update');
        expect(w.data!.containsKey('role'), isFalse);
        expect(w.data!.containsKey('isActive'), isFalse);
        expect(w.data!.containsKey('verifiedByAdmin'), isFalse);
      }
    });
  });

  group(
    'Stage 1B-2d Compatibility — ChatService & ChatNotificationService',
    () {
      test('ChatService listeners are participant-scoped, use /doctors lookup, and block client doctor message spoofing', () async {
        final db = _SpyFirestore();
        db.docs['doctors/doc_uid_1'] = {
          'nama': 'dr. Andi Pratama, Sp.JP',
          'role': 'doctor',
          'isActive': true,
          'verifiedByAdmin': true,
        };
        final auth = _FakeAuth()
          ..setUser(_FakeUser('pat_uid_1', displayName: 'Siti'));
        final chatService = ChatService.forTesting(firestore: db, auth: auth);
        addTearDown(() async {
          chatService.dispose();
          await db.dispose();
          await auth.dispose();
        });

        chatService.setActiveRole('patient');
        chatService.initGlobalChatNotificationListener();
        await Future<void>.delayed(Duration.zero);

        expect(
          db.queries.any(
            (q) =>
                q.collectionPath == 'chats' &&
                q.filters.any(
                  (f) => f.field == 'patientId' && f.isEqualTo == 'pat_uid_1',
                ),
          ),
          isTrue,
        );
        expect(
          db.queries.any(
            (q) => q.collectionPath == 'chats' && q.filters.isEmpty,
          ),
          isFalse,
        );

        // getOrCreateChatRoom resolves doctor via /doctors, preserves computeChatId, does NOT write doctor welcome_msg or doctor lastSenderRole
        final chatId = await chatService.getOrCreateChatRoom(
          doctorName: 'dr. Andi Pratama',
          doctorPhoto: '',
          doctorSpecialty: 'Spesialis Jantung',
        );
        expect(chatId, 'chat_pat_uid_1_doc_uid_1');
        expect(db.queries.any((q) => q.collectionPath == 'users'), isFalse);
        expect(
          db.writes.any((w) => w.path.endsWith('/messages/welcome_msg')),
          isFalse,
        );
        final roomCreateWrite = db.writes.firstWhere(
          (w) => w.path == 'chats/$chatId' && w.op == 'set',
        );
        expect(roomCreateWrite.data!['lastSenderRole'], 'patient');
        expect(roomCreateWrite.data!['lastSenderId'], 'pat_uid_1');

        // Patient sending simulated doctor reply must NOT write senderRole=doctor to Firestore
        final writesBefore = db.writes.length;
        final cloudOk = await chatService.sendMessage(
          chatId: chatId,
          message: 'Auto reply sim',
          senderRole: 'doctor',
          senderName: 'dr. Andi Pratama',
          patientId: 'pat_uid_1',
          doctorId: 'doc_uid_1',
        );
        expect(cloudOk, isFalse);
        expect(db.writes.length, writesBefore);

        // Valid patient message uses canonical auth UID and updates room without doctor metadata or unreadCountPatient
        final patientSent = await chatService.sendMessage(
          chatId: chatId,
          message: 'Halo dok',
          senderRole: 'patient',
          senderName: 'Siti',
          patientId: 'pat_uid_1',
          doctorId: 'doc_uid_1',
          doctorName: 'dr. Andi Pratama',
        );
        expect(patientSent, isTrue);
        final patRoomUpdate = db.writes.lastWhere(
          (w) => w.path == 'chats/$chatId' && w.op == 'update',
        );
        expect(patRoomUpdate.data!['lastSenderRole'], 'patient');
        expect(patRoomUpdate.data!['lastSenderId'], 'pat_uid_1');
        expect(
          (patRoomUpdate.data!['lastMessageId'] as String?)?.isNotEmpty,
          isTrue,
        );
        expect(patRoomUpdate.data!.containsKey('doctorName'), isFalse);
        expect(patRoomUpdate.data!.containsKey('doctorPhoto'), isFalse);
        expect(patRoomUpdate.data!.containsKey('doctorSpecialty'), isFalse);
        expect(patRoomUpdate.data!.containsKey('unreadCountPatient'), isFalse);
        final msgWrite = db.writes.lastWhere(
          (w) => w.path.contains('/messages/'),
        );
        expect(msgWrite.data!['senderId'], 'pat_uid_1');

        // markMessagesAsRead patient updates unreadCountPatient & patient_read
        await chatService.markMessagesAsRead(chatId, 'patient');
        final patReadUpdate = db.writes.lastWhere(
          (w) => w.path == 'chats/$chatId' && w.op == 'update',
        );
        expect(patReadUpdate.data, {
          'unreadCountPatient': 0,
          'lastSenderRole': 'patient_read',
        });

        // Doctor sendMessage updates room without patient metadata or unreadCountDoctor
        auth.setUser(_FakeUser('doc_uid_1', displayName: 'dr. Andi'));
        chatService.setActiveRole('doctor');
        final docSent = await chatService.sendMessage(
          chatId: chatId,
          message: 'Silakan jelaskan keluhan Anda',
          senderRole: 'doctor',
          senderName: 'dr. Andi Pratama',
          patientId: 'pat_uid_1',
          patientName: 'Siti',
          patientPhoto: 'https://example.com/siti.jpg',
          doctorId: 'doc_uid_1',
          doctorName: 'dr. Andi Pratama',
        );
        expect(docSent, isTrue);
        final docRoomUpdate = db.writes.lastWhere(
          (w) => w.path == 'chats/$chatId' && w.op == 'update',
        );
        expect(docRoomUpdate.data!['lastSenderRole'], 'doctor');
        expect(docRoomUpdate.data!['lastSenderId'], 'doc_uid_1');
        expect(
          (docRoomUpdate.data!['lastMessageId'] as String?)?.isNotEmpty,
          isTrue,
        );
        expect(docRoomUpdate.data!.containsKey('patientName'), isFalse);
        expect(docRoomUpdate.data!.containsKey('patientPhoto'), isFalse);
        expect(docRoomUpdate.data!.containsKey('unreadCountDoctor'), isFalse);

        // markMessagesAsRead doctor updates unreadCountDoctor & doctor_read
        await chatService.markMessagesAsRead(chatId, 'doctor');
        final docReadUpdate = db.writes.lastWhere(
          (w) => w.path == 'chats/$chatId' && w.op == 'update',
        );
        expect(docReadUpdate.data, {
          'unreadCountDoctor': 0,
          'lastSenderRole': 'doctor_read',
        });

        // Spoofed incoming snapshot (lastSenderRole='patient' tetapi lastSenderId='doc_uid_1') diabaikan oleh ChatService
        db.emitChatsSnapshot('doctorId', 'doc_uid_1', [
          {
            'chatId': chatId,
            'patientId': 'pat_uid_1',
            'doctorId': 'doc_uid_1',
            'patientName': 'Siti',
            'lastMessage': 'Pesan pasien palsu',
            'lastSenderRole': 'patient',
            'lastSenderId': 'doc_uid_1',
            'lastMessageLocalTime': DateTime.now().millisecondsSinceEpoch,
          },
        ]);
        await Future<void>.delayed(Duration.zero);

        // Auth logout cleans up listener
        auth.setUser(null);
        await Future<void>.delayed(Duration.zero);
        expect(db.activeListenerCount, 0);
      });

      test('ChatNotificationService restricts listener by role+UID, rejects spoofed lastSenderId, and cleans up on role null / sign-out', () async {
        final db = _SpyFirestore();
        final auth = _FakeAuth();
        final notif = ChatNotificationService.instance;
        await notif.resetForTesting();
        notif.configureForTesting(firestore: db, auth: auth);
        addTearDown(() async {
          await notif.resetForTesting();
          await db.dispose();
          await auth.dispose();
        });

        // Unauthenticated -> 0 queries / 0 listeners
        notif.startFirestoreSync();
        expect(db.queries, isEmpty);
        expect(db.activeListenerCount, 0);

        // Signed in as patient
        auth.setUser(_FakeUser('pat_99'));
        notif.currentAppRole = ChatSenderRole.patient;
        notif.startFirestoreSync();
        expect(db.activeListenerCount, 1);
        expect(db.queries.last.filters.single.field, 'patientId');
        expect(db.queries.last.filters.single.isEqualTo, 'pat_99');

        final countBefore = notif
            .getNotificationsForUser(
              viewerRole: ChatSenderRole.patient,
              patientId: 'pat_99',
            )
            .length;

        // Spoofed snapshot: mengaku lastSenderRole='doctor' tetapi lastSenderId='pat_99' (bukan doc_1)
        db.emitChatsSnapshot('patientId', 'pat_99', [
          {
            'chatId': 'chat_pat_99_doc_1',
            'patientId': 'pat_99',
            'doctorId': 'doc_1',
            'doctorName': 'dr. Andi Pratama',
            'patientName': 'Budi',
            'lastMessage': 'Resep palsu oleh pasien',
            'lastSenderRole': 'doctor',
            'lastSenderId': 'pat_99',
            'unreadCountPatient': 1,
            'lastMessageLocalTime': DateTime.now().millisecondsSinceEpoch,
          },
        ]);
        await Future<void>.delayed(Duration.zero);
        expect(
          notif
              .getNotificationsForUser(
                viewerRole: ChatSenderRole.patient,
                patientId: 'pat_99',
              )
              .length,
          countBefore,
        );

        // Snapshot sah dari dokter (lastSenderId == doctorId) diterima
        db.emitChatsSnapshot('patientId', 'pat_99', [
          {
            'chatId': 'chat_pat_99_doc_1',
            'patientId': 'pat_99',
            'doctorId': 'doc_1',
            'doctorName': 'dr. Andi Pratama',
            'patientName': 'Budi',
            'lastMessage': 'Balasan asli dari dokter',
            'lastSenderRole': 'doctor',
            'lastSenderId': 'doc_1',
            'unreadCountPatient': 1,
            'lastMessageLocalTime': DateTime.now().millisecondsSinceEpoch,
          },
        ]);
        await Future<void>.delayed(Duration.zero);
        final afterLegit = notif.getNotificationsForUser(
          viewerRole: ChatSenderRole.patient,
          patientId: 'pat_99',
        );
        expect(afterLegit.length, countBefore + 1);
        expect(
          afterLegit.first.messageSnippet,
          contains('Balasan asli dari dokter'),
        );

        // Signed out -> listener cancelled
        auth.setUser(null);
        await Future<void>.delayed(Duration.zero);
        expect(db.activeListenerCount, 0);
      });
    },
  );

  group('Stage 1B-2d Compatibility — Profile & Local Booking', () {
    test('ProfileService only reads /users/{uid} for self and uses /chats/{chatId} for counterparty', () async {
      final db = _SpyFirestore();
      db.docs['users/pat_self'] = {'fotoProfil': 'self_photo_b64'};
      db.docs['chats/chat_pat_other_doc_1'] = {
        'patientPhoto': 'chat_photo_b64',
      };
      final auth = _FakeAuth()..setUser(_FakeUser('doc_1'));
      addTearDown(() async {
        await db.dispose();
        await auth.dispose();
      });

      // Cross-user tanpa chatId -> dilarang membaca /users/pat_other
      await ProfileService.fetchPatientPhotoFromFirestore(
        'pat_other',
        firestore: db,
        auth: auth,
      );
      expect(db.readDocPaths, isEmpty);

      // Cross-user dengan chatId -> membaca /chats/{chatId}, bukan /users/pat_other
      await ProfileService.fetchPatientPhotoFromFirestore(
        'pat_other',
        chatId: 'chat_pat_other_doc_1',
        firestore: db,
        auth: auth,
      );
      expect(db.readDocPaths, ['chats/chat_pat_other_doc_1']);
      expect(
        ProfileService.patientPhotosNotifier.value['pat_other'],
        'chat_photo_b64',
      );

      // Self -> membaca /users/{uid}
      auth.setUser(_FakeUser('pat_self'));
      await ProfileService.fetchPatientPhotoFromFirestore(
        'pat_self',
        firestore: db,
        auth: auth,
      );
      expect(db.readDocPaths.last, 'users/pat_self');
      expect(
        ProfileService.patientPhotosNotifier.value['pat_self'],
        'self_photo_b64',
      );
    });

    test('BookingService retains local SharedPreferences booking without Firestore dependency', () async {
      final booked = await BookingService.instance.bookSlot(
        doctorId: 'doc_1',
        doctorName: 'dr. Andi',
        doctorSpecialty: 'Jantung',
        doctorPhoto: '',
        dateKey: '2026-12-01',
        dateDisplay: '1 Des 2026',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        timeSlot: '09:00',
        patientName: 'Siti',
      );
      expect(booked, isTrue);
      expect(
        BookingService.instance.bookings.any(
          (b) => b.doctorId == 'doc_1' && b.timeSlot == '09:00',
        ),
        isTrue,
      );
    });
  });
}
