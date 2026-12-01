import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

/// Typed error codes normalized from Cloud Functions callable responses.
enum CallGatewayErrorCode {
  unauthenticated,
  permissionDenied,
  notFound,
  failedPrecondition,
  invalidArgument,
  resourceExhausted,
  unavailable,
  deadlineExceeded,
  internal,
  invalidResponse,
  unknown,
}

/// Safe exception thrown by [CallFunctionsGateway] without exposing backend internals or secrets.
class CallGatewayException implements Exception {
  const CallGatewayException({
    required this.code,
    required this.userMessage,
    this.functionName,
    this.rawCode,
  });

  final CallGatewayErrorCode code;
  final String userMessage;
  final String? functionName;
  final String? rawCode;

  @override
  String toString() =>
      'CallGatewayException(code: ${code.name}, function: ${functionName ?? '-'}, rawCode: ${rawCode ?? '-'})';
}

/// Server-created call session metadata returned by `createCallSession`.
class CreateCallSessionResult {
  const CreateCallSessionResult({
    required this.callId,
    required this.channelName,
    required this.chatId,
    required this.status,
    required this.patientId,
    required this.doctorId,
    required this.callerId,
    required this.receiverId,
    required this.callerRole,
    required this.receiverRole,
    required this.ringExpiresAtMs,
  });

  final String callId;
  final String channelName;
  final String chatId;
  final String status;
  final String patientId;
  final String doctorId;
  final String callerId;
  final String receiverId;
  final String callerRole;
  final String receiverRole;
  final int ringExpiresAtMs;
}

/// Server-accepted call metadata returned by `acceptCall`.
class AcceptCallResult {
  const AcceptCallResult({
    required this.callId,
    required this.chatId,
    required this.channelName,
    required this.status,
    required this.patientId,
    required this.doctorId,
    required this.acceptedAtMs,
    required this.sessionExpiresAtMs,
  });

  final String callId;
  final String chatId;
  final String channelName;
  final String status;
  final String patientId;
  final String doctorId;
  final int acceptedAtMs;
  final int sessionExpiresAtMs;
}

/// Server-ended call metadata returned by `endCall`.
class EndCallResult {
  const EndCallResult({
    required this.callId,
    required this.chatId,
    required this.channelName,
    required this.status,
    this.endedBy,
    this.endReason,
    required this.alreadyEnded,
  });

  final String callId;
  final String chatId;
  final String channelName;
  final String status;
  final String? endedBy;
  final String? endReason;
  final bool alreadyEnded;
}

/// Server-minted Agora RTC join credentials returned by `generateAgoraToken`.
/// Token string is redacted in [toString] so credentials never leak to logs.
class AgoraTokenResult {
  const AgoraTokenResult({
    required this.token,
    required this.appId,
    required this.channelName,
    required this.uid,
    required this.role,
    required this.sessionStatus,
    required this.expiresAt,
    required this.ttlSeconds,
  });

  final String token;
  final String appId;
  final String channelName;
  final int uid;
  final String role;
  final String sessionStatus;
  final int expiresAt;
  final int ttlSeconds;

  @override
  String toString() =>
      'AgoraTokenResult(channelName: $channelName, uid: $uid, role: $role, '
      'sessionStatus: $sessionStatus, ttlSeconds: $ttlSeconds, '
      'hasToken: ${token.isNotEmpty})';
}

typedef CallableInvoker = Future<Object?> Function(
  String region,
  String functionName,
  Map<String, dynamic> payload,
);

typedef GatewayDiagLogger = void Function(String message);

/// Abstraction over backend Cloud Functions callables for the Agora call lifecycle.
abstract interface class CallFunctionsGateway {
  String get region;

  Future<CreateCallSessionResult> createCallSession({
    required String targetUserId,
    String? chatId,
    String? callerSessionId,
  });

  Future<AcceptCallResult> acceptCall({required String callId});

  Future<EndCallResult> endCall({required String callId, String? reason});

  Future<AgoraTokenResult> generateAgoraToken({required String callId});
}

