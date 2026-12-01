// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/call_functions_gateway.dart';
import 'package:heartcare/services/call_service.dart';
import 'package:heartcare/services/notification_service.dart';

class _FakeFirebaseApp extends FirebaseAppPlatform {
  _FakeFirebaseApp(super.name, super.options);
}

class _FakeFirebaseCore extends FirebasePlatform {
  final List<FirebaseAppPlatform> _apps = <FirebaseAppPlatform>[];

  @override
  List<FirebaseAppPlatform> get apps => List.unmodifiable(_apps);

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async {
    final effName = name ?? defaultFirebaseAppName;
    final app = _FakeFirebaseApp(
      effName,
      options ??
          const FirebaseOptions(
            apiKey: 'mock_key',
            appId: 'mock_app',
            messagingSenderId: 'mock_sender',
            projectId: 'demo-heartcare-test',
          ),
    );
    _apps.removeWhere((a) => a.name == effName);
    _apps.add(app);
    return app;
  }

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) {
    final existing = _apps.where((a) => a.name == name).firstOrNull;
    if (existing != null) return existing;
    final app = _FakeFirebaseApp(
      name,
      const FirebaseOptions(
        apiKey: 'mock_key',
        appId: 'mock_app',
        messagingSenderId: 'mock_sender',
        projectId: 'demo-heartcare-test',
      ),
    );
    _apps.add(app);
    return app;
  }
}

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);

  @override
  final String uid;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  final StreamController<User?> _controller =
      StreamController<User?>.broadcast();

  User? _currentUser;

  @override
  User? get currentUser => _currentUser;

  void setUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Stream<User?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

class _RecordedFirestoreStreamQuery {
  _RecordedFirestoreStreamQuery({
    required this.collectionPath,
    required this.whereConditions,
  });

  final String collectionPath;
  final List<List<dynamic>> whereConditions;
}

class _SpyFirestorePlatform extends FirebaseFirestorePlatform {
  _SpyFirestorePlatform() : super();

  int writeAttemptCount = 0;
  int activeStreamCount = 0;
  int totalStreamsCreated = 0;
  final List<_RecordedFirestoreStreamQuery> recordedQueries =
      <_RecordedFirestoreStreamQuery>[];

  StreamController<QuerySnapshotPlatform>? _activeController;

  void reset() {
    writeAttemptCount = 0;
    activeStreamCount = 0;
    totalStreamsCreated = 0;
    recordedQueries.clear();
    _activeController = null;
  }

  void emitIncomingDocs(List<({String id, Map<String, dynamic> data})> items) {
    final controller = _activeController;
    if (controller == null || controller.isClosed) return;

    final docs = items
        .map(
          (item) => DocumentSnapshotPlatform(
            this,
            'video_calls/${item.id}',
            item.data,
            InternalSnapshotMetadata(
              hasPendingWrites: false,
              isFromCache: false,
            ),
          ),
        )
        .toList();

    controller.add(
      QuerySnapshotPlatform(
        docs,
        const <DocumentChangePlatform>[],
        SnapshotMetadataPlatform(false, false),
      ),
    );
  }

  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) {
    return this;
  }

  @override
  CollectionReferencePlatform collection(String collectionPath) {
    return _SpyCollectionPlatform(this, collectionPath);
  }

  @override
  DocumentReferencePlatform doc(String documentPath) {
    return _SpyDocumentPlatform(this, documentPath);
  }
}

Map<String, dynamic> _buildQueryParams(List<List<dynamic>> conditions) {
  return <String, dynamic>{
    'where': conditions,
    'orderBy': const <List<dynamic>>[],
    'startAt': null,
    'startAfter': null,
    'endAt': null,
    'endBefore': null,
    'limit': null,
    'limitToLast': null,
  };
}

class _SpyCollectionPlatform extends CollectionReferencePlatform {
  _SpyCollectionPlatform(this._spy, String path) : super(_spy, path);

  final _SpyFirestorePlatform _spy;
  static final Map<String, dynamic> _emptyParams = _buildQueryParams(
    const <List<dynamic>>[],
  );

  @override
  Map<String, dynamic> get parameters => _emptyParams;

  @override
  QueryPlatform where(List<List<dynamic>> conditions) {
    return _SpyQueryPlatform(_spy, path, _buildQueryParams(conditions));
  }

  @override
  DocumentReferencePlatform doc([String? docId]) {
    final resolved = (docId == null || docId.isEmpty)
        ? '$path/auto'
        : '$path/$docId';
    return _SpyDocumentPlatform(_spy, resolved);
  }

  @override
  Stream<QuerySnapshotPlatform> snapshots({
    bool includeMetadataChanges = false,
    required ListenSource listenSource,
  }) {
    // Query global tanpa filter tidak boleh dipanggil.
    _spy.recordedQueries.add(
      _RecordedFirestoreStreamQuery(
        collectionPath: path,
        whereConditions: const <List<dynamic>>[],
      ),
    );
    return const Stream<QuerySnapshotPlatform>.empty();
  }
}

class _SpyQueryPlatform extends QueryPlatform {
  _SpyQueryPlatform(
    this._spy,
    this._collectionPath,
    Map<String, dynamic> params,
  ) : super(_spy, params);

  final _SpyFirestorePlatform _spy;
  final String _collectionPath;

  @override
  QueryPlatform where(List<List<dynamic>> conditions) {
    return _SpyQueryPlatform(_spy, _collectionPath, <String, dynamic>{
      ...parameters,
      'where': conditions,
    });
  }

  @override
  Stream<QuerySnapshotPlatform> snapshots({
    bool includeMetadataChanges = false,
    required ListenSource listenSource,
  }) {
    final rawWhere =
        (parameters['where'] as List<dynamic>? ?? const <dynamic>[])
            .cast<List<dynamic>>();
    final whereList = rawWhere
        .map(
          (cond) => <dynamic>[
            cond[0] is FieldPath
                ? (cond[0] as FieldPath).components.join('.')
                : cond[0],
            cond[1],
            cond[2],
          ],
        )
        .toList();
    _spy.recordedQueries.add(
      _RecordedFirestoreStreamQuery(
        collectionPath: _collectionPath,
        whereConditions: whereList,
      ),
    );

    late final StreamController<QuerySnapshotPlatform> controller;
    controller = StreamController<QuerySnapshotPlatform>(
      onListen: () {
        _spy.activeStreamCount += 1;
        _spy.totalStreamsCreated += 1;
        _spy._activeController = controller;
      },
      onCancel: () {
        _spy.activeStreamCount -= 1;
        if (identical(_spy._activeController, controller)) {
          _spy._activeController = null;
        }
      },
    );
    return controller.stream;
  }
}

class _SpyDocumentPlatform extends DocumentReferencePlatform {
  _SpyDocumentPlatform(this._spy, String path) : super(_spy, path);

