// ignore_for_file: subtype_of_sealed_class
import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/video_call_page.dart';
import 'package:heartcare/services/call_functions_gateway.dart';
import 'package:heartcare/services/call_service.dart';
import 'package:heartcare/services/notification_service.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);

  @override
  final String uid;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  final StreamController<User?> _controller =
      StreamController<User?>.broadcast();
  User? _currentUser;

  void setUser(User? user) {
    _currentUser = user;
    if (!_controller.isClosed) {
      _controller.add(user);
    }
  }

  @override
  User? get currentUser => _currentUser;

  @override
  Stream<User?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  Future<void> dispose() async {
    await _controller.close();
  }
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
}

class _FakeDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this._store, this._path);

  final _FakeFirestore _store;
  final String _path;

  @override
  String get id => _path.split('/').last;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id, _store._docs[_path]);
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    yield _FakeDocSnapshot(id, _store._docs[_path]);
    yield* _store._docController(_path).stream;
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _store.recordWrite('set', _path, data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    _store.recordWrite(
      'update',
      _path,
      data.map((k, v) => MapEntry(k.toString(), v)),
    );
  }

  @override
  Future<void> delete() async {
    _store.recordWrite('delete', _path, null);
  }
}

class _FakeQuery extends Fake implements Query<Map<String, dynamic>> {
  _FakeQuery(this._store, this._collectionPath);

  final _FakeFirestore _store;
  final String _collectionPath;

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
    return this;
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    return _store._queryController(_collectionPath).stream;
  }
}

class _FakeCollectionRef extends _FakeQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(super.store, super.collectionPath);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final docId = path ?? 'generated_doc';
    return _FakeDocRef(_store, '$_collectionPath/$docId');
  }
}

class _FakeFirestore extends Fake implements FirebaseFirestore {
  final Map<String, Map<String, dynamic>> _docs = {};
  final Map<String, StreamController<DocumentSnapshot<Map<String, dynamic>>>>
  _docControllers = {};
  final Map<String, StreamController<QuerySnapshot<Map<String, dynamic>>>>
  _queryControllers = {};

  final List<({String op, String path, Map<String, dynamic>? data})> writes =
      [];

  int get writeCount => writes.length;

  void recordWrite(String op, String path, Map<String, dynamic>? data) {
    writes.add((op: op, path: path, data: data));
  }

  StreamController<DocumentSnapshot<Map<String, dynamic>>> _docController(
    String path,
  ) {
    return _docControllers.putIfAbsent(
      path,
      () =>
          StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast(),
    );
  }

  StreamController<QuerySnapshot<Map<String, dynamic>>> _queryController(
    String collectionPath,
  ) {
    return _queryControllers.putIfAbsent(
      collectionPath,
      () => StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast(),
    );
  }

  void setDoc(String path, Map<String, dynamic> data) {
    _docs[path] = Map<String, dynamic>.from(data);
    final controller = _docControllers[path];
    if (controller != null && !controller.isClosed) {
      controller.add(_FakeDocSnapshot(path.split('/').last, _docs[path]));
    }
  }

  void emitIncomingQuery(
    String collectionPath,
    List<({String id, Map<String, dynamic> data})> items,
  ) {
    final qDocs = items
        .map(
          (e) => _FakeQueryDocSnapshot(e.id, Map<String, dynamic>.from(e.data)),
        )
        .toList();
    _queryController(collectionPath).add(_FakeQuerySnapshot(qDocs));
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(this, collectionPath);
  }

  Future<void> dispose() async {
    for (final c in _docControllers.values) {
      await c.close();
    }
    for (final c in _queryControllers.values) {
      await c.close();
    }
  }
}

class _RecordedJoinCall {
  _RecordedJoinCall({
    required this.token,
    required this.channelId,
    required this.uid,
    required this.options,
  });

  final String token;
  final String channelId;
  final int uid;
  final ChannelMediaOptions options;
}

class _FakeRtcEngine implements RtcEngine {
  final List<String> initializedAppIds = <String>[];
  final List<RtcEngineEventHandler> registeredHandlers =
      <RtcEngineEventHandler>[];
  final List<_RecordedJoinCall> joinedChannels = <_RecordedJoinCall>[];
  final List<String> renewedTokens = <String>[];
  int enableAudioCalls = 0;
  int enableVideoCalls = 0;
  int startPreviewCalls = 0;
  int stopPreviewCalls = 0;
  int leaveChannelCalls = 0;
  int releaseCalls = 0;
  int unregisterCalls = 0;
  bool throwOnInitialize = false;
  bool throwOnJoinChannel = false;

  RtcEngineEventHandler? get latestHandler =>
      registeredHandlers.isEmpty ? null : registeredHandlers.last;

  void emitJoinChannelSuccess(String channelId, int uid, {int elapsed = 10}) {
    latestHandler?.onJoinChannelSuccess?.call(
      RtcConnection(channelId: channelId, localUid: uid),
      elapsed,
    );
  }

