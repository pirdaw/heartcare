import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../config/agora_config.dart';
import '../services/theme_service.dart';
import '../services/doctor_service.dart';
import '../services/profile_service.dart';
import '../services/user_profile_service.dart';
import '../services/chat_service.dart';
import '../services/video_call_audio.dart';
import '../services/call_functions_gateway.dart';
import '../services/call_service.dart';

/// State diagnostik koneksi dan media Agora untuk Stage 1A.
/// Tidak menyimpan token, App Certificate, password, maupun PII pasien.
class AgoraCallDiagnosticsState {
  AgoraCallDiagnosticsState({
    required this.callId,
    required this.channelName,
    required this.role,
    required this.isCaller,
  });

  final String callId;
  final String channelName;
  final String role;
  final bool isCaller;

  String cameraPermission = 'unknown';
  String microphonePermission = 'unknown';
  String notificationPermission = 'unknown';

  String signalingStatus = 'initializing';
  bool isSignalingConnected = false;

  bool localUserJoined = false;
  int? localUid;
  int? remoteUid;

  String connectionState = 'idle';
  String? connectionReason;

  String localAudioState = 'unknown';
  String localVideoState = 'unknown';
  String remoteAudioState = 'unknown';
  String remoteVideoState = 'unknown';

  bool hasReceivedRemoteAudio = false;
  bool hasReceivedRemoteVideo = false;
  bool firstRemoteVideoFrameRendered = false;
  String? firstRemoteVideoResolution;

  bool isFetchingToken = false;
  bool hasValidToken = false;
  int? serverAgoraUid;
  int? tokenExpiresAtSec;
  bool isEnded = false;

  String? lastErrorCode;
  String? lastErrorMessage;

  final List<String> events = <String>[];

  bool get isAgoraPeerJoined => localUserJoined && remoteUid != null;
  bool get isAgoraMediaConnected =>
      isAgoraPeerJoined &&
      (hasReceivedRemoteAudio ||
          hasReceivedRemoteVideo ||
          firstRemoteVideoFrameRendered);

  String resolveStatusLabel() {
    if (isEnded) {
      return 'Panggilan Berakhir';
    }
    if (lastErrorCode != null && !localUserJoined) {
      return 'Gagal Koneksi Agora ($lastErrorCode)';
    }
    if (lastErrorCode == 'token_renewal_failed' ||
        lastErrorCode == 'token_expired') {
      return 'Gagal Perbarui Token Agora';
    }
    if (isAgoraMediaConnected) {
      return 'Terhubung • Audio & Video HD Agora';
    }
    if (isAgoraPeerJoined) {
      return 'Masuk Channel Agora • Menunggu Media Lawan';
    }
    if (localUserJoined) {
      return 'Masuk Channel Agora • Menunggu Lawan Bergabung';
    }
    if (isSignalingConnected) {
      return 'Signaling Terhubung • Menghubungkan Agora...';
    }
    if (isFetchingToken) {
      return 'Menyiapkan Panggilan...';
    }
    return 'Menghubungkan...';
  }

  String resolveHeaderTimerLabel(String formattedDuration) {
    if (isEnded) {
      return 'Berakhir';
    }
    if (isAgoraPeerJoined) {
      return formattedDuration;
    }
    if (lastErrorCode != null && !localUserJoined) {
      return 'Error Agora';
    }
    if (localUserJoined) {
      return 'Menunggu Lawan...';
    }
    if (isSignalingConnected) {
      return 'Menghubungkan Agora...';
    }
    if (isFetchingToken) {
      return 'Menyiapkan...';
    }
    return 'Memanggil...';
  }

  void recordEvent(
    String event, [
    Map<String, Object?> details = const <String, Object?>{},
  ]) {
    final now = DateTime.now();
    final iso = now.toIso8601String();
    final shortTime =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}.'
        '${now.millisecond.toString().padLeft(3, '0')}';

    final detailParts = <String>[];
    details.forEach((key, value) {
      if (value != null) {
        detailParts.add('$key=$value');
      }
    });
    final detailStr = detailParts.isEmpty ? '' : ' | ${detailParts.join(' ')}';

    final entry = '[$shortTime] $event$detailStr';
    events.add(entry);
    if (events.length > 40) {
      events.removeAt(0);
    }

    debugPrint(
      '[AgoraDiag] ts=$iso callId=$callId channel=$channelName '
      'role=$role isCaller=$isCaller event=$event$detailStr',
    );
  }
}

typedef VideoCallEngineFactory = RtcEngine Function();
typedef VideoCallPermissionChecker = Future<Map<String, String>> Function();
typedef VideoCallViewBuilder = Widget Function(
  bool isLocal,
  int uid,
  String channelId,
);

/// Halaman Panggilan Video Telekonsultasi Real-time menggunakan Agora RTC Engine
/// Menghubungkan audio (suara jernih dengan noise cancellation) dan video HD antara dokter dan pasien
class VideoCallPage extends StatefulWidget {
  final String? callId;
  final bool isCaller;
  final bool isDoctorView;
  final String? doctorId;
  final String doctorName;
  final String doctorPhoto;
  final String doctorSpecialty;
  final String patientName;
  final String? patientPhoto;
  final String? patientId;
  final String? chatId;

  // Dependency injection opsional untuk pengujian offline & integrasi CallService
  final CallFunctionsGateway? gateway;
  final CallService? callService;
  final FirebaseFirestore? firestore;
  final FirebaseAuth? auth;

  @visibleForTesting
  final VideoCallEngineFactory? engineFactory;
  @visibleForTesting
  final VideoCallPermissionChecker? permissionChecker;
  @visibleForTesting
  final VideoCallViewBuilder? videoViewBuilder;
  @visibleForTesting
  final bool disableAudioEffects;
  @visibleForTesting
  final Duration? noAnswerTimeout;

  const VideoCallPage({
    super.key,
    this.callId,
    this.isCaller = true,
    this.isDoctorView = false,
    this.doctorId,
    this.doctorName = 'dr. Nurlitta Dwi, Sp.JP',
    this.doctorPhoto = 'assets/images/dokter_nurlitta.jpg',
    this.doctorSpecialty = 'Spesialis Jantung & Pembuluh Darah',
    this.patientName = 'Pasien HeartCare',
    this.patientPhoto,
    this.patientId,
    this.chatId,
    this.gateway,
    this.callService,
    this.firestore,
    this.auth,
    this.engineFactory,
    this.permissionChecker,
    this.videoViewBuilder,
    this.disableAudioEffects = false,
    this.noAnswerTimeout,
  });

  @override
  State<VideoCallPage> createState() => _VideoCallPageState();
}

