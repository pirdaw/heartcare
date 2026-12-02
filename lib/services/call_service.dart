import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../config/agora_config.dart';
import '../pages/video_call_page.dart';
import 'call_functions_gateway.dart';
import 'doctor_service.dart';
import 'notification_service.dart';
import 'profile_service.dart';
import 'video_call_audio.dart';

typedef IncomingCallHandler = void Function(
  String callId,
  Map<String, dynamic> data,
);

typedef AcceptedCallNavigationHandler = void Function(
  AcceptCallResult accepted,
  Map<String, dynamic> data,
);

enum _IncomingSheetCloseCause {
  none,
  accepted,
  explicitRejectCancel,
  callerCancelledOrExpired,
  externalDismiss,
}

class _InFlightEndEntry {
  _InFlightEndEntry({required this.reasonKey, required this.future});

  final String reasonKey;
  final Future<EndCallResult> future;
}

/// Layanan pensinyalan panggilan video real-time dengan lifecycle otoritatif server.
class CallService extends ChangeNotifier {
  CallService._({
    CallFunctionsGateway? gateway,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    this._incomingCallHandler,
    this._acceptedCallNavigationHandler,
    this._disableAudioEffects = false,
    this._videoCallEngineFactory,
    this._videoCallPermissionChecker,
    this._videoCallViewBuilder,
  }) : _gateway = gateway ?? FirebaseCallFunctionsGateway(),
       _firestoreOverride = firestore,
       _authOverride = auth;

  /// Constructor terisolasi untuk unit test offline tanpa menyentuh Firebase produksi.
  @visibleForTesting
  factory CallService.forTesting({
    required CallFunctionsGateway gateway,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    IncomingCallHandler? incomingCallHandler,
    AcceptedCallNavigationHandler? acceptedCallNavigationHandler,
    bool disableAudioEffects = true,
    VideoCallEngineFactory? videoCallEngineFactory,
    VideoCallPermissionChecker? videoCallPermissionChecker,
    VideoCallViewBuilder? videoCallViewBuilder,
  }) {
    return CallService._(
      gateway: gateway,
      firestore: firestore,
      auth: auth,
      incomingCallHandler: incomingCallHandler,
      acceptedCallNavigationHandler: acceptedCallNavigationHandler,
      disableAudioEffects: disableAudioEffects,
      videoCallEngineFactory: videoCallEngineFactory,
      videoCallPermissionChecker: videoCallPermissionChecker,
      videoCallViewBuilder: videoCallViewBuilder,
    );
  }

  /// Kontrol fitur UI Video Call (disembunyikan sementara dari UI tanpa menghapus backend Agora/Cloud Functions).
  static bool videoCallUiEnabled = false;

  static final CallService instance = CallService._();

  final CallFunctionsGateway _gateway;
  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final IncomingCallHandler? _incomingCallHandler;
  final AcceptedCallNavigationHandler? _acceptedCallNavigationHandler;
  final bool _disableAudioEffects;
  final VideoCallEngineFactory? _videoCallEngineFactory;
  final VideoCallPermissionChecker? _videoCallPermissionChecker;
  final VideoCallViewBuilder? _videoCallViewBuilder;

  static const Set<String> _terminalStatuses = <String>{
    'ended',
    'rejected',
    'missed',
    'cancelled',
  };
  static const int _fallbackRingWindowMs = 90 * 1000;

  FirebaseFirestore get _effectiveFirestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _effectiveAuth => _authOverride ?? FirebaseAuth.instance;

  void _logCallDiag(String event, [Map<String, Object?> details = const {}]) {
    final parts = <String>[];
    details.forEach((k, v) {
      if (v != null) parts.add('$k=$v');
    });
    final suffix = parts.isEmpty ? '' : ' | ${parts.join(' ')}';
    debugPrint(
      '[CallDiag] ts=${DateTime.now().toIso8601String()} activeRole=$_activeRole event=$event$suffix',
    );
  }

  final String instanceSessionId =
      'call_sess_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(999999)}';

  String _activeRole = 'patient';
  String get activeRole => _activeRole;

  StreamSubscription<User?>? _authStateSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _callSubscription;
  String? _listeningUid;

  bool _isShowingIncomingCall = false;
  bool get isShowingIncomingCall => _isShowingIncomingCall;

  int _incomingDialogSeq = 0;
  int? _activeIncomingDialogId;
  int? _activeIncomingRingtoneToken;
  String? _activeListenerIncomingCallId;
  void Function(String callId)? _activeDialogDismissForCancel;
  final Map<int, _IncomingSheetCloseCause> _dialogCloseCauses =
      <int, _IncomingSheetCloseCause>{};

  bool _isIncomingRingtonePlaying = false;
  @visibleForTesting
  bool get isIncomingRingtonePlaying => _isIncomingRingtonePlaying;

  int _incomingRingtoneStopCount = 0;
  @visibleForTesting
  int get incomingRingtoneStopCount => _incomingRingtoneStopCount;

  CallGatewayException? _lastLifecycleError;
  @visibleForTesting
  CallGatewayException? get lastLifecycleError => _lastLifecycleError;

  String? _currentCallId;
  String? get currentCallId => _currentCallId;

  CreateCallSessionResult? _latestCallSession;
  CreateCallSessionResult? get latestCallSession => _latestCallSession;

  final Map<String, String> _callIdToChatId = <String, String>{};

  // Guard anti-double-tap & duplikasi request per operasi
  Future<String>? _inFlightCreateFuture;
  String? _inFlightCreateTargetUid;
  final Map<String, Future<AcceptCallResult>> _inFlightAccepts =
      <String, Future<AcceptCallResult>>{};
  final Map<String, _InFlightEndEntry> _inFlightEnds =
      <String, _InFlightEndEntry>{};