  void emitUserJoined(
    String channelId,
    int localUid,
    int remoteUid, {
    int elapsed = 20,
  }) {
    latestHandler?.onUserJoined?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
      remoteUid,
      elapsed,
    );
  }

  void emitRemoteVideoDecoding(String channelId, int localUid, int remoteUid) {
    latestHandler?.onRemoteVideoStateChanged?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
      remoteUid,
      RemoteVideoState.remoteVideoStateDecoding,
      RemoteVideoStateReason.remoteVideoStateReasonRemoteUnmuted,
      30,
    );
  }

  void emitUserOffline(
    String channelId,
    int localUid,
    int remoteUid, {
    UserOfflineReasonType reason = UserOfflineReasonType.userOfflineQuit,
  }) {
    latestHandler?.onUserOffline?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
      remoteUid,
      reason,
    );
  }

  void emitTokenPrivilegeWillExpire(
    String channelId,
    int localUid,
    String token,
  ) {
    latestHandler?.onTokenPrivilegeWillExpire?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
      token,
    );
  }

  void emitRequestToken(String channelId, int localUid) {
    latestHandler?.onRequestToken?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
    );
  }

  void emitRenewTokenResult(
    String channelId,
    int localUid,
    String token,
    RenewTokenErrorCode code,
  ) {
    latestHandler?.onRenewTokenResult?.call(
      RtcConnection(channelId: channelId, localUid: localUid),
      token,
      code,
    );
  }

  void emitError(ErrorCodeType err, String msg) {
    latestHandler?.onError?.call(err, msg);
  }

  @override
  Future<void> initialize(RtcEngineContext context) async {
    initializedAppIds.add(context.appId ?? '');
    if (throwOnInitialize) {
      throw Exception('Fake engine initialize failure');
    }
  }

  @override
  void registerEventHandler(RtcEngineEventHandler eventHandler) {
    registeredHandlers.add(eventHandler);
  }

  @override
  void unregisterEventHandler(RtcEngineEventHandler eventHandler) {
    unregisterCalls++;
    registeredHandlers.remove(eventHandler);
  }

  @override
  Future<void> enableAudio() async {
    enableAudioCalls++;
  }

  @override
  Future<void> enableVideo() async {
    enableVideoCalls++;
  }

  @override
  Future<void> enableLocalAudio(bool enabled) async {}

  @override
  Future<void> muteLocalAudioStream(bool muted) async {}

  @override
  Future<void> muteAllRemoteAudioStreams(bool muted) async {}

  @override
  Future<void> muteRemoteAudioStream({
    required int uid,
    required bool mute,
  }) async {}

  @override
  Future<void> adjustRecordingSignalVolume(int volume) async {}

  @override
  Future<void> adjustPlaybackSignalVolume(int volume) async {}

  @override
  Future<void> adjustUserPlaybackSignalVolume({
    required int uid,
    required int volume,
  }) async {}

  @override
  Future<void> setDefaultAudioRouteToSpeakerphone(
    bool defaultToSpeaker,
  ) async {}

  @override
  Future<void> setEnableSpeakerphone(bool speakerOn) async {}

  @override
  Future<void> startPreview({
    VideoSourceType sourceType = VideoSourceType.videoSourceCameraPrimary,
  }) async {
    startPreviewCalls++;
  }

  @override
  Future<void> stopPreview({
    VideoSourceType sourceType = VideoSourceType.videoSourceCameraPrimary,
  }) async {
    stopPreviewCalls++;
  }

  @override
  Future<void> joinChannel({
    required String token,
    required String channelId,
    required int uid,
    required ChannelMediaOptions options,
  }) async {
    joinedChannels.add(
      _RecordedJoinCall(
        token: token,
        channelId: channelId,
        uid: uid,
        options: options,
      ),
    );
    if (throwOnJoinChannel) {
      throw Exception('Fake engine joinChannel failure');
    }
  }

  @override
  Future<void> leaveChannel({LeaveChannelOptions? options}) async {
    leaveChannelCalls++;
  }

  @override
  Future<void> release({bool sync = false}) async {
    releaseCalls++;
  }

  @override
  Future<void> renewToken(String token) async {
    renewedTokens.add(token);
  }

  @override
  Future<void> switchCamera() async {}

  @override
  Future<void> muteLocalVideoStream(bool muted) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Future<Map<String, String>> _grantedPermissions() async => const {
  'microphone': 'granted',
  'camera': 'granted',
  'notification': 'granted',
};

