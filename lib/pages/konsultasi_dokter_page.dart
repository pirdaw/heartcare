import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:heartcare/pages/Skrining/screening_input_page.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:heartcare/pages/riwayat_model.dart';
import 'package:heartcare/services/theme_service.dart';

import '../services/profile_service.dart';
import '../services/user_profile_service.dart';
import '../services/chat_service.dart';
import '../services/booking_service.dart';
import '../services/doctor_service.dart';
import '../services/notification_service.dart';
import '../services/call_service.dart';
import 'video_call_page.dart';
import '../services/chat_notification_service.dart';
import '../services/reminder_notification_service.dart';
import '../widgets/chat_notification_sheet.dart';
import '../widgets/heartcare_bottom_nav_bar.dart';

class ChatItem {
  final String message;
  final String time;
  final bool isDoctor;
  final String? attachmentType;
  final String? imagePath;

  ChatItem({
    required this.message,
    required this.time,
    required this.isDoctor,
    this.attachmentType,
    this.imagePath,
  });
}

class KonsultasiDokterPage extends StatefulWidget {
  final String doctorName;
  final String doctorPhoto;
  final String doctorSpecialty;
  final String? doctorId;
  final String? chatId;
  final String? bookingId;
  final bool isDoctorView;
  final String? patientName;
  final String? patientPhoto;
  final String? patientId;
  final ScreeningData? initialScreeningData;
  final HeartRiskResult? initialRiskResult;
  final ChatService? chatService;
  final DateTime Function()? nowProvider;

  const KonsultasiDokterPage({
    super.key,
    this.doctorName = 'Dokter Spesialis Jantung',
    this.doctorPhoto = '',
    this.doctorSpecialty = 'Spesialis Jantung',
    this.doctorId,
    this.chatId,
    this.bookingId,
    this.isDoctorView = false,
    this.patientName,
    this.patientPhoto,
    this.patientId,
    this.initialScreeningData,
    this.initialRiskResult,
    this.chatService,
    this.nowProvider,
  });

  @override
  State<KonsultasiDokterPage> createState() => _KonsultasiDokterPageState();
}

class _KonsultasiDokterPageState extends State<KonsultasiDokterPage> {
  final TextEditingController messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String? _activeChatId;
  String? _patientPhoto;
  String? _patientName;
  bool _isLoadingChat = false;
  final bool _isDoctorTyping = false;
  bool _hasSharedInitialScreening = false;
  final List<ChatMessage> _optimisticMessages = [];
  String selectedReminder = "1 hari sebelumnya";
  StreamSubscription? _doctorStatusSub;
  StreamSubscription<ChatRoom?>? _chatRoomSub;
  Stream<List<ChatMessage>>? _messagesStream;
  String? _messagesStreamChatId;
  String? _watchedRoomChatId;
  int _lastAutoScrolledMessageCount = 0;
  Timer? _sessionBoundaryTimer;
  Timer? _botReplyTimer;
  ChatRoom? _currentRoom;
  bool _isDoctorOnline = true;
  final ImagePicker _picker = ImagePicker();
  String? _resolvedPatientPhoto;

  ChatService get _chatService => widget.chatService ?? ChatService.instance;
  DateTime get _currentNow => widget.nowProvider?.call() ?? DateTime.now();

  Stream<List<ChatMessage>> _ensureMessagesStream(String chatId) {
    final cleanId = chatId.trim();
    if (cleanId.isEmpty) return const Stream.empty();
    if (_messagesStream != null && _messagesStreamChatId == cleanId) {
      return _messagesStream!;
    }
    _messagesStreamChatId = cleanId;
    _messagesStream = _chatService.getMessagesStream(cleanId);
    return _messagesStream!;
  }

  static bool _hasRoomMetadataChanged(ChatRoom? prev, ChatRoom? next) {
    if (identical(prev, next)) return false;
    if (prev == null || next == null) return prev != next;
    return prev.id != next.id ||
        prev.bookingId != next.bookingId ||
        prev.status != next.status ||
        prev.startAt != next.startAt ||
        prev.endAt != next.endAt ||
        prev.patientId != next.patientId ||
        prev.doctorId != next.doctorId ||
        prev.patientName != next.patientName ||
        prev.patientPhoto != next.patientPhoto ||
        prev.lastMessage != next.lastMessage ||
        prev.lastSenderRole != next.lastSenderRole ||
        prev.unreadCountDoctor != next.unreadCountDoctor ||
        prev.unreadCountPatient != next.unreadCountPatient;
  }

  ChatSessionValidationResult _evaluateSessionValidation() {
    final chatId = (_activeChatId ?? widget.chatId ?? '').trim();
    if (chatId.isEmpty) {
      return const ChatSessionValidationResult(
        state: ChatSessionAccessState.unrestricted,
        canRead: true,
        canSend: true,
        reason: '',
      );
    }
    return _chatService.validateChatSessionAccess(
      chatId: chatId,
      room: _currentRoom ?? _chatService.getRoomById(chatId),
      senderRole: widget.isDoctorView ? 'doctor' : 'patient',
      patientId: widget.patientId,
      doctorId: widget.doctorId,
      bookingId: widget.bookingId,
      now: _currentNow,
    );
  }

  void _watchCurrentChatRoom({bool force = false}) {
    final chatId = (_activeChatId ?? '').trim();
    if (chatId.isEmpty) return;
    if (!force && _watchedRoomChatId == chatId && _chatRoomSub != null) {
      return;
    }

    _chatRoomSub?.cancel();
    _watchedRoomChatId = chatId;
    _chatRoomSub = _chatService.watchChatRoom(chatId).listen((room) {
      if (!mounted) return;
      if (_hasRoomMetadataChanged(_currentRoom, room)) {
        setState(() {
          _currentRoom = room;
        });
      }
      _scheduleSessionBoundaryTimer(_evaluateSessionValidation());
    }, onError: (_) {});

    _scheduleSessionBoundaryTimer(_evaluateSessionValidation());
  }

  void _scheduleSessionBoundaryTimer(ChatSessionValidationResult validation) {
    _sessionBoundaryTimer?.cancel();
    if (widget.nowProvider != null) return;

    final now = DateTime.now();
    DateTime? nextBoundary;
    if (validation.startAt != null && now.isBefore(validation.startAt!)) {
      nextBoundary = validation.startAt;
    } else if (validation.endAt != null && now.isBefore(validation.endAt!)) {
      nextBoundary = validation.endAt;
    }
    if (nextBoundary == null) return;

    final wait = nextBoundary.difference(now) + const Duration(seconds: 1);
    if (wait <= Duration.zero || wait > const Duration(hours: 24)) return;

    _sessionBoundaryTimer = Timer(wait, () {
      if (!mounted) return;
      setState(() {});
      _scheduleSessionBoundaryTimer(_evaluateSessionValidation());
    });
  }

  @override
  void initState() {
    super.initState();
_resolvedPatientPhoto = widget.patientPhoto;

if (widget.isDoctorView &&
    (_resolvedPatientPhoto == null || _resolvedPatientPhoto!.isEmpty)) {
  _loadPatientPhotoIfAvailable();
}

// Mengatur role pengguna dari versi Valent
_chatService.setActiveRole(
  widget.isDoctorView ? 'doctor' : 'patient',
);

    _patientPhoto = widget.patientPhoto;
    _patientName = widget.patientName;

    if (!widget.isDoctorView) {
      UserProfileData? profile;
      try {
        profile = UserProfileService.instance.currentProfile;
      } catch (_) {}
      if (_patientPhoto == null || _patientPhoto!.isEmpty) {
        _patientPhoto = (profile != null && profile.fotoProfil.isNotEmpty)
            ? profile.fotoProfil
            : ProfileService.instance.currentImagePath;
      }
      if (_patientName == null || _patientName!.isEmpty) {
        _patientName = (profile != null && profile.nama.isNotEmpty)
            ? profile.nama
            : 'Pasien HeartCare';
      }
    } else if (widget.patientId != null && widget.patientId!.isNotEmpty) {
      if (_patientPhoto == null || _patientPhoto!.isEmpty) {
        ProfileService.fetchPatientPhotoFromFirestore(widget.patientId!);
      }
    }
    _listenDoctorOnlineStatus();
    // Pre-komputasi activeChatId secara instan pada frame pertama
    if (widget.chatId != null && widget.chatId!.isNotEmpty) {
      _activeChatId = widget.chatId;
    } else {
      UserProfileData? profile;
      try {
        profile = UserProfileService.instance.currentProfile;
      } catch (_) {}
      String? currentUid;
      try {
        currentUid = FirebaseAuth.instance.currentUser?.uid;
      } catch (_) {}
      final patientId =
          widget.patientId ??
          currentUid ??
          ((profile != null && profile.nama.isNotEmpty)
              ? profile.nama
                    .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_')
                    .toLowerCase()
              : 'patient_user');
      final doctorId = widget.doctorId ?? widget.doctorName;
      _activeChatId = _chatService.computeChatId(
        patientId: patientId,
        doctorId: doctorId,
      );
    }

    // Mengatur ruang chat aktif dengan chatId deterministik yang sudah terkomputasi
    ChatNotificationService.instance.setActiveChatRoom(
      doctorName: widget.doctorName,
      isDoctorView: widget.isDoctorView,
      patientId: widget.patientId,
      patientName: _patientName ?? widget.patientName,
      chatId: _activeChatId,
    );

    ChatNotificationService.instance.markAsRead(
      widget.doctorName,
      viewerRole: widget.isDoctorView
          ? ChatSenderRole.doctor
          : ChatSenderRole.patient,
      patientId: widget.patientId,
      patientName: _patientName ?? widget.patientName,
      doctorId: widget.doctorId,
      chatId: _activeChatId,
    );
    ChatNotificationService.instance.currentActiveDoctorRoom =
        widget.doctorName;
    _currentRoom = _chatService.getRoomById(_activeChatId);
    if (_activeChatId != null && _activeChatId!.isNotEmpty) {
      _ensureMessagesStream(_activeChatId!);
    }
    _isLoadingChat = false;
    _watchCurrentChatRoom();
    _initChat();
  }