  @visibleForTesting
  bool get hasActiveIncomingListener => _callSubscription != null;

  @visibleForTesting
  String? get activeListeningUid => _listeningUid;

  bool get isCreateInFlight => _inFlightCreateFuture != null;
  bool isAcceptInFlight(String callId) =>
      _inFlightAccepts.containsKey(callId.trim());
  bool isEndInFlight(String callId) => _inFlightEnds.containsKey(callId.trim());

  void setActiveRole(String role) {
    final clean = role.toLowerCase().trim();
    _activeRole = clean;
    if (clean.isEmpty) {
      _cancelIncomingFirestoreSubscription();
    } else if (_authStateSub != null) {
      _syncIncomingListenerForUid(_safeCurrentUid());
    }
    debugPrint(
      '[CallService] Active Role disetel ke: $_activeRole (Session: $instanceSessionId)',
    );
  }

  String? _safeCurrentUid() {
    try {
      final uid = _effectiveAuth.currentUser?.uid.trim() ?? '';
      return uid.isEmpty ? null : uid;
    } catch (_) {
      return null;
    }
  }

  /// Aktifkan pemantau panggilan masuk berbasis receiverId + status + createdByServer.
  /// Tidak pernah memasang query global apabila pengguna belum terautentikasi.
  void initGlobalCallListener() {
    _authStateSub?.cancel();
    _authStateSub = null;
    if (!videoCallUiEnabled && _incomingCallHandler == null) {
      _cancelIncomingFirestoreSubscription();
      return;
    }

    try {
      _authStateSub = _effectiveAuth.authStateChanges().listen(
        (user) {
          _syncIncomingListenerForUid(user?.uid.trim());
        },
        onError: (err) {
          debugPrint('[CallService] Auth listener notice: $err');
        },
      );

      final uid = _safeCurrentUid();
      _syncIncomingListenerForUid(uid);
    } catch (e) {
      debugPrint('[CallService] Gagal inisialisasi auth/call listener: $e');
    }
  }

  void _syncIncomingListenerForUid(String? rawUid) {
    final uid = (rawUid ?? '').trim();
    if (uid.isEmpty || _activeRole.isEmpty) {
      _cancelIncomingFirestoreSubscription();
      return;
    }

    // Hindari memasang listener ganda untuk UID yang sama
    if (_callSubscription != null && _listeningUid == uid) {
      return;
    }

    _cancelIncomingFirestoreSubscription();
    _listeningUid = uid;

    try {
      late final StreamSubscription<QuerySnapshot<Map<String, dynamic>>> sub;
      String? listenerObservedCallId;
      sub = _effectiveFirestore
          .collection('video_calls')
          .where('receiverId', isEqualTo: uid)
          .where('status', isEqualTo: 'calling')
          .where('createdByServer', isEqualTo: true)
          .snapshots()
          .listen(
            (snapshot) {
              if (!identical(_callSubscription, sub)) return;
              listenerObservedCallId = _handleIncomingCallsSnapshot(
                snapshot,
                uid,
                previousListenerCallId: listenerObservedCallId,
              );
              _activeListenerIncomingCallId = listenerObservedCallId;
            },
            onError: (err) {
              if (!identical(_callSubscription, sub)) return;
              _logCallDiag('incoming_listener_error', {
                'error': err.toString(),
              });
              debugPrint('[CallService] Listener notice: $err');
            },
          );
      _callSubscription = sub;
      debugPrint(
        '[CallService] Global Video Call Listener Aktif untuk receiver terautentikasi.',
      );
    } catch (e) {
      _listeningUid = null;
      debugPrint('[CallService] Gagal inisialisasi listener: $e');
    }
  }

  void _cancelIncomingFirestoreSubscription() {
    _callSubscription?.cancel();
    _callSubscription = null;
    _listeningUid = null;
    final cancelledCallId = _activeListenerIncomingCallId;
    _activeListenerIncomingCallId = null;

    final activeToken = _activeIncomingDialogId;
    if (activeToken != null) {
      final cause = _dialogCloseCauses[activeToken];
      if (cause == _IncomingSheetCloseCause.none) {
        _dialogCloseCauses[activeToken] =
            _IncomingSheetCloseCause.externalDismiss;
      }
      final current = _currentCallId;
      if (current != null &&
          (cancelledCallId == null || cancelledCallId == current)) {
        _activeDialogDismissForCancel?.call(current);
      } else {
        _stopIncomingRingtoneSafe(forDialogToken: activeToken);
        if (_activeIncomingDialogId == activeToken) {
          _activeIncomingDialogId = null;
          _isShowingIncomingCall = false;
          _activeDialogDismissForCancel = null;
        }
      }
    } else if (_isShowingIncomingCall || _isIncomingRingtonePlaying) {
      if (cancelledCallId == null || _currentCallId == cancelledCallId) {
        _stopAllAudioSafe();
        _isShowingIncomingCall = false;
        if (cancelledCallId != null && _currentCallId == cancelledCallId) {
          _currentCallId = null;
        }
      }
    }
  }

  /// Menghentikan seluruh listener aktif dan membersihkan state sesi.
  void stopListeners() {
    _authStateSub?.cancel();
    _authStateSub = null;
    _cancelIncomingFirestoreSubscription();
  }

  @override
  void dispose() {
    stopListeners();
    super.dispose();
  }