/// Production [CallFunctionsGateway] backed by `cloud_functions` on region `asia-southeast2`.
class FirebaseCallFunctionsGateway implements CallFunctionsGateway {
  FirebaseCallFunctionsGateway({
    this._functions,
    this._invoker,
    this.region = defaultRegion,
    this._timeout = const Duration(seconds: 20),
    GatewayDiagLogger? diagLogger,
  }) : _diagLogger = diagLogger ?? _defaultDiagLogger;

  static const String defaultRegion = 'asia-southeast2';
  static const String fnCreateCallSession = 'createCallSession';
  static const String fnAcceptCall = 'acceptCall';
  static const String fnEndCall = 'endCall';
  static const String fnGenerateAgoraToken = 'generateAgoraToken';

  final FirebaseFunctions? _functions;
  final CallableInvoker? _invoker;
  final Duration _timeout;
  final GatewayDiagLogger _diagLogger;

  @override
  final String region;

  static void _defaultDiagLogger(String message) {
    debugPrint(message);
  }

  Future<Object?> _invokeRaw(
    String functionName,
    Map<String, dynamic> payload,
  ) async {
    _diagLogger(
      '[CallGateway] invoke function=$functionName region=$region '
      'keys=${payload.keys.join(',')}',
    );

    try {
      final invoker = _invoker;
      final Object? raw;
      if (invoker != null) {
        raw = await invoker(region, functionName, payload);
      } else {
        final fn = _functions ?? FirebaseFunctions.instanceFor(region: region);
        final callable = fn.httpsCallable(
          functionName,
          options: HttpsCallableOptions(timeout: _timeout),
        );
        final result = await callable.call<dynamic>(payload);
        raw = result.data;
      }
      _diagLogger(
        '[CallGateway] success function=$functionName region=$region',
      );
      return raw;
    } on FirebaseFunctionsException catch (e) {
      final mapped = mapFirebaseFunctionsException(
        e,
        functionName: functionName,
      );
      _diagLogger(
        '[CallGateway] error function=$functionName region=$region '
        'code=${mapped.code.name} rawCode=${mapped.rawCode ?? '-'}',
      );
      throw mapped;
    } on CallGatewayException {
      rethrow;
    } catch (_) {
      _diagLogger(
        '[CallGateway] unexpected_error function=$functionName region=$region',
      );
      throw CallGatewayException(
        code: CallGatewayErrorCode.unknown,
        userMessage: 'Terjadi gangguan saat menghubungi layanan panggilan. Silakan coba lagi.',
        functionName: functionName,
      );
    }
  }

  @override
  Future<CreateCallSessionResult> createCallSession({
    required String targetUserId,
    String? chatId,
    String? callerSessionId,
  }) async {
    final cleanTarget = targetUserId.trim();
    if (cleanTarget.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID penerima panggilan tidak valid.',
        functionName: fnCreateCallSession,
      );
    }

    final payload = <String, dynamic>{
      'targetUserId': cleanTarget,
      if (chatId != null && chatId.trim().isNotEmpty) 'chatId': chatId.trim(),
      if (callerSessionId != null && callerSessionId.trim().isNotEmpty)
        'callerSessionId': callerSessionId.trim(),
    };

    final raw = await _invokeRaw(fnCreateCallSession, payload);
    final map = _requireMap(raw, fnCreateCallSession);