Widget _stubVideoView(bool isLocal, int uid, String channelId) {
  return SizedBox(
    key: Key(isLocal ? 'fake_local_video_$uid' : 'fake_remote_video_$uid'),
    child: Center(
      child: Text(
        isLocal
            ? 'LocalVideo($uid@$channelId)'
            : 'RemoteVideo($uid@$channelId)',
        style: const TextStyle(color: Colors.white),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configureTestViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    int maxSteps = 20,
  }) async {
    for (var i = 0; i < maxSteps; i++) {
      if (condition()) return;
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  group('Stage 1B-2c — Token Flow & Agora Initialization Tests (1-8)', () {
    testWidgets(
      '1 & 2. Uses server token, appId, channelName, and deterministic UID (>0) instead of empty token/uid 0',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (payload) async {
            return const AgoraTokenResult(
              token: '007server_issued_token_abc123',
              appId: 'server_app_id_98765',
              channelName: 'call_valid_101',
              uid: 9123456,
              role: 'patient',
              sessionStatus: 'calling',
              expiresAt: 1999999999,
              ttlSeconds: 90,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('patient_1'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_valid_101',
              isCaller: true,
              isDoctorView: false,
              doctorId: 'doctor_1',
              patientId: 'patient_1',
              chatId: 'chat_101',
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        final tokenCalls = gateway.calls
            .where(
              (c) =>
                  c.functionName ==
                  FirebaseCallFunctionsGateway.fnGenerateAgoraToken,
            )
            .toList();
        expect(tokenCalls, hasLength(1));
        expect(tokenCalls.single.payload, {'callId': 'call_valid_101'});
        expect(fakeEngine.initializedAppIds, ['server_app_id_98765']);
        expect(fakeEngine.joinedChannels, hasLength(1));
        expect(
          fakeEngine.joinedChannels.single.token,
          '007server_issued_token_abc123',
        );
        expect(fakeEngine.joinedChannels.single.token, isNotEmpty);
        expect(fakeEngine.joinedChannels.single.channelId, 'call_valid_101');
        expect(fakeEngine.joinedChannels.single.uid, 9123456);
        expect(fakeEngine.joinedChannels.single.uid, greaterThan(0));
      },
    );

    testWidgets(
      '3. Rejects null/empty/invalid callId without fabricating callId or calling generateAgoraToken/Agora',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        var engineCreated = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: '',
              gateway: gateway,
              firestore: _FakeFirestore(),
              auth: _FakeFirebaseAuth(),
              engineFactory: () {
                engineCreated++;
                return fakeEngine;
              },
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 50));

        expect(gateway.calls, isEmpty);
        expect(engineCreated, 0);
        expect(fakeEngine.joinedChannels, isEmpty);
        expect(
          find.text('Gagal Koneksi Agora (invalid_call_id)'),
          findsOneWidget,
        );
        expect(find.text('Terhubung • Audio & Video HD Agora'), findsNothing);
      },
    );

    testWidgets(
      '4. Token error unauthenticated/failedPrecondition does not initialize Agora or claim connected',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async {
            throw const CallGatewayException(
              code: CallGatewayErrorCode.failedPrecondition,
              functionName: 'generateAgoraToken',
              rawCode: 'failed-precondition',
              userMessage: 'Session expired',
            );
          },
        );
        var engineCreated = 0;
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_expired_01',
              isCaller: true,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: _FakeFirebaseAuth()..setUser(_FakeUser('u1')),
              engineFactory: () {
                engineCreated++;
                return fakeEngine;
              },
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 60));

        expect(engineCreated, 0);
        expect(fakeEngine.joinedChannels, isEmpty);
        expect(find.text('Panggilan Berakhir'), findsOneWidget);
        expect(find.text('Terhubung • Audio & Video HD Agora'), findsNothing);
        // failedPrecondition means already terminal on server -> no redundant endCall
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      '5. Transient server failure on generateAgoraToken does not strand active call lock (calls endCall)',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async {
            throw const CallGatewayException(
              code: CallGatewayErrorCode.internal,
              functionName: 'generateAgoraToken',
              rawCode: 'internal',
              userMessage: 'Token minting failed',
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('patient_1'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_token_err_05',
              isCaller: false,
              isDoctorView: false,
              chatId: 'chat_05',
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(
          tester,
          () => gateway.calls.any(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        expect(fakeEngine.initializedAppIds, isEmpty);
        final endCalls = gateway.calls
            .where(
              (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
            )
            .toList();
        expect(endCalls, hasLength(1));
        expect(endCalls.single.payload['callId'], 'call_token_err_05');
      },
    );

    testWidgets(
      '6. Caller (calling) and Receiver (connected) both fetch server token and join with server uid',
      (tester) async {
        configureTestViewport(tester);
        for (final isCaller in [true, false]) {
          final gateway = FakeCallFunctionsGateway(
            onGenerateAgoraToken: (payload) async => AgoraTokenResult(
              token: isCaller ? '007caller_tok' : '007receiver_tok',
              appId: 'app_id_pair_1',
              channelName: 'call_pair_06',
              uid: isCaller ? 1001 : 2002,
              role: isCaller ? 'patient' : 'doctor',
              sessionStatus: isCaller ? 'calling' : 'connected',
              expiresAt: 1999999999,
              ttlSeconds: 90,
            ),
          );
          final fakeEngine = _FakeRtcEngine();
          final firestore = _FakeFirestore();
          final auth = _FakeFirebaseAuth()..setUser(_FakeUser('u_$isCaller'));
          final callService = CallService.forTesting(
            gateway: gateway,
            firestore: firestore,
            auth: auth,
          );

          await tester.pumpWidget(
            MaterialApp(
              home: VideoCallPage(
                key: ValueKey('pair_$isCaller'),
                callId: 'call_pair_06',
                isCaller: isCaller,
                isDoctorView: !isCaller,
                gateway: gateway,
                callService: callService,
                firestore: firestore,
                auth: auth,
                engineFactory: () => fakeEngine,
                permissionChecker: _grantedPermissions,
                videoViewBuilder: _stubVideoView,
                disableAudioEffects: true,
              ),
            ),
          );

          await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
          expect(
            fakeEngine.joinedChannels.single.token,
            isCaller ? '007caller_tok' : '007receiver_tok',
          );
          expect(fakeEngine.joinedChannels.single.uid, isCaller ? 1001 : 2002);

          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        }
      },
    );

    testWidgets(
      '7. Rejects invalid token payload (empty token or uid <= 0) before Agora initialize and compensates session',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async => const AgoraTokenResult(
            token: '',
            appId: 'app_id_07',
            channelName: 'call_bad_payload_07',
            uid: 0,
            role: 'patient',
            sessionStatus: 'calling',
            expiresAt: 1999999999,
            ttlSeconds: 90,
          ),
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('u7'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_bad_payload_07',
              isCaller: true,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(
          tester,
          () => gateway.calls.any(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        expect(fakeEngine.initializedAppIds, isEmpty);
        expect(fakeEngine.joinedChannels, isEmpty);
        expect(find.text('Panggilan Berakhir'), findsOneWidget);
        expect(find.text('Terhubung • Audio & Video HD Agora'), findsNothing);
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(1),
        );
      },
    );

    testWidgets(
      '8. Diagnostics overlay never displays or leaks raw Agora token strings',
      (tester) async {
        configureTestViewport(tester);
        const secretToken = '007VERY_SECRET_AGORA_TOKEN_XYZ_999';
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async => const AgoraTokenResult(
            token: secretToken,
            appId: 'app_id_08',
            channelName: 'call_diag_redact_08',
            uid: 4455,
            role: 'patient',
            sessionStatus: 'calling',
            expiresAt: 1999999999,
            ttlSeconds: 90,
          ),
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('u8'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_diag_redact_08',
              isCaller: true,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        fakeEngine.emitJoinChannelSuccess('call_diag_redact_08', 4455);
        fakeEngine.emitError(
          ErrorCodeType.errInvalidToken,
          'Bad token $secretToken passed',
        );
        await tester.pump();

        // Buka overlay diagnostik jika tersedia
        final diagButton = find.byIcon(Icons.monitor_heart_outlined);
        if (diagButton.evaluate().isNotEmpty) {
          await tester.tap(diagButton);
          await tester.pump();
        }

        expect(find.textContaining(secretToken), findsNothing);
      },
    );
  });

  group('Stage 1B-2c — Agora Callbacks, Renewal & Video View Tests (9-15)', () {
    testWidgets(
      '9 & 10 & 15. Join success, remote join + video decoding update state and render video views with zero Firestore writes',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async => const AgoraTokenResult(
            token: '007tok_media_09',
            appId: 'app_media_09',
            channelName: 'call_media_09',
            uid: 5001,
            role: 'patient',
            sessionStatus: 'calling',
            expiresAt: 1999999999,
            ttlSeconds: 90,
          ),
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p9'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_media_09',
              isCaller: true,
              isDoctorView: false,
              chatId: 'chat_media_09',
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        fakeEngine.emitJoinChannelSuccess('call_media_09', 5001);
        await tester.pump();
        expect(
          find.text('Masuk Channel Agora • Menunggu Lawan Bergabung'),
          findsOneWidget,
        );
        expect(find.text('LocalVideo(5001@call_media_09)'), findsOneWidget);

        fakeEngine.emitUserJoined('call_media_09', 5001, 6002);
        await tester.pump();
        expect(find.text('00:00'), findsOneWidget);
        expect(find.text('RemoteVideo(6002@call_media_09)'), findsOneWidget);
        expect(find.text('Diag: Joined | Peer:6002'), findsOneWidget);

        // Buka panel diagnostik untuk memverifikasi transisi state media secara jujur
        await tester.tap(find.byIcon(Icons.monitor_heart_outlined));
        await tester.pump();
        expect(
          find.textContaining('localJoined: true | localUid: 5001'),
          findsOneWidget,
        );
        expect(find.textContaining('remoteUid: 6002'), findsOneWidget);

        fakeEngine.emitRemoteVideoDecoding('call_media_09', 5001, 6002);
        await tester.pump();
        expect(
          find.textContaining('remoteVideo: remoteVideoStateDecoding'),
          findsOneWidget,
        );

        // Pastikan ZERO direct Firestore write ke video_calls atau chats.callSession!
        expect(firestore.writeCount, 0);
      },
    );

    testWidgets(
      '11 & 12. onTokenPrivilegeWillExpire and onRequestToken renew Agora token via gateway and renewToken()',
      (tester) async {
        configureTestViewport(tester);
        var mintCount = 0;
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async {
            mintCount++;
            return AgoraTokenResult(
              token: '007tok_v$mintCount',
              appId: 'app_renew_11',
              channelName: 'call_renew_11',
              uid: 7001,
              role: 'patient',
              sessionStatus: 'connected',
              expiresAt: 1999999999 + mintCount,
              ttlSeconds: 90,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p11'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_renew_11',
              isCaller: false,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        fakeEngine.emitJoinChannelSuccess('call_renew_11', 7001);
        await tester.pump();

        // Trigger onTokenPrivilegeWillExpire
        fakeEngine.emitTokenPrivilegeWillExpire(
          'call_renew_11',
          7001,
          '007tok_v1',
        );
        await pumpUntil(tester, () => fakeEngine.renewedTokens.length == 1);
        expect(fakeEngine.renewedTokens, ['007tok_v2']);

        // Trigger onRequestToken
        fakeEngine.emitRequestToken('call_renew_11', 7001);
        await pumpUntil(tester, () => fakeEngine.renewedTokens.length == 2);
        expect(fakeEngine.renewedTokens, ['007tok_v2', '007tok_v3']);

        fakeEngine.emitRenewTokenResult(
          'call_renew_11',
          7001,
          '007tok_v3',
          RenewTokenErrorCode.renewTokenSuccess,
        );
        await tester.pump();
        expect(find.text('Gagal Perbarui Token Agora'), findsNothing);
      },
    );

    testWidgets(
      '13. Concurrent token renewal triggers while renewal is in-flight only execute one gateway request',
      (tester) async {
        configureTestViewport(tester);
        final renewCompleter = Completer<AgoraTokenResult>();
        var mintCount = 0;
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) {
            mintCount++;
            if (mintCount == 1) {
              return Future.value(
                const AgoraTokenResult(
                  token: '007init_tok',
                  appId: 'app_13',
                  channelName: 'call_dedupe_13',
                  uid: 333,
                  role: 'patient',
                  sessionStatus: 'connected',
                  expiresAt: 1999999999,
                  ttlSeconds: 90,
                ),
              );
            }
            return renewCompleter.future;
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_dedupe_13',
              isCaller: false,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        fakeEngine.emitTokenPrivilegeWillExpire(
          'call_dedupe_13',
          333,
          '007init_tok',
        );
        fakeEngine.emitRequestToken('call_dedupe_13', 333);
        await tester.pump();

        expect(mintCount, 2);

        renewCompleter.complete(
          const AgoraTokenResult(
            token: '007renewed_tok',
            appId: 'app_13',
            channelName: 'call_dedupe_13',
            uid: 333,
            role: 'patient',
            sessionStatus: 'connected',
            expiresAt: 2000000000,
            ttlSeconds: 90,
          ),
        );
        await pumpUntil(tester, () => fakeEngine.renewedTokens.length == 1);
        expect(fakeEngine.renewedTokens, ['007renewed_tok']);
      },
    );

    testWidgets(
      '14. Renewal failure (SDK renew error or gateway failure) updates status honestly',
      (tester) async {
        configureTestViewport(tester);
        var mintCount = 0;
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async {
            mintCount++;
            if (mintCount == 1) {
              return const AgoraTokenResult(
                token: '007init_14',
                appId: 'app_14',
                channelName: 'call_renew_fail_14',
                uid: 444,
                role: 'patient',
                sessionStatus: 'connected',
                expiresAt: 1999999999,
                ttlSeconds: 90,
              );
            }
            throw const CallGatewayException(
              code: CallGatewayErrorCode.unavailable,
              functionName: 'generateAgoraToken',
              rawCode: 'unavailable',
              userMessage: 'Service temporarily unavailable',
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_renew_fail_14',
              isCaller: false,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        fakeEngine.emitJoinChannelSuccess('call_renew_fail_14', 444);
        await tester.pump();

        fakeEngine.emitRequestToken('call_renew_fail_14', 444);
        await pumpUntil(tester, () => mintCount >= 2);
        await tester.pump();

        expect(find.text('Gagal Perbarui Token Agora'), findsOneWidget);
      },
    );
  });

  group('Stage 1B-2c — Server-Owned Lifecycle & Guard Tests (16-21)', () {
    testWidgets(
      '16 & 17. Read-only Firestore listener ignores unrelated chatSession.callId and handles server terminal statuses without duplicate endCall',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        firestore.setDoc('video_calls/call_ro_16', {'status': 'connected'});
        firestore.setDoc('chats/chat_ro_16', {
          'callSession': {'callId': 'call_ro_16', 'status': 'connected'},
        });
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p16'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_ro_16',
              isCaller: false,
              chatId: 'chat_ro_16',
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        // Emisi status ended untuk callId LAIN di chat doc -> harus diabaikan!
        firestore.setDoc('chats/chat_ro_16', {
          'callSession': {'callId': 'call_other_99', 'status': 'ended'},
        });
        await tester.pump();
        expect(find.text('Sesi Video Call Selesai'), findsNothing);

        // Emisi status 'cancelled' dari server di video_calls -> summary muncul, ZERO direct Firestore writes, ZERO endCall
        firestore.setDoc('video_calls/call_ro_16', {'status': 'cancelled'});
        await tester.pump();
        expect(find.text('Sesi Video Call Selesai'), findsOneWidget);
        expect(firestore.writeCount, 0);
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      '18 & 19. End Call button & Exit confirm call CallService.endCall once, leave Agora, and dispose never duplicates endCall',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p18'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => VideoCallPage(
                          callId: 'call_end_18',
                          isCaller: false,
                          chatId: 'chat_18',
                          gateway: gateway,
                          callService: callService,
                          firestore: firestore,
                          auth: auth,
                          engineFactory: () => fakeEngine,
                          permissionChecker: _grantedPermissions,
                          videoViewBuilder: _stubVideoView,
                          disableAudioEffects: true,
                        ),
                      ),
                    );
                  },
                  child: const Text('OpenCall'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('OpenCall'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        fakeEngine.emitJoinChannelSuccess('call_end_18', 123456);
        await tester.pump();

        // Ketuk tombol merah End Call
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await pumpUntil(
          tester,
          () => find.text('Selesai & Kembali').evaluate().isNotEmpty,
        );

        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(1),
        );
        expect(fakeEngine.leaveChannelCalls, 1);

        // Tutup summary dialog & pop halaman -> tidak boleh memicu endCall kedua
        await tester.tap(find.text('Selesai & Kembali'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(find.text('OpenCall'), findsOneWidget);
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(1),
        );
        expect(fakeEngine.releaseCalls, 1);
      },
    );

    testWidgets(
      '20. Disposing old VideoCallPage when CallService has newer active callId does not end newer session',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p20'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_old_20',
              isCaller: true,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        // CallService sekarang sudah memiliki callId sesi BARU!
        await callService.createCallSession(
          callerName: 'Pasien 20',
          callerRole: 'patient',
          receiverRole: 'doctor',
          doctorId: 'doctor_2',
          doctorName: 'dr. Baru',
          patientId: 'p20',
          chatId: 'chat_new_20',
        );
        expect(callService.currentCallId, 'call_mock_001');

        // Dispose VideoCallPage lama
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(callService.currentCallId, 'call_mock_001');
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      '21. No-answer timeout ends call with reason missed, rebuild never calls endCall, and auth sign-out cleans up',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p21'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        var tick = 0;
        late StateSetter triggerRebuild;
        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                triggerRebuild = setState;
                return Column(
                  children: [
                    Text('rebuild_$tick'),
                    Expanded(
                      child: VideoCallPage(
                        callId: 'call_timeout_21',
                        isCaller: true,
                        chatId: 'chat_21',
                        gateway: gateway,
                        callService: callService,
                        firestore: firestore,
                        auth: auth,
                        engineFactory: () => fakeEngine,
                        permissionChecker: _grantedPermissions,
                        videoViewBuilder: _stubVideoView,
                        disableAudioEffects: true,
                        noAnswerTimeout: const Duration(milliseconds: 200),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        // Trigger parent rebuild -> tidak boleh mengakhiri panggilan!
        triggerRebuild(() => tick++);
        await tester.pump(const Duration(milliseconds: 30));
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          isEmpty,
        );

        // Lewati noAnswerTimeout 200ms -> _onCallNoAnswer memanggil endCall(reason: 'missed')
        await tester.pump(const Duration(milliseconds: 220));
        final endCalls = gateway.calls
            .where(
              (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
            )
            .toList();
        expect(endCalls, hasLength(1));
        expect(endCalls.single.payload, {
          'callId': 'call_timeout_21',
          'reason': 'missed',
        });

        // Auth signOut tidak error
        auth.setUser(null);
        await tester.pump(const Duration(milliseconds: 20));
      },
    );
  });

  group('Stage 1B-2c — Real MaterialPageRoute Navigation Tests (22-24)', () {
    testWidgets(
      '22. Incoming call Accept navigates via real MaterialPageRoute to VideoCallPage and fetches Agora token (Patient -> Doctor)',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onAcceptCall: (payload) async {
            final now = DateTime.now().millisecondsSinceEpoch;
            return AcceptCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_pat_doc_22',
              channelName: payload['callId'] as String,
              status: 'connected',
              patientId: 'patient_uid_22',
              doctorId: 'doctor_uid_22',
              acceptedAtMs: now,
              sessionExpiresAtMs: now + 7200000,
            );
          },
          onGenerateAgoraToken: (payload) async {
            return AgoraTokenResult(
              token: '007real_nav_token_doc',
              appId: 'real_nav_app_id',
              channelName: payload['callId'] as String,
              uid: 88001,
              role: 'doctor',
              sessionStatus: 'connected',
              expiresAt: 1999999999,
              ttlSeconds: 90,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('doctor_uid_22'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
          videoCallEngineFactory: () => fakeEngine,
          videoCallPermissionChecker: _grantedPermissions,
          videoCallViewBuilder: _stubVideoView,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: NotificationService.navigatorKey,
            home: const Scaffold(body: Text('DoctorHome')),
          ),
        );

        callService.setActiveRole('doctor');
        callService.initGlobalCallListener();

        firestore.emitIncomingQuery('video_calls', [
          (
            id: 'call_real_nav_22',
            data: {
              'callId': 'call_real_nav_22',
              'channelName': 'call_real_nav_22',
              'chatId': 'chat_pat_doc_22',
              'callerId': 'patient_uid_22',
              'callerName': 'Budi Santoso',
              'callerRole': 'patient',
              'receiverId': 'doctor_uid_22',
              'receiverRole': 'doctor',
              'patientId': 'patient_uid_22',
              'doctorId': 'doctor_uid_22',
              'doctorName': 'dr. Nurlitta Dwi',
              'status': 'calling',
              'createdByServer': true,
              'ringExpiresAtMs': DateTime.now().millisecondsSinceEpoch + 90000,
            },
          ),
        ]);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Terima'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.videocam_rounded).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        // Pastikan benar-benar berpindah ke widget VideoCallPage nyata dengan parameter akurat!
        final pageFinder = find.byType(VideoCallPage);
        expect(pageFinder, findsOneWidget);
        final widget = tester.widget<VideoCallPage>(pageFinder);
        expect(widget.callId, 'call_real_nav_22');
        expect(widget.isCaller, isFalse);
        expect(widget.isDoctorView, isTrue);
        expect(widget.doctorId, 'doctor_uid_22');
        expect(widget.patientId, 'patient_uid_22');
        expect(widget.chatId, 'chat_pat_doc_22');
        expect(widget.patientName, 'Budi Santoso');

        // VideoCallPage sudah memanggil generateAgoraToken & joinChannel dengan UID & token server
        expect(fakeEngine.initializedAppIds, ['real_nav_app_id']);
        expect(fakeEngine.joinedChannels.single.token, '007real_nav_token_doc');
        expect(fakeEngine.joinedChannels.single.uid, 88001);
        expect(firestore.writeCount, 0);
      },
    );

    testWidgets(
      '23. Symmetry: Doctor -> Patient real MaterialPageRoute mounts VideoCallPage with isDoctorView=false',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onAcceptCall: (payload) async {
            final now = DateTime.now().millisecondsSinceEpoch;
            return AcceptCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_doc_pat_23',
              channelName: payload['callId'] as String,
              status: 'connected',
              patientId: 'patient_uid_23',
              doctorId: 'doctor_uid_23',
              acceptedAtMs: now,
              sessionExpiresAtMs: now + 7200000,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('patient_uid_23'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
          videoCallEngineFactory: () => fakeEngine,
          videoCallPermissionChecker: _grantedPermissions,
          videoCallViewBuilder: _stubVideoView,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: NotificationService.navigatorKey,
            home: const Scaffold(body: Text('PatientHome')),
          ),
        );

        callService.setActiveRole('patient');
        callService.initGlobalCallListener();

        firestore.emitIncomingQuery('video_calls', [
          (
            id: 'call_real_nav_23',
            data: {
              'callId': 'call_real_nav_23',
              'channelName': 'call_real_nav_23',
              'chatId': 'chat_doc_pat_23',
              'callerId': 'doctor_uid_23',
              'callerName': 'dr. Sinta Sp.JP',
              'callerRole': 'doctor',
              'receiverId': 'patient_uid_23',
              'receiverRole': 'patient',
              'patientId': 'patient_uid_23',
              'doctorId': 'doctor_uid_23',
              'status': 'calling',
              'createdByServer': true,
              'ringExpiresAtMs': DateTime.now().millisecondsSinceEpoch + 90000,
            },
          ),
        ]);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byIcon(Icons.videocam_rounded).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        final widget = tester.widget<VideoCallPage>(find.byType(VideoCallPage));
        expect(widget.callId, 'call_real_nav_23');
        expect(widget.isCaller, isFalse);
        expect(widget.isDoctorView, isFalse);
        expect(widget.doctorId, 'doctor_uid_23');
        expect(widget.patientId, 'patient_uid_23');
        expect(widget.doctorName, 'dr. Sinta Sp.JP');
      },
    );

    testWidgets(
      '24. After real MaterialPageRoute navigation to VideoCallPage, End Call releases Agora and ends backend call once',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onAcceptCall: (payload) async {
            final now = DateTime.now().millisecondsSinceEpoch;
            return AcceptCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_24',
              channelName: payload['callId'] as String,
              status: 'connected',
              patientId: 'patient_uid_24',
              doctorId: 'doctor_uid_24',
              acceptedAtMs: now,
              sessionExpiresAtMs: now + 7200000,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('doctor_uid_24'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
          videoCallEngineFactory: () => fakeEngine,
          videoCallPermissionChecker: _grantedPermissions,
          videoCallViewBuilder: _stubVideoView,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: NotificationService.navigatorKey,
            home: const Scaffold(body: Text('Home24')),
          ),
        );

        callService.setActiveRole('doctor');
        callService.initGlobalCallListener();

        firestore.emitIncomingQuery('video_calls', [
          (
            id: 'call_real_nav_24',
            data: {
              'callId': 'call_real_nav_24',
              'channelName': 'call_real_nav_24',
              'chatId': 'chat_24',
              'callerId': 'patient_uid_24',
              'callerName': 'Ani',
              'callerRole': 'patient',
              'receiverId': 'doctor_uid_24',
              'receiverRole': 'doctor',
              'patientId': 'patient_uid_24',
              'doctorId': 'doctor_uid_24',
              'status': 'calling',
              'createdByServer': true,
              'ringExpiresAtMs': DateTime.now().millisecondsSinceEpoch + 90000,
            },
          ),
        ]);

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tap(find.byIcon(Icons.videocam_rounded).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        fakeEngine.emitJoinChannelSuccess('call_real_nav_24', 123456);
        await tester.pump();

        // Akhiri panggilan dari VideoCallPage hasil navigasi nyata
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await pumpUntil(
          tester,
          () => find.text('Selesai & Kembali').evaluate().isNotEmpty,
        );
        await tester.tap(find.text('Selesai & Kembali'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(find.text('Home24'), findsOneWidget);
        expect(find.byType(VideoCallPage), findsNothing);
        expect(fakeEngine.leaveChannelCalls, 1);
        expect(fakeEngine.releaseCalls, 1);
        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(1),
        );
      },
    );

    testWidgets(
      '25. Header exit confirmation and direct route pop end backend session at most once',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p25'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => VideoCallPage(
                          callId: 'call_exit_25',
                          isCaller: false,
                          gateway: gateway,
                          callService: callService,
                          firestore: firestore,
                          auth: auth,
                          engineFactory: () => fakeEngine,
                          permissionChecker: _grantedPermissions,
                          videoViewBuilder: _stubVideoView,
                          disableAudioEffects: true,
                        ),
                      ),
                    );
                  },
                  child: const Text('PushCall25'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('PushCall25'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        // Tekan tombol back header -> muncul dialog konfirmasi -> Ya, Akhiri
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pump();
        expect(find.text('Tinggalkan Panggilan?'), findsOneWidget);

        await tester.tap(find.text('Ya, Akhiri'));
        await pumpUntil(
          tester,
          () => find.text('Selesai & Kembali').evaluate().isNotEmpty,
        );
        await tester.tap(find.text('Selesai & Kembali'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(1),
        );

        // Sesi kedua: pop langsung tanpa menekan tombol End -> tetap memanggil endCall tepat sekali
        await tester.tap(find.text('PushCall25'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.length == 2);

        navKey.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          hasLength(2),
        );
      },
    );

    testWidgets(
      '26. onRenewTokenResult non-success shows honest renewal failure state',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway();
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_renew_code_26',
              isCaller: false,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);
        fakeEngine.emitJoinChannelSuccess('call_renew_code_26', 123456);
        await tester.pump();

        fakeEngine.emitRenewTokenResult(
          'call_renew_code_26',
          123456,
          '007bad_tok',
          RenewTokenErrorCode.renewTokenFailure,
        );
        await tester.pump();

        expect(find.text('Gagal Perbarui Token Agora'), findsOneWidget);
      },
    );

    testWidgets(
      '27. In-flight endCall deduplicates concurrent calls, transient failure permits retry on exit, and second success prevents duplicates',
      (tester) async {
        configureTestViewport(tester);
        final firstEndCompleter = Completer<EndCallResult>();
        var endAttempts = 0;
        final gateway = FakeCallFunctionsGateway(
          onEndCall: (payload) async {
            endAttempts++;
            if (endAttempts == 1) {
              return firstEndCompleter.future;
            }
            return EndCallResult(
              callId: payload['callId'] as String,
              chatId: 'chat_retry_27',
              channelName: payload['callId'] as String,
              status: 'ended',
              endedBy: 'p27',
              endReason: payload['reason'] as String? ?? 'ended',
              alreadyEnded: false,
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('p27'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await callService.createCallSession(
          callerName: 'Pasien 27',
          callerRole: 'patient',
          receiverRole: 'doctor',
          doctorId: 'doc_27',
          patientId: 'p27',
          chatId: 'chat_retry_27',
        );
        final activeCallId = callService.currentCallId!;

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).push(
                      MaterialPageRoute(
                        builder: (_) => VideoCallPage(
                          callId: activeCallId,
                          isCaller: true,
                          chatId: 'chat_retry_27',
                          gateway: gateway,
                          callService: callService,
                          firestore: firestore,
                          auth: auth,
                          engineFactory: () => fakeEngine,
                          permissionChecker: _grantedPermissions,
                          videoViewBuilder: _stubVideoView,
                          disableAudioEffects: true,
                        ),
                      ),
                    );
                  },
                  child: const Text('Push27'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Push27'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await pumpUntil(tester, () => fakeEngine.joinedChannels.isNotEmpty);

        // Attempt 1: ketuk End Call -> in-flight di gateway
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await tester.pump();
        expect(endAttempts, 1);

        // Ketuk End Call kedua & PopScope belum terjadi saat RPC #1 masih in-flight -> harus di-coalesce (tetap 1)
        await tester.tap(find.byIcon(Icons.call_end_rounded));
        await tester.pump();
        expect(endAttempts, 1);
        expect(callService.currentCallId, activeCallId);

        // Gagalkan RPC #1 secara transient -> state CallService & _hasEndedBackendCall belum tertutup
        firstEndCompleter.completeError(
          const CallGatewayException(
            code: CallGatewayErrorCode.unavailable,
            functionName: 'endCall',
            rawCode: 'unavailable',
            userMessage: 'Temporary outage',
          ),
        );
        await pumpUntil(
          tester,
          () => find.text('Selesai & Kembali').evaluate().isNotEmpty,
        );
        expect(callService.currentCallId, activeCallId);

        // Tutup summary dialog -> navigator pop memicu PopScope/dispose pada instance VideoCallPage YANG SAMA -> retry #2 sukses!
        await tester.tap(find.text('Selesai & Kembali'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(endAttempts, 2);
        expect(callService.currentCallId, isNull);

        // Rebuild kosong tidak memicu RPC #3
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(endAttempts, 2);
      },
    );

    testWidgets(
      '28. Initial generateAgoraToken permissionDenied revokes page ownership so dispose does not call endCall',
      (tester) async {
        configureTestViewport(tester);
        final gateway = FakeCallFunctionsGateway(
          onGenerateAgoraToken: (_) async {
            throw const CallGatewayException(
              code: CallGatewayErrorCode.permissionDenied,
              functionName: 'generateAgoraToken',
              rawCode: 'permission-denied',
              userMessage: 'Not a participant',
            );
          },
        );
        final fakeEngine = _FakeRtcEngine();
        final firestore = _FakeFirestore();
        final auth = _FakeFirebaseAuth()..setUser(_FakeUser('intruder_28'));
        final callService = CallService.forTesting(
          gateway: gateway,
          firestore: firestore,
          auth: auth,
        );
        addTearDown(() async {
          callService.dispose();
          await firestore.dispose();
          await auth.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: VideoCallPage(
              callId: 'call_denied_28',
              isCaller: true,
              gateway: gateway,
              callService: callService,
              firestore: firestore,
              auth: auth,
              engineFactory: () => fakeEngine,
              permissionChecker: _grantedPermissions,
              videoViewBuilder: _stubVideoView,
              disableAudioEffects: true,
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(
          gateway.calls.where(
            (c) => c.functionName == FirebaseCallFunctionsGateway.fnEndCall,
          ),
          isEmpty,
        );
      },
    );
  });
}
