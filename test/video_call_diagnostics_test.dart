import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/config/agora_config.dart';
import 'package:heartcare/pages/video_call_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_firebase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await setupMockFirebase();
  });

  group('Stage 1A: AgoraCallDiagnosticsState Separation & Status Honesty', () {
    test('1. Firestore signaling connected alone never claims Agora media connected', () {
      final diag = AgoraCallDiagnosticsState(
        callId: 'call_12345',
        channelName: AgoraConfig.formatChannelName('call_12345'),
        role: 'patient',
        isCaller: true,
      );

      expect(diag.resolveStatusLabel(), 'Menghubungkan...');
      expect(diag.resolveHeaderTimerLabel('00:05'), 'Memanggil...');

      diag.signalingStatus = 'connected';
      diag.isSignalingConnected = true;

      expect(diag.localUserJoined, isFalse);
      expect(diag.remoteUid, isNull);
      expect(diag.isAgoraPeerJoined, isFalse);
      expect(diag.isAgoraMediaConnected, isFalse);
      expect(
        diag.resolveStatusLabel(),
        'Signaling Terhubung • Menghubungkan Agora...',
      );
      expect(diag.resolveHeaderTimerLabel('00:05'), 'Menghubungkan Agora...');
      expect(
        diag.resolveStatusLabel(),
        isNot('Terhubung • Audio & Video HD Agora'),
      );
    });

    test('2. Agora join without remote peer reports waiting state honestly', () {
      final diag = AgoraCallDiagnosticsState(
        callId: 'call_222',
        channelName: 'call_222',
        role: 'doctor',
        isCaller: false,
      );

      diag.isSignalingConnected = true;
      diag.localUserJoined = true;
      diag.localUid = 1001;

      expect(diag.isAgoraPeerJoined, isFalse);
      expect(
        diag.resolveStatusLabel(),
        'Masuk Channel Agora • Menunggu Lawan Bergabung',
      );
      expect(diag.resolveHeaderTimerLabel('00:10'), 'Menunggu Lawan...');
    });

    test('3. Remote peer join + media active transitions to full connected label', () {
      final diag = AgoraCallDiagnosticsState(
        callId: 'call_333',
        channelName: 'call_333',
        role: 'patient',
        isCaller: true,
      );

      diag.localUserJoined = true;
      diag.localUid = 1001;
      diag.remoteUid = 2002;

      expect(diag.isAgoraPeerJoined, isTrue);
      expect(diag.isAgoraMediaConnected, isFalse);
      expect(
        diag.resolveStatusLabel(),
        'Masuk Channel Agora • Menunggu Media Lawan',
      );
      expect(diag.resolveHeaderTimerLabel('00:12'), '00:12');

      diag.hasReceivedRemoteAudio = true;
      expect(diag.isAgoraMediaConnected, isTrue);
      expect(diag.resolveStatusLabel(), 'Terhubung • Audio & Video HD Agora');
    });

    test('4. Agora error before join exposes honest error state', () {
      final diag = AgoraCallDiagnosticsState(
        callId: 'call_err',
        channelName: 'call_err',
        role: 'doctor',
        isCaller: true,
      );

      diag.isSignalingConnected = true;
      diag.lastErrorCode = 'errInvalidToken';
      diag.lastErrorMessage = 'invalid token';

      expect(
        diag.resolveStatusLabel(),
        'Gagal Koneksi Agora (errInvalidToken)',
      );
      expect(diag.resolveHeaderTimerLabel('00:00'), 'Error Agora');
    });

    test('5. recordEvent caps event buffer and records timestamp & details', () {
      final diag = AgoraCallDiagnosticsState(
        callId: 'call_buf',
        channelName: 'call_buf',
        role: 'patient',
        isCaller: true,
      );

      for (int i = 0; i < 50; i++) {
        diag.recordEvent('evt_$i', {'seq': i});
      }

      expect(diag.events.length, 40);
      expect(diag.events.first, contains('evt_10 | seq=10'));
      expect(diag.events.last, contains('evt_49 | seq=49'));
    });
  });

  group('Stage 1A: VideoCallPage Widget Diagnostics (Mocked Firebase)', () {
    testWidgets(
      '6. Receiver view does not falsely claim Agora HD connected on signaling accept',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: VideoCallPage(
              callId: 'call_diag_recv_01',
              isCaller: false,
              isDoctorView: true,
              doctorName: 'dr. Kavalera Valent, S.T., Sp.JP',
              patientName: 'Pasien Uji',
            ),
          ),
        );

        await tester.pump();

        expect(
          find.text('Signaling Terhubung • Menghubungkan Agora...'),
          findsOneWidget,
        );
        expect(find.text('Menghubungkan Agora...'), findsOneWidget);
        expect(
          find.text('Terhubung • Audio & Video HD Agora'),
          findsNothing,
        );

        // Toggle debug diagnostics panel open and verify safe fields
        await tester.tap(find.textContaining('Diag:'));
        await tester.pump();

        expect(find.text('Tutup Diag Agora'), findsOneWidget);
        expect(find.textContaining('callId: call_diag_recv_01'), findsOneWidget);
        expect(find.textContaining('channel: call_diag_recv_01'), findsOneWidget);

        // Drain the 45s no-answer Future.delayed before teardown
        await tester.pump(const Duration(seconds: 46));
      },
    );

    testWidgets(
      '7. Caller view preserves toolbar, mic mute toggle, and debug panel toggle',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: VideoCallPage(
              callId: 'call_diag_caller_01',
              isCaller: true,
              isDoctorView: false,
              doctorName: 'dr. Nurlitta Dwi, Sp.JP',
              doctorSpecialty: 'Spesialis Jantung & Pembuluh Darah',
              patientName: 'Pasien Uji',
            ),
          ),
        );

        await tester.pump();

        expect(find.text('dr. Nurlitta Dwi, Sp.JP'), findsOneWidget);
        expect(find.text('Enkripsi Medis'), findsOneWidget);
        expect(find.text('Anda'), findsOneWidget);
        expect(find.text('Memanggil...'), findsOneWidget);
        expect(find.text('Menghubungkan...'), findsOneWidget);

        await tester.tap(find.text('Mic'));
        await tester.pump();
        expect(find.text('Unmute'), findsOneWidget);

        // Drain the 45s no-answer timer + 1600ms post-snack pop delay
        await tester.pump(const Duration(seconds: 46));
        await tester.pump(const Duration(seconds: 2));
      },
    );
  });
}