  final _SpyFirestorePlatform _spy;

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _spy.writeAttemptCount += 1;
    throw StateError('Direct Firestore write dilarang pada $path');
  }

  @override
  Future<void> update(Map<FieldPath, dynamic> data) async {
    _spy.writeAttemptCount += 1;
    throw StateError('Direct Firestore update dilarang pada $path');
  }

  @override
  Future<void> delete() async {
    _spy.writeAttemptCount += 1;
    throw StateError('Direct Firestore delete dilarang pada $path');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _SpyFirestorePlatform spyFirestore;
  late _FakeFirebaseAuth fakeAuth;
  late FirebaseFirestore firestoreInstance;

  setUpAll(() async {
    FirebasePlatform.instance = _FakeFirebaseCore();
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'mock_key',
        appId: 'mock_app',
        messagingSenderId: 'mock_sender',
        projectId: 'demo-heartcare-test',
      ),
    );
    spyFirestore = _SpyFirestorePlatform();
    FirebaseFirestorePlatform.instance = spyFirestore;
    firestoreInstance = FirebaseFirestore.instance;
  });

  setUp(() {
    spyFirestore.reset();
    fakeAuth = _FakeFirebaseAuth();
  });

  tearDown(() async {
    await fakeAuth.dispose();
  });

  test(
    '1-2. createCallSession memakai gateway tanpa direct Firestore write',
    () async {
      fakeAuth.setUser(_FakeUser('PatientUid_001'));
      final gateway = FakeCallFunctionsGateway();
      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
      );

      final callId = await service.createCallSession(
        callerName: 'Pasien Uji',
        callerRole: 'patient',
        receiverRole: 'doctor',
        doctorId: 'DoctorUid_002',
        patientId: 'PatientUid_001',
        chatId: 'chat_patientuid_001_doctoruid_002',
      );

      expect(callId, 'call_mock_001');
      expect(service.currentCallId, 'call_mock_001');
      expect(gateway.calls.length, 1);
      expect(gateway.calls.single.functionName, 'createCallSession');
      expect(gateway.calls.single.payload['targetUserId'], 'DoctorUid_002');
      expect(
        gateway.calls.single.payload['chatId'],
        'chat_patientuid_001_doctoruid_002',
      );
      expect(spyFirestore.writeAttemptCount, 0);

      service.dispose();
    },
  );

  test('3 & 10. createCallSession gagal meneruskan CallGatewayException, tidak membuat status lokal, dan guard dibersihkan untuk retry manual', () async {
    fakeAuth.setUser(_FakeUser('PatientUid_001'));
    var failFirst = true;
    final gateway = FakeCallFunctionsGateway(
      onCreateCallSession: (payload) async {
        if (failFirst) {
          failFirst = false;
          throw const CallGatewayException(
            code: CallGatewayErrorCode.unavailable,
            userMessage: 'Layanan sementara tidak tersedia.',
            functionName: 'createCallSession',
          );
        }
        return CreateCallSessionResult(
          callId: 'call_retry_manual_002',
          channelName: 'call_retry_manual_002',
          chatId: 'chat_p1_d2',
          status: 'calling',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          callerId: 'PatientUid_001',
          receiverId: 'DoctorUid_002',
          callerRole: 'patient',
          receiverRole: 'doctor',
          ringExpiresAtMs: DateTime.now().millisecondsSinceEpoch + 90000,
        );
      },
    );

    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    await expectLater(
      service.createCallSession(
        callerName: 'Pasien',
        callerRole: 'patient',
        receiverRole: 'doctor',
        doctorId: 'DoctorUid_002',
        patientId: 'PatientUid_001',
      ),
      throwsA(
        isA<CallGatewayException>().having(
          (e) => e.code,
          'code',
          CallGatewayErrorCode.unavailable,
        ),
      ),
    );

    // Status lokal tetap bersih setelah gagal
    expect(service.currentCallId, isNull);
    expect(service.latestCallSession, isNull);
    expect(service.isCreateInFlight, isFalse);
    expect(spyFirestore.writeAttemptCount, 0);

    // Retry manual kini diizinkan dan berhasil
    final retryId = await service.createCallSession(
      callerName: 'Pasien',
      callerRole: 'patient',
      receiverRole: 'doctor',
      doctorId: 'DoctorUid_002',
      patientId: 'PatientUid_001',
    );
    expect(retryId, 'call_retry_manual_002');
    expect(service.currentCallId, 'call_retry_manual_002');
    expect(gateway.calls.length, 2);

    service.dispose();
    await pumpEventQueue();
  });

  test('4. Double-tap createCallSession bersamaan pada target sama dikoordinasikan menjadi 1 request gateway; target berbeda saat in-flight ditolak', () async {
    fakeAuth.setUser(_FakeUser('PatientUid_001'));
    final completer = Completer<CreateCallSessionResult>();
    final gateway = FakeCallFunctionsGateway(
      onCreateCallSession: (_) => completer.future,
    );
    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    final f1 = service.createCallSession(
      callerName: 'Pasien',
      callerRole: 'patient',
      receiverRole: 'doctor',
      doctorId: 'DoctorUid_002',
    );
    final f2 = service.createCallSession(
      callerName: 'Pasien',
      callerRole: 'patient',
      receiverRole: 'doctor',
      doctorId: 'DoctorUid_002',
    );

    expect(service.isCreateInFlight, isTrue);

    // Target berbeda saat in-flight ditolak langsung tanpa memanggil gateway
    await expectLater(
      service.createCallSession(
        callerName: 'Pasien',
        callerRole: 'patient',
        receiverRole: 'doctor',
        doctorId: 'DoctorUid_999',
      ),
      throwsA(
        isA<CallGatewayException>().having(
          (e) => e.code,
          'code',
          CallGatewayErrorCode.failedPrecondition,
        ),
      ),
    );

    completer.complete(
      CreateCallSessionResult(
        callId: 'call_coalesced_001',
        channelName: 'call_coalesced_001',
        chatId: 'chat_p1_d2',
        status: 'calling',
        patientId: 'PatientUid_001',
        doctorId: 'DoctorUid_002',
        callerId: 'PatientUid_001',
        receiverId: 'DoctorUid_002',
        callerRole: 'patient',
        receiverRole: 'doctor',
        ringExpiresAtMs: DateTime.now().millisecondsSinceEpoch + 90000,
      ),
    );

    final results = await Future.wait(<Future<String>>[f1, f2]);
    expect(results, <String>['call_coalesced_001', 'call_coalesced_001']);
    expect(gateway.calls.length, 1);
    expect(service.isCreateInFlight, isFalse);

    service.dispose();
    await pumpEventQueue();
  });

  test('5-7. acceptCall hanya mengirim callId ke gateway dan double accept dikoordinasikan', () async {
    fakeAuth.setUser(_FakeUser('DoctorUid_002'));
    final completer = Completer<AcceptCallResult>();
    final gateway = FakeCallFunctionsGateway(
      onAcceptCall: (_) => completer.future,
    );
    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    final a1 = service.acceptCall(
      'call_123',
      chatId: 'chat_ignored_in_payload',
    );
    final a2 = service.acceptCall('call_123');
    expect(service.isAcceptInFlight('call_123'), isTrue);

    completer.complete(
      AcceptCallResult(
        callId: 'call_123',
        chatId: 'chat_p1_d2',
        channelName: 'call_123',
        status: 'connected',
        patientId: 'PatientUid_001',
        doctorId: 'DoctorUid_002',
        acceptedAtMs: 1796500010000,
        sessionExpiresAtMs: 1796507210000,
      ),
    );

    final res = await Future.wait(<Future<AcceptCallResult>>[a1, a2]);
    expect(res[0].status, 'connected');
    expect(res[1].status, 'connected');
    expect(gateway.calls.length, 1);
    expect(gateway.calls.single.functionName, 'acceptCall');
    expect(gateway.calls.single.payload, <String, dynamic>{
      'callId': 'call_123',
    });
    expect(service.isAcceptInFlight('call_123'), isFalse);
    expect(spyFirestore.writeAttemptCount, 0);

    service.dispose();
    await pumpEventQueue();
  });

  test('8-9. endCall dan rejectCall memakai gateway (endCall) dan double end pada callId sama dikoordinasikan', () async {
    fakeAuth.setUser(_FakeUser('DoctorUid_002'));
    final completer = Completer<EndCallResult>();
    final gateway = FakeCallFunctionsGateway(
      onEndCall: (_) => completer.future,
    );
    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    final e1 = service.rejectCall('call_456');
    final e2 = service.endCall('call_456');
    expect(service.isEndInFlight('call_456'), isTrue);

    completer.complete(
      const EndCallResult(
        callId: 'call_456',
        chatId: 'chat_p1_d2',
        channelName: 'call_456',
        status: 'rejected',
        endedBy: 'DoctorUid_002',
        endReason: 'receiver_rejected',
        alreadyEnded: false,
      ),
    );

    await Future.wait(<Future<EndCallResult>>[e1, e2]);
    expect(gateway.calls.length, 1);
    expect(gateway.calls.single.functionName, 'endCall');
    expect(gateway.calls.single.payload, <String, dynamic>{
      'callId': 'call_456',
      'reason': 'rejected',
    });
    expect(service.isEndInFlight('call_456'), isFalse);
    expect(spyFirestore.writeAttemptCount, 0);

    service.dispose();
    await pumpEventQueue();
  });

  test('11-12. Incoming listener memakai query filter receiverId + status + createdByServer dan menolak dokumen non-server / kedaluwarsa', () async {
    const doctorUid = 'DoctorUid_002';
    fakeAuth.setUser(_FakeUser(doctorUid));

    final displayed = <String>[];
    final service = CallService.forTesting(
      gateway: FakeCallFunctionsGateway(),
      firestore: firestoreInstance,
      auth: fakeAuth,
      incomingCallHandler: (callId, data) => displayed.add(callId),
    );
    service.setActiveRole('doctor');
    service.initGlobalCallListener();

    await Future<void>.delayed(Duration.zero);

    expect(spyFirestore.recordedQueries.length, 1);
    final queryRec = spyFirestore.recordedQueries.single;
    expect(queryRec.collectionPath, 'video_calls');
    expect(
      queryRec.whereConditions,
      equals(<List<dynamic>>[
        <dynamic>['receiverId', '==', doctorUid],
        <dynamic>['status', '==', 'calling'],
        <dynamic>['createdByServer', '==', true],
      ]),
    );

    final futureExpiry = Timestamp.fromDate(
      DateTime.now().add(const Duration(seconds: 60)),
    );
    final pastExpiry = Timestamp.fromDate(
      DateTime.now().subtract(const Duration(seconds: 5)),
    );

    // 1. Dokumen legacy (createdByServer: false) wajib ditolak meski masuk snapshot
    // 2. Dokumen receiver lain wajib ditolak
    // 3. Dokumen expired wajib ditolak
    spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
      (
        id: 'call_legacy_spoof',
        data: <String, dynamic>{
          'callId': 'call_legacy_spoof',
          'receiverId': doctorUid,
          'receiverRole': 'doctor',
          'status': 'calling',
          'createdByServer': false,
          'ringExpiresAt': futureExpiry,
        },
      ),
      (
        id: 'call_wrong_receiver',
        data: <String, dynamic>{
          'callId': 'call_wrong_receiver',
          'receiverId': 'OtherDoctor_999',
          'receiverRole': 'doctor',
          'status': 'calling',
          'createdByServer': true,
          'ringExpiresAt': futureExpiry,
        },
      ),
      (
        id: 'call_expired_90s',
        data: <String, dynamic>{
          'callId': 'call_expired_90s',
          'receiverId': doctorUid,
          'receiverRole': 'doctor',
          'status': 'calling',
          'createdByServer': true,
          'ringExpiresAt': pastExpiry,
        },
      ),
    ]);

    await Future<void>.delayed(Duration.zero);
    expect(displayed, isEmpty);

    // Dokumen server-owned sah untuk receiver aktif ditampilkan
    spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
      (
        id: 'call_valid_server_1',
        data: <String, dynamic>{
          'callId': 'call_valid_server_1',
          'receiverId': doctorUid,
          'receiverRole': 'doctor',
          'callerRole': 'patient',
          'callerName': 'Pasien Budi',
          'status': 'calling',
          'createdByServer': true,
          'ringExpiresAt': futureExpiry,
          'chatId': 'chat_p1_d2',
        },
      ),
    ]);

    await Future<void>.delayed(Duration.zero);
    expect(displayed, <String>['call_valid_server_1']);

    service.dispose();
    await pumpEventQueue();
  });

  test('13-14. Listener tidak dipasang saat unauthenticated, tidak terduplikasi, mengikuti auth changes, dan bersih saat dispose', () async {
    // Mulai dalam kondisi unauthenticated
    fakeAuth.setUser(null);
    final service = CallService.forTesting(
      gateway: FakeCallFunctionsGateway(),
      firestore: firestoreInstance,
      auth: fakeAuth,
      incomingCallHandler: (_, _) {},
    );
    service.setActiveRole('patient');
    service.initGlobalCallListener();

    await pumpEventQueue();
    expect(service.hasActiveIncomingListener, isFalse);
    expect(spyFirestore.totalStreamsCreated, 0);

    // Login sebagai pasien -> listener terpasang tepat satu
    fakeAuth.setUser(_FakeUser('PatientUid_001'));
    await pumpEventQueue();
    expect(service.hasActiveIncomingListener, isTrue);
    expect(service.activeListeningUid, 'PatientUid_001');
    expect(spyFirestore.activeStreamCount, 1);
    expect(spyFirestore.totalStreamsCreated, 1);

    // Memanggil initGlobalCallListener() lagi untuk UID sama TIDAK menduplikasi listener Firestore
    service.initGlobalCallListener();
    await pumpEventQueue();
    expect(spyFirestore.activeStreamCount, 1);
    expect(spyFirestore.totalStreamsCreated, 1);

    // Logout -> listener otomatis dibersihkan
    fakeAuth.setUser(null);
    await pumpEventQueue();
    expect(service.hasActiveIncomingListener, isFalse);
    expect(spyFirestore.activeStreamCount, 0);

    // Login kembali lalu dispose() -> seluruh stream tertutup bersih
    fakeAuth.setUser(_FakeUser('DoctorUid_002'));
    service.setActiveRole('doctor');
    await pumpEventQueue();
    expect(service.hasActiveIncomingListener, isTrue);
    expect(spyFirestore.activeStreamCount, 1);

    service.dispose();
    await pumpEventQueue();
    expect(service.hasActiveIncomingListener, isFalse);
    expect(spyFirestore.activeStreamCount, 0);
  });

  test('15. Kegagalan acceptCall meneruskan error, menjaga status bersih, membersihkan guard untuk retry manual, dan mengoordinasikan concurrent accept', () async {
    fakeAuth.setUser(_FakeUser('DoctorUid_002'));
    var attempt = 0;
    final retryCompleter = Completer<AcceptCallResult>();

    final gateway = FakeCallFunctionsGateway(
      onAcceptCall: (payload) async {
        attempt += 1;
        if (attempt == 1) {
          throw const CallGatewayException(
            code: CallGatewayErrorCode.unavailable,
            userMessage: 'Layanan panggilan sementara tidak tersedia.',
            functionName: 'acceptCall',
          );
        }
        return retryCompleter.future;
      },
    );

    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    // 1-4. Error diteruskan, currentCallId tetap null, guard dibersihkan, nol write Firestore
    await expectLater(
      service.acceptCall('call_fail_accept_1', chatId: 'chat_p1_d2'),
      throwsA(
        isA<CallGatewayException>()
            .having((e) => e.code, 'code', CallGatewayErrorCode.unavailable)
            .having(
              (e) => e.userMessage,
              'userMessage',
              'Layanan panggilan sementara tidak tersedia.',
            ),
      ),
    );
    expect(service.currentCallId, isNull);
    expect(service.isAcceptInFlight('call_fail_accept_1'), isFalse);
    expect(spyFirestore.writeAttemptCount, 0);
    expect(gateway.calls.length, 1);

    // 5-6. Retry manual diizinkan dan dua request bersamaan tetap dikoordinasikan
    final r1 = service.acceptCall('call_fail_accept_1', chatId: 'chat_p1_d2');
    final r2 = service.acceptCall('call_fail_accept_1', chatId: 'chat_p1_d2');
    expect(service.isAcceptInFlight('call_fail_accept_1'), isTrue);

    retryCompleter.complete(
      AcceptCallResult(
        callId: 'call_fail_accept_1',
        chatId: 'chat_p1_d2',
        channelName: 'call_fail_accept_1',
        status: 'connected',
        patientId: 'PatientUid_001',
        doctorId: 'DoctorUid_002',
        acceptedAtMs: 1796500100000,
        sessionExpiresAtMs: 1796507300000,
      ),
    );

    final results = await Future.wait(<Future<AcceptCallResult>>[r1, r2]);
    expect(results[0].status, 'connected');
    expect(results[1].status, 'connected');
    expect(gateway.calls.length, 2);
    expect(service.currentCallId, 'call_fail_accept_1');
    expect(service.isAcceptInFlight('call_fail_accept_1'), isFalse);
    expect(spyFirestore.writeAttemptCount, 0);

    service.dispose();
    await pumpEventQueue();
  });

  test('16. endCall standalone mengirim callId dengan atau tanpa reason sesuai kontrak tanpa rejectCall', () async {
    fakeAuth.setUser(_FakeUser('PatientUid_001'));
    final gateway = FakeCallFunctionsGateway(
      onEndCall: (payload) async => EndCallResult(
        callId: payload['callId'] as String,
        chatId: 'chat_p1_d2',
        channelName: payload['callId'] as String,
        status: 'ended',
        endedBy: 'PatientUid_001',
        endReason: (payload['reason'] as String?) ?? 'patient_hangup',
        alreadyEnded: false,
      ),
    );

    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    // 1. Standalone tanpa reason -> payload hanya { callId }
    final resNoReason = await service.endCall('call_standalone_1');
    expect(resNoReason.status, 'ended');
    expect(gateway.calls.length, 1);
    expect(gateway.calls[0].functionName, 'endCall');
    expect(gateway.calls[0].payload, <String, dynamic>{
      'callId': 'call_standalone_1',
    });

    // 2. Standalone dengan reason eksplisit -> payload memuat { callId, reason }
    final resWithReason = await service.endCall(
      'call_standalone_2',
      reason: 'ended',
    );
    expect(resWithReason.endReason, 'ended');
    expect(gateway.calls.length, 2);
    expect(gateway.calls[1].functionName, 'endCall');
    expect(gateway.calls[1].payload, <String, dynamic>{
      'callId': 'call_standalone_2',
      'reason': 'ended',
    });
    expect(spyFirestore.writeAttemptCount, 0);

    service.dispose();
    await pumpEventQueue();
  });

  test('17. Kegagalan endCall meneruskan error, mempertahankan status aktif lokal, membersihkan guard, dan mengizinkan retry manual', () async {
    fakeAuth.setUser(_FakeUser('PatientUid_001'));
    var failEnd = true;

    final gateway = FakeCallFunctionsGateway(
      onCreateCallSession: (payload) async => CreateCallSessionResult(
        callId: 'call_active_789',
        channelName: 'call_active_789',
        chatId: 'chat_p1_d2',
        status: 'calling',
        patientId: 'PatientUid_001',
        doctorId: 'DoctorUid_002',
        callerId: 'PatientUid_001',
        receiverId: 'DoctorUid_002',
        callerRole: 'patient',
        receiverRole: 'doctor',
        ringExpiresAtMs: DateTime.now().millisecondsSinceEpoch + 90000,
      ),
      onEndCall: (payload) async {
        if (failEnd) {
          failEnd = false;
          throw const CallGatewayException(
            code: CallGatewayErrorCode.deadlineExceeded,
            userMessage: 'Permintaan akhiri panggilan melebihi batas waktu.',
            functionName: 'endCall',
          );
        }
        return EndCallResult(
          callId: payload['callId'] as String,
          chatId: 'chat_p1_d2',
          channelName: payload['callId'] as String,
          status: 'ended',
          endedBy: 'PatientUid_001',
          endReason: 'caller_cancelled',
          alreadyEnded: false,
        );
      },
    );

    final service = CallService.forTesting(
      gateway: gateway,
      firestore: firestoreInstance,
      auth: fakeAuth,
    );

    final createdCallId = await service.createCallSession(
      callerName: 'Pasien Uji',
      callerRole: 'patient',
      receiverRole: 'doctor',
      doctorId: 'DoctorUid_002',
      patientId: 'PatientUid_001',
    );
    expect(createdCallId, 'call_active_789');
    expect(service.currentCallId, 'call_active_789');

    // Gagal endCall -> error diteruskan, currentCallId tetap aktif, guard bersih
    await expectLater(
      service.endCall('call_active_789'),
      throwsA(
        isA<CallGatewayException>().having(
          (e) => e.code,
          'code',
          CallGatewayErrorCode.deadlineExceeded,
        ),
      ),
    );
    expect(service.currentCallId, 'call_active_789');
    expect(service.isEndInFlight('call_active_789'), isFalse);
    expect(spyFirestore.writeAttemptCount, 0);

    // Retry manual berhasil dan baru membersihkan currentCallId
    final endResult = await service.endCall('call_active_789');
    expect(endResult.status, 'ended');
    expect(service.currentCallId, isNull);
    expect(service.isEndInFlight('call_active_789'), isFalse);
    expect(gateway.calls.where((c) => c.functionName == 'endCall').length, 2);

    service.dispose();
    await pumpEventQueue();
  });

  testWidgets(
    '18. _WhatsAppIncomingCallSheet mempertahankan dialog saat acceptCall gagal/in-flight, mencegah double accept, mengizinkan retry, lalu menutup & navigasi setelah sukses',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      var attempt = 0;
      final firstCompleter = Completer<AcceptCallResult>();

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (payload) {
          attempt += 1;
          if (attempt == 1) {
            return firstCompleter.future;
          }
          final now = DateTime.now().millisecondsSinceEpoch;
          return Future<AcceptCallResult>.value(
            AcceptCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p1_d2',
              channelName: payload['callId'] as String,
              status: 'connected',
              patientId: 'PatientUid_001',
              doctorId: 'DoctorUid_002',
              acceptedAtMs: now,
              sessionExpiresAtMs: now + 7200000,
            ),
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_sheet_001',
          data: <String, dynamic>{
            'callId': 'call_sheet_001',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Uji',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Terima'), findsOneWidget);
      expect(service.isShowingIncomingCall, isTrue);

      final acceptButton = find.byIcon(Icons.videocam_rounded).last;

      // Tap Terima pertama -> request in-flight, dialog harus tetap ada
      await tester.tap(acceptButton);
      await tester.pump();
      expect(gateway.calls.length, 1);
      expect(find.text('Terima'), findsOneWidget);
      expect(service.isShowingIncomingCall, isTrue);

      // Tap Terima kedua saat in-flight -> harus ditahan oleh state sheet
      await tester.tap(acceptButton);
      await tester.pump();
      expect(gateway.calls.length, 1);
      expect(navigated, isEmpty);

      // Backend mengembalikan error -> dialog tetap terbuka, tidak navigasi, tampil SnackBar aman
      firstCompleter.completeError(
        const CallGatewayException(
          code: CallGatewayErrorCode.unavailable,
          userMessage: 'Server panggilan tidak dapat dihubungi.',
          functionName: 'acceptCall',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Terima'), findsOneWidget);
      expect(service.isShowingIncomingCall, isTrue);
      expect(navigated, isEmpty);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text('Server panggilan tidak dapat dihubungi.'),
        ),
        findsAtLeastNWidgets(1),
      );

      // Retry manual setelah kegagalan -> kini sukses, dialog ditutup, navigasi terjadi tepat 1x
      await tester.tap(acceptButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(gateway.calls.length, 2);
      expect(find.text('Terima'), findsNothing);
      expect(service.isShowingIncomingCall, isFalse);
      expect(navigated.length, 1);
      expect(navigated.single.callId, 'call_sheet_001');

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '19. _WhatsAppIncomingCallSheet tidak memicu navigasi atau error jika dialog sudah unmounted saat acceptCall selesai',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter = Completer<AcceptCallResult>();

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_sheet_unmounted',
          data: <String, dynamic>{
            'callId': 'call_sheet_unmounted',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Uji',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      expect(gateway.calls.length, 1);

      // Tutup widget tree / route navigator sebelum acceptCall selesai
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(find.text('Terima'), findsNothing);

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter.complete(
        AcceptCallResult(
          callId: 'call_sheet_unmounted',
          chatId: 'chat_p1_d2',
          channelName: 'call_sheet_unmounted',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(navigated, isEmpty);
      expect(service.isShowingIncomingCall, isFalse);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '20. External dismissal sebelum accept selesai memulihkan navigasi via navigatorKey satu kali, menghentikan ringtone, tanpa memanggil endCall, dan menjaga currentCallId',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter = Completer<AcceptCallResult>();

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_ext_dismiss_20',
          data: <String, dynamic>{
            'callId': 'call_ext_dismiss_20',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Eksternal',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(service.isIncomingRingtonePlaying, isTrue);

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      expect(gateway.calls.length, 1);

      // Simulasikan penutupan dialog secara eksternal (bukan Reject) saat navigator masih hidup
      NotificationService.navigatorKey.currentState?.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Terima'), findsNothing);

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter.complete(
        AcceptCallResult(
          callId: 'call_ext_dismiss_20',
          chatId: 'chat_p1_d2',
          channelName: 'call_ext_dismiss_20',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(service.isIncomingRingtonePlaying, isFalse);
      expect(service.incomingRingtoneStopCount, greaterThanOrEqualTo(1));
      expect(navigated.length, 1);
      expect(navigated.single.callId, 'call_ext_dismiss_20');
      expect(gateway.calls.where((c) => c.functionName == 'endCall'), isEmpty);
      expect(service.currentCallId, 'call_ext_dismiss_20');
      expect(service.isShowingIncomingCall, isFalse);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '21. Explicit reject saat accept in-flight tidak menavigasi, menghentikan ringtone, mengompensasi via endCall(reason: ended), dan membersihkan currentCallId hanya setelah sukses',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter = Completer<AcceptCallResult>();
      final compEndCompleter = Completer<EndCallResult>();

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter.future,
        onEndCall: (payload) {
          if (payload['reason'] == 'ended') {
            return compEndCompleter.future;
          }
          return Future<EndCallResult>.value(
            EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p1_d2',
              channelName: payload['callId'] as String,
              status: 'rejected',
              endedBy: 'DoctorUid_002',
              endReason: 'receiver_rejected',
              alreadyEnded: false,
            ),
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_race_reject_21',
          data: <String, dynamic>{
            'callId': 'call_race_reject_21',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Race',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Mulai accept (in-flight), lalu tekan Tolak secara eksplisit
      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(service.isIncomingRingtonePlaying, isFalse);
      expect(find.text('Terima'), findsNothing);

      // Accept ternyata berhasil di backend -> masuk Kondisi B -> kompensasi endCall(reason: 'ended')
      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter.complete(
        AcceptCallResult(
          callId: 'call_race_reject_21',
          chatId: 'chat_p1_d2',
          channelName: 'call_race_reject_21',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(navigated, isEmpty);
      final compCalls = gateway.calls
          .where(
            (c) =>
                c.functionName == 'endCall' &&
                c.payload['callId'] == 'call_race_reject_21' &&
                c.payload['reason'] == 'ended',
          )
          .toList();
      expect(compCalls.length, 1);

      // Sebelum endCall kompensasi selesai, _currentCallId belum dibersihkan
      expect(service.currentCallId, 'call_race_reject_21');

      compEndCompleter.complete(
        const EndCallResult(
          callId: 'call_race_reject_21',
          chatId: 'chat_p1_d2',
          channelName: 'call_race_reject_21',
          status: 'ended',
          endedBy: 'DoctorUid_002',
          endReason: 'doctor_hangup',
          alreadyEnded: false,
        ),
      );
      await tester.pump();

      expect(service.currentCallId, isNull);
      expect(service.isShowingIncomingCall, isFalse);
      expect(
        gateway.calls.where((c) => c.functionName == 'acceptCall').length,
        1,
      );
      expect(spyFirestore.writeAttemptCount, 0);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '22. Kegagalan endCall kompensasi tidak menelan error sebagai berakhir, mempertahankan currentCallId, membersihkan guard, dan tidak memanggil acceptCall kedua kali',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter = Completer<AcceptCallResult>();
      var failCompEnd = true;

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter.future,
        onEndCall: (payload) async {
          if (payload['reason'] == 'ended' && failCompEnd) {
            failCompEnd = false;
            throw const CallGatewayException(
              code: CallGatewayErrorCode.unavailable,
              userMessage: 'Gagal menutup sesi panggilan di server.',
              functionName: 'endCall',
            );
          }
          return EndCallResult(
            callId: payload['callId'] as String,
            chatId: 'chat_p1_d2',
            channelName: payload['callId'] as String,
            status: 'ended',
            endedBy: 'DoctorUid_002',
            endReason: 'ended',
            alreadyEnded: false,
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_comp_fail_22',
          data: <String, dynamic>{
            'callId': 'call_comp_fail_22',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Gagal Kompensasi',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter.complete(
        AcceptCallResult(
          callId: 'call_comp_fail_22',
          chatId: 'chat_p1_d2',
          channelName: 'call_comp_fail_22',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(navigated, isEmpty);
      expect(service.lastLifecycleError, isA<CallGatewayException>());
      expect(
        service.lastLifecycleError?.code,
        CallGatewayErrorCode.unavailable,
      );
      expect(service.currentCallId, 'call_comp_fail_22');
      expect(service.isEndInFlight('call_comp_fail_22'), isFalse);
      expect(
        gateway.calls.where((c) => c.functionName == 'acceptCall').length,
        1,
      );

      // Pemulihan manual lewat endCall tetap bisa dijalankan tanpa memanggil acceptCall kedua kali
      final manualEnd = await service.endCall(
        'call_comp_fail_22',
        reason: 'ended',
      );
      expect(manualEnd.status, 'ended');
      expect(service.currentCallId, isNull);
      expect(
        gateway.calls.where((c) => c.functionName == 'acceptCall').length,
        1,
      );

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '23. External dismissal saat navigatorKey tidak tersedia mencoba endCall kompensasi dan hasil cleanup mengikuti keberhasilan atau kegagalan endCall',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter1 = Completer<AcceptCallResult>();
      var shouldFailEnd = false;

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter1.future,
        onEndCall: (payload) async {
          if (shouldFailEnd) {
            throw const CallGatewayException(
              code: CallGatewayErrorCode.unavailable,
              userMessage: 'End call gagal sementara.',
              functionName: 'endCall',
            );
          }
          return EndCallResult(
            callId: payload['callId'] as String,
            chatId: 'chat_p1_d2',
            channelName: payload['callId'] as String,
            status: 'ended',
            endedBy: 'DoctorUid_002',
            endReason: 'ended',
            alreadyEnded: false,
          );
        },
      );

      // Subcase A: Navigator menjadi tidak tersedia -> endCall kompensasi berhasil -> currentCallId dibersihkan
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_nav_unavail_23a',
          data: <String, dynamic>{
            'callId': 'call_nav_unavail_23a',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Nav Hilang',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();

      // Unmount MaterialApp yang memegang navigatorKey sehingga currentState == null
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await tester.pump();
      expect(NotificationService.navigatorKey.currentState, isNull);

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter1.complete(
        AcceptCallResult(
          callId: 'call_nav_unavail_23a',
          chatId: 'chat_p1_d2',
          channelName: 'call_nav_unavail_23a',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(navigated, isEmpty);
      expect(
        gateway.calls.where(
          (c) =>
              c.functionName == 'endCall' &&
              c.payload['callId'] == 'call_nav_unavail_23a' &&
              c.payload['reason'] == 'ended',
        ),
        hasLength(1),
      );
      expect(service.currentCallId, isNull);
      expect(service.isShowingIncomingCall, isFalse);

      // Subcase B: Navigator tidak tersedia & endCall kompensasi gagal -> currentCallId tetap terjaga
      final acceptCompleter2 = Completer<AcceptCallResult>();
      gateway.onAcceptCall = (_) => acceptCompleter2.future;
      shouldFailEnd = true;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );
      await tester.pump();

      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_nav_unavail_23b',
          data: <String, dynamic>{
            'callId': 'call_nav_unavail_23b',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Nav Hilang B',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();

      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await tester.pump();
      expect(NotificationService.navigatorKey.currentState, isNull);

      acceptCompleter2.complete(
        AcceptCallResult(
          callId: 'call_nav_unavail_23b',
          chatId: 'chat_p1_d2',
          channelName: 'call_nav_unavail_23b',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(navigated, isEmpty);
      expect(service.currentCallId, 'call_nav_unavail_23b');
      expect(
        service.lastLifecycleError?.code,
        CallGatewayErrorCode.unavailable,
      );
      expect(service.isEndInFlight('call_nav_unavail_23b'), isFalse);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '24. Cleanup sesi pertama tidak menghapus currentCallId, flag incoming call, atau menghentikan ringtone milik incoming call kedua',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter1 = Completer<AcceptCallResult>();
      final compEndCompleter1 = Completer<EndCallResult>();

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptCompleter1.future,
        onEndCall: (payload) {
          if (payload['callId'] == 'call_seq_1' &&
              payload['reason'] == 'ended') {
            return compEndCompleter1.future;
          }
          return Future<EndCallResult>.value(
            EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p1_d2',
              channelName: payload['callId'] as String,
              status: 'rejected',
              endedBy: 'DoctorUid_002',
              endReason: 'receiver_rejected',
              alreadyEnded: false,
            ),
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );

      // Sesi 1 masuk -> accept in-flight -> reject -> accept selesai di backend -> kompensasi endCall berjalan
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_seq_1',
          data: <String, dynamic>{
            'callId': 'call_seq_1',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Pertama',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter1.complete(
        AcceptCallResult(
          callId: 'call_seq_1',
          chatId: 'chat_p1_d2',
          channelName: 'call_seq_1',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      // Sementara kompensasi sesi 1 belum selesai, masuk panggilan baru (Sesi 2)
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_seq_2',
          data: <String, dynamic>{
            'callId': 'call_seq_2',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Kedua',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p3_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Pasien Kedua'), findsOneWidget);
      expect(service.currentCallId, 'call_seq_2');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      final stopsBeforeCleanup = service.incomingRingtoneStopCount;

      // Selesaikan kompensasi Sesi 1 sekarang
      compEndCompleter1.complete(
        const EndCallResult(
          callId: 'call_seq_1',
          chatId: 'chat_p1_d2',
          channelName: 'call_seq_1',
          status: 'ended',
          endedBy: 'DoctorUid_002',
          endReason: 'ended',
          alreadyEnded: false,
        ),
      );
      await tester.pump();

      // State, flag, dan ringtone Sesi 2 wajib tetap utuh
      expect(service.currentCallId, 'call_seq_2');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      expect(service.incomingRingtoneStopCount, stopsBeforeCleanup);
      expect(navigated, isEmpty);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '25. Race condition: acceptCall sesi lama selesai setelah sesi baru aktif tidak menimpa currentCallId/ringtone/flag sesi baru dan mengompensasi sesi lama (termasuk saat kompensasi gagal)',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final acceptCompleter1 = Completer<AcceptCallResult>();
      final acceptCompleter2 = Completer<AcceptCallResult>();
      var failCompCall1 = false;

      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (payload) {
          if (payload['callId'] == 'call_race_old_1') {
            return acceptCompleter1.future;
          }
          return acceptCompleter2.future;
        },
        onEndCall: (payload) async {
          if (payload['callId'] == 'call_race_old_1' &&
              payload['reason'] == 'ended' &&
              failCompCall1) {
            throw const CallGatewayException(
              code: CallGatewayErrorCode.unavailable,
              userMessage: 'Kompensasi sesi lama gagal.',
              functionName: 'endCall',
            );
          }
          return EndCallResult(
            callId: payload['callId'] as String,
            chatId: 'chat_p1_d2',
            channelName: payload['callId'] as String,
            status: 'ended',
            endedBy: 'DoctorUid_002',
            endReason: (payload['reason'] as String?) ?? 'ended',
            alreadyEnded: false,
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) {
          navigated.add(accepted);
        },
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );

      // 1. Masuk call_1 -> tekan Accept (in-flight) -> tutup dialog call_1 (eksternal)
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_race_old_1',
          data: <String, dynamic>{
            'callId': 'call_race_old_1',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Lama',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      NotificationService.navigatorKey.currentState?.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // 2. Sebelum accept call_1 selesai, masuk sesi baru call_2 dan menjadi aktif
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_race_new_2',
          data: <String, dynamic>{
            'callId': 'call_race_new_2',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Baru',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p2_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(service.currentCallId, 'call_race_new_2');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      final stopsForCall2Start = service.incomingRingtoneStopCount;

      // 3. Subkasus A: accept call_1 selesai sukses saat call_2 aktif (kompensasi sukses)
      final now = DateTime.now().millisecondsSinceEpoch;
      acceptCompleter1.complete(
        AcceptCallResult(
          callId: 'call_race_old_1',
          chatId: 'chat_p1_d2',
          channelName: 'call_race_old_1',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      expect(service.currentCallId, 'call_race_new_2');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      expect(service.incomingRingtoneStopCount, stopsForCall2Start);
      expect(navigated, isEmpty);
      expect(
        gateway.calls.where(
          (c) =>
              c.functionName == 'acceptCall' &&
              c.payload['callId'] == 'call_race_old_1',
        ),
        hasLength(1),
      );
      expect(
        gateway.calls.where(
          (c) =>
              c.functionName == 'endCall' &&
              c.payload['callId'] == 'call_race_old_1' &&
              c.payload['reason'] == 'ended',
        ),
        hasLength(1),
      );

      // 4. Subkasus B: Uji juga kompensasi gagal untuk sesi lama saat sesi baru aktif
      failCompCall1 = true;
      final acceptCompleterOldB = Completer<AcceptCallResult>();
      gateway.onAcceptCall = (_) => acceptCompleterOldB.future;
      final lateAccept = service.acceptCall('call_race_old_1');
      await tester.pump();
      expect(service.currentCallId, 'call_race_new_2');
      acceptCompleterOldB.complete(
        AcceptCallResult(
          callId: 'call_race_old_1',
          chatId: 'chat_p1_d2',
          channelName: 'call_race_old_1',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await lateAccept;
      // Sesi baru tidak tertimpa oleh acceptCall terlambat maupun gagal endCall sesi lama
      expect(service.currentCallId, 'call_race_new_2');
      await expectLater(
        service.endCall('call_race_old_1', reason: 'ended'),
        throwsA(
          isA<CallGatewayException>().having(
            (e) => e.code,
            'code',
            CallGatewayErrorCode.unavailable,
          ),
        ),
      );
      expect(service.currentCallId, 'call_race_new_2');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      expect(service.isEndInFlight('call_race_old_1'), isFalse);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '26-28 (Remediasi 2 Test A-D). Serialisasi rejectCall dan kompensasi endCall(ended) saat reject in-flight, reject gagal, reject sukses, dan kompensasi gagal',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final now = DateTime.now().millisecondsSinceEpoch;

      // Test A: rejectCall ditahan in-flight, accept berhasil, kompensasi 'ended' ter-serialisasi setelah reject selesai
      final acceptA = Completer<AcceptCallResult>();
      final rejectHoldA = Completer<EndCallResult>();
      final gatewayA = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptA.future,
        onEndCall: (payload) {
          if (payload['reason'] == 'rejected') {
            return rejectHoldA.future;
          }
          return Future<EndCallResult>.value(
            EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p1_d2',
              channelName: payload['callId'] as String,
              status: 'ended',
              endedBy: 'DoctorUid_002',
              endReason: 'ended',
              alreadyEnded: false,
            ),
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final serviceA = CallService.forTesting(
        gateway: gatewayA,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) => navigated.add(accepted),
      );
      serviceA.setActiveRole('doctor');
      serviceA.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_serial_A',
          data: <String, dynamic>{
            'callId': 'call_serial_A',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien A',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // reject sedang in-flight -> baru 1 endCall(rejected) terkirim
      expect(serviceA.isEndInFlight('call_serial_A'), isTrue);
      expect(
        gatewayA.calls.where((c) => c.functionName == 'endCall'),
        hasLength(1),
      );

      // acceptCall berhasil duluan sementara reject masih in-flight -> kompensasi menunggu reject
      acceptA.complete(
        AcceptCallResult(
          callId: 'call_serial_A',
          chatId: 'chat_p1_d2',
          channelName: 'call_serial_A',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      // Sebelum reject selesai, kompensasi 'ended' BELUM dikirim dan _currentCallId masih ada
      expect(serviceA.currentCallId, 'call_serial_A');
      expect(
        gatewayA.calls.where(
          (c) => c.functionName == 'endCall' && c.payload['reason'] == 'ended',
        ),
        isEmpty,
      );

      // Selesaikan reject sekarang -> kompensasi 'ended' otomatis dieksekusi berikutnya
      rejectHoldA.complete(
        const EndCallResult(
          callId: 'call_serial_A',
          chatId: 'chat_p1_d2',
          channelName: 'call_serial_A',
          status: 'rejected',
          endedBy: 'DoctorUid_002',
          endReason: 'receiver_rejected',
          alreadyEnded: false,
        ),
      );
      await tester.pump();

      expect(
        gatewayA.calls.where(
          (c) => c.functionName == 'endCall' && c.payload['reason'] == 'ended',
        ),
        hasLength(1),
      );
      expect(serviceA.currentCallId, isNull);
      expect(serviceA.isEndInFlight('call_serial_A'), isFalse);
      expect(navigated, isEmpty);
      serviceA.dispose();
      await tester.pump();

      // Test B: reject gagal (network error) -> log/error terekam & kompensasi 'ended' tetap terkirim dan berhasil
      final acceptB = Completer<AcceptCallResult>();
      final rejectHoldB = Completer<EndCallResult>();
      final gatewayB = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptB.future,
        onEndCall: (payload) {
          if (payload['reason'] == 'rejected') {
            return rejectHoldB.future;
          }
          return Future<EndCallResult>.value(
            EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p1_d2',
              channelName: payload['callId'] as String,
              status: 'ended',
              endedBy: 'DoctorUid_002',
              endReason: 'ended',
              alreadyEnded: false,
            ),
          );
        },
      );

      final serviceB = CallService.forTesting(
        gateway: gatewayB,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) => navigated.add(accepted),
      );
      serviceB.setActiveRole('doctor');
      serviceB.initGlobalCallListener();
      await tester.pump();

      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_serial_B',
          data: <String, dynamic>{
            'callId': 'call_serial_B',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien B',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      acceptB.complete(
        AcceptCallResult(
          callId: 'call_serial_B',
          chatId: 'chat_p1_d2',
          channelName: 'call_serial_B',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      rejectHoldB.completeError(
        const CallGatewayException(
          code: CallGatewayErrorCode.unavailable,
          userMessage: 'Reject gagal di jaringan.',
          functionName: 'endCall',
        ),
      );
      await tester.pump();

      // Reject error dicatat (tidak ditelan tanpa observabilitas) dan kompensasi 'ended' tetap dikirim & sukses
      expect(
        gatewayB.calls.where(
          (c) => c.functionName == 'endCall' && c.payload['reason'] == 'ended',
        ),
        hasLength(1),
      );
      expect(serviceB.currentCallId, isNull);
      expect(
        serviceB.lastLifecycleError?.code,
        CallGatewayErrorCode.unavailable,
      );
      expect(serviceB.isEndInFlight('call_serial_B'), isFalse);
      serviceB.dispose();
      await tester.pump();

      // Test C & D: reject selesai lebih dulu sementara accept menang; uji kompensasi sukses (C) dan gagal (D)
      final acceptD = Completer<AcceptCallResult>();
      final rejectHoldD = Completer<EndCallResult>();
      final endHoldD = Completer<EndCallResult>();
      final gatewayD = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptD.future,
        onEndCall: (payload) {
          if (payload['reason'] == 'rejected') {
            return rejectHoldD.future;
          }
          return endHoldD.future;
        },
      );

      final serviceD = CallService.forTesting(
        gateway: gatewayD,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) => navigated.add(accepted),
      );
      serviceD.setActiveRole('doctor');
      serviceD.initGlobalCallListener();
      await tester.pump();

      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_serial_D',
          data: <String, dynamic>{
            'callId': 'call_serial_D',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien D',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      acceptD.complete(
        AcceptCallResult(
          callId: 'call_serial_D',
          chatId: 'chat_p1_d2',
          channelName: 'call_serial_D',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      rejectHoldD.complete(
        const EndCallResult(
          callId: 'call_serial_D',
          chatId: 'chat_p1_d2',
          channelName: 'call_serial_D',
          status: 'rejected',
          endedBy: 'DoctorUid_002',
          endReason: 'receiver_rejected',
          alreadyEnded: false,
        ),
      );
      await tester.pump();

      // Saat reject selesai tapi kompensasi 'ended' masih menunggu, _currentCallId TIDAK boleh terhapus
      expect(serviceD.currentCallId, 'call_serial_D');

      endHoldD.completeError(
        const CallGatewayException(
          code: CallGatewayErrorCode.failedPrecondition,
          userMessage: 'Kompensasi gagal.',
          functionName: 'endCall',
        ),
      );
      await tester.pump();

      expect(serviceD.currentCallId, 'call_serial_D');
      expect(
        serviceD.lastLifecycleError?.code,
        CallGatewayErrorCode.failedPrecondition,
      );
      expect(serviceD.isEndInFlight('call_serial_D'), isFalse);
      serviceD.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '29 (Remediasi 2 Test E). Operasi endCall ter-serialisasi milik sesi lama selesai setelah sesi baru aktif tidak mengubah state sesi baru',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final acceptOld = Completer<AcceptCallResult>();
      final rejectOld = Completer<EndCallResult>();
      final endOld = Completer<EndCallResult>();
      final gateway = FakeCallFunctionsGateway(
        onAcceptCall: (_) => acceptOld.future,
        onEndCall: (payload) {
          if (payload['callId'] == 'call_old_E') {
            return payload['reason'] == 'rejected'
                ? rejectOld.future
                : endOld.future;
          }
          return Future<EndCallResult>.value(
            EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_p2_d2',
              channelName: payload['callId'] as String,
              status: 'ended',
              alreadyEnded: false,
            ),
          );
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (_, _) {},
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_old_E',
          data: <String, dynamic>{
            'callId': 'call_old_E',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien E1',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.tap(find.byIcon(Icons.call_end_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final now = DateTime.now().millisecondsSinceEpoch;
      acceptOld.complete(
        AcceptCallResult(
          callId: 'call_old_E',
          chatId: 'chat_p1_d2',
          channelName: 'call_old_E',
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );
      await tester.pump();

      // Masuk incoming call baru saat reject+kompensasi sesi lama masih tertahan
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_new_E',
          data: <String, dynamic>{
            'callId': 'call_new_E',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien E2',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p2_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(service.currentCallId, 'call_new_E');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      final stopsBeforeOld = service.incomingRingtoneStopCount;

      rejectOld.complete(
        const EndCallResult(
          callId: 'call_old_E',
          chatId: 'chat_p1_d2',
          channelName: 'call_old_E',
          status: 'rejected',
          alreadyEnded: false,
        ),
      );
      await tester.pump();
      endOld.complete(
        const EndCallResult(
          callId: 'call_old_E',
          chatId: 'chat_p1_d2',
          channelName: 'call_old_E',
          status: 'ended',
          alreadyEnded: false,
        ),
      );
      await tester.pump();

      expect(service.currentCallId, 'call_new_E');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);
      expect(service.incomingRingtoneStopCount, stopsBeforeOld);

      service.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    '30 (Remediasi 3). Snapshot incoming kosong tidak merusak sesi aktif/accepted/baru, namun menutup dialog bila caller membatalkan atau auth berubah',
    (tester) async {
      fakeAuth.setUser(_FakeUser('DoctorUid_002'));
      final navigated = <AcceptCallResult>[];
      final now = DateTime.now().millisecondsSinceEpoch;
      final gateway = FakeCallFunctionsGateway(
        onCreateCallSession: (payload) async => CreateCallSessionResult(
          callId: 'call_outgoing_keep',
          channelName: 'call_outgoing_keep',
          chatId: 'chat_p1_d2',
          status: 'calling',
          patientId: payload['targetUserId'] as String,
          doctorId: 'DoctorUid_002',
          callerId: 'DoctorUid_002',
          receiverId: payload['targetUserId'] as String,
          callerRole: 'doctor',
          receiverRole: 'patient',
          ringExpiresAtMs: now + 90000,
        ),
        onAcceptCall: (payload) async => AcceptCallResult(
          callId: payload['callId'] as String,
          chatId: 'chat_p1_d2',
          channelName: payload['callId'] as String,
          status: 'connected',
          patientId: 'PatientUid_001',
          doctorId: 'DoctorUid_002',
          acceptedAtMs: now,
          sessionExpiresAtMs: now + 7200000,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NotificationService.navigatorKey,
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      );

      final service = CallService.forTesting(
        gateway: gateway,
        firestore: firestoreInstance,
        auth: fakeAuth,
        acceptedCallNavigationHandler: (accepted, _) => navigated.add(accepted),
      );
      service.setActiveRole('doctor');
      service.initGlobalCallListener();
      await tester.pump();

      // 1. Snapshot kosong saat tidak ada dialog aktif (bahkan ada call outgoing) -> _currentCallId aman
      await service.createCallSession(
        callerName: 'Dokter',
        callerRole: 'doctor',
        receiverRole: 'patient',
        patientId: 'PatientUid_001',
      );
      expect(service.currentCallId, 'call_outgoing_keep');
      spyFirestore.emitIncomingDocs(
        const <({String id, Map<String, dynamic> data})>[],
      );
      await tester.pump();
      expect(service.currentCallId, 'call_outgoing_keep');
      expect(service.isShowingIncomingCall, isFalse);

      // 2. Snapshot kosong ketika dialog incoming masih aktif (caller membatalkan) -> dialog ditutup & ringtone berhenti
      final futureExpiry = Timestamp.fromDate(
        DateTime.now().add(const Duration(seconds: 60)),
      );
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_caller_cancel_30',
          data: <String, dynamic>{
            'callId': 'call_caller_cancel_30',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Batal',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pasien Batal'), findsOneWidget);
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);

      spyFirestore.emitIncomingDocs(
        const <({String id, Map<String, dynamic> data})>[],
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pasien Batal'), findsNothing);
      expect(service.isShowingIncomingCall, isFalse);
      expect(service.isIncomingRingtonePlaying, isFalse);
      expect(service.currentCallId, isNull);

      // 3. Snapshot kosong setelah sesi diterima -> TIDAK menghapus _currentCallId sesi accepted
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_accepted_30',
          data: <String, dynamic>{
            'callId': 'call_accepted_30',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Diterima',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byIcon(Icons.videocam_rounded).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(navigated.length, 1);
      expect(service.currentCallId, 'call_accepted_30');

      spyFirestore.emitIncomingDocs(
        const <({String id, Map<String, dynamic> data})>[],
      );
      await tester.pump();
      expect(service.currentCallId, 'call_accepted_30');

      // 4. Snapshot kosong sesi lama saat incoming baru aktif via chat/sesi baru -> tidak menghapus sesi baru
      spyFirestore.emitIncomingDocs(<({String id, Map<String, dynamic> data})>[
        (
          id: 'call_stream_old_30',
          data: <String, dynamic>{
            'callId': 'call_stream_old_30',
            'receiverId': 'DoctorUid_002',
            'receiverRole': 'doctor',
            'callerRole': 'patient',
            'callerName': 'Pasien Stream Lama',
            'status': 'calling',
            'createdByServer': true,
            'ringExpiresAt': futureExpiry,
            'chatId': 'chat_p1_d2',
          },
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      // Tutup dialog stream lama lalu aktifkan dialog incoming baru lewat chats mirror
      NotificationService.navigatorKey.currentState?.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      service.handleIncomingCallFromChat(<String, dynamic>{
        'callId': 'call_new_chat_30',
        'receiverId': 'DoctorUid_002',
        'receiverRole': 'doctor',
        'callerRole': 'patient',
        'callerName': 'Pasien Chat Baru',
        'status': 'calling',
        'createdByServer': true,
        'ringExpiresAt': futureExpiry,
      }, 'chat_p2_d2');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(service.currentCallId, 'call_new_chat_30');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);

      spyFirestore.emitIncomingDocs(
        const <({String id, Map<String, dynamic> data})>[],
      );
      await tester.pump();
      expect(service.currentCallId, 'call_new_chat_30');
      expect(service.isShowingIncomingCall, isTrue);
      expect(service.isIncomingRingtonePlaying, isTrue);

      // 5. Listener dibatalkan saat auth berubah -> dialog & ringtone UID lama ditutup bersih
      fakeAuth.setUser(null);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pasien Chat Baru'), findsNothing);
      expect(service.hasActiveIncomingListener, isFalse);
      expect(service.isIncomingRingtonePlaying, isFalse);
      expect(service.isShowingIncomingCall, isFalse);

      service.dispose();
      await tester.pump();
    },
  );
}