  @override
  void didUpdateWidget(covariant KonsultasiDokterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chatChanged = widget.chatId != oldWidget.chatId ||
        widget.chatService != oldWidget.chatService;
    if (chatChanged) {
      final nextChatId = (widget.chatId ?? _activeChatId ?? '').trim();
      _activeChatId = nextChatId.isNotEmpty ? nextChatId : _activeChatId;
      _messagesStream = null;
      _messagesStreamChatId = null;
      _lastAutoScrolledMessageCount = 0;
      if (_activeChatId != null && _activeChatId!.isNotEmpty) {
        _ensureMessagesStream(_activeChatId!);
        _watchCurrentChatRoom(force: true);
      }
    }
  }

  Future<void> _loadPatientPhotoIfAvailable() async {
    final room = _chatService.getRoomById(_activeChatId ?? widget.chatId);
    if (room != null && room.patientPhoto.isNotEmpty) {
      if (mounted) {
        setState(() {
          _resolvedPatientPhoto = room.patientPhoto;
        });
      }
      return;
    }

    final bookingPhoto = BookingService.instance
        .getBookingForChat(
          (_activeChatId ?? widget.chatId ?? '').trim(),
          bookingId: widget.bookingId,
        )
        ?.patientPhoto;
    if (bookingPhoto != null && bookingPhoto.isNotEmpty) {
      if (mounted) {
        setState(() {
          _resolvedPatientPhoto = bookingPhoto;
        });
      }
      return;
    }

    if (widget.patientId != null && widget.patientId!.isNotEmpty) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(widget.patientId)
            .get();
        if (doc.exists && mounted) {
          final photo = doc.data()?['fotoProfil'] as String?;
          if (photo != null && photo.isNotEmpty) {
            setState(() {
              _resolvedPatientPhoto = photo;
            });
          }
        }
      } catch (_) {}
    }
  }

  Future<void> _initChat() async {
    try {
      if (widget.chatId != null && widget.chatId!.isNotEmpty) {
        _activeChatId = widget.chatId;
        final cached = _chatService.getCachedRooms();
        for (final r in cached) {
          if (r.id == widget.chatId) {
            if ((_patientPhoto == null || _patientPhoto!.isEmpty) &&
                r.patientPhoto.isNotEmpty) {
              _patientPhoto = r.patientPhoto;
            }
            if ((_patientName == null || _patientName!.isEmpty) &&
                r.patientName.isNotEmpty) {
              _patientName = r.patientName;
            }
            _currentRoom ??= r;
            break;
          }
        }
        final fetched = await _chatService.fetchChatRoom(widget.chatId!);
        if (fetched != null && mounted) {
          _currentRoom = fetched;
        }
      } else {
        final profile = UserProfileService.instance.currentProfile;
        final resolvedId = await _chatService
            .getOrCreateChatRoom(
              doctorName: widget.doctorName,
              doctorPhoto: widget.doctorPhoto,
              doctorSpecialty: widget.doctorSpecialty,
              doctorId: widget.doctorId,
              patientId: widget.patientId,
              patientName:
                  widget.patientName ??
                  (profile.nama.isNotEmpty ? profile.nama : 'Pasien HeartCare'),
              patientPhoto:
                  _patientPhoto ??
                  widget.patientPhoto ??
                  (profile.fotoProfil.isNotEmpty
                      ? profile.fotoProfil
                      : (ProfileService.instance.currentImagePath ?? '')),
            )
            .timeout(
              const Duration(seconds: 2),
              onTimeout: () => _activeChatId ?? 'chat_patient_doctor',
            );
        _activeChatId = resolvedId;
        _currentRoom =
            _chatService.getRoomById(resolvedId) ??
            await _chatService.fetchChatRoom(resolvedId);
      }

      if (_activeChatId != null && _activeChatId!.isNotEmpty) {
        _ensureMessagesStream(_activeChatId!);
        _watchCurrentChatRoom();
        _chatService
            .markMessagesAsRead(
              _activeChatId!,
              widget.isDoctorView ? 'doctor' : 'patient',
            )
            .catchError((_) {});
      }
    } catch (e) {
      debugPrint('[KonsultasiDokterPage] _initChat error: $e');
    } finally {
      if (mounted) {
        if (_isLoadingChat) {
          setState(() {
            _isLoadingChat = false;
          });
        }
      }
    }
  }

  void _listenDoctorOnlineStatus() {
    if (widget.isDoctorView) return;

    final docId = widget.doctorId;
    if (docId != null && docId.isNotEmpty) {
      try {
        _doctorStatusSub = FirebaseFirestore.instance
            .collection('doctors')
            .doc(docId)
            .snapshots()
            .listen((snap) {
              if (snap.exists && snap.data() != null) {
                final isOnline = snap.data()!['isOnline'] as bool? ?? true;
                if (mounted && _isDoctorOnline != isOnline) {
                  setState(() {
                    _isDoctorOnline = isOnline;
                  });
                }
              }
            }, onError: (_) {});
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    ChatNotificationService.instance.currentActiveDoctorRoom = null;
    _doctorStatusSub?.cancel();
    _chatRoomSub?.cancel();
    _chatRoomSub = null;
    _watchedRoomChatId = null;
    _messagesStream = null;
    _messagesStreamChatId = null;
    _sessionBoundaryTimer?.cancel();
    _botReplyTimer?.cancel();
    messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // ==========================================================
  // WARNA SESUAI DESAIN
  // ==========================================================

  static const Color primaryBlue = Color(0xFF0284C7);
  static const Color lightBlue = Color(0xFFE0F2FE);
  static const Color onlineGreen = Color(0xFF10B981);

  // ==========================================================
  // LOGIKA NAVIGASI KEMBALI
  // ==========================================================

  void _backToHome() {
    Navigator.pop(context);
  }

  // ==========================================================
  // LOGIKA CHAT INTERAKTIF
  // ==========================================================

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = messageController.text.trim();
    if (text.isEmpty) return;

    if (_activeChatId == null) {
      await _initChat();
    }

    if (_activeChatId == null) return;

    final isSendingDoctor = widget.isDoctorView;
    final senderRole = isSendingDoctor ? 'doctor' : 'patient';

    final sessionCheck = await _chatService.fetchAndValidateChatSessionAccess(
      chatId: _activeChatId!,
      bookingId: widget.bookingId,
      senderRole: senderRole,
      patientId: widget.patientId,
      doctorId: widget.doctorId,
      now: _currentNow,
    );
    if (!sessionCheck.canSend) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sessionCheck.reason),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    messageController.clear();

    String resolvedPatientName = widget.patientName ?? 'Pasien';
    UserProfileData? profile;
    try {
      profile = UserProfileService.instance.currentProfile;
      if (profile.nama.isNotEmpty && widget.patientName == null) {
        resolvedPatientName = profile.nama;
      }
    } catch (_) {}
    final senderName = isSendingDoctor
        ? widget.doctorName
        : resolvedPatientName;

    // Periksa apakah ini adalah pesan pertama pasien kepada dokter tersebut
    bool isFirstChatWithDoctor = false;
    if (!isSendingDoctor) {
      final alreadyReplied = await _chatService.hasInitialBotReplied(
        chatId: _activeChatId!,
        patientId: widget.patientId,
        doctorId: widget.doctorId,
        doctorName: widget.doctorName,
      );
      if (!alreadyReplied) {
        isFirstChatWithDoctor = true;
        // Tandai langsung agar pesan balasan berikutnya tidak memicu balasan bot lagi
        await _chatService.markInitialBotReplied(
          chatId: _activeChatId!,
          patientId: widget.patientId,
          doctorId: widget.doctorId,
          doctorName: widget.doctorName,
        );
      }
    }

    final now = _currentNow;
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}";

    final optMsg = ChatMessage(
      id: 'opt_${now.millisecondsSinceEpoch}',
      senderId: isSendingDoctor ? 'doctor' : 'patient',
      senderRole: senderRole,
      senderName: senderName,
      message: text,
      timestamp: now,
      timeFormatted: timeStr,
      isRead: false,
    );

    setState(() {
      _optimisticMessages.add(optMsg);
    });
    _scrollToBottom();

    final success = await _chatService.sendMessage(
      chatId: _activeChatId!,
      message: text,
      senderRole: senderRole,
      senderName: senderName,
      patientId: widget.patientId,
      patientName:
          _patientName ??
          widget.patientName ??
          ((profile != null && profile.nama.isNotEmpty)
              ? profile.nama
              : resolvedPatientName),
      patientPhoto:
          _patientPhoto ??
          widget.patientPhoto ??
          ((profile != null && profile.fotoProfil.isNotEmpty)
              ? profile.fotoProfil
              : ProfileService.instance.currentImagePath),
      doctorId: widget.doctorId,
      doctorName: widget.doctorName,
      bookingId: widget.bookingId,
      nowOverride: _currentNow,
    );

    // Pesan bot sambutan otomatis HANYA terkirim jika pasien pertama kali chat dokter tersebut
    // dan sesi chat masih dalam rentang aktif.
    if (!isSendingDoctor && isFirstChatWithDoctor) {
      _botReplyTimer?.cancel();
      _botReplyTimer = Timer(const Duration(milliseconds: 2500), () async {
        if (!mounted || _activeChatId == null) return;
        if (!_evaluateSessionValidation().canSend) return;
        final replyText = ChatNotificationService.instance.getClinicalReply(
          text,
        );
        await _chatService.sendMessage(
          chatId: _activeChatId!,
          message: replyText,
          senderRole: 'doctor',
          senderName: widget.doctorName,
          patientId: widget.patientId,
          patientName: resolvedPatientName,
          doctorId: widget.doctorId,
          doctorName: widget.doctorName,
          bookingId: widget.bookingId,
          nowOverride: _currentNow,
        );
      });
    }

    if (!success && mounted) {
      if (!_evaluateSessionValidation().canSend) {
        setState(() {
          _optimisticMessages.removeWhere((m) => m.id == optMsg.id);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Pesan tersimpan lokal, namun gagal disinkronkan ke server Firestore. Mohon pastikan aturan keamanan (Security Rules) Firestore telah diaktifkan/dipublikasikan di Firebase Console.',
            style: TextStyle(fontSize: 12),
          ),
          backgroundColor: Color(0xFFEF4444),
          duration: Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    _scrollToBottom();
  }

  Future<void> _openVideoCall() async {
    UserProfileData? profile;
    try {
      profile = UserProfileService.instance.currentProfile;
    } catch (_) {}

    final resolvedPatientName =
        _patientName ??
        widget.patientName ??
        (profile != null && profile.nama.isNotEmpty
            ? profile.nama
            : "Pasien HeartCare");
    final resolvedPatientPhoto =
        _patientPhoto ??
        widget.patientPhoto ??
        (profile != null && profile.fotoProfil.isNotEmpty
            ? profile.fotoProfil
            : ProfileService.instance.currentImagePath);

    final isDoctor = widget.isDoctorView;
    final callId = await CallService.instance.createCallSession(
      callerName: isDoctor ? widget.doctorName : resolvedPatientName,
      callerPhoto: isDoctor ? widget.doctorPhoto : resolvedPatientPhoto,
      callerRole: isDoctor ? 'doctor' : 'patient',
      receiverRole: isDoctor ? 'patient' : 'doctor',
      doctorId: widget.doctorId,
      doctorName: widget.doctorName,
      doctorPhoto: widget.doctorPhoto,
      doctorSpecialty: widget.doctorSpecialty,
      patientId: widget.patientId,
      patientName: resolvedPatientName,
      patientPhoto: resolvedPatientPhoto,
      chatId: _activeChatId,
    );

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => VideoCallPage(
          callId: callId,
          isCaller: true,
          isDoctorView: widget.isDoctorView,
          doctorId: widget.doctorId,
          doctorName: widget.doctorName,
          doctorPhoto: widget.doctorPhoto,
          doctorSpecialty: widget.doctorSpecialty,
          patientName: resolvedPatientName,
          patientPhoto: resolvedPatientPhoto,
          patientId: widget.patientId,
          chatId: _activeChatId,
        ),
      ),
    );
  }

  void _showAttachmentOptions() {
    final sessionCheck = _evaluateSessionValidation();
    if (!sessionCheck.canSend) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(sessionCheck.reason),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final isDark = ThemeService.isDarkMode;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF475569)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.attach_file_rounded,
                        color: Color(0xFF0284C7),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Kirim Lampiran & Foto Medis",
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          "Bagikan hasil lab, resep, atau catatan dokter",
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _attachmentItem(
                  icon: Icons.photo_library_rounded,
                  iconColor: const Color(0xFF0284C7),
                  bgColor: const Color(0xFF0284C7).withValues(alpha: 0.12),
                  title: "Pilih dari Galeri (Hasil Lab / EKG)",
                  subtitle:
                      "Kirim foto hasil lab darah, EKG, rontgen, atau resep",
                  isDark: isDark,
                  onTap: () {
                    Navigator.pop(context);
                    _pickAndSendImage(ImageSource.gallery);
                  },
                ),
                _attachmentItem(
                  icon: Icons.camera_alt_rounded,
                  iconColor: const Color(0xFF10B981),
                  bgColor: const Color(0xFF10B981).withValues(alpha: 0.12),
                  title: "Ambil Foto dengan Kamera",
                  subtitle: "Buka kamera untuk memotret berkas lab atau obat langsung",
                  isDark: isDark,
                  onTap: () {
                    Navigator.pop(context);
                    _pickAndSendImage(ImageSource.camera);
                  },
                ),
                if (!widget.isDoctorView)
                  _attachmentItem(
                    icon: Icons.monitor_heart_rounded,
                    iconColor: const Color(0xFF6366F1),
                    bgColor: const Color(0xFF6366F1).withValues(alpha: 0.12),
                    title: "Hasil Skrining Jantung HeartCare",
                    subtitle:
                        "Kirim ringkasan skrining risiko jantung AI terakhir",
                    isDark: isDark,
                    onTap: () {
                      Navigator.pop(context);
                      _promptShareScreening();
                    },
                  ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _attachmentItem({
    required IconData icon,
    required Color iconColor,
    required Color bgColor,
    required String title,
    required String subtitle,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
              child: Icon(icon, size: 22, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _promptShareScreening() async {
    if (widget.initialScreeningData == null &&
        RiwayatService().latestScreeningData == null &&
        !RiwayatService().hasLoadedOnce) {
      await RiwayatService().ensureLoadedForCurrentUser();
      if (!mounted) return;
    }
    final screeningData =
        widget.initialScreeningData ?? RiwayatService().latestScreeningData;
    final riskResult =
        widget.initialRiskResult ?? RiwayatService().latestRiskResult;
    final isDark = ThemeService.isDarkMode;

    if (screeningData == null) {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.monitor_heart_outlined,
                  color: Color(0xFF0284C7),
                  size: 32,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                "Belum Ada Data Skrining",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                "Anda belum melakukan skrining mandiri. Lakukan skrining risiko penyakit jantung terlebih dahulu untuk membagikan hasilnya kepada dokter.",
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ScreeningInputPage(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.favorite_rounded, size: 18),
                  label: const Text(
                    "Mulai Skrining Sekarang",
                    style: TextStyle(fontWeight: FontWeight.bold),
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
        ),
      );
      return;
    }

    final activeResult =
        riskResult ??
        HeartRiskResult(
          level: RiskLevel.low,
          title: 'RISIKO RENDAH',
          subtitle: 'Kondisi jantung dalam batas normal',
          description: '',
          advice: '',
          statusColor: const Color(0xFF0D9488),
          backgroundColor: const Color(0xFFCCFBF1),
        );

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.monitor_heart_rounded,
                    color: Color(0xFF6366F1),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Bagikan Hasil Skrining AI",
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        "Kepada ${widget.doctorName}",
                        style: TextStyle(
                          fontSize: 12,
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : activeResult.backgroundColor.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: activeResult.statusColor.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        activeResult.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: activeResult.statusColor,
                        ),
                      ),
                      if (activeResult.probability != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: activeResult.statusColor.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            "AI Prob: ${(activeResult.probability! * 100).toStringAsFixed(1)}%",
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: activeResult.statusColor,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    activeResult.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? const Color(0xFFE2E8F0)
                          : const Color(0xFF1E293B),
                    ),
                  ),
                  const Divider(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _miniCardInfo(
                          "Tekanan Darah",
                          screeningData.displayBloodPressure,
                          isDark,
                        ),
                      ),
                      Expanded(
                        child: _miniCardInfo(
                          "Kolesterol",
                          screeningData.displayCholesterol,
                          isDark,
                        ),
                      ),
                      Expanded(
                        child: _miniCardInfo(
                          "Detak Maks",
                          screeningData.displayMaxHeartRate,
                          isDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _miniCardInfo(
                          "Nyeri Dada",
                          screeningData.displayChestPainType,
                          isDark,
                        ),
                      ),
                      Expanded(
                        child: _miniCardInfo(
                          "EKG Istirahat",
                          screeningData.displayEcg,
                          isDark,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text("Batal"),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _sendScreeningData(screeningData, activeResult);
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text(
                      "Kirim ke Dokter",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniCardInfo(String label, String value, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Future<void> _sendAttachment({
    required String title,
    String? message,
    String? attachmentType,
    String? imagePath,
    String? successSnackBarMessage,
  }) async {
    if (_activeChatId == null) {
      await _initChat();
    }

    if (_activeChatId == null) return;

    final senderRole = widget.isDoctorView ? 'doctor' : 'patient';
    final sessionCheck = await _chatService.fetchAndValidateChatSessionAccess(
      chatId: _activeChatId!,
      bookingId: widget.bookingId,
      senderRole: senderRole,
      patientId: widget.patientId,
      doctorId: widget.doctorId,
      now: _currentNow,
    );
    if (!sessionCheck.canSend) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sessionCheck.reason),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final profile = UserProfileService.instance.currentProfile;
    final senderName = widget.isDoctorView
        ? widget.doctorName
        : (widget.patientName ??
              (profile.nama.isNotEmpty ? profile.nama : 'Pasien'));

    final path =
        imagePath ??
        (title.contains("Skrining") || title.contains("EKG")
            ? "assets/images/screening_jantung.png"
            : null);

    final displayMessage = message ?? "📎 Lampiran: $title";
    final effectiveType = attachmentType ?? title;

    final now = _currentNow;
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}";

    final optMsg = ChatMessage(
      id: 'opt_att_${now.millisecondsSinceEpoch}',
      senderId: widget.isDoctorView ? 'doctor' : 'patient',
      senderRole: senderRole,
      senderName: senderName,
      message: displayMessage,
      attachmentType: effectiveType,
      imagePath: path,
      timestamp: now,
      timeFormatted: timeStr,
      isRead: false,
    );

    setState(() {
      _optimisticMessages.add(optMsg);
    });
    _scrollToBottom();

    await _chatService.sendMessage(
      chatId: _activeChatId!,
      message: displayMessage,
      senderRole: senderRole,
      senderName: senderName,
      attachmentType: effectiveType,
      imagePath: path,
      patientId: widget.patientId,
      patientName:
          _patientName ??
          widget.patientName ??
          (profile.nama.isNotEmpty ? profile.nama : 'Pasien'),
      patientPhoto:
          _patientPhoto ??
          widget.patientPhoto ??
          (profile.fotoProfil.isNotEmpty
              ? profile.fotoProfil
              : ProfileService.instance.currentImagePath),
      doctorId: widget.doctorId,
      doctorName: widget.doctorName,
      bookingId: widget.bookingId,
      nowOverride: _currentNow,
    );

    _scrollToBottom();

    if (mounted && successSnackBarMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(successSnackBarMessage),
          backgroundColor: const Color(0xFF10B981),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _sendScreeningData(
    ScreeningData data,
    HeartRiskResult result,
  ) async {
    final profile = UserProfileService.instance.currentProfile;
    final senderName = widget.isDoctorView
        ? widget.doctorName
        : (widget.patientName ??
              (profile.nama.isNotEmpty ? profile.nama : 'Pasien'));

    final reportText = data.toDoctorReport(
      patientName: senderName,
      result: result,
    );

    await _sendAttachment(
      title: "Skrining Jantung",
      message: reportText,
      attachmentType: 'screening',
      imagePath: 'assets/images/screening_jantung.png',
      successSnackBarMessage:
          "Data skrining jantung berhasil dibagikan ke dokter!",
    );
  }

  Widget _buildScreeningMessageBubble({
    required ChatMessage msg,
    required bool isMyMessage,
    required bool isDark,
  }) {
    final text = msg.message;
    final isHigh = text.contains('RISIKO TINGGI');
    final isModerate = text.contains('RISIKO SEDANG');

    final Color statusColor = isHigh
        ? const Color(0xFFDC2626)
        : (isModerate ? const Color(0xFFD97706) : const Color(0xFF0D9488));

    final Color badgeBg = isHigh
        ? const Color(0xFFFFE4E6)
        : (isModerate ? const Color(0xFFFEF3C7) : const Color(0xFFCCFBF1));

    final String statusText = isHigh
        ? 'RISIKO TINGGI'
        : (isModerate ? 'RISIKO SEDANG' : 'RISIKO RENDAH');

    String bp = '-';
    String chol = '-';
    String hr = '-';
    String cp = '-';

    for (final line in text.split('\n')) {
      if (line.contains('Tekanan Darah')) {
        bp = line
            .replaceAll('• Tekanan Darah Istirahat:', '')
            .replaceAll('• Tekanan Darah:', '')
            .trim();
      } else if (line.contains('Kolesterol Total')) {
        chol = line.replaceAll('• Kolesterol Total:', '').trim();
      } else if (line.contains('Detak Jantung')) {
        hr = line
            .replaceAll('• Detak Jantung Maksimum:', '')
            .replaceAll('• Detak Jantung Maks:', '')
            .trim();
      } else if (line.contains('Tipe Nyeri Dada')) {
        cp = line.replaceAll('• Tipe Nyeri Dada:', '').trim();
      }
    }

    return Align(
      alignment: isMyMessage ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.82,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMyMessage ? 18 : 4),
            bottomRight: Radius.circular(isMyMessage ? 4 : 18),
          ),
          border: Border.all(
            color: isMyMessage
                ? const Color(0xFF0284C7)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.monitor_heart_rounded,
                      size: 18,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Hasil Skrining Jantung AI",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                        Text(
                          msg.senderRole == 'patient'
                              ? "Dibagikan oleh Pasien"
                              : "Catatan Skrining",
                          style: TextStyle(
                            fontSize: 10,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _miniCardInfo("Tekanan Darah", bp, isDark),
                        ),
                        Container(
                          width: 1,
                          height: 26,
                          color: isDark ? Colors.white12 : Colors.black12,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _miniCardInfo("Kolesterol", chol, isDark),
                        ),
                        Container(
                          width: 1,
                          height: 26,
                          color: isDark ? Colors.white12 : Colors.black12,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _miniCardInfo("Detak Maks", hr, isDark),
                        ),
                      ],
                    ),
                  ),
                  if (cp != '-') ...[
                    const SizedBox(height: 6),
                    Text(
                      "• Nyeri Dada: $cp",
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF334155),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
              child: SizedBox(
                width: double.infinity,
                height: 38,
                child: ElevatedButton.icon(
                  onPressed: () => _showFullScreeningDetailModal(
                    context,
                    msg.message,
                    isDark,
                  ),
                  icon: const Icon(Icons.assignment_outlined, size: 15),
                  label: const Text(
                    "Lihat Detail Skrining Lengkap",
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 6),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  msg.timeFormatted,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: isDark
                        ? const Color(0xFF64748B)
                        : const Color(0xFF94A3B8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showFullScreeningDetailModal(
    BuildContext context,
    String fullReport,
    bool isDark,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Color(0xFFE0F2FE),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.monitor_heart_rounded,
                        color: Color(0xFF0284C7),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Detail Rekam Skrining AI",
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            "Data 11 Parameter Klinis Pasien",
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.2 : 0.04,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: SelectableText(
                          fullReport,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.55,
                            color: isDark
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF1E293B),
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0284C7),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            "Tutup",
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInitialScreeningBanner(bool isDark) {
    final result = widget.initialRiskResult;
    final color = result?.statusColor ?? const Color(0xFF0284C7);

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE0F2FE),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(Icons.monitor_heart_rounded, color: color, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Hasil Skrining: ${result?.title ?? 'Tersedia'}",
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                Text(
                  "Bagikan data 11 parameter ke dokter agar evaluasi klinis dapat dilakukan.",
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF475569),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () {
              if (widget.initialScreeningData != null) {
                _sendScreeningData(
                  widget.initialScreeningData!,
                  widget.initialRiskResult ?? HeartRiskAnalyzer.resultFor(0.1),
                );
                setState(() {
                  _hasSharedInitialScreening = true;
                });
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0284C7),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text(
              "Kirim",
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            icon: const Icon(Icons.close, size: 16),
            onPressed: () {
              setState(() {
                _hasSharedInitialScreening = true;
              });
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickAndSendImage(ImageSource source) async {
    final sessionCheck = _evaluateSessionValidation();
    if (!sessionCheck.canSend) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sessionCheck.reason),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 75,
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      final base64String = base64Encode(bytes);

      if (!mounted) return;
      _showImagePreviewAndConfirm(bytes, base64String);
    } catch (e) {
      debugPrint('[KonsultasiDokterPage] Gagal mengambil gambar: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memilih foto: $e'),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showImagePreviewAndConfirm(Uint8List bytes, String base64String) {
    final isDark = ThemeService.isDarkMode;
    String selectedCategory = "Hasil Laboratorium";
    final TextEditingController captionCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF475569)
                              : const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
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
                            Icons.photo_library_rounded,
                            color: Color(0xFF0284C7),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Kirim Foto Berkas Medis",
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              Text(
                                widget.isDoctorView
                                    ? "Kirim ke pasien: ${widget.patientName ?? 'Pasien'}"
                                    : "Kirim ke dokter: ${widget.doctorName}",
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
                    const SizedBox(height: 14),

                    // Preview Gambar
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          constraints: const BoxConstraints(maxHeight: 220),
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Image.memory(bytes, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Kategori Dokumen
                    Text(
                      "Pilih Jenis Dokumen:",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFFE2E8F0)
                            : const Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _categoryChip(
                          label: "🔬 Hasil Lab",
                          categoryValue: "Hasil Laboratorium",
                          selected: selectedCategory == "Hasil Laboratorium",
                          isDark: isDark,
                          onTap: () => setModalState(
                            () => selectedCategory = "Hasil Laboratorium",
                          ),
                        ),
                        _categoryChip(
                          label: "📈 EKG / Rontgen",
                          categoryValue: "Hasil EKG / Rontgen",
                          selected: selectedCategory == "Hasil EKG / Rontgen",
                          isDark: isDark,
                          onTap: () => setModalState(
                            () => selectedCategory = "Hasil EKG / Rontgen",
                          ),
                        ),
                        _categoryChip(
                          label: "💊 Resep Obat",
                          categoryValue: "Resep Obat",
                          selected: selectedCategory == "Resep Obat",
                          isDark: isDark,
                          onTap: () => setModalState(
                            () => selectedCategory = "Resep Obat",
                          ),
                        ),
                        _categoryChip(
                          label: "📷 Keluhan Fisik",
                          categoryValue: "Foto Keluhan Fisik",
                          selected: selectedCategory == "Foto Keluhan Fisik",
                          isDark: isDark,
                          onTap: () => setModalState(
                            () => selectedCategory = "Foto Keluhan Fisik",
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Input Catatan / Keterangan
                    Container(
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: TextField(
                        controller: captionCtrl,
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                        ),
                        decoration: InputDecoration(
                          hintText: "Tulis catatan atau keluhan foto ini (opsional)...",
                          hintStyle: TextStyle(
                            fontSize: 12.5,
                            color: isDark
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Tombol Aksi
                    Row(
                      children: [
                        Expanded(
                          flex: 1,
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF475569)
                                    : const Color(0xFFCBD5E1),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              "Batal",
                              style: TextStyle(
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              _sendPhotoMessage(
                                base64String: base64String,
                                category: selectedCategory,
                                caption: captionCtrl.text.trim(),
                              );
                            },
                            icon: const Icon(Icons.send_rounded, size: 18),
                            label: const Text(
                              "Kirim Foto",
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _categoryChip({
    required String label,
    required String categoryValue,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF0284C7)
              : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? const Color(0xFF0284C7)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.bold : FontWeight.w500,
            color: selected
                ? Colors.white
                : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155)),
          ),
        ),
      ),
    );
  }

  Future<void> _sendPhotoMessage({
    required String base64String,
    required String category,
    String? caption,
  }) async {
    if (_activeChatId == null) {
      await _initChat();
    }

    if (_activeChatId == null) return;

    final senderRole = widget.isDoctorView ? 'doctor' : 'patient';
    final sessionCheck = await _chatService.fetchAndValidateChatSessionAccess(
      chatId: _activeChatId!,
      bookingId: widget.bookingId,
      senderRole: senderRole,
      patientId: widget.patientId,
      doctorId: widget.doctorId,
      now: _currentNow,
    );
    if (!sessionCheck.canSend) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(sessionCheck.reason),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    final profile = UserProfileService.instance.currentProfile;
    final senderName = widget.isDoctorView
        ? widget.doctorName
        : (widget.patientName ??
              (profile.nama.isNotEmpty ? profile.nama : 'Pasien HeartCare'));

    final now = _currentNow;
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}";

    final displayMessage = (caption != null && caption.isNotEmpty)
        ? caption
        : "📷 $category";

    final optMsg = ChatMessage(
      id: 'opt_img_${now.millisecondsSinceEpoch}',
      senderId: widget.isDoctorView ? 'doctor' : 'patient',
      senderRole: senderRole,
      senderName: senderName,
      message: displayMessage,
      attachmentType: category,
      imagePath: base64String,
      timestamp: now,
      timeFormatted: timeStr,
      isRead: false,
    );

    setState(() {
      _optimisticMessages.add(optMsg);
    });
    _scrollToBottom();

    final success = await _chatService.sendMessage(
      chatId: _activeChatId!,
      message: displayMessage,
      senderRole: senderRole,
      senderName: senderName,
      attachmentType: category,
      imagePath: base64String,
      patientId: widget.patientId,
      patientName:
          _patientName ??
          widget.patientName ??
          (profile.nama.isNotEmpty ? profile.nama : 'Pasien HeartCare'),
      patientPhoto:
          _patientPhoto ??
          widget.patientPhoto ??
          (profile.fotoProfil.isNotEmpty
              ? profile.fotoProfil
              : ProfileService.instance.currentImagePath),
      doctorId: widget.doctorId,
      doctorName: widget.doctorName,
      bookingId: widget.bookingId,
      nowOverride: _currentNow,
    );

    if (!success && mounted && !_evaluateSessionValidation().canSend) {
      setState(() {
        _optimisticMessages.removeWhere((m) => m.id == optMsg.id);
      });
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            success
                ? "Foto $category berhasil dikirim!"
                : "Foto tersimpan lokal (menunggu sinkronisasi)",
          ),
          backgroundColor: success
              ? const Color(0xFF10B981)
              : const Color(0xFFF59E0B),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    _scrollToBottom();
  }


  // ==========================================================
  // HALAMAN UTAMA
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        final isDark = themeMode == ThemeMode.dark;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) {
              _backToHome();
            }
          },
          child: Scaffold(
            backgroundColor: isDark
                ? const Color(0xFF0F172A)
                : const Color(0xFFF8FAFC),

            body: SafeArea(
              child: Column(
                children: [
                  // ==================================================
                  // HEADER DOKTER
                  // ==================================================

                  Container(
                    height: 74,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      border: Border(
                        bottom: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE1E1E1),
                          width: 1,
                        ),
                      ),
                    ),

                    child: Row(
                      children: [
                        // TOMBOL KEMBALI KE BERANDA
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            onPressed: _backToHome,
                            icon: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 18,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),

                        const SizedBox(width: 10),

                        // FOTO DOKTER
                        // FOTO / AVATAR HEADER
                    widget.isDoctorView
    ? Container(
        width: 44,
        height: 44,
        foregroundDecoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: isDark
                ? const Color(0xFF334155)
                : const Color(0xFFBAE6FD),
            width: 1.5,
          ),
        ),
        child: ProfileService.buildPatientAvatar(
          photo: _resolvedPatientPhoto ??
              _patientPhoto ??
              widget.patientPhoto,
          patientId: widget.patientId,
          width: 44,
          height: 44,
          isDark: isDark,
        ),
      )
    : _doctorImage(width: 44, height: 44),

                        const SizedBox(width: 10),

                        // NAMA
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.isDoctorView
                                    ? "Konsultasi Pasien"
                                    : "Konsultasi dengan",
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B),
                                ),
                              ),

                              const SizedBox(height: 1),

                              Text(
                                widget.isDoctorView
                                    ? (_patientName ??
                                          widget.patientName ??
                                          "Pasien HeartCare")
                                    : widget.doctorName,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),

                              const SizedBox(height: 2),

                              Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: _isDoctorTyping
                                        ? primaryBlue
                                        : (widget.isDoctorView
                                              ? onlineGreen
                                              : (_isDoctorOnline
                                                    ? onlineGreen
                                                    : const Color(0xFFF59E0B))),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _isDoctorTyping
                                        ? "Sedang mengetik..."
                                        : (widget.isDoctorView
                                              ? "Pasien Aktif"
                                              : (_isDoctorOnline
                                                    ? "Online"
                                                    : "Offline")),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: _isDoctorTyping
                                          ? primaryBlue
                                          : (widget.isDoctorView
                                                ? onlineGreen
                                                : (_isDoctorOnline
                                                      ? onlineGreen
                                                      : const Color(
                                                          0xFFF59E0B,
                                                        ))),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // TOMBOL VIDEO CALL (HEADER)
                        if (CallService.videoCallUiEnabled)
                          Container(
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: isDark ? 0.22 : 0.10),
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              onPressed: _openVideoCall,
                              tooltip: "Mulai Video Call Langsung",
                              icon: const Icon(
                                Icons.videocam_rounded,
                                size: 22,
                                color: Color(0xFF0284C7),
                              ),
                            ),
                          ),

                        // TOMBOL PUSAT NOTIFIKASI CHAT
                        AnimatedBuilder(
                          animation: ChatNotificationService.instance,
                          builder: (context, _) {
                            User? authUser;
                            try {
                              authUser = FirebaseAuth.instance.currentUser;
                            } catch (_) {}
                            final isDoctor = widget.isDoctorView;
                            final String? docId =
                                widget.doctorId ??
                                (isDoctor ? authUser?.uid : null);
                            final String docName = widget.doctorName;

                            final profile =
                                UserProfileService.instance.currentProfile;
                            final String? patId =
                                widget.patientId ??
                                (isDoctor
                                    ? null
                                    : (authUser?.uid ??
                                          authUser?.email ??
                                          profile.nama));
                            final String patName =
                                widget.patientName ??
                                (profile.nama.isNotEmpty
                                    ? profile.nama
                                    : (authUser?.displayName ?? 'Pasien'));

                            final unread = isDoctor
                                ? ChatNotificationService.instance
                                      .getUnreadCountForDoctorAccount(
                                        doctorId: docId,
                                        doctorName: docName,
                                      )
                                : ChatNotificationService.instance
                                      .getUnreadCountForPatientAccount(
                                        patientId: patId,
                                        patientName: patName,
                                      );

                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                IconButton(
                                  onPressed: () => ChatNotificationSheet.show(
                                    context,
                                    viewerRole: isDoctor
                                        ? ChatSenderRole.doctor
                                        : ChatSenderRole.patient,
                                    doctorId: isDoctor ? docId : null,
                                    doctorName: isDoctor ? docName : null,
                                    patientId: isDoctor ? null : patId,
                                    patientName: isDoctor ? null : patName,
                                  ),
                                  tooltip: "Pusat Notifikasi Chat",
                                  icon: Icon(
                                    Icons.notifications_active_outlined,
                                    size: 22,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF475569),
                                  ),
                                ),
                                if (unread > 0)
                                  Positioned(
                                    top: 8,
                                    right: 8,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFEF4444),
                                        shape: BoxShape.circle,
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 15,
                                        minHeight: 15,
                                      ),
                                      child: Center(
                                        child: Text(
                                          '$unread',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),

                        // TOMBOL ATUR PENGINGAT (HEADER)
                        IconButton(
                          onPressed: showReminderSheet,
                          tooltip: "Atur Pengingat",
                          icon: Icon(
                            Icons.alarm_rounded,
                            size: 22,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ==================================================
                  // PENGINGAT JIKA DOKTER SEDANG OFFLINE (UNTUK PASIEN)
                  // ==================================================
                  if (widget.initialScreeningData != null &&
                      !_hasSharedInitialScreening)
                    _buildInitialScreeningBanner(isDark),
                  if (!widget.isDoctorView && !_isDoctorOnline)
                    Container(
                      margin: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF2A2415)
                            : const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF78350F)
                              : const Color(0xFFFDE68A),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.04),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.pause_circle_filled_rounded,
                              color: Color(0xFFD97706),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Dokter Sedang Offline',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFF92400E),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Dokter saat ini sedang tidak menerima konsultasi langsung. Anda tetap dapat meninggalkan pesan atau pertanyaan di bawah ini, dokter akan merespons saat kembali online.',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: isDark
                                        ? const Color(0xFFE2E8F0)
                                        : const Color(0xFF78350F),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // ==================================================
                  // AREA CHAT INTERAKTIF
                  // ==================================================
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final sessionValidation = _evaluateSessionValidation();
                        if (sessionValidation.state ==
                            ChatSessionAccessState.unauthorized) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 48,
                                    color: isDark
                                        ? const Color(0xFFF87171)
                                        : const Color(0xFFDC2626),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Akses Ruang Chat Ditolak',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    sessionValidation.reason,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return Column(
                          children: [
                            Expanded(
                              child: StreamBuilder<List<ChatMessage>>(
                                initialData: _activeChatId != null
                                    ? _chatService.getCachedMessages(
                                        _activeChatId!,
                                      )
                                    : [],
                                stream: _activeChatId != null
                                    ? _ensureMessagesStream(_activeChatId!)
                                    : const Stream.empty(),
                            builder: (context, snapshot) {
                              if (_isLoadingChat &&
                                  _optimisticMessages.isEmpty &&
                                  (!snapshot.hasData ||
                                      snapshot.data!.isEmpty)) {
                                return const Center(
                                  child: CircularProgressIndicator(),
                                );
                              }

                              final streamMessages = snapshot.data ?? [];
                              final Map<String, ChatMessage> map = {};

                              for (final m in _optimisticMessages) {
                                map[m.id] = m;
                              }

                              for (final m in streamMessages) {
                                _optimisticMessages.removeWhere(
                                  (opt) =>
                                      opt.message == m.message &&
                                      opt.senderRole == m.senderRole,
                                );
                                map[m.id] = m;
                              }

                              final messages = map.values.toList();
                              messages.sort(
                                (a, b) => a.timestamp.compareTo(b.timestamp),
                              );

                              if (messages.isNotEmpty &&
                                  messages.length !=
                                      _lastAutoScrolledMessageCount) {
                                _lastAutoScrolledMessageCount = messages.length;
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (!mounted ||
                                      !_scrollController.hasClients) {
                                    return;
                                  }
                                  _scrollController.jumpTo(
                                    _scrollController.position.maxScrollExtent,
                                  );
                                });
                              }

                              return ListView.builder(
                                controller: _scrollController,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                itemCount: messages.length + 1,
                                itemBuilder: (context, index) {
                                  // TANGGAL HARI INI
                                  if (index == 0) {
                                    return Column(
                                      children: [
                                        Center(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 14,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xFF1E293B)
                                                  : const Color(0xFFE0F2FE),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              border: Border.all(
                                                color: isDark
                                                    ? const Color(0xFF334155)
                                                    : const Color(0xFFBAE6FD),
                                                width: 1,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.lock_outline_rounded,
                                                  size: 12,
                                                  color: isDark
                                                      ? const Color(0xFF38BDF8)
                                                      : const Color(0xFF0284C7),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  "Terkoneksi Real-Time (Aman dengan Firebase)",
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: isDark
                                                        ? const Color(
                                                            0xFF38BDF8,
                                                          )
                                                        : const Color(
                                                            0xFF0284C7,
                                                          ),
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 18),
                                      ],
                                    );
                                  }

                                  final msg = messages[index - 1];
                                  final bool isMyMessage = widget.isDoctorView
                                      ? msg.senderRole == 'doctor'
                                      : msg.senderRole == 'patient';

                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child:
                                        (msg.attachmentType == 'screening' ||
                                            (msg.attachmentType != null &&
                                                msg.attachmentType!
                                                    .toLowerCase()
                                                    .contains('skrining')) ||
                                            msg.message.contains(
                                              'LAPORAN HASIL SKRINING JANTUNG',
                                            ) ||
                                            msg.message.contains(
                                              'LAPORAN SKRINING JANTUNG',
                                            ))
                                        ? _buildScreeningMessageBubble(
                                            msg: msg,
                                            isMyMessage: isMyMessage,
                                            isDark: isDark,
                                          )
                                        : msg.imagePath != null &&
                                              msg.imagePath!.isNotEmpty
                                        ? _buildImageMessageBubble(
                                            msg: msg,
                                            isMyMessage: isMyMessage,
                                            isDark: isDark,
                                          )
                                        : (isMyMessage
                                              ? _userMessage(
                                                  msg.message,
                                                  msg.timeFormatted,
                                                  isDark,
                                                )
                                              : _doctorMessage(
                                                  msg.message,
                                                  msg.timeFormatted,
                                                  isDark,
                                                  senderName: msg.senderName,
                                                )),
                                  );
                                },
                              );
                            },
                          ),
                        ),

                        // ==================================================
                        // BANNER STATUS SESI KONSULTASI (READ-ONLY)
                        // ==================================================
                        if (sessionValidation.isReadOnly)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFFEF3C7),
                              border: Border(
                                top: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFFDE68A),
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  sessionValidation.state ==
                                          ChatSessionAccessState.notStarted
                                      ? Icons.schedule_rounded
                                      : Icons.lock_clock_rounded,
                                  size: 16,
                                  color: isDark
                                      ? const Color(0xFFFBBF24)
                                      : const Color(0xFF92400E),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    sessionValidation.reason,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: isDark
                                          ? const Color(0xFFFDE68A)
                                          : const Color(0xFF78350F),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // ==================================================
                        // INPUT PESAN
                        // ==================================================
                        Container(
                          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            border: Border(
                              top: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.2 : 0.03,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, -3),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Container(
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFFF8FAFC),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                    borderRadius: BorderRadius.circular(24),
                                  ),
                                  child: TextField(
                                    controller: messageController,
                                    enabled: sessionValidation.canSend,
                                    textInputAction: TextInputAction.send,
                                    onSubmitted: sessionValidation.canSend
                                        ? (_) => _sendMessage()
                                        : null,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: !sessionValidation.canSend
                                          ? (sessionValidation.state ==
                                                    ChatSessionAccessState
                                                        .notStarted
                                                ? "Sesi konsultasi belum dimulai"
                                                : "Chat hanya-baca (sesi berakhir)")
                                          : (widget.isDoctorView
                                                ? "Ketik balasan sebagai dokter..."
                                                : ((!widget.isDoctorView &&
                                                          !_isDoctorOnline)
                                                      ? "Tinggalkan pesan untuk dokter..."
                                                      : "Ketik pesan sebagai pasien...")),
                                      hintStyle: TextStyle(
                                        fontSize: 13.5,
                                        color: isDark
                                            ? const Color(0xFF64748B)
                                            : const Color(0xFF94A3B8),
                                      ),
                                      border: InputBorder.none,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 12,
                                          ),
                                      prefixIcon: GestureDetector(
                                        onTap: sessionValidation.canSend
                                            ? _showAttachmentOptions
                                            : null,
                                        child: Tooltip(
                                          message: "Menu Lampiran Medis",
                                          child: Icon(
                                            Icons.add_circle_outline_rounded,
                                            size: 22,
                                            color: sessionValidation.canSend
                                                ? (isDark
                                                      ? const Color(0xFF38BDF8)
                                                      : const Color(0xFF0284C7))
                                                : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ),
                                      suffixIcon: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          GestureDetector(
                                            onTap: sessionValidation.canSend
                                                ? () => _pickAndSendImage(
                                                    ImageSource.gallery,
                                                  )
                                                : null,
                                            child: Tooltip(
                                              message:
                                                  "Kirim Foto dari Galeri (Hasil Lab / EKG)",
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                    ),
                                                child: Icon(
                                                  Icons.photo_library_outlined,
                                                  size: 21,
                                                  color: sessionValidation.canSend
                                                      ? (isDark
                                                            ? const Color(
                                                                0xFF94A3B8,
                                                              )
                                                            : const Color(
                                                                0xFF0284C7,
                                                              ))
                                                      : const Color(0xFF94A3B8),
                                                ),
                                              ),
                                            ),
                                          ),
                                          GestureDetector(
                                            onTap: sessionValidation.canSend
                                                ? () => _pickAndSendImage(
                                                    ImageSource.camera,
                                                  )
                                                : null,
                                            child: Tooltip(
                                              message:
                                                  "Ambil Foto dengan Kamera",
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 3,
                                                  right: 12,
                                                ),
                                                child: Icon(
                                                  Icons.camera_alt_outlined,
                                                  size: 21,
                                                  color: sessionValidation.canSend
                                                      ? (isDark
                                                            ? const Color(
                                                                0xFF94A3B8,
                                                              )
                                                            : const Color(
                                                                0xFF0284C7,
                                                              ))
                                                      : const Color(0xFF94A3B8),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),

                              // TOMBOL KIRIM
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  gradient: sessionValidation.canSend
                                      ? const LinearGradient(
                                          colors: [
                                            Color(0xFF0EA5E9),
                                            Color(0xFF0284C7),
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        )
                                      : const LinearGradient(
                                          colors: [
                                            Color(0xFF94A3B8),
                                            Color(0xFF64748B),
                                          ],
                                        ),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    if (sessionValidation.canSend)
                                      BoxShadow(
                                        color: const Color(0xFF0284C7)
                                            .withValues(alpha: 0.35),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                  ],
                                ),
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  onPressed: sessionValidation.canSend
                                      ? _sendMessage
                                      : null,
                                  icon: const Icon(
                                    Icons.send_rounded,
                                    size: 20,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            // ========================================================
            // BOTTOM NAVIGATION
            // ========================================================
            bottomNavigationBar: const HeartCareBottomNavBar(
              currentIndex: 2,
              isSubpage: true,
            ),
          ),
        );
      },
    );
  }

  // ==========================================================
  // PESAN DOKTER
  // ==========================================================

  Widget _doctorMessage(
    String message,
    String time,
    bool isDark, {
    String? senderName,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        widget.isDoctorView
    ? Container(
        width: 32,
        height: 32,
        foregroundDecoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: isDark
                ? const Color(0xFF334155)
                : const Color(0xFFBAE6FD),
            width: 1,
          ),
        ),
        child: ProfileService.buildPatientAvatar(
          photo: _resolvedPatientPhoto ??
              _patientPhoto ??
              widget.patientPhoto,
          patientId: widget.patientId,
          width: 32,
          height: 32,
          isDark: isDark,
        ),
      )
    : _doctorImage(width: 32, height: 32),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.74,
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 5),
                Align(
                  alignment: Alignment.bottomRight,
                  child: Text(
                    time,
                    style: TextStyle(
                      fontSize: 10,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================================
  // PESAN USER
  // ==========================================================

  Widget _userMessage(String message, String time, bool isDark) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(18),
            topRight: Radius.circular(18),
            bottomLeft: Radius.circular(18),
            bottomRight: Radius.circular(4),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0284C7).withValues(alpha: 0.28),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: Colors.white,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  time,
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.done_all_rounded,
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================================
  // PESAN GAMBAR USER
  // ==========================================================

  // ==========================================================
  // PESAN GAMBAR / LAMPIRAN MEDIS (HASIL LAB, EKG, RESEP, DLL)
  // ==========================================================

  Widget _buildImageMessageBubble({
    required ChatMessage msg,
    required bool isMyMessage,
    required bool isDark,
  }) {
    final category = msg.attachmentType ?? "Hasil Laboratorium";
    final isLab = category.toLowerCase().contains("lab");
    final isEkg =
        category.toLowerCase().contains("ekg") ||
        category.toLowerCase().contains("skrining") ||
        category.toLowerCase().contains("rontgen");
    final isResep =
        category.toLowerCase().contains("resep") ||
        category.toLowerCase().contains("obat");

    final IconData badgeIcon = isLab
        ? Icons.science_rounded
        : (isEkg
              ? Icons.monitor_heart_rounded
              : (isResep
                    ? Icons.medication_rounded
                    : Icons.photo_library_rounded));

    final Color badgeColor = isLab
        ? const Color(0xFF0284C7)
        : (isEkg
              ? const Color(0xFF6366F1)
              : (isResep ? const Color(0xFF10B981) : const Color(0xFF0EA5E9)));

    final senderDisplay = msg.senderRole == 'doctor'
        ? (msg.senderName.isNotEmpty ? msg.senderName : 'Dokter')
        : (msg.senderName.isNotEmpty ? msg.senderName : 'Pasien');

    return Align(
      alignment: isMyMessage ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.76,
        ),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMyMessage ? 18 : 4),
            bottomRight: Radius.circular(isMyMessage ? 4 : 18),
          ),
          border: Border.all(
            color: isMyMessage
                ? const Color(0xFF0284C7)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isMyMessage ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: isMyMessage
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // Header: Pengirim dan Jenis Lampiran
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(badgeIcon, size: 15, color: badgeColor),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isMyMessage ? category : "$senderDisplay • $category",
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Gambar (Bisa Diklik untuk Fullscreen Zoom)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: GestureDetector(
                onTap: () => _openFullScreenImageViewer(
                  msg.imagePath!,
                  category,
                  msg.message,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    children: [
                      Container(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        child: _buildChatImage(
                          msg.imagePath!,
                          width: double.infinity,
                          height: 200,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.zoom_in_rounded,
                                size: 13,
                                color: Colors.white,
                              ),
                              SizedBox(width: 4),
                              Text(
                                "Perbesar",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Keterangan / Pesan Tambahan jika ada
            if (msg.message.isNotEmpty &&
                !msg.message.startsWith('📷') &&
                !msg.message.startsWith('📎'))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Text(
                  msg.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),

            // Waktu dan Indikator Centang
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    msg.timeFormatted,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                  if (isMyMessage) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.done_all_rounded,
                      size: 14,
                      color: Color(0xFF0284C7),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatImage(
    String path, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Image.network(
        path,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _errorImagePlaceholder(),
      );
    }
    if (path.startsWith('assets/')) {
      return Image.asset(
        path,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _errorImagePlaceholder(),
      );
    }
    try {
      final clean = path.contains(',') ? path.split(',').last : path;
      final bytes = base64Decode(clean);
      return Image.memory(
        bytes,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => _errorImagePlaceholder(),
      );
    } catch (_) {
      return _errorImagePlaceholder();
    }
  }

  Widget _errorImagePlaceholder() {
    return Container(
      height: 160,
      width: double.infinity,
      color: Colors.grey.withValues(alpha: 0.15),
      alignment: Alignment.center,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_rounded, color: Colors.grey, size: 36),
          SizedBox(height: 6),
          Text(
            "Gambar tidak dapat dimuat",
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  void _openFullScreenImageViewer(
    String imagePath,
    String title,
    String caption,
  ) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.94),
      builder: (context) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.black45,
            elevation: 0,
            leading: IconButton(
              icon: const Icon(
                Icons.close_rounded,
                color: Colors.white,
                size: 24,
              ),
              onPressed: () => Navigator.pop(context),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Text(
                  "Gunakan 2 jari untuk memperbesar (zoom in)",
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
          body: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  panEnabled: true,
                  boundaryMargin: const EdgeInsets.all(24),
                  minScale: 0.8,
                  maxScale: 4.5,
                  child: _buildChatImage(imagePath, fit: BoxFit.contain),
                ),
              ),
              if (caption.isNotEmpty &&
                  !caption.startsWith('📎') &&
                  !caption.startsWith('📷'))
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 24,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white24),
                    ),
                    child: Text(
                      caption,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  // ==========================================================
  // FOTO DOKTER
  // ==========================================================

  Widget _doctorImage({required double width, required double height}) {
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: Color(0xFFE6E6E6),
      ),
      clipBehavior: Clip.antiAlias,
      child: DoctorService.buildDoctorImage(
        widget.doctorPhoto,
        width: width,
        height: height,
      ),
    );
  }

  // ==========================================================
  // BOTTOM NAVIGATION
  // ==========================================================

  // ==========================================================
  // BOTTOM SHEET PENGINGAT
  // ==========================================================

  void showReminderSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.85,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // HANDLE
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 8),
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFD1D1D1),
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),

                    const SizedBox(height: 14),

                    // ICON BULAT
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: const BoxDecoration(
                          color: Color(0xFFD7F0F7),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.access_time_rounded,
                          color: primaryBlue,
                          size: 20,
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        "Atur Pengingat Konsultasi",
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Colors.black,
                        ),
                      ),
                    ),

                    const SizedBox(height: 4),

                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF00AA13).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFF00AA13), width: 0.8),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.check_circle_rounded, size: 13, color: Color(0xFF00AA13)),
                                SizedBox(width: 5),
                                Text(
                                  "Pengingat Otomatis Aktif ala Gojek",
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF00AA13),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            "Pengingat telah aktif otomatis oleh sistem. Anda akan otomatis menerima notifikasi pengingat ala Gojek sebelum jadwal konsultasi dimulai tanpa perlu mengatur manual.",
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.35,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ==================================================
                    // CARD DOKTER
                    // ==================================================
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: lightBlue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            _doctorImage(width: 48, height: 48),

                            const SizedBox(width: 10),

                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.doctorName,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),

                                  Text(
                                    widget.doctorSpecialty,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Color(0xFF475569),
                                    ),
                                  ),

                                  const SizedBox(height: 4),

                                  Row(
                                    children: const [
                                      Icon(
                                        Icons.calendar_today,
                                        size: 11,
                                        color: Color(0xFF0284C7),
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        "Jumat, 18 September 2026",
                                        style: TextStyle(fontSize: 9.5),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 2),

                                  Row(
                                    children: const [
                                      Icon(
                                        Icons.access_time,
                                        size: 11,
                                        color: Color(0xFF0284C7),
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        "10:00 WIB",
                                        style: TextStyle(fontSize: 9.5),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        "Pilih Waktu Pengingat",
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),

                    const SizedBox(height: 6),

                    // ==================================================
                    // PILIHAN WAKTU
                    // ==================================================
                    _reminderOption("1 hari sebelumnya", setSheetState),

                    _reminderOption("3 jam sebelumnya", setSheetState),

                    _reminderOption("1 jam sebelumnya", setSheetState),

                    _reminderOption("30 menit sebelumnya", setSheetState),

                    const SizedBox(height: 10),

                    // SIMPAN
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 38,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(context);

                            // Simpan & aktifkan notifikasi reminder ala Gojek
                            ReminderNotificationService.instance.scheduleConsultationReminder(
                              doctorName: widget.doctorName,
                              doctorSpecialty: widget.doctorSpecialty,
                              doctorPhoto: widget.doctorPhoto,
                              doctorId: widget.doctorId,
                              chatId: _activeChatId ?? widget.chatId,
                              timeSlot: '10:00 WIB',
                              dateDisplay: 'Jumat, 18 September 2026',
                              timingLabel: selectedReminder,
                              notifyImmediately: true,
                            );

                            Future.delayed(
                              const Duration(milliseconds: 150),
                              () {
                                if (mounted) {
                                  showReminderSuccess();
                                }
                              },
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryBlue,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            "Simpan Pengingat",
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 8),

                    // TOMBOL TES POP-UP CHAT DOKTER
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 38,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            NotificationService.instance
                                .showDoctorChatNotification(
                                  context: context,
                                  doctorName: widget.doctorName,
                                  message: "Halo, saya sedang memeriksa data konsultasi Anda. Mohon minum obat secara teratur ya.",
                                  doctorPhoto: widget.doctorPhoto,
                                  doctorSpecialty: widget.doctorSpecialty,
                                  chatId: _activeChatId,
                                );
                          },
                          icon: const Icon(
                            Icons.notifications_active_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          label: const Text(
                            "Tes Pop-up Chat Masuk Dokter",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // TOMBOL MULAI VIDEO CALL LANGSUNG
                    if (CallService.videoCallUiEnabled) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SizedBox(
                          width: double.infinity,
                          height: 38,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.pop(context);
                              _openVideoCall();
                            },
                            icon: const Icon(
                              Icons.videocam_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                            label: const Text(
                              "Mulai Video Call Dokter Sekarang",
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 8),

                    // BATAL
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        width: double.infinity,
                        height: 38,
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.pop(context);
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            "Batal",
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ==========================================================
  // PILIHAN REMINDER
  // ==========================================================

  Widget _reminderOption(String text, StateSetter setSheetState) {
    final bool selected = selectedReminder == text;

    return GestureDetector(
      onTap: () {
        setSheetState(() {
          selectedReminder = text;
        });
      },
      child: Container(
        height: 28,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? lightBlue : Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? const Color(0xFF087EFF)
                      : const Color(0xFF9DAEB4),
                  width: 1.5,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF087EFF),
                        ),
                      ),
                    )
                  : null,
            ),

            const SizedBox(width: 8),

            Text(
              text,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: Colors.black87,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================================
  // SUCCESS REMINDER
  // ==========================================================

  void showReminderSuccess() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (context) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 20),
            child: Column(
              children: [
                // HANDLE
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFD1D1D1),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),

                const SizedBox(height: 25),

                // ==================================================
                // CHECK HIJAU
                // ==================================================
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFE3F6EC),
                    border: Border.all(
                      color: const Color(0xFFD0F0DF),
                      width: 6,
                    ),
                  ),
                  child: Container(
                    margin: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF18B86A),
                    ),
                    child: const Icon(
                      Icons.check,
                      size: 35,
                      color: Colors.white,
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const Text(
                  "Pengingat Berhasil Diatur!",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.black,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  "Anda akan menerima notifikasi 1 hari sebelum\njadwal konsultasi dimulai",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: Color(0xFF475569),
                  ),
                ),

                const SizedBox(height: 20),

                // ==================================================
                // CARD JADWAL
                // ==================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: lightBlue,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        _doctorImage(width: 48, height: 48),

                        const SizedBox(width: 10),

                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.doctorName,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),

                            Text(
                              widget.doctorSpecialty,
                              style: const TextStyle(
                                fontSize: 10,
                                color: Color(0xFF475569),
                              ),
                            ),

                            const SizedBox(height: 4),

                            Row(
                              children: const [
                                Icon(
                                  Icons.calendar_today,
                                  size: 11,
                                  color: Color(0xFF0284C7),
                                ),
                                SizedBox(width: 4),
                                Text(
                                  "Jumat, 18 September 2026",
                                  style: TextStyle(fontSize: 9.5),
                                ),
                              ],
                            ),

                            const SizedBox(height: 2),

                            Row(
                              children: const [
                                Icon(
                                  Icons.access_time,
                                  size: 11,
                                  color: Color(0xFF0284C7),
                                ),
                                SizedBox(width: 4),
                                Text(
                                  "10:00 WIB",
                                  style: TextStyle(fontSize: 9.5),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                // ==================================================
                // MENGERTI
                // ==================================================
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 40,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryBlue,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text(
                        "Mengerti",
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}