class _VideoCallPageState extends State<VideoCallPage>
    with SingleTickerProviderStateMixin {
  static final RegExp _callIdPattern = RegExp(r'^[a-zA-Z0-9_-]{3,64}$');

  // Identifikasi panggilan & saluran Agora
  late String _callId;
  late String _channelName;
  late bool _isCaller;
  bool _hasValidCallId = false;

  CallFunctionsGateway? _safeGateway() {
    if (widget.gateway != null) return widget.gateway;
    try {
      return _gatewayInstance ??= FirebaseCallFunctionsGateway();
    } catch (_) {
      return null;
    }
  }

  CallFunctionsGateway? _gatewayInstance;

  CallService? _safeCallService() {
    if (widget.callService != null) return widget.callService;
    try {
      return CallService.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? _safeFirestore() {
    if (widget.firestore != null) return widget.firestore;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseAuth? _safeAuth() {
    if (widget.auth != null) return widget.auth;
    try {
      return FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  // Engine Agora & state token
  RtcEngine? _engine;
  RtcEngineEventHandler? _engineEventHandler;
  bool _isAgoraInitialized = false;
  int? _remoteUid;
  bool _localUserJoined = false;
  bool _remoteCameraOff = false;
  String? _activeAppId;
  bool _joinChannelRequested = false;
  bool _isRenewingToken = false;
  bool _hasOwnedSessionActivity = false;

  // Timer durasi & timeout panggilan
  Timer? _durationTimer;
  Timer? _noAnswerTimer;
  Timer? _autoPopTimer;
  int _secondsElapsed = 0;

  // Status koneksi, akhir sesi & perangkat
  bool _isMuted = false;
  bool _isCameraOff = false;
  bool _isFrontCamera = true;
  bool _isSpeakerOn = true;
  bool _isSignalingConnected = false;
  bool _isRejected = false;
  bool _hasEndedBackendCall = false;
  bool _didServerOrRemoteEnd = false;
  bool _isShowingEndSummary = false;
  bool _isDisposed = false;
  Future<void>? _inFlightPageEndCall;
  String? _initialAuthUid;
  bool _showDiagnosticsPanel = false;

  late AgoraCallDiagnosticsState _diag;

  // Profil dinamis dokter & pasien
  late String _patientName;
  String? _patientPhoto;
  late String _doctorName;
  String? _doctorPhoto;

  // Posisi floating window Picture-in-Picture (PiP)
  Offset _pipPosition = const Offset(16, 90);

  // Animasi gelombang audio
  late AnimationController _waveController;

  // Catatan keluhan pasien
  final List<String> _selectedSymptoms = [];
  final TextEditingController _symptomNotesController = TextEditingController();

  StreamSubscription<DocumentSnapshot>? _callDocSub;
  StreamSubscription<DocumentSnapshot>? _chatDocSub;
  StreamSubscription<User?>? _authSub;

  static const List<String> _commonSymptoms = [
    'Nyeri Dada',
    'Sesak Napas',
    'Jantung Berdebar',
    'Pusing / Kliyengan',
    'Cepat Lelah',
    'Kaki Bengkak',
    'Keringat Dingin',
    'Tekanan Darah Naik',
  ];

  void _playOutgoingRingtoneSafe() {
    if (widget.disableAudioEffects) return;
    try {
      VideoCallAudioService.instance.playWhatsAppOutgoingRingtone();
    } catch (_) {}
  }

  void _stopOutgoingRingtoneSafe() {
    if (widget.disableAudioEffects) return;
    try {
      VideoCallAudioService.instance.stopWhatsAppOutgoingRingtone();
    } catch (_) {}
  }

  void _playConnectedChimeSafe() {
    if (widget.disableAudioEffects) return;
    try {
      VideoCallAudioService.instance.playConnectedChime();
    } catch (_) {}
  }

  void _playCallEndedToneSafe() {
    if (widget.disableAudioEffects) return;
    try {
      VideoCallAudioService.instance.playCallEndedTone();
    } catch (_) {}
  }

  void _stopAllAudioSafe() {
    if (widget.disableAudioEffects) return;
    try {
      VideoCallAudioService.instance.stopAll();
    } catch (_) {}
  }

  bool _isAnotherCallActiveInService() {
    try {
      final activeCallId = _safeCallService()?.currentCallId;
      return activeCallId != null &&
          activeCallId.isNotEmpty &&
          activeCallId != _callId;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();

    final rawCallId = (widget.callId ?? '').trim();
    _hasValidCallId = _callIdPattern.hasMatch(rawCallId);
    _callId = rawCallId;
    _channelName = _hasValidCallId
        ? AgoraConfig.formatChannelName(_callId)
        : '';
    _isCaller = widget.isCaller;
    _diag = AgoraCallDiagnosticsState(
      callId: _callId,
      channelName: _channelName,
      role: widget.isDoctorView ? 'doctor' : 'patient',
      isCaller: _isCaller,
    );
    _diag.recordEvent('lifecycle_page_init', {
      'hasWidgetCallId': widget.callId != null,
      'hasValidCallId': _hasValidCallId,
      'hasChatId': (widget.chatId ?? '').isNotEmpty,
    });

    _patientName = widget.patientName;
    _patientPhoto = widget.patientPhoto;
    _doctorName = widget.doctorName;
    _doctorPhoto = widget.doctorPhoto;

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _listenAuthStateChanges();

    // Muat foto profil dokter & pasien
    _initProfiles();

    // Jalankan pensinyalan status read-only Firestore & dering
    _initCallSignaling();

    // Inisialisasi Agora RTC Engine dengan token server-generated
    _initAgora();
  }

  void _listenAuthStateChanges() {
    final auth = _safeAuth();
    if (auth == null) return;
    try {
      _initialAuthUid = auth.currentUser?.uid;
      _authSub = auth.authStateChanges().listen((user) {
        if (!mounted || _isDisposed) return;
        if (_initialAuthUid != null && user?.uid != _initialAuthUid) {
          _diag.recordEvent('lifecycle_auth_state_changed', {
            'hadUid': true,
            'hasUid': user != null,
          });
          _handleAuthSessionInvalidated();
        }
      });
    } catch (_) {}
  }

  Future<void> _handleAuthSessionInvalidated() async {
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _stopAllAudioSafe();
    if (_hasOwnedSessionActivity &&
        !_hasEndedBackendCall &&
        !_didServerOrRemoteEnd &&
        !_isRejected &&
        !_isAnotherCallActiveInService()) {
      await _endCallSafely(reason: 'ended');
    }
    await _disposeAgora();
    if (mounted && !_isDisposed && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  /// Sinkronisasi profil foto dokter & pasien dari cache & Firestore
  Future<void> _initProfiles() async {
    if (!widget.isDoctorView) {
      try {
        final profile = UserProfileService.instance.currentProfile;
        if (profile.nama.isNotEmpty) _patientName = profile.nama;
        if (profile.fotoProfil.isNotEmpty) {
          _patientPhoto = profile.fotoProfil;
        } else if (ProfileService.instance.currentImagePath != null) {
          _patientPhoto = ProfileService.instance.currentImagePath;
        }
      } catch (_) {}
    } else {
      final firestore = _safeFirestore();
      final currentUid = _safeAuth()?.currentUser?.uid.trim() ?? '';
      final cleanPatientId = (widget.patientId ?? '').trim();
      final cleanChatId = (widget.chatId ?? '').trim();

      if (firestore != null && currentUid.isNotEmpty) {
        if (cleanPatientId.isNotEmpty && cleanPatientId == currentUid) {
          try {
            final pDoc = await firestore
                .collection('users')
                .doc(cleanPatientId)
                .get();
            if (pDoc.exists && pDoc.data() != null) {
              final data = pDoc.data()!;
              final photo =
                  (data['fotoProfil'] as String? ??
                          data['foto'] as String? ??
                          '')
                      .trim();
              final name =
                  (data['nama'] as String? ?? data['name'] as String? ?? '')
                      .trim();
              if (photo.isNotEmpty && mounted) {
                setState(() => _patientPhoto = photo);
              }
              if (name.isNotEmpty && mounted) {
                setState(() => _patientName = name);
              }
            }
          } catch (_) {}
        } else if (cleanChatId.isNotEmpty) {
          try {
            final chatDoc = await firestore
                .collection('chats')
                .doc(cleanChatId)
                .get();
            if (chatDoc.exists && chatDoc.data() != null) {
              final data = chatDoc.data()!;
              final photo = (data['patientPhoto'] as String? ?? '').trim();
              final name = (data['patientName'] as String? ?? '').trim();
              if (photo.isNotEmpty && mounted) {
                setState(() => _patientPhoto = photo);
              }
              if (name.isNotEmpty && mounted) {
                setState(() => _patientName = name);
              }
            }
          } catch (_) {}
        }
      }
    }

    try {
      final cachedDoctors = await DoctorService.instance.getCachedDoctors();
      final targetId = (widget.doctorId ?? '').trim().toLowerCase();
      final targetName = widget.doctorName
          .replaceAll(
            RegExp(r'(dr\.|dr|sp\.jp|spjp)', caseSensitive: false),
            '',
          )
          .trim()
          .toLowerCase();

      for (final doc in cachedDoctors) {
        final dId = (doc['id'] as String? ?? doc['uid'] as String? ?? '')
            .toLowerCase();
        final dName = (doc['nama'] as String? ?? doc['name'] as String? ?? '')
            .replaceAll(
              RegExp(r'(dr\.|dr|sp\.jp|spjp)', caseSensitive: false),
              '',
            )
            .trim()
            .toLowerCase();

        if ((targetId.isNotEmpty &&
                (dId == targetId || dId.contains(targetId))) ||
            (targetName.isNotEmpty &&
                (dName == targetName || dName.contains(targetName)))) {
          final photo = doc['foto'] as String? ?? doc['photo'] as String?;
          if (photo != null && photo.isNotEmpty && mounted) {
            setState(() => _doctorPhoto = photo);
          }
          break;
        }
      }
    } catch (_) {}

    if (mounted) setState(() {});
  }

  String _sanitizeErrorText(Object error) {
    final text = error.toString();
    return text
        .replaceAll(RegExp(r'00[67][A-Za-z0-9+/=_-]{16,}'), '[REDACTED_TOKEN]')
        .trim();
  }

  String _friendlyGatewayError(CallGatewayException error) {
    switch (error.code) {
      case CallGatewayErrorCode.unauthenticated:
        return 'Sesi login Anda berakhir. Silakan masuk kembali.';
      case CallGatewayErrorCode.permissionDenied:
        return 'Anda tidak memiliki izin untuk mengakses sesi panggilan ini.';
      case CallGatewayErrorCode.notFound:
        return 'Sesi panggilan tidak ditemukan di server.';
      case CallGatewayErrorCode.failedPrecondition:
        return 'Sesi panggilan sudah tidak aktif.';
      case CallGatewayErrorCode.unavailable:
      case CallGatewayErrorCode.deadlineExceeded:
        return 'Server panggilan sedang sibuk. Silakan coba lagi.';
      default:
        return 'Gagal menyiapkan token panggilan aman (${error.code.name}).';
    }
  }

  bool _shouldAbortOnTerminalTokenError(CallGatewayException error) {
    return error.code == CallGatewayErrorCode.failedPrecondition ||
        error.code == CallGatewayErrorCode.notFound;
  }

  bool _shouldCompensateSessionOnTokenFailure(Object error) {
    final raw = error.toString();
    if (raw.contains('no-app') || raw.contains('No Firebase App')) {
      return false;
    }
    if (error is CallGatewayException) {
      return error.code != CallGatewayErrorCode.unauthenticated &&
          error.code != CallGatewayErrorCode.permissionDenied &&
          error.code != CallGatewayErrorCode.failedPrecondition &&
          error.code != CallGatewayErrorCode.notFound;
    }
    return true;
  }

  bool _isValidTokenResult(AgoraTokenResult result) {
    return result.token.trim().isNotEmpty &&
        result.appId.trim().isNotEmpty &&
        result.channelName.trim().isNotEmpty &&
        result.uid > 0;
  }

  /// Inisialisasi Agora RTC Engine untuk Audio & Video real-time
  Future<void> _initAgora() async {
    if (!_hasValidCallId) {
      _diag.lastErrorCode = 'invalid_call_id';
      _diag.lastErrorMessage = 'ID panggilan tidak valid.';
      _diag.recordEvent('agora_init_aborted_invalid_call_id');
      if (mounted) {
        setState(() {});
      }
      return;
    }

    try {
      // 1. Meminta izin kamera, mikrofon, dan notifikasi secara berurutan
      if (widget.permissionChecker != null) {
        try {
          final perms = await widget.permissionChecker!();
          _diag.microphonePermission = perms['microphone'] ?? 'granted';
          _diag.cameraPermission = perms['camera'] ?? 'granted';
          _diag.notificationPermission = perms['notification'] ?? 'granted';
          _diag.recordEvent('permissions_checked', {
            'mic': _diag.microphonePermission,
            'cam': _diag.cameraPermission,
            'notif': _diag.notificationPermission,
          });
        } catch (e) {
          _diag.recordEvent('permissions_check_error', {
            'error': _sanitizeErrorText(e),
          });
        }
      } else if (!kIsWeb) {
        try {
          PermissionStatus micStatus = await Permission.microphone.status;
          if (!micStatus.isGranted) {
            micStatus = await Permission.microphone.request();
          }
          PermissionStatus camStatus = await Permission.camera.status;
          if (!camStatus.isGranted) {
            camStatus = await Permission.camera.request();
          }
          PermissionStatus notifStatus = await Permission.notification.status;
          if (!notifStatus.isGranted) {
            notifStatus = await Permission.notification.request();
          }
          _diag.microphonePermission = micStatus.name;
          _diag.cameraPermission = camStatus.name;
          _diag.notificationPermission = notifStatus.name;
          _diag.recordEvent('permissions_checked', {
            'mic': micStatus.name,
            'cam': camStatus.name,
            'notif': notifStatus.name,
          });
        } catch (e) {
          _diag.recordEvent('permissions_check_error', {
            'error': _sanitizeErrorText(e),
          });
          debugPrint('[Agora] Izin sistem notice: $e');
        }
      } else {
        _diag.microphonePermission = 'web';
        _diag.cameraPermission = 'web';
        _diag.notificationPermission = 'web';
      }

      if (!mounted ||
          _isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected) {
        return;
      }

      // 2. Ambil token RTC aman dari backend via CallFunctionsGateway
      final gateway = _safeGateway();
      if (gateway == null) {
        _diag.lastErrorCode = 'token_gateway_unavailable';
        _diag.lastErrorMessage = 'Layanan token panggilan tidak tersedia.';
        _diag.recordEvent('token_fetch_failed', {
          'code': 'token_gateway_unavailable',
        });
        if (mounted) {
          setState(() {});
        }
        return;
      }

      _diag.isFetchingToken = true;
      _diag.hasValidToken = false;
      _diag.recordEvent('token_fetch_start', {'callId': _callId});
      if (mounted) {
        setState(() {});
      }

      final AgoraTokenResult tokenResult;
      try {
        tokenResult = await gateway.generateAgoraToken(callId: _callId);
      } on CallGatewayException catch (e) {
        _diag.isFetchingToken = false;
        _diag.hasValidToken = false;
        _diag.lastErrorCode = 'token_${e.code.name}';
        _diag.lastErrorMessage = _friendlyGatewayError(e);
        _diag.recordEvent('token_fetch_failed', {'code': e.code.name});
        if (e.code == CallGatewayErrorCode.unauthenticated ||
            e.code == CallGatewayErrorCode.permissionDenied) {
          _hasOwnedSessionActivity = false;
        }
        await _handleInitFailure(
          error: e,
          isTerminalServerState: _shouldAbortOnTerminalTokenError(e),
          shouldCompensateSession: _shouldCompensateSessionOnTokenFailure(e),
        );
        return;
      } catch (e) {
        _diag.isFetchingToken = false;
        _diag.hasValidToken = false;
        _diag.lastErrorCode = 'token_fetch_error';
        _diag.lastErrorMessage = 'Gagal mengambil token panggilan Agora.';
        _diag.recordEvent('token_fetch_failed', {
          'error': _sanitizeErrorText(e),
        });
        await _handleInitFailure(
          error: e,
          isTerminalServerState: false,
          shouldCompensateSession: _shouldCompensateSessionOnTokenFailure(e),
        );
        return;
      }

      _diag.isFetchingToken = false;
      if (!mounted ||
          _isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected) {
        return;
      }

      if (!_isValidTokenResult(tokenResult)) {
        _diag.hasValidToken = false;
        _diag.lastErrorCode = 'invalid_token_payload';
        _diag.lastErrorMessage =
            'Respons token panggilan dari server tidak lengkap.';
        _diag.recordEvent('token_payload_invalid', {
          'hasAppId': tokenResult.appId.trim().isNotEmpty,
          'hasChannel': tokenResult.channelName.trim().isNotEmpty,
          'uid': tokenResult.uid,
        });
        await _handleInitFailure(
          error: 'invalid_token_payload',
          isTerminalServerState: false,
          shouldCompensateSession: true,
        );
        return;
      }

      _channelName = tokenResult.channelName.trim();
      _activeAppId = tokenResult.appId.trim();
      _diag.hasValidToken = true;
      _diag.serverAgoraUid = tokenResult.uid;
      _diag.tokenExpiresAtSec = tokenResult.expiresAt;
      _hasOwnedSessionActivity = true;
      _diag.recordEvent('token_fetch_success', {
        'channelName': _channelName,
        'uid': tokenResult.uid,
        'expiresAt': tokenResult.expiresAt,
        'ttlSeconds': tokenResult.ttlSeconds,
        'sessionStatus': tokenResult.sessionStatus,
      });

      // 3. Buat RTC Engine menggunakan App ID terotorisasi dari server
      _diag.recordEvent('lifecycle_initialize_start');
      final engine = widget.engineFactory != null
          ? widget.engineFactory!()
          : createAgoraRtcEngine();
      _engine = engine;
      await engine.initialize(
        RtcEngineContext(
          appId: _activeAppId!,
          channelProfile: ChannelProfileType.channelProfileCommunication,
        ),
      );
      _diag.recordEvent('lifecycle_initialize_done');

      if (!mounted ||
          _isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected) {
        await _disposeAgora();
        return;
      }

      // 4. Pasang Event Handler (SDK 6.6.4) termasuk token renewal callbacks
      _engineEventHandler = RtcEngineEventHandler(
        onJoinChannelSuccess: (RtcConnection connection, int elapsed) {
          debugPrint('[Agora] Berhasil masuk channel: ${connection.channelId}');
          if (!kIsWeb) {
            try {
              _engine?.setDefaultAudioRouteToSpeakerphone(true);
              _engine?.setEnableSpeakerphone(true);
            } catch (_) {}
          }
          _localUserJoined = true;
          _diag.localUserJoined = true;
          _diag.localUid = connection.localUid;
          _hasOwnedSessionActivity = true;
          _diag.recordEvent('onJoinChannelSuccess', {
            'channelId': connection.channelId,
            'localUid': connection.localUid,
            'elapsedMs': elapsed,
          });
          if (mounted) {
            setState(() {
              _localUserJoined = true;
            });
          }
        },
        onConnectionStateChanged:
            (
              RtcConnection connection,
              ConnectionStateType state,
              ConnectionChangedReasonType reason,
            ) {
              _diag.connectionState = state.name;
              _diag.connectionReason = reason.name;
              _diag.recordEvent('onConnectionStateChanged', {
                'state': state.name,
                'reason': reason.name,
                'localUid': connection.localUid,
              });
              if (state == ConnectionStateType.connectionStateFailed) {
                _diag.lastErrorCode = 'connection_failed';
                _diag.lastErrorMessage =
                    'Koneksi media Agora terputus (${reason.name}).';
              }
              if (mounted) {
                setState(() {});
              }
            },
        onTokenPrivilegeWillExpire: (RtcConnection connection, String token) {
          _diag.recordEvent('agora_token_will_expire', {
            'localUid': connection.localUid,
          });
          _renewAgoraToken(trigger: 'privilege_will_expire');
        },
        onRequestToken: (RtcConnection connection) {
          _diag.hasValidToken = false;
          _diag.recordEvent('agora_request_token', {
            'localUid': connection.localUid,
          });
          _renewAgoraToken(trigger: 'request_token');
        },
        onRenewTokenResult:
            (RtcConnection connection, String token, RenewTokenErrorCode code) {
              _diag.recordEvent('agora_renew_token_result', {
                'code': code.name,
              });
              if (code == RenewTokenErrorCode.renewTokenSuccess) {
                _diag.hasValidToken = true;
                if (_diag.lastErrorCode == 'token_renewal_failed' ||
                    _diag.lastErrorCode == 'token_expired') {
                  _diag.lastErrorCode = null;
                  _diag.lastErrorMessage = null;
                }
              } else {
                _diag.hasValidToken = false;
                _diag.lastErrorCode = 'token_renewal_failed';
                _diag.lastErrorMessage =
                    'Gagal memperbarui token panggilan (${code.name}).';
              }
              if (mounted) {
                setState(() {});
              }
            },
        onUserJoined: (RtcConnection connection, int remoteUid, int elapsed) {
          debugPrint('[Agora] Lawan bicara terhubung dengan UID: $remoteUid');
          _remoteUid = remoteUid;
          _remoteCameraOff = false;
          _diag.remoteUid = remoteUid;
          _diag.recordEvent('onUserJoined', {
            'localUid': connection.localUid,
            'remoteUid': remoteUid,
            'elapsedMs': elapsed,
          });
          if (mounted) {
            setState(() {
              _remoteUid = remoteUid;
              _remoteCameraOff = false;
            });
            // Pastikan suara lawan bicara aktif & loudspeaker menyala maksimal
            try {
              _engine?.muteRemoteAudioStream(uid: remoteUid, mute: false);
              _engine?.adjustPlaybackSignalVolume(200);
              _engine?.adjustUserPlaybackSignalVolume(
                uid: remoteUid,
                volume: 200,
              );
              if (!kIsWeb) {
                _engine?.setDefaultAudioRouteToSpeakerphone(true);
                _engine?.setEnableSpeakerphone(true);
              }
            } catch (e) {
              debugPrint('[Agora] Remote audio adjust error: $e');
            }
            _noAnswerTimer?.cancel();
            _onAgoraPeerJoined();
          }
        },
        onUserOffline:
            (
              RtcConnection connection,
              int remoteUid,
              UserOfflineReasonType reason,
            ) {
              debugPrint(
                '[Agora] Lawan bicara keluar: $remoteUid, alasan: $reason',
              );
              _diag.remoteUid = null;
              _diag.hasReceivedRemoteAudio = false;
              _diag.hasReceivedRemoteVideo = false;
              _diag.firstRemoteVideoFrameRendered = false;
              _diag.recordEvent('onUserOffline', {
                'remoteUid': remoteUid,
                'reason': reason.name,
              });
              if (mounted) {
                setState(() {
                  _remoteUid = null;
                });
                _handleCallEnded();
              }
            },
        onLocalAudioStateChanged:
            (
              RtcConnection connection,
              LocalAudioStreamState state,
              LocalAudioStreamReason reason,
            ) {
              _diag.localAudioState = '${state.name} (${reason.name})';
              _diag.recordEvent('onLocalAudioStateChanged', {
                'state': state.name,
                'reason': reason.name,
              });
              if (mounted) {
                setState(() {});
              }
            },
        onLocalVideoStateChanged:
            (
              VideoSourceType source,
              LocalVideoStreamState state,
              LocalVideoStreamReason reason,
            ) {
              _diag.localVideoState = '${state.name} (${reason.name})';
              _diag.recordEvent('onLocalVideoStateChanged', {
                'source': source.name,
                'state': state.name,
                'reason': reason.name,
              });
              if (mounted) {
                setState(() {});
              }
            },
        onRemoteAudioStateChanged:
            (
              RtcConnection connection,
              int remoteUid,
              RemoteAudioState state,
              RemoteAudioStateReason reason,
              int elapsed,
            ) {
              _diag.remoteAudioState = '${state.name} (${reason.name})';
              if (state == RemoteAudioState.remoteAudioStateDecoding ||
                  state == RemoteAudioState.remoteAudioStateStarting) {
                _diag.hasReceivedRemoteAudio = true;
              } else if (state == RemoteAudioState.remoteAudioStateStopped ||
                  state == RemoteAudioState.remoteAudioStateFailed) {
                _diag.hasReceivedRemoteAudio = false;
              }
              _diag.recordEvent('onRemoteAudioStateChanged', {
                'remoteUid': remoteUid,
                'state': state.name,
                'reason': reason.name,
                'elapsedMs': elapsed,
              });
              if (mounted) {
                setState(() {});
              }
            },
        onRemoteVideoStateChanged:
            (
              RtcConnection connection,
              int remoteUid,
              RemoteVideoState state,
              RemoteVideoStateReason reason,
              int elapsed,
            ) {
              _diag.remoteVideoState = '${state.name} (${reason.name})';
              if (state == RemoteVideoState.remoteVideoStateDecoding) {
                _diag.hasReceivedRemoteVideo = true;
              } else if (state == RemoteVideoState.remoteVideoStateStopped ||
                  state == RemoteVideoState.remoteVideoStateFailed) {
                _diag.hasReceivedRemoteVideo = false;
              }
              _diag.recordEvent('onRemoteVideoStateChanged', {
                'remoteUid': remoteUid,
                'state': state.name,
                'reason': reason.name,
                'elapsedMs': elapsed,
              });
              if (mounted) {
                setState(() {});
              }
            },
        onFirstRemoteVideoFrame:
            (
              RtcConnection connection,
              int remoteUid,
              int width,
              int height,
              int elapsed,
            ) {
              _diag.firstRemoteVideoFrameRendered = true;
              _diag.hasReceivedRemoteVideo = true;
              _diag.firstRemoteVideoResolution = '${width}x$height';
              _diag.recordEvent('onFirstRemoteVideoFrame', {
                'remoteUid': remoteUid,
                'size': '${width}x$height',
                'elapsedMs': elapsed,
              });
              if (mounted) {
                setState(() {});
              }
            },
        onUserMuteVideo: (RtcConnection connection, int remoteUid, bool muted) {
          debugPrint(
            '[Agora] Lawan bicara mengubah status kamera: muted=$muted',
          );
          _diag.recordEvent('onUserMuteVideo', {
            'remoteUid': remoteUid,
            'muted': muted,
          });
          if (mounted && _remoteUid == remoteUid) {
            setState(() {
              _remoteCameraOff = muted;
            });
          }
        },
        onUserMuteAudio: (RtcConnection connection, int remoteUid, bool muted) {
          debugPrint('[Agora] Lawan bicara mengubah status mic: muted=$muted');
          _diag.recordEvent('onUserMuteAudio', {
            'remoteUid': remoteUid,
            'muted': muted,
          });
        },
        onError: (ErrorCodeType err, String msg) {
          debugPrint('[Agora] Error $err');
          _diag.lastErrorCode = err.name;
          _diag.lastErrorMessage = _sanitizeErrorText(msg);
          _diag.recordEvent('onError', {
            'code': err.name,
            'msg': _sanitizeErrorText(msg),
          });
          if (err == ErrorCodeType.errTokenExpired ||
              err == ErrorCodeType.errInvalidToken) {
            _diag.hasValidToken = false;
            _renewAgoraToken(trigger: 'agora_error_${err.name}');
          }
          if (mounted) {
            setState(() {});
          }
        },
      );
      engine.registerEventHandler(_engineEventHandler!);
      _diag.recordEvent('lifecycle_event_handler_registered');

      // 5. Aktifkan Audio & Video HD secara penuh
      await engine.enableAudio();
      await engine.enableVideo();
      await engine.enableLocalAudio(true);
      await engine.muteLocalAudioStream(false);
      await engine.muteAllRemoteAudioStreams(false);
      await engine.adjustRecordingSignalVolume(200);
      await engine.adjustPlaybackSignalVolume(200);

      // Pada HP Android: Arahkan output suara ke Speakerphone (Loudspeaker)
      if (!kIsWeb) {
        try {
          await engine.setDefaultAudioRouteToSpeakerphone(true);
          await engine.setEnableSpeakerphone(true);
        } catch (e) {
          debugPrint('[Agora] Speakerphone setup notice: $e');
        }
      }

      await engine.startPreview();
      _diag.recordEvent('lifecycle_media_preview_started');

      if (!mounted ||
          _isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected) {
        await _disposeAgora();
        return;
      }

      // 6. Masuk ke Channel Agora menggunakan token dan UID server
      _diag.recordEvent('lifecycle_join_channel_start', {
        'hasToken': true,
        'uid': tokenResult.uid,
      });
      _joinChannelRequested = true;
      await engine.joinChannel(
        token: tokenResult.token,
        channelId: tokenResult.channelName,
        uid: tokenResult.uid,
        options: const ChannelMediaOptions(
          clientRoleType: ClientRoleType.clientRoleBroadcaster,
          channelProfile: ChannelProfileType.channelProfileCommunication,
          publishCameraTrack: true,
          publishMicrophoneTrack: true,
          autoSubscribeAudio: true,
          autoSubscribeVideo: true,
        ),
      );
      _diag.recordEvent('lifecycle_join_channel_returned', {
        'localUserJoinedCallback': _diag.localUserJoined,
      });

      if (!mounted ||
          _isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected) {
        await _disposeAgora();
        return;
      }

      if (mounted) {
        setState(() {
          _isAgoraInitialized = true;
        });
      }
    } catch (e) {
      _diag.lastErrorCode = 'init_exception';
      _diag.lastErrorMessage = _sanitizeErrorText(e);
      _diag.recordEvent('lifecycle_init_exception', {
        'error': _sanitizeErrorText(e),
      });
      debugPrint('[Agora] Catatan inisialisasi Agora: $e');
      await _handleInitFailure(
        error: e,
        isTerminalServerState: false,
        shouldCompensateSession: _shouldCompensateSessionOnTokenFailure(e),
      );
    }
  }

  Future<void> _renewAgoraToken({required String trigger}) async {
    if (_isRenewingToken ||
        _isDisposed ||
        _hasEndedBackendCall ||
        _didServerOrRemoteEnd ||
        _isRejected ||
        !_hasValidCallId ||
        _engine == null) {
      return;
    }

    final gateway = _safeGateway();
    if (gateway == null) return;

    _isRenewingToken = true;
    _diag.recordEvent('agora_token_renew_start', {'trigger': trigger});
    try {
      final refreshed = await gateway.generateAgoraToken(callId: _callId);
      if (_isDisposed ||
          _hasEndedBackendCall ||
          _didServerOrRemoteEnd ||
          _isRejected ||
          _engine == null) {
        return;
      }
      if (!_isValidTokenResult(refreshed)) {
        _diag.hasValidToken = false;
        _diag.lastErrorCode = 'token_renewal_failed';
        _diag.lastErrorMessage = 'Respons pembaruan token tidak valid.';
        _diag.recordEvent('agora_token_renew_invalid_payload');
        if (mounted) {
          setState(() {});
        }
        return;
      }

      await _engine!.renewToken(refreshed.token);
      _diag.hasValidToken = true;
      _diag.tokenExpiresAtSec = refreshed.expiresAt;
      _diag.recordEvent('agora_token_renew_submitted', {
        'expiresAt': refreshed.expiresAt,
        'ttlSeconds': refreshed.ttlSeconds,
      });
      if (mounted) {
        setState(() {});
      }
    } on CallGatewayException catch (e) {
      _diag.hasValidToken = false;
      _diag.lastErrorCode = 'token_renewal_failed';
      _diag.lastErrorMessage = _friendlyGatewayError(e);
      _diag.recordEvent('agora_token_renew_failed', {'code': e.code.name});
      if (_shouldAbortOnTerminalTokenError(e)) {
        _didServerOrRemoteEnd = true;
        _diag.isEnded = true;
        _noAnswerTimer?.cancel();
        _durationTimer?.cancel();
        _stopAllAudioSafe();
      }
      if (mounted) {
        setState(() {});
      }
    } catch (e) {
      _diag.hasValidToken = false;
      _diag.lastErrorCode = 'token_renewal_failed';
      _diag.lastErrorMessage = 'Gagal memperbarui token panggilan.';
      _diag.recordEvent('agora_token_renew_failed', {
        'error': _sanitizeErrorText(e),
      });
      if (mounted) {
        setState(() {});
      }
    } finally {
      _isRenewingToken = false;
    }
  }

  Future<void> _handleInitFailure({
    required Object error,
    required bool isTerminalServerState,
    required bool shouldCompensateSession,
  }) async {
    _diag.isFetchingToken = false;
    _diag.hasValidToken = false;
    if (isTerminalServerState) {
      _didServerOrRemoteEnd = true;
      _diag.isEnded = true;
    }
    if (shouldCompensateSession || isTerminalServerState) {
      _noAnswerTimer?.cancel();
      _durationTimer?.cancel();
      _stopAllAudioSafe();
    }
    if (shouldCompensateSession && _hasOwnedSessionActivity) {
      await _endCallSafely(reason: 'ended');
    }
    await _disposeAgora();
    if (mounted) {
      setState(() {});
    }
  }

  /// Pensinyalan read-only Firestore untuk status panggilan, penolakan, dan dering
  void _initCallSignaling() {
    if (!_hasValidCallId) {
      _diag.signalingStatus = 'invalid_call_id';
      _diag.lastErrorCode ??= 'invalid_call_id';
      _diag.lastErrorMessage ??= 'ID panggilan tidak valid.';
      _diag.recordEvent('signaling_invalid_call_id');
      return;
    }

    // Mainkan nada dering keluar WhatsApp jika sebagai Penelepon
    if (_isCaller) {
      _diag.signalingStatus = 'calling';
      _diag.recordEvent('signaling_caller_ringing');
      _hasOwnedSessionActivity = true;
      _playOutgoingRingtoneSafe();
    } else {
      // Penerima sudah mengonfirmasi penerimaan sesi via CallFunctionsGateway.acceptCall()
      _hasOwnedSessionActivity = true;
      _onSignalingConnected(source: 'receiver_accept');
    }

    final firestore = _safeFirestore();
    if (firestore != null) {
      // Listener read-only dokumen video_calls/{callId}
      _callDocSub = firestore
          .collection('video_calls')
          .doc(_callId)
          .snapshots()
          .listen((snapshot) {
            if (!snapshot.exists || snapshot.data() == null) return;
            final data = snapshot.data()!;
            final status = (data['status'] as String? ?? '').trim();
            if (status.isEmpty) return;
            _diag.signalingStatus = status;

            if (status == 'rejected' && !_isRejected) {
              _didServerOrRemoteEnd = true;
              _diag.recordEvent('signaling_video_calls_rejected');
              _onCallRejected();
              return;
            }

            if (status == 'ended' ||
                status == 'cancelled' ||
                status == 'missed') {
              _didServerOrRemoteEnd = true;
              _noAnswerTimer?.cancel();
              _diag.recordEvent('signaling_video_calls_ended', {
                'status': status,
              });
              _handleCallEnded();
              return;
            }

            if (status == 'connected' && !_isSignalingConnected) {
              _noAnswerTimer?.cancel();
              _onSignalingConnected(source: 'firestore_video_calls');
            }
          });

      // Listener read-only dokumen chats/{chatId} difilter tepat untuk callId aktif
      if (widget.chatId != null && widget.chatId!.isNotEmpty) {
        _chatDocSub = firestore
            .collection('chats')
            .doc(widget.chatId)
            .snapshots()
            .listen((snapshot) {
              if (!snapshot.exists || snapshot.data() == null) return;
              final data = snapshot.data()!;
              final callSession = data['callSession'] as Map<String, dynamic>?;
              if (callSession == null) return;
              final sessionCallId = (callSession['callId'] as String? ?? '')
                  .trim();
              if (sessionCallId.isNotEmpty && sessionCallId != _callId) {
                return;
              }
              final status = (callSession['status'] as String? ?? '').trim();
              if (status.isEmpty) return;
              _diag.signalingStatus = status;

              if (status == 'rejected' && !_isRejected) {
                _didServerOrRemoteEnd = true;
                _diag.recordEvent('signaling_chats_rejected');
                _onCallRejected();
              } else if (status == 'ended' ||
                  status == 'cancelled' ||
                  status == 'missed') {
                _didServerOrRemoteEnd = true;
                _noAnswerTimer?.cancel();
                _diag.recordEvent('signaling_chats_ended', {'status': status});
                _handleCallEnded();
              } else if (status == 'connected' && !_isSignalingConnected) {
                _noAnswerTimer?.cancel();
                _onSignalingConnected(source: 'firestore_chats');
              }
            });
      }
    }

    // Batas waktu panggilan: jika belum terhubung dalam durasi timeout, akhiri panggilan
    _noAnswerTimer?.cancel();
    _noAnswerTimer = Timer(
      widget.noAnswerTimeout ?? const Duration(seconds: 45),
      () {
        if (mounted &&
            !_isDisposed &&
            !_isSignalingConnected &&
            !_diag.isAgoraPeerJoined &&
            !_isRejected &&
            !_hasEndedBackendCall &&
            !_didServerOrRemoteEnd) {
          _diag.recordEvent('signaling_no_answer_timeout');
          _onCallNoAnswer();
        }
      },
    );
  }

  void _onCallNoAnswer() {
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _diag.isEnded = true;
    _stopOutgoingRingtoneSafe();
    _playCallEndedToneSafe();
    unawaited(_endCallSafely(reason: 'missed'));

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Panggilan tidak terjawab / Lawan bicara sedang tidak dapat dihubungi.",
          ),
          backgroundColor: Color(0xFFE11D48),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _autoPopTimer?.cancel();
      _autoPopTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted && !_isDisposed && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  /// Menandai bahwa handshake signaling server sudah berstatus 'connected'.
  /// Tidak menyalakan timer/status media Agora sampai remote peer benar-benar bergabung.
  void _onSignalingConnected({required String source}) {
    if (_isSignalingConnected) return;
    _noAnswerTimer?.cancel();
    _stopOutgoingRingtoneSafe();
    _isSignalingConnected = true;
    _diag.signalingStatus = 'connected';
    _diag.isSignalingConnected = true;
    _diag.recordEvent('signaling_connected', {
      'source': source,
      'agoraLocalJoined': _diag.localUserJoined,
      'remoteUid': _diag.remoteUid,
    });
    if (mounted) {
      setState(() {});
    }
  }

  /// Menandai peer remote benar-benar masuk ke channel Agora (`onUserJoined`).
  void _onAgoraPeerJoined() {
    _noAnswerTimer?.cancel();
    _stopOutgoingRingtoneSafe();
    _playConnectedChimeSafe();
    _isSignalingConnected = true;
    _diag.isSignalingConnected = true;
    _diag.signalingStatus = 'connected';
    _startCallTimer();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _endCallSafely({required String reason}) {
    if (_hasEndedBackendCall || _didServerOrRemoteEnd) {
      return Future<void>.value();
    }
    if (!_hasValidCallId || _isAnotherCallActiveInService()) {
      return Future<void>.value();
    }
    if (_inFlightPageEndCall != null) {
      return _inFlightPageEndCall!;
    }
    final callService = _safeCallService();
    if (callService == null) {
      return Future<void>.value();
    }

    late final Future<void> future;
    future = () async {
      try {
        await callService.endCall(
          _callId,
          chatId: widget.chatId,
          reason: reason,
        );
        _hasEndedBackendCall = true;
        _diag.isEnded = true;
      } on CallGatewayException catch (e) {
        if (e.code == CallGatewayErrorCode.failedPrecondition ||
            e.code == CallGatewayErrorCode.notFound) {
          _didServerOrRemoteEnd = true;
          _diag.isEnded = true;
        } else if (e.code == CallGatewayErrorCode.unauthenticated ||
            e.code == CallGatewayErrorCode.permissionDenied) {
          _hasOwnedSessionActivity = false;
        }
        _diag.recordEvent('lifecycle_end_call_error', {
          'code': e.code.name,
          'error': _sanitizeErrorText(e),
        });
        debugPrint('[VideoCall] endCall notice: $e');
      } catch (e) {
        _diag.recordEvent('lifecycle_end_call_error', {
          'error': _sanitizeErrorText(e),
        });
        debugPrint('[VideoCall] endCall notice: $e');
      } finally {
        if (identical(_inFlightPageEndCall, future)) {
          _inFlightPageEndCall = null;
        }
      }
    }();
    _inFlightPageEndCall = future;
    return future;
  }

  void _onCallRejected() {
    _isRejected = true;
    _didServerOrRemoteEnd = true;
    _diag.isEnded = true;
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _stopOutgoingRingtoneSafe();
    _playCallEndedToneSafe();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Panggilan ditolak atau lawan bicara sedang sibuk."),
          backgroundColor: Color(0xFFE11D48),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _autoPopTimer?.cancel();
      _autoPopTimer = Timer(const Duration(milliseconds: 1400), () {
        if (mounted && !_isDisposed && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  void _handleCallEnded() {
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _diag.isEnded = true;
    _stopAllAudioSafe();
    if (mounted && !_isDisposed && !_isRejected && !_isShowingEndSummary) {
      _showCallSummaryDialog();
    }
  }

  void _startCallTimer() {
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _secondsElapsed++;
        });
      }
    });
  }

  String _formatDuration(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _isDisposed = true;
    _diag.recordEvent('lifecycle_dispose_start', {
      'localUserJoined': _localUserJoined,
      'hasEngine': _engine != null,
    });
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _callDocSub?.cancel();
    _chatDocSub?.cancel();
    _authSub?.cancel();
    if (_hasOwnedSessionActivity &&
        !_hasEndedBackendCall &&
        !_didServerOrRemoteEnd &&
        !_isRejected &&
        !_isAnotherCallActiveInService()) {
      unawaited(_endCallSafely(reason: 'ended'));
    }
    _waveController.dispose();
    _symptomNotesController.dispose();
    _stopAllAudioSafe();
    _disposeAgora();
    super.dispose();
  }

  Future<void> _disposeAgora() async {
    final engine = _engine;
    final handler = _engineEventHandler;
    _engine = null;
    _engineEventHandler = null;
    try {
      if (engine != null) {
        if (_localUserJoined || _joinChannelRequested) {
          _diag.recordEvent('lifecycle_dispose_leave_start');
          await engine.leaveChannel();
          _localUserJoined = false;
          _joinChannelRequested = false;
          _diag.localUserJoined = false;
          _diag.recordEvent('lifecycle_dispose_leave_done');
        }
        if (handler != null) {
          try {
            engine.unregisterEventHandler(handler);
          } catch (_) {}
        }
        _diag.recordEvent('lifecycle_release_start');
        await engine.release();
        _diag.recordEvent('lifecycle_release_done');
      }
    } catch (e) {
      _diag.recordEvent('lifecycle_dispose_error', {
        'error': _sanitizeErrorText(e),
      });
      debugPrint('[Agora] Notice dispose: $e');
    }
  }

  void _toggleMute() async {
    setState(() {
      _isMuted = !_isMuted;
    });
    try {
      await _engine?.muteLocalAudioStream(_isMuted);
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isMuted ? 'Mikrofon Dimatikan' : 'Mikrofon Aktif'),
          duration: const Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
          backgroundColor: _isMuted
              ? const Color(0xFFEF4444)
              : const Color(0xFF10B981),
        ),
      );
    }
  }

  void _toggleSpeaker() async {
    if (kIsWeb) {
      try {
        await _engine?.muteAllRemoteAudioStreams(false);
        await _engine?.adjustPlaybackSignalVolume(200);
        if (_remoteUid != null) {
          await _engine?.adjustUserPlaybackSignalVolume(
            uid: _remoteUid!,
            volume: 200,
          );
        }
      } catch (_) {}
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('🔊 Audio Browser Diaktifkan & Dimaksimalkan (200%)'),
            duration: Duration(milliseconds: 1500),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFF0284C7),
          ),
        );
      }
      return;
    }

    final newState = !_isSpeakerOn;
    setState(() {
      _isSpeakerOn = newState;
    });

    try {
      await _engine?.setEnableSpeakerphone(newState);
      await _engine?.setDefaultAudioRouteToSpeakerphone(newState);
      await _engine?.adjustPlaybackSignalVolume(newState ? 200 : 100);
      if (_remoteUid != null) {
        await _engine?.adjustUserPlaybackSignalVolume(
          uid: _remoteUid!,
          volume: newState ? 200 : 100,
        );
      }
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newState
                ? '🔊 Loudspeaker Aktif (Suara Keras & Jelas)'
                : '👂 Earpiece Aktif (Suara Telepon Telinga)',
          ),
          duration: const Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
          backgroundColor: newState
              ? const Color(0xFF10B981)
              : const Color(0xFF64748B),
        ),
      );
    }
  }

  void _toggleCamera() async {
    setState(() {
      _isCameraOff = !_isCameraOff;
    });
    try {
      await _engine?.muteLocalVideoStream(_isCameraOff);
      if (_isCameraOff) {
        await _engine?.stopPreview();
      } else {
        await _engine?.startPreview();
      }
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isCameraOff ? 'Kamera Dimatikan' : 'Kamera Aktif'),
          duration: const Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _switchCamera() async {
    setState(() {
      _isFrontCamera = !_isFrontCamera;
    });
    try {
      await _engine?.switchCamera();
    } catch (_) {}

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isFrontCamera
                ? 'Beralih ke Kamera Depan'
                : 'Beralih ke Kamera Belakang',
          ),
          duration: const Duration(milliseconds: 1200),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Membuka lembar catatan keluhan langsung saat video call berlangsung
  void _openSymptomNotesSheet() {
    final isDark = ThemeService.isDarkMode;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return Container(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black38,
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey[700] : Colors.grey[300],
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7)
                              .withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.assignment_turned_in_rounded,
                          color: Color(0xFF0284C7),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "Catatan Keluhan Pasien Langsung",
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              "Pilih gejala yang dirasakan untuk dicatat ke rekam medis",
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _commonSymptoms.map((symptom) {
                      final isSelected = _selectedSymptoms.contains(symptom);
                      return FilterChip(
                        label: Text(symptom),
                        selected: isSelected,
                        onSelected: (selected) {
                          setSheetState(() {
                            if (selected) {
                              _selectedSymptoms.add(symptom);
                            } else {
                              _selectedSymptoms.remove(symptom);
                            }
                          });
                          setState(() {});
                        },
                        selectedColor: const Color(0xFF0284C7)
                            .withValues(alpha: 0.2),
                        checkmarkColor: const Color(0xFF0284C7),
                        backgroundColor: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        labelStyle: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: isSelected
                              ? const Color(0xFF0284C7)
                              : (isDark
                                    ? const Color(0xFFE2E8F0)
                                    : const Color(0xFF334155)),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _symptomNotesController,
                    maxLines: 2,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    decoration: InputDecoration(
                      hintText: "Deskripsi keluhan tambahan (opsional)...",
                      hintStyle: TextStyle(
                        fontSize: 12.5,
                        color: isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8),
                      ),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _saveSymptomsToChat();
                      },
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text(
                        "Simpan Catatan ke Rekam Medis",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _saveSymptomsToChat() {
    final notes = _symptomNotesController.text.trim();
    if (_selectedSymptoms.isEmpty && notes.isEmpty) return;

    final buffer = StringBuffer();
    buffer.writeln("📹 [Catatan Telekonsultasi Video Call]");
    if (_selectedSymptoms.isNotEmpty) {
      buffer.writeln("• Gejala: ${_selectedSymptoms.join(', ')}");
    }
    if (notes.isNotEmpty) {
      buffer.writeln("• Catatan: $notes");
    }

    final messageText = buffer.toString().trim();

    if (widget.chatId != null && widget.chatId!.isNotEmpty) {
      ChatService.instance.sendMessage(
        chatId: widget.chatId!,
        message: messageText,
        senderRole: widget.isDoctorView ? 'doctor' : 'patient',
        senderName: widget.isDoctorView ? _doctorName : _patientName,
        patientId: widget.patientId,
        patientName: _patientName,
        patientPhoto: _patientPhoto,
        doctorId: widget.doctorId,
        doctorName: _doctorName,
      );
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          "Catatan keluhan berhasil disimpan ke ruang obrolan konsultasi!",
        ),
        backgroundColor: Color(0xFF10B981),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Mengakhiri panggilan telepon video
  void _endCall() async {
    _noAnswerTimer?.cancel();
    _autoPopTimer?.cancel();
    _durationTimer?.cancel();
    _diag.isEnded = true;
    _diag.recordEvent('lifecycle_end_call', {
      'localUserJoined': _localUserJoined,
    });
    _stopAllAudioSafe();
    _playCallEndedToneSafe();
    final endFuture = _endCallSafely(reason: 'ended');
    try {
      if (_localUserJoined || _joinChannelRequested) {
        _diag.recordEvent('lifecycle_end_leave_start');
        await _engine?.leaveChannel();
        _localUserJoined = false;
        _joinChannelRequested = false;
        _diag.localUserJoined = false;
        _diag.recordEvent('lifecycle_end_leave_done');
      }
    } catch (_) {}
    await endFuture;
    if (mounted && !_isDisposed && !_isRejected && !_isShowingEndSummary) {
      _showCallSummaryDialog();
    }
  }

  void _showCallSummaryDialog() {
    if (_isShowingEndSummary || !mounted || _isDisposed) return;
    _isShowingEndSummary = true;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final isDark = ThemeService.isDarkMode;
        final durationStr = _formatDuration(_secondsElapsed);

        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          contentPadding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.phone_callback_rounded,
                  color: Color(0xFF10B981),
                  size: 34,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                "Sesi Video Call Selesai",
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                "Durasi Konsultasi: $durationStr",
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0284C7),
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.isDoctorView ? "Pasien:" : "Dokter Pemeriksa:",
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      widget.isDoctorView ? _patientName : _doctorName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  onPressed: () {
                    _isShowingEndSummary = false;
                    Navigator.of(ctx).pop();
                    if (mounted &&
                        !_isDisposed &&
                        Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    "Selesai & Kembali",
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ).whenComplete(() {
      _isShowingEndSummary = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop &&
            _hasOwnedSessionActivity &&
            !_hasEndedBackendCall &&
            !_didServerOrRemoteEnd &&
            !_isRejected &&
            !_isAnotherCallActiveInService()) {
          unawaited(_endCallSafely(reason: 'ended'));
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0F1D),
        body: Stack(
          children: [
            // 1. TAMPILAN UTAMA LAWAN BICARA (HD VIDEO VIA AGORA ATAU AVATAR GLOW)
            Positioned.fill(child: _buildRemoteParticipantView(size)),

            // 2. OVERLAY HEADER: DURASI, NAMA, ENKRIPSI MEDIS
            Positioned(top: 0, left: 0, right: 0, child: _buildCallHeader()),

            // Banner Audio Web jika diuji melalui Browser Chrome
            if (kIsWeb)
              Positioned(
                top: 76,
                left: 16,
                right: 16,
                child: Center(
                  child: InkWell(
                    onTap: _toggleSpeaker,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF0284C7).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: const [
                          Icon(
                            Icons.volume_up_rounded,
                            color: Color(0xFF38BDF8),
                            size: 16,
                          ),
                          SizedBox(width: 8),
                          Text(
                            "Audio Browser: Klik untuk un-mute / maksimalkan suara",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // 3. FLOATING PICTURE-IN-PICTURE (KAMERA DIRI SENDIRI)
            Positioned(
              right: _pipPosition.dx,
              top: _pipPosition.dy,
              child: GestureDetector(
                onPanUpdate: (details) {
                  setState(() {
                    _pipPosition = Offset(
                      (_pipPosition.dx - details.delta.dx).clamp(
                        10.0,
                        size.width - 130,
                      ),
                      (_pipPosition.dy + details.delta.dy).clamp(
                        70.0,
                        size.height - 220,
                      ),
                    );
                  });
                },
                child: _buildLocalPipWindow(),
              ),
            ),

            // 4. FLOATING ACTION TOOLBAR BAWAH
            Positioned(
              bottom: 24,
              left: 12,
              right: 12,
              child: _buildBottomControls(),
            ),

            // 5. PANEL DIAGNOSTIK AGORA (HANYA MODE DEBUG)
            if (kDebugMode) _buildDiagnosticsOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagnosticsOverlay() {
    final isError = _diag.lastErrorCode != null && !_diag.localUserJoined;
    return Positioned(
      top: kIsWeb ? 114 : 98,
      left: 12,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 310),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onTap: () {
                setState(() {
                  _showDiagnosticsPanel = !_showDiagnosticsPanel;
                });
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color:
                      (isError
                              ? const Color(0xFF991B1B)
                              : const Color(0xFF0F172A))
                          .withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color:
                        (isError
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFF38BDF8))
                            .withValues(alpha: 0.6),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showDiagnosticsPanel
                          ? Icons.bug_report_rounded
                          : Icons.monitor_heart_outlined,
                      color: isError
                          ? const Color(0xFFFCA5A5)
                          : const Color(0xFF38BDF8),
                      size: 14,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _showDiagnosticsPanel
                          ? 'Tutup Diag Agora'
                          : 'Diag: ${_diag.localUserJoined ? "Joined" : _diag.connectionState} | Peer:${_diag.remoteUid ?? "-"}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_showDiagnosticsPanel)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                constraints: const BoxConstraints(maxHeight: 260),
                decoration: BoxDecoration(
                  color: const Color(0xFF020617).withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'callId: ${_diag.callId}\n'
                        'channel: ${_diag.channelName}\n'
                        'role: ${_diag.role} | isCaller: ${_diag.isCaller}\n'
                        'perm cam/mic: ${_diag.cameraPermission} / ${_diag.microphonePermission}\n'
                        'signaling: ${_diag.signalingStatus} (${_diag.isSignalingConnected})\n'
                        'agoraConn: ${_diag.connectionState} (${_diag.connectionReason ?? "-"})\n'
                        'localJoined: ${_diag.localUserJoined} | localUid: ${_diag.localUid ?? "-"}\n'
                        'remoteUid: ${_diag.remoteUid ?? "-"} | firstFrame: ${_diag.firstRemoteVideoFrameRendered} (${_diag.firstRemoteVideoResolution ?? "-"})\n'
                        'localAudio: ${_diag.localAudioState}\n'
                        'localVideo: ${_diag.localVideoState}\n'
                        'remoteAudio: ${_diag.remoteAudioState}\n'
                        'remoteVideo: ${_diag.remoteVideoState}\n'
                        'lastError: ${_diag.lastErrorCode ?? "none"} ${_diag.lastErrorMessage ?? ""}',
                        style: const TextStyle(
                          color: Color(0xFFE2E8F0),
                          fontSize: 10,
                          fontFamily: 'monospace',
                          height: 1.35,
                        ),
                      ),
                      const Divider(color: Color(0xFF334155), height: 12),
                      ..._diag.events.reversed
                          .take(8)
                          .map(
                            (e) => Text(
                              e,
                              style: const TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 9.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Tampilan video utama lawan bicara (Dokter untuk Pasien, Pasien untuk Dokter)
  Widget _buildRemoteParticipantView(Size size) {
    final remoteName = widget.isDoctorView ? _patientName : _doctorName;
    final remoteSpecialty = widget.isDoctorView
        ? "Pasien Terhubung • Konsultasi Jantung"
        : widget.doctorSpecialty;
    final remotePhoto = widget.isDoctorView ? _patientPhoto : _doctorPhoto;

    final hasRemoteVideo =
        _remoteUid != null && !_remoteCameraOff && _engine != null;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0F172A), Color(0xFF070B14), Color(0xFF020617)],
        ),
      ),
      child: Stack(
        children: [
          // Video Langsung Kamera Lawan Bicara melalui Agora Video View
          if (hasRemoteVideo)
            Positioned.fill(
              child: widget.videoViewBuilder != null
                  ? widget.videoViewBuilder!(false, _remoteUid!, _channelName)
                  : AgoraVideoView(
                      controller: VideoViewController.remote(
                        rtcEngine: _engine!,
                        canvas: VideoCanvas(uid: _remoteUid!),
                        connection: RtcConnection(channelId: _channelName),
                      ),
                    ),
            ),

          // Tampilan Avatar jika lawan bicara belum menyalakan kamera / masih menghubungkan
          if (!hasRemoteVideo)
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedBuilder(
                    animation: _waveController,
                    builder: (context, child) {
                      final waveScale = 1.0 + (_waveController.value * 0.08);
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 175 * waveScale,
                            height: 175 * waveScale,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF0284C7).withValues(
                                alpha: 0.15 * (1.0 - _waveController.value),
                              ),
                            ),
                          ),
                          Container(
                            width: 148,
                            height: 148,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _diag.isAgoraPeerJoined
                                    ? const Color(0xFF10B981)
                                    : (_diag.lastErrorCode != null &&
                                          !_diag.localUserJoined)
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFF0284C7)
                                          .withValues(alpha: 0.85),
                                width: 3.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      (_diag.isAgoraPeerJoined
                                              ? const Color(0xFF10B981)
                                              : (_diag.lastErrorCode != null &&
                                                    !_diag.localUserJoined)
                                              ? const Color(0xFFEF4444)
                                              : const Color(0xFF0284C7))
                                          .withValues(alpha: 0.4),
                                  blurRadius: 26,
                                  spreadRadius: 3,
                                ),
                              ],
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: widget.isDoctorView
                                ? ProfileService.buildPatientImage(
                                    remotePhoto,
                                    patientId: widget.patientId,
                                    width: 148,
                                    height: 148,
                                    isDark: true,
                                  )
                                : DoctorService.buildDoctorImage(
                                    remotePhoto,
                                    width: 148,
                                    height: 148,
                                    fit: BoxFit.cover,
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  Text(
                    remoteName,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    remoteSpecialty,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: _diag.isAgoraMediaConnected
                          ? const Color(0xFF10B981).withValues(alpha: 0.2)
                          : (_diag.lastErrorCode != null &&
                                !_diag.localUserJoined)
                          ? const Color(0xFFEF4444).withValues(alpha: 0.2)
                          : const Color(0xFF0284C7).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _diag.isAgoraMediaConnected
                            ? const Color(0xFF10B981)
                            : (_diag.lastErrorCode != null &&
                                  !_diag.localUserJoined)
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF0284C7).withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      _diag.resolveStatusLabel(),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: _diag.isAgoraMediaConnected
                            ? const Color(0xFF34D399)
                            : (_diag.lastErrorCode != null &&
                                  !_diag.localUserJoined)
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFF38BDF8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Overlay Header atas: tombol kembali, live timer, enkripsi medis
  Widget _buildCallHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 44, 16, 12),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 20,
            ),
            onPressed: () {
              _showConfirmExitDialog();
            },
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _diag.isAgoraMediaConnected
                        ? const Color(0xFF10B981)
                        : (_diag.lastErrorCode != null &&
                              !_diag.localUserJoined)
                        ? const Color(0xFFEF4444)
                        : const Color(0xFFF59E0B),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _diag.resolveHeaderTimerLabel(
                    _formatDuration(_secondsElapsed),
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF10B981).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.3),
              ),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_rounded, color: Color(0xFF10B981), size: 13),
                SizedBox(width: 5),
                Text(
                  "Enkripsi Medis",
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF10B981),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showConfirmExitDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E293B),
        title: const Text(
          "Tinggalkan Panggilan?",
          style: TextStyle(color: Colors.white),
        ),
        content: const Text(
          "Apakah Anda yakin ingin meninggalkan sesi telekonsultasi ini?",
          style: TextStyle(color: Color(0xFF94A3B8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Batal", style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE11D48),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _endCall();
            },
            child: const Text(
              "Ya, Akhiri",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  /// Floating Window Picture-in-Picture (PiP) Kamera Diri Sendiri
  Widget _buildLocalPipWindow() {
    final localPhoto = widget.isDoctorView ? _doctorPhoto : _patientPhoto;
    final hasLocalVideo =
        !_isCameraOff && _isAgoraInitialized && _engine != null;

    return Container(
      width: 108,
      height: 148,
      decoration: BoxDecoration(
        color: const Color(0xFF1E293B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF0284C7), width: 2.2),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (hasLocalVideo)
            Positioned.fill(
              child: widget.videoViewBuilder != null
                  ? widget.videoViewBuilder!(
                      true,
                      _diag.localUid ?? _diag.serverAgoraUid ?? 0,
                      _channelName,
                    )
                  : AgoraVideoView(
                      controller: VideoViewController(
                        rtcEngine: _engine!,
                        canvas: const VideoCanvas(uid: 0),
                      ),
                    ),
            ),

          if (!hasLocalVideo)
            Positioned.fill(
              child: Container(
                color: const Color(0xFF0F172A),
                child: Center(
                  child: widget.isDoctorView
                      ? DoctorService.buildDoctorImage(
                          localPhoto,
                          width: 108,
                          height: 148,
                          fit: BoxFit.cover,
                        )
                      : ProfileService.buildPatientImage(
                          localPhoto,
                          patientId: widget.patientId,
                          width: 108,
                          height: 148,
                        ),
                ),
              ),
            ),

          // Label "Anda"
          Positioned(
            bottom: 6,
            left: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                "Anda",
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Floating action toolbar bawah (seperti tombol WhatsApp Video Call)
  Widget _buildBottomControls() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
          width: 1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // 1. Mute Mic
          _controlButton(
            icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: _isMuted ? "Unmute" : "Mic",
            isActive: _isMuted,
            activeColor: const Color(0xFFEF4444),
            inactiveColor: Colors.white.withValues(alpha: 0.15),
            iconColor: Colors.white,
            onTap: _toggleMute,
          ),

          // 2. Speaker / Loudspeaker (HP) & Booster Audio Browser (Web)
          _controlButton(
            icon: _isSpeakerOn
                ? Icons.volume_up_rounded
                : Icons.phone_in_talk_rounded,
            label: kIsWeb ? "Audio" : (_isSpeakerOn ? "Speaker" : "Ear"),
            isActive: _isSpeakerOn,
            activeColor: const Color(0xFF10B981),
            inactiveColor: Colors.white.withValues(alpha: 0.15),
            iconColor: Colors.white,
            onTap: _toggleSpeaker,
          ),

          // 3. Toggle Kamera
          _controlButton(
            icon: _isCameraOff
                ? Icons.videocam_off_rounded
                : Icons.videocam_rounded,
            label: _isCameraOff ? "Kamera On" : "Kamera",
            isActive: _isCameraOff,
            activeColor: const Color(0xFFEF4444),
            inactiveColor: Colors.white.withValues(alpha: 0.15),
            iconColor: Colors.white,
            onTap: _toggleCamera,
          ),

          // 4. Balik Kamera Depan / Belakang
          _controlButton(
            icon: Icons.flip_camera_ios_rounded,
            label: "Putar",
            isActive: false,
            activeColor: const Color(0xFF0284C7),
            inactiveColor: Colors.white.withValues(alpha: 0.15),
            iconColor: Colors.white,
            onTap: _switchCamera,
          ),

          // 5. Catat Keluhan Pasien Langsung
          _controlButton(
            icon: Icons.note_alt_rounded,
            label: "Keluhan",
            isActive:
                _selectedSymptoms.isNotEmpty ||
                _symptomNotesController.text.isNotEmpty,
            activeColor: const Color(0xFF0284C7),
            inactiveColor: const Color(0xFF0284C7).withValues(alpha: 0.25),
            iconColor: const Color(0xFF38BDF8),
            onTap: _openSymptomNotesSheet,
          ),

          // 5. Akhiri Panggilan (End Call - Tombol Merah WhatsApp)
          GestureDetector(
            onTap: _endCall,
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFE11D48).withValues(alpha: 0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Icon(
                Icons.call_end_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlButton({
    required IconData icon,
    required String label,
    required bool isActive,
    required Color activeColor,
    required Color inactiveColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? activeColor : inactiveColor,
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: isActive ? Colors.white : const Color(0xFF94A3B8),
            ),
          ),
        ],
      ),
    );
  }
}