    return CreateCallSessionResult(
      callId: _requireNonEmptyString(map, 'callId', fnCreateCallSession),
      channelName: _requireNonEmptyString(
        map,
        'channelName',
        fnCreateCallSession,
      ),
      chatId: _requireNonEmptyString(map, 'chatId', fnCreateCallSession),
      status: _requireNonEmptyString(map, 'status', fnCreateCallSession),
      patientId: _requireNonEmptyString(map, 'patientId', fnCreateCallSession),
      doctorId: _requireNonEmptyString(map, 'doctorId', fnCreateCallSession),
      callerId: _requireNonEmptyString(map, 'callerId', fnCreateCallSession),
      receiverId: _requireNonEmptyString(
        map,
        'receiverId',
        fnCreateCallSession,
      ),
      callerRole: _requireNonEmptyString(
        map,
        'callerRole',
        fnCreateCallSession,
      ),
      receiverRole: _requireNonEmptyString(
        map,
        'receiverRole',
        fnCreateCallSession,
      ),
      ringExpiresAtMs: _requireInt(
        map,
        'ringExpiresAtMs',
        fnCreateCallSession,
        minValue: 1,
      ),
    );
  }

  @override
  Future<AcceptCallResult> acceptCall({required String callId}) async {
    final cleanCallId = callId.trim();
    if (cleanCallId.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID panggilan tidak valid.',
        functionName: fnAcceptCall,
      );
    }

    final raw = await _invokeRaw(fnAcceptCall, <String, dynamic>{
      'callId': cleanCallId,
    });
    final map = _requireMap(raw, fnAcceptCall);

    return AcceptCallResult(
      callId: _requireNonEmptyString(map, 'callId', fnAcceptCall),
      chatId: _requireNonEmptyString(map, 'chatId', fnAcceptCall),
      channelName: _requireNonEmptyString(map, 'channelName', fnAcceptCall),
      status: _requireNonEmptyString(map, 'status', fnAcceptCall),
      patientId: _requireNonEmptyString(map, 'patientId', fnAcceptCall),
      doctorId: _requireNonEmptyString(map, 'doctorId', fnAcceptCall),
      acceptedAtMs: _requireInt(map, 'acceptedAtMs', fnAcceptCall, minValue: 1),
      sessionExpiresAtMs: _requireInt(
        map,
        'sessionExpiresAtMs',
        fnAcceptCall,
        minValue: 1,
      ),
    );
  }

  @override
  Future<EndCallResult> endCall({
    required String callId,
    String? reason,
  }) async {
    final cleanCallId = callId.trim();
    if (cleanCallId.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID panggilan tidak valid.',
        functionName: fnEndCall,
      );
    }

    final payload = <String, dynamic>{
      'callId': cleanCallId,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };

    final raw = await _invokeRaw(fnEndCall, payload);
    final map = _requireMap(raw, fnEndCall);

    return EndCallResult(
      callId: _requireNonEmptyString(map, 'callId', fnEndCall),
      chatId: _optionalString(map['chatId']) ?? '',
      channelName: _requireNonEmptyString(map, 'channelName', fnEndCall),
      status: _requireNonEmptyString(map, 'status', fnEndCall),
      endedBy: _optionalString(map['endedBy']),
      endReason: _optionalString(map['endReason']),
      alreadyEnded: map['alreadyEnded'] == true,
    );
  }

  @override
  Future<AgoraTokenResult> generateAgoraToken({required String callId}) async {
    final cleanCallId = callId.trim();
    if (cleanCallId.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID panggilan tidak valid.',
        functionName: fnGenerateAgoraToken,
      );
    }

    final raw = await _invokeRaw(fnGenerateAgoraToken, <String, dynamic>{
      'callId': cleanCallId,
    });
    final map = _requireMap(raw, fnGenerateAgoraToken);

    return AgoraTokenResult(
      token: _requireNonEmptyString(map, 'token', fnGenerateAgoraToken),
      appId: _requireNonEmptyString(map, 'appId', fnGenerateAgoraToken),
      channelName: _requireNonEmptyString(
        map,
        'channelName',
        fnGenerateAgoraToken,
      ),
      uid: _requireInt(map, 'uid', fnGenerateAgoraToken, minValue: 1),
      role: _requireNonEmptyString(map, 'role', fnGenerateAgoraToken),
      sessionStatus: _requireNonEmptyString(
        map,
        'sessionStatus',
        fnGenerateAgoraToken,
      ),
      expiresAt: _requireInt(
        map,
        'expiresAt',
        fnGenerateAgoraToken,
        minValue: 1,
      ),
      ttlSeconds: _requireInt(
        map,
        'ttlSeconds',
        fnGenerateAgoraToken,
        minValue: 1,
      ),
    );
  }

  static CallGatewayException mapFirebaseFunctionsException(
    FirebaseFunctionsException exception, {
    String? functionName,
  }) {
    final rawCode = exception.code.trim().toLowerCase();
    final normalized = rawCode.startsWith('functions/')
        ? rawCode.substring('functions/'.length)
        : rawCode;

    switch (normalized) {
      case 'unauthenticated':
        return CallGatewayException(
          code: CallGatewayErrorCode.unauthenticated,
          userMessage: 'Sesi login Anda telah berakhir. Silakan masuk kembali sebelum memulai panggilan.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'permission-denied':
        return CallGatewayException(
          code: CallGatewayErrorCode.permissionDenied,
          userMessage:
              'Anda tidak memiliki izin untuk mengakses sesi panggilan ini.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'not-found':
        return CallGatewayException(
          code: CallGatewayErrorCode.notFound,
          userMessage: 'Sesi panggilan tidak ditemukan atau sudah berakhir.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'failed-precondition':
        return CallGatewayException(
          code: CallGatewayErrorCode.failedPrecondition,
          userMessage: 'Panggilan tidak dapat diproses karena sesi sudah berakhir, kedaluwarsa, atau peserta sedang sibuk.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'invalid-argument':
        return CallGatewayException(
          code: CallGatewayErrorCode.invalidArgument,
          userMessage: 'Data permintaan panggilan tidak valid.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'resource-exhausted':
        return CallGatewayException(
          code: CallGatewayErrorCode.resourceExhausted,
          userMessage: 'Terlalu banyak permintaan panggilan dalam waktu singkat. Coba sebentar lagi.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'unavailable':
        return CallGatewayException(
          code: CallGatewayErrorCode.unavailable,
          userMessage: 'Layanan panggilan sedang tidak tersedia atau koneksi bermasalah. Periksa internet Anda.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'deadline-exceeded':
        return CallGatewayException(
          code: CallGatewayErrorCode.deadlineExceeded,
          userMessage: 'Permintaan panggilan melebihi batas waktu. Periksa koneksi internet Anda.',
          functionName: functionName,
          rawCode: exception.code,
        );
      case 'internal':
        return CallGatewayException(
          code: CallGatewayErrorCode.internal,
          userMessage: 'Terjadi kesalahan pada server layanan panggilan. Silakan coba beberapa saat lagi.',
          functionName: functionName,
          rawCode: exception.code,
        );
      default:
        return CallGatewayException(
          code: CallGatewayErrorCode.unknown,
          userMessage:
              'Gagal terhubung ke layanan panggilan. Silakan coba lagi.',
          functionName: functionName,
          rawCode: exception.code,
        );
    }
  }

  static Map<String, dynamic> _requireMap(Object? raw, String functionName) {
    if (raw is Map<String, dynamic>) {
      return raw;
    }
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    throw CallGatewayException(
      code: CallGatewayErrorCode.invalidResponse,
      userMessage: 'Respons server layanan panggilan tidak valid.',
      functionName: functionName,
    );
  }

  static String _requireNonEmptyString(
    Map<String, dynamic> map,
    String key,
    String functionName,
  ) {
    final val = map[key];
    if (val is String && val.trim().isNotEmpty) {
      return val.trim();
    }
    throw CallGatewayException(
      code: CallGatewayErrorCode.invalidResponse,
      userMessage: 'Data respons layanan panggilan tidak lengkap.',
      functionName: functionName,
    );
  }

  static String? _optionalString(Object? val) {
    if (val is String && val.trim().isNotEmpty) {
      return val.trim();
    }
    return null;
  }

  static int _requireInt(
    Map<String, dynamic> map,
    String key,
    String functionName, {
    int? minValue,
  }) {
    final val = map[key];
    final parsed = val is int ? val : (val is num ? val.toInt() : null);
    if (parsed == null || (minValue != null && parsed < minValue)) {
      throw CallGatewayException(
        code: CallGatewayErrorCode.invalidResponse,
        userMessage: 'Data numerik dari layanan panggilan tidak valid.',
        functionName: functionName,
      );
    }
    return parsed;
  }
}

/// Recorded invocation entry for [FakeCallFunctionsGateway] in unit tests.
@visibleForTesting
class RecordedGatewayCall {
  const RecordedGatewayCall({
    required this.region,
    required this.functionName,
    required this.payload,
  });

  final String region;
  final String functionName;
  final Map<String, dynamic> payload;
}

/// Test double implementation of [CallFunctionsGateway] requiring no Firebase initialization.
@visibleForTesting
class FakeCallFunctionsGateway implements CallFunctionsGateway {
  FakeCallFunctionsGateway({
    this.region = FirebaseCallFunctionsGateway.defaultRegion,
    this.onCreateCallSession,
    this.onAcceptCall,
    this.onEndCall,
    this.onGenerateAgoraToken,
  });

  @override
  final String region;

  final List<RecordedGatewayCall> calls = <RecordedGatewayCall>[];

  Future<CreateCallSessionResult> Function(Map<String, dynamic> payload)?
  onCreateCallSession;
  Future<AcceptCallResult> Function(Map<String, dynamic> payload)? onAcceptCall;
  Future<EndCallResult> Function(Map<String, dynamic> payload)? onEndCall;
  Future<AgoraTokenResult> Function(Map<String, dynamic> payload)?
  onGenerateAgoraToken;

  @override
  Future<CreateCallSessionResult> createCallSession({
    required String targetUserId,
    String? chatId,
    String? callerSessionId,
  }) async {
    final payload = <String, dynamic>{
      'targetUserId': targetUserId,
      'chatId': ?chatId,
      'callerSessionId': ?callerSessionId,
    };
    calls.add(
      RecordedGatewayCall(
        region: region,
        functionName: FirebaseCallFunctionsGateway.fnCreateCallSession,
        payload: payload,
      ),
    );
    final handler = onCreateCallSession;
    if (handler != null) return handler(payload);
    return CreateCallSessionResult(
      callId: 'call_mock_001',
      channelName: 'call_mock_001',
      chatId: chatId ?? 'chat_patient_doctor',
      status: 'calling',
      patientId: 'patient_uid_1',
      doctorId: targetUserId,
      callerId: 'patient_uid_1',
      receiverId: targetUserId,
      callerRole: 'patient',
      receiverRole: 'doctor',
      ringExpiresAtMs: DateTime.now().millisecondsSinceEpoch + 90000,
    );
  }

  @override
  Future<AcceptCallResult> acceptCall({required String callId}) async {
    final payload = <String, dynamic>{'callId': callId};
    calls.add(
      RecordedGatewayCall(
        region: region,
        functionName: FirebaseCallFunctionsGateway.fnAcceptCall,
        payload: payload,
      ),
    );
    final handler = onAcceptCall;
    if (handler != null) return handler(payload);
    final now = DateTime.now().millisecondsSinceEpoch;
    return AcceptCallResult(
      callId: callId,
      chatId: 'chat_patient_doctor',
      channelName: callId,
      status: 'connected',
      patientId: 'patient_uid_1',
      doctorId: 'doctor_uid_1',
      acceptedAtMs: now,
      sessionExpiresAtMs: now + 7200000,
    );
  }

  @override
  Future<EndCallResult> endCall({
    required String callId,
    String? reason,
  }) async {
    final payload = <String, dynamic>{'callId': callId, 'reason': ?reason};
    calls.add(
      RecordedGatewayCall(
        region: region,
        functionName: FirebaseCallFunctionsGateway.fnEndCall,
        payload: payload,
      ),
    );
    final handler = onEndCall;
    if (handler != null) return handler(payload);
    return EndCallResult(
      callId: callId,
      chatId: 'chat_patient_doctor',
      channelName: callId,
      status: 'ended',
      endedBy: 'patient_uid_1',
      endReason: reason ?? 'ended',
      alreadyEnded: false,
    );
  }

  @override
  Future<AgoraTokenResult> generateAgoraToken({required String callId}) async {
    final payload = <String, dynamic>{'callId': callId};
    calls.add(
      RecordedGatewayCall(
        region: region,
        functionName: FirebaseCallFunctionsGateway.fnGenerateAgoraToken,
        payload: payload,
      ),
    );
    final handler = onGenerateAgoraToken;
    if (handler != null) return handler(payload);
    return AgoraTokenResult(
      token: 'dummy_test_rtc_token',
      appId: '0123456789abcdef0123456789abcdef',
      channelName: callId,
      uid: 123456,
      role: 'patient',
      sessionStatus: 'calling',
      expiresAt: (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 90,
      ttlSeconds: 90,
    );
  }
}
