import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/services/call_functions_gateway.dart';

void main() {
  group('Stage 1B-2a: CallFunctionsGateway Offline Unit Tests', () {
    test('1. Default region adalah asia-southeast2', () {
      final prodGateway = FirebaseCallFunctionsGateway();
      final fakeGateway = FakeCallFunctionsGateway();

      expect(prodGateway.region, 'asia-southeast2');
      expect(fakeGateway.region, 'asia-southeast2');
    });

    test('2-4. Keempat nama callable, payload sesuai kontrak backend, dan response valid ter-parse', () async {
      final recorded =
          <({String region, String name, Map<String, dynamic> payload})>[];
      final diagLogs = <String>[];

      final gateway = FirebaseCallFunctionsGateway(
        diagLogger: diagLogs.add,
        invoker: (region, functionName, payload) async {
          recorded.add((region: region, name: functionName, payload: payload));
          switch (functionName) {
            case 'createCallSession':
              return <String, dynamic>{
                'callId': 'call_srv_100',
                'channelName': 'call_srv_100',
                'chatId': 'chat_p1_d1',
                'status': 'calling',
                'patientId': 'PatientUid_1',
                'doctorId': 'DoctorUid_2',
                'callerId': 'PatientUid_1',
                'receiverId': 'DoctorUid_2',
                'callerRole': 'patient',
                'receiverRole': 'doctor',
                'ringExpiresAtMs': 1796500090000,
              };
            case 'acceptCall':
              return <String, dynamic>{
                'callId': 'call_srv_100',
                'chatId': 'chat_p1_d1',
                'channelName': 'call_srv_100',
                'status': 'connected',
                'patientId': 'PatientUid_1',
                'doctorId': 'DoctorUid_2',
                'acceptedAtMs': 1796500010000,
                'sessionExpiresAtMs': 1796507210000,
              };
            case 'generateAgoraToken':
              return <String, dynamic>{
                'token': '007_dummy_test_token_value',
                'appId': 'c491ba3311ed431a845b4970e17d51a3',
                'channelName': 'call_srv_100',
                'uid': 12345678,
                'role': 'patient',
                'sessionStatus': 'connected',
                'expiresAt': 1796501810,
                'ttlSeconds': 1800,
              };
            case 'endCall':
              return <String, dynamic>{
                'callId': 'call_srv_100',
                'chatId': 'chat_p1_d1',
                'channelName': 'call_srv_100',
                'status': 'ended',
                'endedBy': 'PatientUid_1',
                'endReason': 'patient_hangup',
                'alreadyEnded': false,
              };
            default:
              throw StateError('Unexpected callable $functionName');
          }
        },
      );

      final created = await gateway.createCallSession(
        targetUserId: 'DoctorUid_2',
        chatId: 'chat_p1_d1',
        callerSessionId: 'sess_1',
      );
      expect(created.callId, 'call_srv_100');
      expect(created.channelName, 'call_srv_100');
      expect(created.status, 'calling');
      expect(created.ringExpiresAtMs, 1796500090000);

      final accepted = await gateway.acceptCall(callId: 'call_srv_100');
      expect(accepted.status, 'connected');
      expect(accepted.sessionExpiresAtMs, 1796507210000);

      final tokenRes = await gateway.generateAgoraToken(callId: 'call_srv_100');
      expect(tokenRes.token, '007_dummy_test_token_value');
      expect(tokenRes.uid, 12345678);
      expect(tokenRes.ttlSeconds, 1800);
      expect(tokenRes.role, 'patient');

      final ended = await gateway.endCall(
        callId: 'call_srv_100',
        reason: 'patient_hangup',
      );
      expect(ended.status, 'ended');
      expect(ended.alreadyEnded, isFalse);

      // Verifikasi region, urutan nama callable, dan kebersihan payload
      expect(recorded.length, 4);
      expect(recorded.every((e) => e.region == 'asia-southeast2'), isTrue);
      expect(recorded.map((e) => e.name).toList(), [
        'createCallSession',
        'acceptCall',
        'generateAgoraToken',
        'endCall',
      ]);

      final createPayload = recorded[0].payload;
      expect(createPayload['targetUserId'], 'DoctorUid_2');
      expect(createPayload.containsKey('callerId'), isFalse);
      expect(createPayload.containsKey('patientId'), isFalse);
      expect(createPayload.containsKey('doctorId'), isFalse);
      expect(createPayload.containsKey('role'), isFalse);
      expect(createPayload.containsKey('uid'), isFalse);
      expect(createPayload.containsKey('channelName'), isFalse);

      expect(recorded[1].payload, {'callId': 'call_srv_100'});
      expect(recorded[2].payload, {'callId': 'call_srv_100'});
      expect(recorded[3].payload, {
        'callId': 'call_srv_100',
        'reason': 'patient_hangup',
      });

      // Token tidak boleh pernah muncul di log diagnostik atau toString()
      expect(
        tokenRes.toString(),
        isNot(contains('007_dummy_test_token_value')),
      );
      expect(
        diagLogs.join('\n'),
        isNot(contains('007_dummy_test_token_value')),
      );
    });

    test(
      '5. Response kosong/tidak valid dan input kosong ditangani aman',
      () async {
        Object? nextRawResponse;
        final gateway = FirebaseCallFunctionsGateway(
          diagLogger: (_) {},
          invoker: (region, name, payload) async => nextRawResponse,
        );

        // Input kosong ditolak di klien sebelum memanggil callable
        await expectLater(
          gateway.createCallSession(targetUserId: '  '),
          throwsA(
            isA<CallGatewayException>().having(
              (e) => e.code,
              'code',
              CallGatewayErrorCode.invalidArgument,
            ),
          ),
        );
        await expectLater(
          gateway.acceptCall(callId: ''),
          throwsA(
            isA<CallGatewayException>().having(
              (e) => e.code,
              'code',
              CallGatewayErrorCode.invalidArgument,
            ),
          ),
        );

        // Response null -> invalidResponse
        nextRawResponse = null;
        await expectLater(
          gateway.generateAgoraToken(callId: 'call_1'),
          throwsA(
            isA<CallGatewayException>().having(
              (e) => e.code,
              'code',
              CallGatewayErrorCode.invalidResponse,
            ),
          ),
        );

        // Response non-Map -> invalidResponse
        nextRawResponse = 'not_a_map';
        await expectLater(
          gateway.endCall(callId: 'call_1'),
          throwsA(
            isA<CallGatewayException>().having(
              (e) => e.code,
              'code',
              CallGatewayErrorCode.invalidResponse,
            ),
          ),
        );

        // Token response dengan uid <= 0 atau token kosong -> invalidResponse
        nextRawResponse = <String, dynamic>{
          'token': '',
          'appId': 'app',
          'channelName': 'call_1',
          'uid': 0,
          'role': 'patient',
          'sessionStatus': 'calling',
          'expiresAt': 1000,
          'ttlSeconds': 60,
        };
        await expectLater(
          gateway.generateAgoraToken(callId: 'call_1'),
          throwsA(
            isA<CallGatewayException>().having(
              (e) => e.code,
              'code',
              CallGatewayErrorCode.invalidResponse,
            ),
          ),
        );
      },
    );

    test('6-9. Error FirebaseFunctionsException (unauthenticated, permission-denied, failed-precondition, unavailable, dll) dipetakan tanpa retry & tanpa kebocoran internal', () async {
      final cases = <({String firebaseCode, CallGatewayErrorCode expected})>[
        (
          firebaseCode: 'unauthenticated',
          expected: CallGatewayErrorCode.unauthenticated,
        ),
        (
          firebaseCode: 'permission-denied',
          expected: CallGatewayErrorCode.permissionDenied,
        ),
        (
          firebaseCode: 'functions/permission-denied',
          expected: CallGatewayErrorCode.permissionDenied,
        ),
        (firebaseCode: 'not-found', expected: CallGatewayErrorCode.notFound),
        (
          firebaseCode: 'failed-precondition',
          expected: CallGatewayErrorCode.failedPrecondition,
        ),
        (
          firebaseCode: 'resource-exhausted',
          expected: CallGatewayErrorCode.resourceExhausted,
        ),
        (
          firebaseCode: 'unavailable',
          expected: CallGatewayErrorCode.unavailable,
        ),
        (
          firebaseCode: 'deadline-exceeded',
          expected: CallGatewayErrorCode.deadlineExceeded,
        ),
        (firebaseCode: 'internal', expected: CallGatewayErrorCode.internal),
      ];

      for (final tc in cases) {
        var invokeCount = 0;
        final gateway = FirebaseCallFunctionsGateway(
          diagLogger: (_) {},
          invoker: (region, name, payload) async {
            invokeCount += 1;
            throw FirebaseFunctionsException(
              code: tc.firebaseCode,
              message: 'INTERNAL_STACK_SECRET_DETAIL_DO_NOT_EXPOSE',
            );
          },
        );

        await expectLater(
          gateway.createCallSession(targetUserId: 'DoctorUid_2'),
          throwsA(
            isA<CallGatewayException>()
                .having((e) => e.code, 'code', tc.expected)
                .having(
                  (e) => e.userMessage,
                  'userMessage',
                  isNot(contains('INTERNAL_STACK_SECRET_DETAIL_DO_NOT_EXPOSE')),
                ),
          ),
        );

        // Pastikan tidak ada retry otomatis pada error mutasi
        expect(invokeCount, 1);
      }
    });

    test('10. FakeCallFunctionsGateway dapat digunakan tanpa Firebase.initializeApp', () async {
      final CallFunctionsGateway fake = FakeCallFunctionsGateway();

      final created = await fake.createCallSession(targetUserId: 'DoctorUid_X');
      final token = await fake.generateAgoraToken(callId: created.callId);
      final accepted = await fake.acceptCall(callId: created.callId);
      final ended = await fake.endCall(callId: created.callId);

      expect(created.callId, isNotEmpty);
      expect(token.uid, greaterThan(0));
      expect(accepted.status, 'connected');
      expect(ended.status, 'ended');
      expect((fake as FakeCallFunctionsGateway).calls.length, 4);
    });
  });
}