  String? _handleIncomingCallsSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
    String expectedUid, {
    String? previousListenerCallId,
  }) {
    if (snapshot.docs.isEmpty) {
      final trackedCallId = previousListenerCallId;
      if (trackedCallId != null) {
        _dismissIncomingUiIfTrackedCallCancelled(trackedCallId);
      }
      return null;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    String? nextTrackedCallId;

    for (final doc in snapshot.docs) {
      final data = doc.data();
      final callId = doc.id;

      // Pertahanan lapis kedua di klien: wajib dibuat server & ditujukan ke UID aktif
      if (data['createdByServer'] != true) {
        _logCallDiag('incoming_skip_not_server_owned', {'callId': callId});
        continue;
      }

      final receiverId = (data['receiverId'] as String? ?? '').trim();
      if (receiverId.isEmpty || receiverId != expectedUid) {
        _logCallDiag('incoming_skip_receiver_mismatch', {'callId': callId});
        continue;
      }

      final senderSessionId = data['callerSessionId'] as String? ?? '';
      if (senderSessionId.isNotEmpty && senderSessionId == instanceSessionId) {
        continue;
      }

      final receiverRole = (data['receiverRole'] as String? ?? '')
          .toLowerCase();
      if (receiverRole.isNotEmpty && receiverRole != _activeRole) {
        _logCallDiag('incoming_skip_role_mismatch', {
          'callId': callId,
          'channel': AgoraConfig.formatChannelName(callId),
          'receiverRole': receiverRole,
        });
        continue;
      }

      final status = (data['status'] as String? ?? '').trim().toLowerCase();
      if (status != 'calling' || _terminalStatuses.contains(status)) {
        continue;
      }

      if (_isCallExpired(data, nowMs)) {
        _logCallDiag('incoming_skip_expired', {'callId': callId});
        continue;
      }

      nextTrackedCallId ??= callId;

      final chatId = (data['chatId'] as String? ?? '').trim();
      if (chatId.isNotEmpty) {
        _callIdToChatId[callId] = chatId;
      }

      if (!_isShowingIncomingCall) {
        _logCallDiag('incoming_from_video_calls', {
          'callId': callId,
          'channel': AgoraConfig.formatChannelName(callId),
        });
        _dispatchIncomingCallUi(callId, data);
        break;
      }
    }

    if (previousListenerCallId != null &&
        nextTrackedCallId != previousListenerCallId) {
      _dismissIncomingUiIfTrackedCallCancelled(previousListenerCallId);
    }

    return nextTrackedCallId;
  }

  void _dismissIncomingUiIfTrackedCallCancelled(String trackedCallId) {
    // Jangan tutup dialog atau ubah state jika acceptCall untuk callId ini sedang menunggu respons server.
    if (_inFlightAccepts.containsKey(trackedCallId)) {
      return;
    }

    final dismissDialog = _activeDialogDismissForCancel;
    if (dismissDialog != null) {
      dismissDialog(trackedCallId);
      return;
    }

    // Mode incomingCallHandler kustom tanpa dialog: bersihkan hanya jika callId cocok & masih ringing.
    if (_activeIncomingDialogId == null &&
        _isShowingIncomingCall &&
        _currentCallId == trackedCallId) {
      _stopIncomingRingtoneSafe();
      _isShowingIncomingCall = false;
      _currentCallId = null;
    }
  }

  /// Tangani sinyal panggilan masuk yang disalurkan melalui dokumen chats/{chatId}.callSession.
  void handleIncomingCallFromChat(Map<String, dynamic> data, String chatId) {
    final currentUid = _safeCurrentUid();
    if (currentUid == null || _activeRole.isEmpty) return;
    if (data['createdByServer'] != true) return;

    final receiverId = (data['receiverId'] as String? ?? '').trim();
    if (receiverId.isEmpty || receiverId != currentUid) return;

    final status = (data['status'] as String? ?? '').trim().toLowerCase();
    final senderSessionId = data['callerSessionId'] as String? ?? '';
    final receiverRole = (data['receiverRole'] as String? ?? '').toLowerCase();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    if (senderSessionId.isNotEmpty && senderSessionId == instanceSessionId) {
      return;
    }
    if (receiverRole.isNotEmpty && receiverRole != _activeRole) return;

    final callId = (data['callId'] as String? ?? '').trim();
    if (callId.isEmpty) return;
    _callIdToChatId[callId] = chatId;

    if (_terminalStatuses.contains(status) && _isShowingIncomingCall) {
      _stopIncomingRingtoneSafe();
      _isShowingIncomingCall = false;
      return;
    }

    if (status == 'calling' &&
        !_isCallExpired(data, nowMs) &&
        !_isShowingIncomingCall) {
      _logCallDiag('incoming_from_chats', {
        'callId': callId,
        'channel': AgoraConfig.formatChannelName(callId),
        'chatId': chatId,
      });
      _dispatchIncomingCallUi(callId, data);
    }
  }

  bool _isCallExpired(Map<String, dynamic> data, int nowMs) {
    final ringExpiresAtMs = _parseMillis(data['ringExpiresAt']);
    if (ringExpiresAtMs != null) {
      return nowMs >= ringExpiresAtMs;
    }
    final createdAtMs = _parseMillis(data['createdAt']);
    if (createdAtMs != null) {
      return (nowMs - createdAtMs).abs() > _fallbackRingWindowMs;
    }
    return false;
  }

  int? _parseMillis(Object? value) {
    if (value is Timestamp) {
      return value.millisecondsSinceEpoch;
    }
    if (value is DateTime) {
      return value.millisecondsSinceEpoch;
    }
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return null;
  }

  void _dispatchIncomingCallUi(String callId, Map<String, dynamic> data) {
    final customHandler = _incomingCallHandler;
    if (customHandler != null) {
      _isShowingIncomingCall = true;
      _currentCallId = callId;
      customHandler(callId, data);
      return;
    }
    if (!videoCallUiEnabled) {
      _stopIncomingRingtoneSafe();
      return;
    }
    _showIncomingCallUi(callId, data);
  }

  void _stopIncomingRingtoneSafe({int? forDialogToken}) {
    if (forDialogToken != null &&
        _activeIncomingRingtoneToken != forDialogToken) {
      return;
    }
    _isIncomingRingtonePlaying = false;
    _activeIncomingRingtoneToken = null;
    _incomingRingtoneStopCount += 1;
    if (_disableAudioEffects) return;
    VideoCallAudioService.instance.stopWhatsAppIncomingRingtone();
  }

  void _stopAllAudioSafe({int? forDialogToken}) {
    if (forDialogToken != null &&
        _activeIncomingRingtoneToken != forDialogToken) {
      return;
    }
    _isIncomingRingtonePlaying = false;
    _activeIncomingRingtoneToken = null;
    _incomingRingtoneStopCount += 1;
    if (_disableAudioEffects) return;
    VideoCallAudioService.instance.stopAll();
  }

  bool _tryNavigateToAcceptedCall({
    required AcceptCallResult accepted,
    required Map<String, dynamic> data,
    required bool isCallerDoctor,
    required String callerName,
    required String? callerPhoto,
  }) {
    final navState = NotificationService.navigatorKey.currentState;
    if (navState == null || !navState.mounted) {
      return false;
    }

    try {
      final customNav = _acceptedCallNavigationHandler;
      if (customNav != null) {
        customNav(accepted, data);
        return true;
      }

      navState.push(
        MaterialPageRoute(
          builder: (_) => VideoCallPage(
            callId: accepted.callId,
            isCaller: false,
            isDoctorView: _activeRole == 'doctor',
            doctorId: accepted.doctorId,
            doctorName: isCallerDoctor
                ? callerName
                : (data['doctorName'] as String? ?? 'dr. Dokter HeartCare'),
            doctorPhoto:
                (isCallerDoctor
                    ? callerPhoto
                    : (data['doctorPhoto'] as String?)) ??
                '',
            doctorSpecialty:
                data['doctorSpecialty'] as String? ??
                'Spesialis Jantung & Pembuluh Darah',
            patientId: accepted.patientId,
            patientName: !isCallerDoctor
                ? callerName
                : (data['patientName'] as String? ?? 'Pasien HeartCare'),
            patientPhoto: !isCallerDoctor
                ? callerPhoto
                : (data['patientPhoto'] as String?),
            chatId: accepted.chatId,
            gateway: _gateway,
            callService: this,
            firestore: _firestoreOverride,
            auth: _authOverride,
            engineFactory: _videoCallEngineFactory,
            permissionChecker: _videoCallPermissionChecker,
            videoViewBuilder: _videoCallViewBuilder,
            disableAudioEffects: _disableAudioEffects,
          ),
        ),
      );
      return true;
    } catch (e) {
      _logCallDiag('incoming_accept_navigation_failed', {
        'callId': accepted.callId,
        'error': e.runtimeType.toString(),
      });
      return false;
    }
  }

  Future<void> _compensateStrandedAcceptedCall(
    AcceptCallResult accepted, {
    String? fallbackChatId,
  }) async {
    final resolvedChatId = accepted.chatId.isNotEmpty
        ? accepted.chatId
        : fallbackChatId;
    try {
      await endCall(accepted.callId, chatId: resolvedChatId, reason: 'ended');
      if (_currentCallId == accepted.callId) {
        _currentCallId = null;
      }
      _logCallDiag('incoming_accept_compensated', {'callId': accepted.callId});
    } on CallGatewayException catch (e) {
      _lastLifecycleError = e;
      _logCallDiag('incoming_accept_compensation_failed', {
        'callId': accepted.callId,
        'code': e.code.name,
      });
      notifyListeners();
    } catch (_) {
      _lastLifecycleError = const CallGatewayException(
        code: CallGatewayErrorCode.unknown,
        userMessage: 'Gagal mengakhiri sesi panggilan setelah pembatalan.',
        functionName: FirebaseCallFunctionsGateway.fnEndCall,
      );
      _logCallDiag('incoming_accept_compensation_failed', {
        'callId': accepted.callId,
        'code': 'unknown',
      });
      notifyListeners();
    }
  }

  void _showIncomingCallUi(String callId, Map<String, dynamic> data) {
    final callerName = data['callerName'] as String? ?? 'Panggilan Masuk';
    final callerPhoto = data['callerPhoto'] as String?;
    final callerRole = data['callerRole'] as String? ?? 'patient';
    final isCallerDoctor = callerRole == 'doctor';

    NotificationService.triggerSystemNotification(
      title: isCallerDoctor
          ? '📞 Panggilan Video dari Dokter'
          : '📞 Panggilan Video Masuk Pasien',
      message: '$callerName memanggil Anda untuk telekonsultasi jantung...',
      isCall: true,
    );

    final context = _getValidContext();
    if (context == null) {
      _logCallDiag('incoming_skip_no_context', {
        'callId': callId,
        'channel': AgoraConfig.formatChannelName(callId),
      });
      debugPrint(
        '[CallService] Context navigator belum siap untuk menampilkan incoming call sheet, notifikasi sistem telah ditembakkan.',
      );
      return;
    }

    final dialogToken = ++_incomingDialogSeq;
    _activeIncomingDialogId = dialogToken;
    _activeIncomingRingtoneToken = dialogToken;
    _dialogCloseCauses[dialogToken] = _IncomingSheetCloseCause.none;
    _isShowingIncomingCall = true;
    _currentCallId = callId;
    _isIncomingRingtonePlaying = true;
    var didNavigate = false;
    var acceptInFlightForDialog = false;

    void clearDialogCallbacks() {
      if (_activeIncomingDialogId == dialogToken) {
        _activeIncomingDialogId = null;
        _isShowingIncomingCall = false;
        _activeDialogDismissForCancel = null;
      }
    }

    if (!_disableAudioEffects) {
      VideoCallAudioService.instance.playWhatsAppIncomingRingtone();
    }

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      pageBuilder: (ctx, anim1, anim2) {
        _activeDialogDismissForCancel = (String targetCallId) {
          if (targetCallId != callId ||
              _activeIncomingDialogId != dialogToken) {
            return;
          }
          final cause = _dialogCloseCauses[dialogToken];
          if (cause == _IncomingSheetCloseCause.accepted) {
            return;
          }
          if (cause == _IncomingSheetCloseCause.none) {
            _dialogCloseCauses[dialogToken] =
                _IncomingSheetCloseCause.callerCancelledOrExpired;
          }
          _stopIncomingRingtoneSafe(forDialogToken: dialogToken);
          clearDialogCallbacks();
          if (_currentCallId == callId) {
            _currentCallId = null;
          }
          if (ctx.mounted) {
            Navigator.of(ctx).pop();
          }
        };

        return _WhatsAppIncomingCallSheet(
          callId: callId,
          callerName: callerName,
          callerPhoto: callerPhoto,
          isCallerDoctor: isCallerDoctor,
          onAccept: (sheetContext) async {
            acceptInFlightForDialog = true;
            try {
              final accepted = await _acceptCallInternal(
                callId,
                chatId: data['chatId'] as String?,
                expectedDialogSeq: dialogToken,
              );

              _stopIncomingRingtoneSafe(forDialogToken: dialogToken);
              clearDialogCallbacks();

              final supersededByNewerSession =
                  _incomingDialogSeq != dialogToken ||
                  (_currentCallId != null && _currentCallId != accepted.callId);

              // Kondisi 5: Dialog masih mounted & sesi masih aktif saat accept berhasil.
              if (sheetContext.mounted && !supersededByNewerSession) {
                if (_dialogCloseCauses[dialogToken] ==
                    _IncomingSheetCloseCause.none) {
                  _dialogCloseCauses[dialogToken] =
                      _IncomingSheetCloseCause.accepted;
                }
                Navigator.of(sheetContext).pop();

                if (didNavigate) {
                  return true;
                }

                final navigated = _tryNavigateToAcceptedCall(
                  accepted: accepted,
                  data: data,
                  isCallerDoctor: isCallerDoctor,
                  callerName: callerName,
                  callerPhoto: callerPhoto,
                );
                if (navigated) {
                  didNavigate = true;
                  return true;
                }

                await _compensateStrandedAcceptedCall(
                  accepted,
                  fallbackChatId: data['chatId'] as String?,
                );
                return false;
              }

              // Sesi sudah tergantikan sesi baru: jangan timpa sesi baru & kompensasi sesi lama.
              if (supersededByNewerSession) {
                await _compensateStrandedAcceptedCall(
                  accepted,
                  fallbackChatId: data['chatId'] as String?,
                );
                return false;
              }

              // Kondisi C: Accept berhasil tetapi dialog sudah tidak mounted.
              final cause = _dialogCloseCauses[dialogToken];
              if (cause == _IncomingSheetCloseCause.explicitRejectCancel ||
                  cause == _IncomingSheetCloseCause.callerCancelledOrExpired) {
                await _compensateStrandedAcceptedCall(
                  accepted,
                  fallbackChatId: data['chatId'] as String?,
                );
                return false;
              }

              // Kondisi A: Dialog ditutup eksternal -> pulihkan UI melalui navigatorKey.
              if (!didNavigate) {
                final recovered = _tryNavigateToAcceptedCall(
                  accepted: accepted,
                  data: data,
                  isCallerDoctor: isCallerDoctor,
                  callerName: callerName,
                  callerPhoto: callerPhoto,
                );
                if (recovered) {
                  didNavigate = true;
                  return true;
                }
              }

              // Navigator tidak tersedia atau gagal -> kompensasi endCall.
              if (!didNavigate) {
                await _compensateStrandedAcceptedCall(
                  accepted,
                  fallbackChatId: data['chatId'] as String?,
                );
              }
              return false;
            } on CallGatewayException catch (e) {
              _lastLifecycleError = e;
              if (sheetContext.mounted) {
                _isShowingIncomingCall = _activeIncomingDialogId == dialogToken;
                _showSafeIncomingCallError(sheetContext, e.userMessage);
              } else if (_activeIncomingDialogId == dialogToken) {
                clearDialogCallbacks();
              }
              return false;
            } catch (_) {
              _lastLifecycleError = const CallGatewayException(
                code: CallGatewayErrorCode.unknown,
                userMessage: 'Gagal menerima panggilan. Silakan coba lagi.',
                functionName: FirebaseCallFunctionsGateway.fnAcceptCall,
              );
              if (sheetContext.mounted) {
                _isShowingIncomingCall = _activeIncomingDialogId == dialogToken;
                _showSafeIncomingCallError(
                  sheetContext,
                  'Gagal menerima panggilan. Silakan coba lagi.',
                );
              } else if (_activeIncomingDialogId == dialogToken) {
                clearDialogCallbacks();
              }
              return false;
            } finally {
              acceptInFlightForDialog = false;
              if (!sheetContext.mounted) {
                _dialogCloseCauses.remove(dialogToken);
              }
            }
          },
          onReject: () {
            if (_dialogCloseCauses[dialogToken] ==
                _IncomingSheetCloseCause.none) {
              _dialogCloseCauses[dialogToken] =
                  _IncomingSheetCloseCause.explicitRejectCancel;
            }
            _stopIncomingRingtoneSafe(forDialogToken: dialogToken);
            clearDialogCallbacks();
            if (ctx.mounted) {
              Navigator.of(ctx).pop();
            }
            unawaited(
              rejectCall(callId, chatId: data['chatId'] as String?).then<void>(
                (_) {},
                onError: (Object error, StackTrace _) {
                  if (error is CallGatewayException) {
                    _lastLifecycleError = error;
                    _logCallDiag('incoming_reject_failed', {
                      'callId': callId,
                      'code': error.code.name,
                    });
                  } else {
                    _lastLifecycleError = const CallGatewayException(
                      code: CallGatewayErrorCode.unknown,
                      userMessage: 'Gagal menolak panggilan.',
                      functionName: FirebaseCallFunctionsGateway.fnEndCall,
                    );
                    _logCallDiag('incoming_reject_failed', {
                      'callId': callId,
                      'code': 'unknown',
                    });
                  }
                  notifyListeners();
                },
              ),
            );
          },
          onDisposed: () {
            if (_dialogCloseCauses[dialogToken] ==
                _IncomingSheetCloseCause.none) {
              _dialogCloseCauses[dialogToken] =
                  _IncomingSheetCloseCause.externalDismiss;
            }
            _stopIncomingRingtoneSafe(forDialogToken: dialogToken);
            clearDialogCallbacks();
          },
        );
      },
    ).whenComplete(() {
      if (_dialogCloseCauses[dialogToken] == _IncomingSheetCloseCause.none) {
        _dialogCloseCauses[dialogToken] =
            _IncomingSheetCloseCause.externalDismiss;
      }
      _stopIncomingRingtoneSafe(forDialogToken: dialogToken);
      clearDialogCallbacks();
      if (!acceptInFlightForDialog) {
        _dialogCloseCauses.remove(dialogToken);
      }
    });
  }

  void _showSafeIncomingCallError(BuildContext sheetContext, String message) {
    if (!sheetContext.mounted) return;
    final fallbackCtx = _getValidContext();
    final messenger =
        ScaffoldMessenger.maybeOf(sheetContext) ??
        ((fallbackCtx != null && fallbackCtx.mounted)
            ? ScaffoldMessenger.maybeOf(fallbackCtx)
            : null);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFE11D48),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Menentukan `targetUserId` dari akun Auth aktif dan parameter penerima
  /// tanpa pernah mengirim identitas caller buatan klien sebagai otoritas.
  String _resolveTargetUserId({
    required String currentUid,
    required String callerRole,
    String? doctorId,
    String? patientId,
  }) {
    final cleanDoctorId = (doctorId ?? '').trim();
    final cleanPatientId = (patientId ?? '').trim();
    final normalizedRole = callerRole.trim().toLowerCase();

    if (normalizedRole == 'doctor') {
      return cleanPatientId;
    }
    if (normalizedRole == 'patient') {
      return cleanDoctorId;
    }

    if (cleanDoctorId.isNotEmpty && cleanDoctorId != currentUid) {
      return cleanDoctorId;
    }
    if (cleanPatientId.isNotEmpty && cleanPatientId != currentUid) {
      return cleanPatientId;
    }
    return '';
  }

  /// Membuat sesi panggilan baru melalui Firebase Callable `createCallSession`.
  /// Tidak menulis langsung ke `video_calls` atau `chats.callSession`.
  Future<String> createCallSession({
    required String callerName,
    String? callerPhoto,
    required String callerRole,
    required String receiverRole,
    String? doctorId,
    String? doctorName,
    String? doctorPhoto,
    String? doctorSpecialty,
    String? patientId,
    String? patientName,
    String? patientPhoto,
    String? chatId,
  }) async {
    final currentUid = _safeCurrentUid();
    if (currentUid == null) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.unauthenticated,
        userMessage: 'Sesi login Anda telah berakhir. Silakan masuk kembali sebelum memulai panggilan.',
        functionName: FirebaseCallFunctionsGateway.fnCreateCallSession,
      );
    }

    final targetUserId = _resolveTargetUserId(
      currentUid: currentUid,
      callerRole: callerRole,
      doctorId: doctorId,
      patientId: patientId,
    );

    if (targetUserId.isEmpty || targetUserId == currentUid) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID tujuan panggilan tidak valid.',
        functionName: FirebaseCallFunctionsGateway.fnCreateCallSession,
      );
    }

    final existingCreate = _inFlightCreateFuture;
    if (existingCreate != null) {
      if (_inFlightCreateTargetUid == targetUserId) {
        _logCallDiag('create_call_coalesced_double_tap', {
          'targetUserId': targetUserId,
        });
        return existingCreate;
      }
      throw const CallGatewayException(
        code: CallGatewayErrorCode.failedPrecondition,
        userMessage: 'Permintaan panggilan lain sedang diproses.',
        functionName: FirebaseCallFunctionsGateway.fnCreateCallSession,
      );
    }

    final cleanChatId = (chatId ?? '').trim();
    final future = () async {
      final result = await _gateway.createCallSession(
        targetUserId: targetUserId,
        chatId: cleanChatId.isEmpty ? null : cleanChatId,
        callerSessionId: instanceSessionId,
      );

      _currentCallId = result.callId;
      _latestCallSession = result;
      _callIdToChatId[result.callId] = result.chatId;

      _logCallDiag('create_call_session', {
        'callId': result.callId,
        'channel': result.channelName,
        'callerRole': result.callerRole,
        'receiverRole': result.receiverRole,
        'chatId': result.chatId,
        'status': result.status,
      });

      notifyListeners();
      return result.callId;
    }();

    _inFlightCreateFuture = future;
    _inFlightCreateTargetUid = targetUserId;

    try {
      return await future;
    } finally {
      if (identical(_inFlightCreateFuture, future)) {
        _inFlightCreateFuture = null;
        _inFlightCreateTargetUid = null;
      }
    }
  }

  /// Menerima panggilan masuk melalui Firebase Callable `acceptCall`.
  Future<AcceptCallResult> acceptCall(String callId, {String? chatId}) {
    return _acceptCallInternal(callId, chatId: chatId);
  }

  Future<AcceptCallResult> _acceptCallInternal(
    String callId, {
    String? chatId,
    int? expectedDialogSeq,
  }) async {
    final cleanCallId = callId.trim();
    if (cleanCallId.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID panggilan tidak valid.',
        functionName: FirebaseCallFunctionsGateway.fnAcceptCall,
      );
    }

    final currentUid = _safeCurrentUid();
    if (currentUid == null) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.unauthenticated,
        userMessage: 'Sesi login Anda telah berakhir. Silakan masuk kembali untuk menerima panggilan.',
        functionName: FirebaseCallFunctionsGateway.fnAcceptCall,
      );
    }

    final existing = _inFlightAccepts[cleanCallId];
    if (existing != null) {
      _logCallDiag('accept_call_coalesced', {'callId': cleanCallId});
      return existing;
    }

    final startDialogSeq = expectedDialogSeq ?? _incomingDialogSeq;
    final future = () async {
      final result = await _gateway.acceptCall(callId: cleanCallId);

      // Jangan timpa _currentCallId apabila sesi baru (dialog / outgoing) sudah mengambil alih.
      final supersededByNewerDialog = _incomingDialogSeq != startDialogSeq;
      final replacedByDifferentCall =
          _currentCallId != null && _currentCallId != result.callId;
      if (!supersededByNewerDialog && !replacedByDifferentCall) {
        _currentCallId = result.callId;
      } else {
        _logCallDiag('accept_call_superseded', {
          'callId': result.callId,
          'activeCallId': _currentCallId,
        });
      }

      if (result.chatId.isNotEmpty) {
        _callIdToChatId[result.callId] = result.chatId;
      } else if (chatId != null && chatId.trim().isNotEmpty) {
        _callIdToChatId[cleanCallId] = chatId.trim();
      }

      _logCallDiag('accept_call', {
        'callId': result.callId,
        'channel': result.channelName,
        'chatId': result.chatId,
        'status': result.status,
      });
      notifyListeners();
      return result;
    }();

    _inFlightAccepts[cleanCallId] = future;

    try {
      return await future;
    } finally {
      if (identical(_inFlightAccepts[cleanCallId], future)) {
        _inFlightAccepts.remove(cleanCallId);
      }
    }
  }

  /// Menolak panggilan masuk melalui Firebase Callable `endCall` (reason: 'rejected').
  Future<EndCallResult> rejectCall(String callId, {String? chatId}) async {
    final cleanCallId = callId.trim();
    final activeDialog = _activeIncomingDialogId;
    if (activeDialog != null && _currentCallId == cleanCallId) {
      if (_dialogCloseCauses[activeDialog] == _IncomingSheetCloseCause.none) {
        _dialogCloseCauses[activeDialog] =
            _IncomingSheetCloseCause.explicitRejectCancel;
      }
      _stopIncomingRingtoneSafe(forDialogToken: activeDialog);
      _activeIncomingDialogId = null;
      _activeDialogDismissForCancel = null;
      _isShowingIncomingCall = false;
    } else if (_currentCallId == null || _currentCallId == cleanCallId) {
      _stopAllAudioSafe();
      if (_activeIncomingDialogId == null) {
        _isShowingIncomingCall = false;
      }
    }
    return _invokeEndCall(cleanCallId, chatId: chatId, reason: 'rejected');
  }

  /// Mengakhiri panggilan melalui Firebase Callable `endCall`.
  Future<EndCallResult> endCall(
    String callId, {
    String? chatId,
    String? reason,
  }) async {
    final cleanCallId = callId.trim();
    if (_currentCallId == null || _currentCallId == cleanCallId) {
      _stopAllAudioSafe();
      if (_activeIncomingDialogId == null) {
        _isShowingIncomingCall = false;
      }
    }
    return _invokeEndCall(cleanCallId, chatId: chatId, reason: reason);
  }

  Future<EndCallResult> _invokeEndCall(
    String callId, {
    String? chatId,
    String? reason,
  }) async {
    final cleanCallId = callId.trim();
    if (cleanCallId.isEmpty) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.invalidArgument,
        userMessage: 'ID panggilan tidak valid.',
        functionName: FirebaseCallFunctionsGateway.fnEndCall,
      );
    }

    final currentUid = _safeCurrentUid();
    if (currentUid == null) {
      throw const CallGatewayException(
        code: CallGatewayErrorCode.unauthenticated,
        userMessage: 'Sesi login Anda telah berakhir. Tidak dapat memperbarui status panggilan.',
        functionName: FirebaseCallFunctionsGateway.fnEndCall,
      );
    }

    final cleanReason = (reason ?? '').trim();
    final existing = _inFlightEnds[cleanCallId];
    if (existing != null &&
        (cleanReason.isEmpty || existing.reasonKey == cleanReason)) {
      _logCallDiag('end_call_coalesced', {'callId': cleanCallId});
      return existing.future;
    }

    late final _InFlightEndEntry entry;
    final future = () async {
      if (existing != null) {
        _logCallDiag('end_call_serialized_wait', {
          'callId': cleanCallId,
          'prevReason': existing.reasonKey,
          'nextReason': cleanReason,
        });
        try {
          await existing.future;
        } catch (_) {
          // Request sebelumnya (mis. reject) gagal; kompensasi / reason baru tetap dijalankan.
        }
      }

      final result = await _gateway.endCall(
        callId: cleanCallId,
        reason: reason,
      );
      if (identical(_inFlightEnds[cleanCallId], entry) &&
          _currentCallId == cleanCallId) {
        _currentCallId = null;
      }
      if (result.chatId.isNotEmpty) {
        _callIdToChatId[cleanCallId] = result.chatId;
      } else if (chatId != null && chatId.trim().isNotEmpty) {
        _callIdToChatId[cleanCallId] = chatId.trim();
      }

      _logCallDiag('end_call', {
        'callId': result.callId,
        'channel': result.channelName,
        'status': result.status,
        'alreadyEnded': result.alreadyEnded,
      });
      notifyListeners();
      return result;
    }();

    entry = _InFlightEndEntry(reasonKey: cleanReason, future: future);
    _inFlightEnds[cleanCallId] = entry;

    try {
      return await future;
    } finally {
      if (identical(_inFlightEnds[cleanCallId], entry)) {
        _inFlightEnds.remove(cleanCallId);
      }
    }
  }

  BuildContext? _getValidContext() {
    return NotificationService.navigatorKey.currentContext ??
        NotificationService.navigatorKey.currentState?.context;
  }
}

/// Tampilan Panggilan Video Masuk gaya WhatsApp (WhatsApp Incoming Video Call Screen)
class _WhatsAppIncomingCallSheet extends StatefulWidget {
  final String callId;
  final String callerName;
  final String? callerPhoto;
  final bool isCallerDoctor;
  final Future<bool> Function(BuildContext sheetContext) onAccept;
  final VoidCallback onReject;
  final VoidCallback onDisposed;

  const _WhatsAppIncomingCallSheet({
    required this.callId,
    required this.callerName,
    this.callerPhoto,
    required this.isCallerDoctor,
    required this.onAccept,
    required this.onReject,
    required this.onDisposed,
  });

  @override
  State<_WhatsAppIncomingCallSheet> createState() =>
      _WhatsAppIncomingCallSheetState();
}

class _WhatsAppIncomingCallSheetState extends State<_WhatsAppIncomingCallSheet>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  bool _isSubmittingAccept = false;
  bool _isSubmittingReject = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  Future<void> _handleAcceptTap() async {
    if (_isSubmittingAccept || _isSubmittingReject) return;
    setState(() {
      _isSubmittingAccept = true;
    });

    var accepted = false;
    try {
      accepted = await widget.onAccept(context);
    } finally {
      if (mounted && !accepted && !_isSubmittingReject) {
        setState(() {
          _isSubmittingAccept = false;
        });
      }
    }
  }

  void _handleRejectTap() {
    if (_isSubmittingReject) return;
    setState(() {
      _isSubmittingReject = true;
    });
    widget.onReject();
  }

  @override
  void dispose() {
    widget.onDisposed();
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF075E54).withValues(alpha: 0.94),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            children: [
              // Header WhatsApp Telekonsultasi
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.videocam_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Text(
                          "Panggilan Video Masuk • HeartCare",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 36),

              // Nama Penelepon
              Text(
                widget.callerName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.isCallerDoctor
                    ? "Dokter Spesialis Jantung Sedang Menghubungi Anda..."
                    : "Pasien Menghubungi untuk Sesi Telekonsultasi Langsung...",
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 13.5,
                ),
              ),

              const Spacer(),

              // Foto Profil Bergelombang (Pulsing WhatsApp Avatar)
              AnimatedBuilder(
                animation: _animController,
                builder: (context, child) {
                  final scale = 1.0 + (_animController.value * 0.12);
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 170 * scale,
                        height: 170 * scale,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF25D366).withValues(
                            alpha: 0.25 * (1.0 - _animController.value),
                          ),
                        ),
                      ),
                      Container(
                        width: 140,
                        height: 140,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF25D366),
                            width: 3.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF25D366)
                                  .withValues(alpha: 0.4),
                              blurRadius: 20,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: widget.isCallerDoctor
                            ? DoctorService.buildDoctorImage(
                                widget.callerPhoto,
                                width: 140,
                                height: 140,
                                fit: BoxFit.cover,
                              )
                            : ProfileService.buildPatientImage(
                                widget.callerPhoto,
                                width: 140,
                                height: 140,
                              ),
                      ),
                    ],
                  );
                },
              ),

              const Spacer(),

              // Tombol Terima & Tolak Bergaya WhatsApp
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Tombol Tolak (Merah)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: _isSubmittingReject ? null : _handleRejectTap,
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFE11D48),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x66E11D48),
                                blurRadius: 14,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.call_end_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        "Tolak",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),

                  // Tombol Terima (Hijau WhatsApp)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: _isSubmittingAccept ? null : _handleAcceptTap,
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF25D366),
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x6625D366),
                                blurRadius: 16,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.videocam_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        "Terima",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
