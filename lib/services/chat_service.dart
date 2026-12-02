import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'booking_service.dart';
import 'doctor_service.dart';
import 'notification_service.dart';
import 'call_service.dart';
import 'chat_notification_service.dart';

class ChatMessage {
  final String id;
  final String senderId;
  final String senderRole; // 'patient' atau 'doctor'
  final String senderName;
  final String message;
  final String? attachmentType; // 'image', 'screening', 'prescription'
  final String? imagePath;
  final DateTime timestamp;
  final String timeFormatted;
  final bool isRead;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.senderRole,
    required this.senderName,
    required this.message,
    this.attachmentType,
    this.imagePath,
    required this.timestamp,
    required this.timeFormatted,
    this.isRead = false,
  });

  factory ChatMessage.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};

    DateTime ts = DateTime.now();
    final rawTs = data['timestamp'];
    final rawLocalTs = data['localTimestamp'];

    if (rawTs is Timestamp) {
      ts = rawTs.toDate();
    } else if (rawLocalTs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawLocalTs.toInt());
    } else if (rawTs is num) {
      ts = DateTime.fromMillisecondsSinceEpoch(rawTs.toInt());
    }

    final clientTime = (data['clientTime'] as String?)?.trim();
    String timeStr;
    if (clientTime != null && clientTime.isNotEmpty) {
      timeStr = clientTime;
    } else {
      final h = ts.hour.toString().padLeft(2, '0');
      final m = ts.minute.toString().padLeft(2, '0');
      timeStr = "$h.$m";
    }

    return ChatMessage(
      id: doc.id,
      senderId: data['senderId'] ?? '',
      senderRole: data['senderRole'] ?? 'patient',
      senderName: data['senderName'] ?? '',
      message: data['message'] ?? '',
      attachmentType: data['attachmentType'],
      imagePath: data['imagePath'],
      timestamp: ts,
      timeFormatted: timeStr,
      isRead: data['isRead'] ?? false,
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final tsMillis =
        json['localTimestamp'] as num? ??
        (json['timestampMillis'] as num?) ??
        DateTime.now().millisecondsSinceEpoch;

    return ChatMessage(
      id:
          json['id'] as String? ??
          'msg_${DateTime.now().millisecondsSinceEpoch}',
      senderId: json['senderId'] as String? ?? '',
      senderRole: json['senderRole'] as String? ?? 'patient',
      senderName: json['senderName'] as String? ?? '',
      message: json['message'] as String? ?? '',
      attachmentType: json['attachmentType'] as String?,
      imagePath: json['imagePath'] as String?,
      timestamp: DateTime.fromMillisecondsSinceEpoch(tsMillis.toInt()),
      timeFormatted:
          json['timeFormatted'] as String? ??
          json['clientTime'] as String? ??
          '${DateTime.now().hour.toString().padLeft(2, '0')}.${DateTime.now().minute.toString().padLeft(2, '0')}',
      isRead: json['isRead'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'senderId': senderId,
      'senderRole': senderRole,
      'senderName': senderName,
      'message': message,
      'attachmentType': attachmentType,
      'imagePath': imagePath,
      'localTimestamp': timestamp.millisecondsSinceEpoch,
      'clientTime': timeFormatted,
      'isRead': isRead,
    };
  }
}

enum ChatSessionAccessState {
  active,
  notStarted,
  ended,
  cancelled,
  unauthorized,
  unrestricted,
}

class ChatSessionValidationResult {
  final ChatSessionAccessState state;
  final bool canRead;
  final bool canSend;
  final String reason;
  final DateTime? startAt;
  final DateTime? endAt;
  final String? bookingId;
  final String? status;

  const ChatSessionValidationResult({
    required this.state,
    required this.canRead,
    required this.canSend,
    required this.reason,
    this.startAt,
    this.endAt,
    this.bookingId,
    this.status,
  });

  bool get isReadOnly => canRead && !canSend;
}

class ChatRoom {
  final String id;
  final String patientId;
  final String patientName;
  final String patientPhoto;
  final String doctorId;
  final String doctorName;
  final String doctorPhoto;
  final String doctorSpecialty;
  final String lastMessage;
  final DateTime lastMessageTime;
  final String lastSenderRole;
  final int unreadCountDoctor;
  final int unreadCountPatient;
  final DateTime updatedAt;
  final String? bookingId;
  final DateTime? startAt;
  final DateTime? endAt;
  final String? status;

  ChatRoom({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.patientPhoto,
    required this.doctorId,
    required this.doctorName,
    required this.doctorPhoto,
    required this.doctorSpecialty,
    required this.lastMessage,
    required this.lastMessageTime,
    required this.lastSenderRole,
    required this.unreadCountDoctor,
    required this.unreadCountPatient,
    required this.updatedAt,
    this.bookingId,
    this.startAt,
    this.endAt,
    this.status,
  });

  bool get hasBookingSession =>
      (bookingId != null && bookingId!.trim().isNotEmpty) ||
      startAt != null ||
      endAt != null;

  ChatRoom copyWith({
    String? id,
    String? patientId,
    String? patientName,
    String? patientPhoto,
    String? doctorId,
    String? doctorName,
    String? doctorPhoto,
    String? doctorSpecialty,
    String? lastMessage,
    DateTime? lastMessageTime,
    String? lastSenderRole,
    int? unreadCountDoctor,
    int? unreadCountPatient,
    DateTime? updatedAt,
    String? bookingId,
    DateTime? startAt,
    DateTime? endAt,
    String? status,
  }) {
    return ChatRoom(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      patientName: patientName ?? this.patientName,
      patientPhoto: patientPhoto ?? this.patientPhoto,
      doctorId: doctorId ?? this.doctorId,
      doctorName: doctorName ?? this.doctorName,
      doctorPhoto: doctorPhoto ?? this.doctorPhoto,
      doctorSpecialty: doctorSpecialty ?? this.doctorSpecialty,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      lastSenderRole: lastSenderRole ?? this.lastSenderRole,
      unreadCountDoctor: unreadCountDoctor ?? this.unreadCountDoctor,
      unreadCountPatient: unreadCountPatient ?? this.unreadCountPatient,
      updatedAt: updatedAt ?? this.updatedAt,
      bookingId: bookingId ?? this.bookingId,
      startAt: startAt ?? this.startAt,
      endAt: endAt ?? this.endAt,
      status: status ?? this.status,
    );
  }

  String get lastMessageTimeFormatted {
    final h = lastMessageTime.hour.toString().padLeft(2, '0');
    final m = lastMessageTime.minute.toString().padLeft(2, '0');
    return "$h.$m";
  }

  factory ChatRoom.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};

    DateTime lastTime = DateTime.now();
    if (data['lastMessageTime'] is Timestamp) {
      lastTime = (data['lastMessageTime'] as Timestamp).toDate();
    } else if (data['lastMessageLocalTime'] is num) {
      lastTime = DateTime.fromMillisecondsSinceEpoch(
        (data['lastMessageLocalTime'] as num).toInt(),
      );
    }

    DateTime updated = DateTime.now();
    if (data['updatedAt'] is Timestamp) {
      updated = (data['updatedAt'] as Timestamp).toDate();
    }

    int unreadDoctor = (data['unreadCountDoctor'] is num)
        ? (data['unreadCountDoctor'] as num).toInt()
        : 0;
    final lastSender = (data['lastSenderRole'] as String? ?? '').toLowerCase();
    if (unreadDoctor <= 0 && lastSender == 'patient') {
      unreadDoctor = 1;
    }

    final rawBookingId = (data['bookingId'] as String?)?.trim();
    final parsedStartAt = BookingService.parseDateTimeValue(
      data['startAt'] ?? data['startAtMillis'],
    );
    final parsedEndAt = BookingService.parseDateTimeValue(
      data['endAt'] ?? data['endAtMillis'],
    );
    final rawStatus =
        (data['bookingStatus'] as String? ?? data['status'] as String?)?.trim();

    return ChatRoom(
      id: doc.id,
      patientId: data['patientId'] ?? '',
      patientName: data['patientName'] ?? 'Pasien HeartCare',
      patientPhoto: data['patientPhoto'] ?? '',
      doctorId: data['doctorId'] ?? '',
      doctorName: data['doctorName'] ?? 'Dokter Spesialis Jantung',
      doctorPhoto: data['doctorPhoto'] ?? '',
      doctorSpecialty: data['doctorSpecialty'] ?? 'Spesialis Jantung',
      lastMessage: data['lastMessage'] ?? '',
      lastMessageTime: lastTime,
      lastSenderRole: data['lastSenderRole'] ?? '',
      unreadCountDoctor: unreadDoctor,
      unreadCountPatient: (data['unreadCountPatient'] is num)
          ? (data['unreadCountPatient'] as num).toInt()
          : 0,
      updatedAt: updated,
      bookingId: (rawBookingId != null && rawBookingId.isNotEmpty)
          ? rawBookingId
          : null,
      startAt: parsedStartAt,
      endAt: parsedEndAt,
      status: (rawStatus != null && rawStatus.isNotEmpty) ? rawStatus : null,
    );
  }

  factory ChatRoom.fromJson(Map<String, dynamic> json) {
    final lastTimeMillis =
        json['lastMessageLocalTime'] as num? ??
        DateTime.now().millisecondsSinceEpoch;
    int unreadDoctor = (json['unreadCountDoctor'] as num?)?.toInt() ?? 0;
    final lastSender = (json['lastSenderRole'] as String? ?? '').toLowerCase();
    if (unreadDoctor <= 0 && lastSender == 'patient') {
      unreadDoctor = 1;
    }

    final rawBookingId = (json['bookingId'] as String?)?.trim();
    final parsedStartAt = BookingService.parseDateTimeValue(
      json['startAt'] ?? json['startAtMillis'],
    );
    final parsedEndAt = BookingService.parseDateTimeValue(
      json['endAt'] ?? json['endAtMillis'],
    );
    final rawStatus =
        (json['bookingStatus'] as String? ?? json['status'] as String?)?.trim();

    return ChatRoom(
      id: json['id'] as String? ?? json['chatId'] as String? ?? '',
      patientId: json['patientId'] as String? ?? '',
      patientName: json['patientName'] as String? ?? 'Pasien HeartCare',
      patientPhoto: json['patientPhoto'] as String? ?? '',
      doctorId: json['doctorId'] as String? ?? '',
      doctorName: json['doctorName'] as String? ?? 'Dokter Spesialis Jantung',
      doctorPhoto: json['doctorPhoto'] as String? ?? '',
      doctorSpecialty:
          json['doctorSpecialty'] as String? ?? 'Spesialis Jantung',
      lastMessage: json['lastMessage'] as String? ?? '',
      lastMessageTime: DateTime.fromMillisecondsSinceEpoch(
        lastTimeMillis.toInt(),
      ),
      lastSenderRole: json['lastSenderRole'] as String? ?? '',
      unreadCountDoctor: unreadDoctor,
      unreadCountPatient: (json['unreadCountPatient'] as num?)?.toInt() ?? 0,
      updatedAt: DateTime.fromMillisecondsSinceEpoch(lastTimeMillis.toInt()),
      bookingId: (rawBookingId != null && rawBookingId.isNotEmpty)
          ? rawBookingId
          : null,
      startAt: parsedStartAt,
      endAt: parsedEndAt,
      status: (rawStatus != null && rawStatus.isNotEmpty) ? rawStatus : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'chatId': id,
      'patientId': patientId,
      'patientName': patientName,
      'patientPhoto': patientPhoto,
      'doctorId': doctorId,
      'doctorName': doctorName,
      'doctorPhoto': doctorPhoto,
      'doctorSpecialty': doctorSpecialty,
      'lastMessage': lastMessage,
      'lastMessageLocalTime': lastMessageTime.millisecondsSinceEpoch,
      'lastSenderRole': lastSenderRole,
      'unreadCountDoctor': unreadCountDoctor,
      'unreadCountPatient': unreadCountPatient,
      if (bookingId != null && bookingId!.isNotEmpty) 'bookingId': bookingId,
      if (startAt != null) 'startAtMillis': startAt!.millisecondsSinceEpoch,
      if (endAt != null) 'endAtMillis': endAt!.millisecondsSinceEpoch,
      if (status != null && status!.isNotEmpty) 'status': status,
    };
  }
}

class ChatService {
  ChatService._({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    BookingService? bookingService,
    DateTime Function()? nowProvider,
    bool autoInit = true,
  }) : _firestoreOverride = firestore,
       _authOverride = auth,
       _bookingServiceOverride = bookingService,
       // ignore: prefer_initializing_formals
       _nowProvider = nowProvider {
    if (autoInit) {
      _loadCache();
      initGlobalChatNotificationListener();
    }
  }

  /// Constructor terisolasi untuk unit test offline.
  @visibleForTesting
  factory ChatService.forTesting({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    BookingService? bookingService,
    DateTime Function()? nowProvider,
    bool autoInit = false,
  }) {
    return ChatService._(
      firestore: firestore,
      auth: auth,
      bookingService: bookingService,
      nowProvider: nowProvider,
      autoInit: autoInit,
    );
  }

  static final ChatService instance = ChatService._();
  static int _messageSeq = 0;

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final BookingService? _bookingServiceOverride;
  final DateTime Function()? _nowProvider;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  BookingService get _bookingService =>
      _bookingServiceOverride ?? BookingService.instance;
  DateTime get _now => _nowProvider?.call() ?? DateTime.now();

  // In-memory instant message cache
  final Map<String, List<ChatMessage>> _localMessages = {};
  final Map<String, ChatRoom> _localRooms = {};

  ChatRoom? getRoomById(String? chatId) {
    if (chatId == null || chatId.isEmpty) return null;
    return _localRooms[chatId];
  }

  static String _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      final clean = (value ?? '').trim();
      if (clean.isNotEmpty) return clean;
    }
    return '';
  }

  static String _resolveSessionStatus({
    required DoctorBooking? booking,
    required ChatRoom? room,
  }) {
    final bookingStatus = (booking?.status ?? '').trim();
    final roomStatus = (room?.status ?? '').trim();
    if (booking != null &&
        room != null &&
        (room.bookingId ?? '').trim().isNotEmpty &&
        booking.id != room.bookingId!.trim()) {
      return bookingStatus;
    }
    if (bookingStatus.isNotEmpty &&
        BookingService.isTerminalStatus(bookingStatus)) {
      return bookingStatus;
    }
    if (roomStatus.isNotEmpty && BookingService.isTerminalStatus(roomStatus)) {
      return roomStatus;
    }
    return bookingStatus.isNotEmpty ? bookingStatus : roomStatus;
  }

  /// Mengambil metadata ruang chat terbaru dari Firestore (atau cache lokal jika offline).
  Future<ChatRoom?> fetchChatRoom(String chatId) async {
    final cleanId = chatId.trim();
    if (cleanId.isEmpty) return null;
    try {
      final snap = await _firestore.collection('chats').doc(cleanId).get();
      if (snap.exists) {
        final room = ChatRoom.fromFirestore(snap);
        _localRooms[cleanId] = room;
        _saveRoomToLocal(room);
        return room;
      }
    } catch (e) {
      debugPrint('[ChatService] fetchChatRoom error: $e');
    }
    return _localRooms[cleanId];
  }

  /// Memantau perubahan metadata ruang chat (termasuk startAt, endAt, status) secara real-time.
  Stream<ChatRoom?> watchChatRoom(String chatId) async* {
    final cleanId = chatId.trim();
    if (cleanId.isEmpty) {
      yield null;
      return;
    }
    if (_localRooms.containsKey(cleanId)) {
      yield _localRooms[cleanId];
    }
    try {
      await for (final snap
          in _firestore.collection('chats').doc(cleanId).snapshots()) {
        if (!snap.exists) {
          yield _localRooms[cleanId];
        } else {
          final room = ChatRoom.fromFirestore(snap);
          _localRooms[cleanId] = room;
          _saveRoomToLocal(room);
          yield room;
        }
      }
    } catch (e) {
      debugPrint('[ChatService] watchChatRoom error: $e');
      yield _localRooms[cleanId];
    }
  }

  /// Memvalidasi hak akses peserta dan jendela waktu [startAt, endAt) sesi chat.
  ChatSessionValidationResult validateChatSessionAccess({
    required String chatId,
    ChatRoom? room,
    DoctorBooking? booking,
    String? actingUserId,
    String? senderRole,
    String? patientId,
    String? doctorId,
    String? bookingId,
    DateTime? now,
  }) {
    final effectiveRoom = room ?? _localRooms[chatId];
    final effectiveBooking =
        booking ??
        _bookingService.getBookingForChat(
          chatId,
          bookingId: bookingId ?? effectiveRoom?.bookingId,
        );

    final resolvedPatientId = _firstNonEmpty([
      effectiveBooking?.patientId,
      effectiveRoom?.patientId,
      patientId,
    ]);
    final resolvedDoctorId = _firstNonEmpty([
      effectiveBooking?.doctorId,
      effectiveRoom?.doctorId,
      doctorId,
    ]);
    final effectiveBookingId = _firstNonEmpty([
      effectiveBooking?.id,
      effectiveRoom?.bookingId,
      bookingId,
    ]);

    String authUid = (actingUserId ?? '').trim();
    if (authUid.isEmpty) {
      try {
        authUid = (_auth.currentUser?.uid ?? '').trim();
      } catch (_) {}
    }

    if (resolvedPatientId.isNotEmpty &&
        resolvedDoctorId.isNotEmpty &&
        resolvedPatientId == resolvedDoctorId) {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.unauthorized,
        canRead: false,
        canSend: false,
        reason: 'Peserta ruang chat tidak valid (patientId == doctorId).',
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
      );
    }

    if (authUid.isNotEmpty) {
      final hasParticipants =
          resolvedPatientId.isNotEmpty || resolvedDoctorId.isNotEmpty;
      if (hasParticipants &&
          !ChatNotificationService.canAccessChatParticipants(
            userId: authUid,
            patientId: resolvedPatientId,
            doctorId: resolvedDoctorId,
            chatId: chatId,
          )) {
        return ChatSessionValidationResult(
          state: ChatSessionAccessState.unauthorized,
          canRead: false,
          canSend: false,
          reason:
              'Akses ditolak: hanya pasien dan dokter terkait booking yang boleh mengakses ruang chat ini.',
          bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        );
      }

      final cleanRole = (senderRole ?? '').trim().toLowerCase();
      if (cleanRole == 'patient' &&
          resolvedPatientId.isNotEmpty &&
          authUid != resolvedPatientId) {
        return ChatSessionValidationResult(
          state: ChatSessionAccessState.unauthorized,
          canRead: false,
          canSend: false,
          reason:
              'Akses ditolak: identitas akun tidak sesuai dengan pasien booking.',
          bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        );
      }
      if (cleanRole == 'doctor' &&
          resolvedDoctorId.isNotEmpty &&
          authUid != resolvedDoctorId) {
        return ChatSessionValidationResult(
          state: ChatSessionAccessState.unauthorized,
          canRead: false,
          canSend: false,
          reason:
              'Akses ditolak: identitas akun tidak sesuai dengan dokter booking.',
          bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        );
      }
    }

    final resolvedStatus = _resolveSessionStatus(
      booking: effectiveBooking,
      room: effectiveRoom,
    );

    final DateTime? effectiveStart =
        effectiveBooking?.startAt ??
        (effectiveBooking != null
            ? BookingService.computeSlotDateTime(
                effectiveBooking.dateKey,
                effectiveBooking.startMinutes,
              )
            : null) ??
        effectiveRoom?.startAt;

    // Durasi sesi konsultasi tepat 30 menit terhitung dari startAt jadwal (tidak bergeser bila terlambat)
    final DateTime? effectiveEnd = effectiveStart != null
        ? effectiveStart.add(
            const Duration(minutes: BookingService.requiredDurationMinutes),
          )
        : (effectiveBooking?.endAt ?? effectiveRoom?.endAt);

    final bool hasSessionScope =
        effectiveBooking != null ||
        (effectiveRoom?.hasBookingSession ?? false) ||
        effectiveStart != null ||
        effectiveEnd != null ||
        resolvedStatus.isNotEmpty;

    if (!hasSessionScope) {
      return const ChatSessionValidationResult(
        state: ChatSessionAccessState.unrestricted,
        canRead: true,
        canSend: true,
        reason: '',
      );
    }

    if (BookingService.isCancelledStatus(resolvedStatus) ||
        resolvedStatus.toLowerCase() == 'ditolak' ||
        resolvedStatus.toLowerCase() == 'rejected') {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.cancelled,
        canRead: true,
        canSend: false,
        reason:
            'Booking konsultasi telah dibatalkan. Ruang chat bersifat hanya-baca.',
        startAt: effectiveStart,
        endAt: effectiveEnd,
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        status: resolvedStatus,
      );
    }

    final lowerStatus = resolvedStatus.trim().toLowerCase();
    if (lowerStatus == 'selesai' || lowerStatus == 'completed') {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.ended,
        canRead: true,
        canSend: false,
        reason:
            'Sesi konsultasi telah selesai. Anda masih dapat membaca riwayat chat.',
        startAt: effectiveStart,
        endAt: effectiveEnd,
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        status: resolvedStatus,
      );
    }

    if (resolvedStatus.isNotEmpty &&
        !BookingService.isConfirmedChatStatus(resolvedStatus)) {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.notStarted,
        canRead: true,
        canSend: false,
        reason:
            'Sesi chat hanya aktif untuk booking yang sudah terkonfirmasi.',
        startAt: effectiveStart,
        endAt: effectiveEnd,
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        status: resolvedStatus,
      );
    }

    final currentTime = now ?? _now;
    if (effectiveStart != null && currentTime.isBefore(effectiveStart)) {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.notStarted,
        canRead: true,
        canSend: false,
        reason:
            'Sesi konsultasi belum dimulai. Pesan hanya dapat dikirim pada jadwal konsultasi.',
        startAt: effectiveStart,
        endAt: effectiveEnd,
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        status: resolvedStatus.isEmpty ? 'confirmed' : resolvedStatus,
      );
    }

    if (effectiveEnd != null && !currentTime.isBefore(effectiveEnd)) {
      return ChatSessionValidationResult(
        state: ChatSessionAccessState.ended,
        canRead: true,
        canSend: false,
        reason:
            'Sesi konsultasi 30 menit telah berakhir. Ruang chat sekarang hanya-baca.',
        startAt: effectiveStart,
        endAt: effectiveEnd,
        bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
        status: resolvedStatus.isEmpty ? 'confirmed' : resolvedStatus,
      );
    }

    return ChatSessionValidationResult(
      state: ChatSessionAccessState.active,
      canRead: true,
      canSend: true,
      reason: '',
      startAt: effectiveStart,
      endAt: effectiveEnd,
      bookingId: effectiveBookingId.isEmpty ? null : effectiveBookingId,
      status: resolvedStatus.isEmpty ? 'confirmed' : resolvedStatus,
    );
  }

  /// Memuat metadata chat room dari Firestore bila belum ada di cache lalu memvalidasi akses sesi.
  Future<ChatSessionValidationResult> fetchAndValidateChatSessionAccess({
    required String chatId,
    String? actingUserId,
    String? senderRole,
    String? patientId,
    String? doctorId,
    String? bookingId,
    DateTime? now,
  }) async {
    final room = await fetchChatRoom(chatId) ?? _localRooms[chatId];
    return validateChatSessionAccess(
      chatId: chatId,
      room: room,
      actingUserId: actingUserId,
      senderRole: senderRole,
      patientId: patientId,
      doctorId: doctorId,
      bookingId: bookingId,
      now: now,
    );
  }

  static const String _prefPrefixMessages = 'chat_messages_v2_';
  static const String _prefKeyRooms = 'chat_rooms_cache_v2';

  /// ID unik per sesi / tab browser untuk membedakan port Chrome yang berbeda
  static final String instanceSessionId =
      'sess_${DateTime.now().microsecondsSinceEpoch}_${(1000 + (DateTime.now().millisecondsSinceEpoch % 9000))}';

  /// Role aktif portal saat ini ('patient' atau 'doctor')
  String _activeRole = 'patient';
  String get activeRole => _activeRole;

  void setActiveRole(String role) {
    final clean = role.toLowerCase().trim();
    _activeRole = clean;
    CallService.instance.setActiveRole(clean);
    if (clean.isEmpty) {
      stopGlobalChatNotificationListener();
    } else if (_authSubscription != null || _incomingChatSub != null) {
      _startFirestoreChatsListener();
    }
    debugPrint(
      '[ChatService] Active portal role disetel ke: $_activeRole (Session: $instanceSessionId)',
    );
  }

  StreamSubscription? _incomingChatSub;
  StreamSubscription? _authSubscription;
  String? _listeningUid;
  String? _listeningRole;
  final Set<String> _notifiedMessageKeys = {};
  DateTime _listenerStartTime = DateTime.now();

  void stopGlobalChatNotificationListener() {
    _incomingChatSub?.cancel();
    _incomingChatSub = null;
    _listeningUid = null;
    _listeningRole = null;
  }

  void dispose() {
    _authSubscription?.cancel();
    _authSubscription = null;
    stopGlobalChatNotificationListener();
  }

  /// Mengaktifkan listener notifikasi chat real-time yang terikat peserta & UID aktif.
  void initGlobalChatNotificationListener() {
    _authSubscription?.cancel();
    try {
      _authSubscription = _auth.authStateChanges().listen((user) {
        if (user != null && user.uid.trim().isNotEmpty) {
          _startFirestoreChatsListener();
        } else {
          stopGlobalChatNotificationListener();
        }
      });
    } catch (_) {}

    _startFirestoreChatsListener();
  }

  void _startFirestoreChatsListener() {
    String currentUid = '';
    try {
      currentUid = _auth.currentUser?.uid.trim() ?? '';
    } catch (_) {}

    if (currentUid.isEmpty ||
        (_activeRole != 'patient' && _activeRole != 'doctor')) {
      stopGlobalChatNotificationListener();
      return;
    }

    if (_incomingChatSub != null &&
        _listeningUid == currentUid &&
        _listeningRole == _activeRole) {
      return;
    }

    stopGlobalChatNotificationListener();
    _listeningUid = currentUid;
    _listeningRole = _activeRole;
    _listenerStartTime = DateTime.now().subtract(const Duration(seconds: 2));

    try {
      debugPrint(
        '[ChatService] Memulai listener chat peserta (Session: $instanceSessionId, Role: $_activeRole)...',
      );
      final query = _activeRole == 'doctor'
          ? _firestore
                .collection('chats')
                .where('doctorId', isEqualTo: currentUid)
          : _firestore
                .collection('chats')
                .where('patientId', isEqualTo: currentUid);

      _incomingChatSub = query.snapshots().listen(
        (snapshot) {
          _handleIncomingChatsSnapshot(snapshot);
        },
        onError: (err) {
          debugPrint('[ChatService] Info listener chat: $err');
        },
      );
    } catch (e) {
      _listeningUid = null;
      _listeningRole = null;
      debugPrint('[ChatService] Exception starting chat listener: $e');
    }
  }

  void _handleIncomingChatsSnapshot(QuerySnapshot snapshot) {
    String currentUid = '';
    try {
      currentUid = _auth.currentUser?.uid.trim() ?? '';
    } catch (_) {}
    if (currentUid.isEmpty) return;

    for (final change in snapshot.docChanges) {
      if (change.type != DocumentChangeType.added &&
          change.type != DocumentChangeType.modified) {
        continue;
      }

      final doc = change.doc;
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) continue;

      final pId = (data['patientId'] as String? ?? '').trim();
      final dId = (data['doctorId'] as String? ?? '').trim();
      if (pId != currentUid && dId != currentUid) {
        continue;
      }

      // Pantau sinyal panggilan masuk ganda via chats hanya jika UI video call diaktifkan
      final callSession = data['callSession'] as Map<String, dynamic>?;
      if (callSession != null && CallService.videoCallUiEnabled) {
        CallService.instance.handleIncomingCallFromChat(callSession, doc.id);
      }

      final rawLastMsg = data['lastMessage'];
      final lastMessage = (rawLastMsg is String ? rawLastMsg : '').trim();
      if (lastMessage.isEmpty) continue;

      final lastSenderRole =
          (data['lastSenderRole'] is String
                  ? data['lastSenderRole'] as String
                  : '')
              .trim()
              .toLowerCase();
      // Abaikan status baca pesan dan role yang tidak dikenal
      if (lastSenderRole != 'doctor' && lastSenderRole != 'patient') {
        continue;
      }

      final patientId =
          (data['patientId'] is String ? data['patientId'] as String : '')
              .trim();
      final doctorId =
          (data['doctorId'] is String ? data['doctorId'] as String : '').trim();
      final senderSessionId =
          (data['senderSessionId'] is String
                  ? data['senderSessionId'] as String
                  : '')
              .trim();
      final lastSenderId =
          (data['lastSenderId'] is String ? data['lastSenderId'] as String : '')
              .trim();

      // Defense-in-depth: cocokkan lastSenderId dengan ID peserta peran yang diklaim
      if (lastSenderRole == 'doctor' &&
          (doctorId.isEmpty || lastSenderId != doctorId)) {
        continue;
      }
      if (lastSenderRole == 'patient' &&
          (patientId.isEmpty || lastSenderId != patientId)) {
        continue;
      }

      // 1. CEK IDENTITAS PENGIRIM:
      // Jika dikirim dari tab/port browser ini, JANGAN beri notifikasi ke pengirim sendiri!
      if (senderSessionId.isNotEmpty && senderSessionId == instanceSessionId) {
        continue;
      }

      // Jika UID pengirim sama dengan UID user saat ini DAN role pengirim sama dengan portal ini, lewati
      if (currentUid.isNotEmpty &&
          lastSenderId.isNotEmpty &&
          currentUid == lastSenderId &&
          lastSenderRole == _activeRole) {
        continue;
      }

      // 2. CEK ROLE PORTAL:
      // Notifikasi HANYA masuk ke portal lawan bicara!
      // - Dokter kirim -> notifikasi hanya masuk ke portal PASIEN (bukan portal dokter)
      // - Pasien kirim -> notifikasi hanya masuk ke portal DOKTER (bukan portal pasien)
      if (lastSenderRole == _activeRole) {
        continue;
      }

      // 3. CEK TIMESTAMP:
      // Hanya notifikasi pesan yang masuk setelah listener ini aktif (cegah popup pesan lama saat buka aplikasi)
      DateTime msgTime = DateTime.now();
      final rawTs = data['lastMessageTime'];
      final rawLocalTs = data['lastMessageLocalTime'];
      if (rawTs is Timestamp) {
        msgTime = rawTs.toDate();
      } else if (rawLocalTs is num) {
        msgTime = DateTime.fromMillisecondsSinceEpoch(rawLocalTs.toInt());
      }

      if (msgTime.isBefore(_listenerStartTime)) {
        continue;
      }

      // 4. CEK DUPLIKAT:
      final msgKey =
          "${doc.id}_${data['lastMessageId'] ?? rawLocalTs ?? msgTime.millisecondsSinceEpoch}";
      if (_notifiedMessageKeys.contains(msgKey)) {
        continue;
      }
      _notifiedMessageKeys.add(msgKey);

      if (_notifiedMessageKeys.length > 500) {
        _notifiedMessageKeys.clear();
        _notifiedMessageKeys.add(msgKey);
      }

      // 5. MUNCULKAN NOTIFIKASI POP-UP DI ATAS HP SESUAI TUJUAN PENERIMA!
      debugPrint(
        '[ChatService] Menampilkan notifikasi chat masuk untuk portal: $_activeRole dari pengirim: $lastSenderRole',
      );

      if (_activeRole == 'doctor' && lastSenderRole == 'patient') {
        // Pasien kirim ke dokter -> POP-UP DI PORTAL DOKTER
        NotificationService.instance.showPatientChatNotification(
          patientName: (data['patientName'] as String?)?.isNotEmpty == true
              ? data['patientName']
              : ((data['lastSenderName'] as String?)?.isNotEmpty == true
                    ? data['lastSenderName']
                    : 'Pasien HeartCare'),
          message: lastMessage,
          patientPhoto: data['patientPhoto'] as String?,
          patientId: data['patientId'] as String?,
          chatId: doc.id,
          doctorName: data['doctorName'] as String?,
          doctorPhoto: data['doctorPhoto'] as String?,
          doctorSpecialty: data['doctorSpecialty'] as String?,
        );
      } else if (_activeRole == 'patient' && lastSenderRole == 'doctor') {
        // Dokter kirim ke pasien -> POP-UP DI PORTAL PASIEN
        NotificationService.instance.showDoctorChatNotification(
          doctorName: (data['doctorName'] as String?)?.isNotEmpty == true
              ? data['doctorName']
              : ((data['lastSenderName'] as String?)?.isNotEmpty == true
                    ? data['lastSenderName']
                    : 'Dokter HeartCare'),
          message: lastMessage,
          doctorPhoto: data['doctorPhoto'] as String?,
          doctorSpecialty: data['doctorSpecialty'] as String?,
          chatId: doc.id,
          doctorId: data['doctorId'] as String?,
        );
      }
    }
  }

  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final roomsList = prefs.getStringList(_prefKeyRooms) ?? [];
      for (final item in roomsList) {
        try {
          final room = ChatRoom.fromJson(
            jsonDecode(item) as Map<String, dynamic>,
          );
          _localRooms[room.id] = room;
        } catch (_) {}
      }
    } catch (_) {}
  }

  String _cleanId(String input) {
    return input.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_').toLowerCase();
  }

  static String cleanDoctorName(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(
          RegExp(
            r'(dr\.|dr\b|sp\.jp|spjp|s\.t\.|s\.t|\bst\b|spesialis|jantung)',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'[^a-z0-9]'), ' ')
        .trim();
  }

  /// Mendapatkan atau membuat ruang chat antara pasien dan dokter secara deterministik di Firestore & Cache
  Future<String> getOrCreateChatRoom({
    required String doctorName,
    required String doctorPhoto,
    required String doctorSpecialty,
    String? doctorId,
    String? patientId,
    String? patientName,
    String? patientPhoto,
  }) async {
    User? currentUser;
    try {
      currentUser = _auth.currentUser;
    } catch (_) {}
    final resolvedPatientId =
        patientId ??
        currentUser?.uid ??
        currentUser?.email?.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_') ??
        'patient_user';

    String resolvedDoctorId = (doctorId != null && doctorId.isNotEmpty)
        ? doctorId
        : _cleanId(doctorName);

    // Jika doctorId tidak dioper atau berupa nama, cari di koleksi direktori /doctors yang diizinkan Rules
    if (doctorId == null || doctorId.isEmpty || doctorId == doctorName) {
      try {
        final targetDocName = cleanDoctorName(doctorName);
        if (targetDocName.isNotEmpty) {
          final doctorsSnap = await DoctorService.verifiedActiveDoctorsQuery(
            _firestore,
          ).get();
          for (final doc in doctorsSnap.docs) {
            final data = doc.data();
            if (DoctorService.isRealDoctorAccount(data, doc.id)) {
              final dName =
                  (data['nama'] as String? ?? data['name'] as String? ?? '');
              final cleanDName = cleanDoctorName(dName);
              if (cleanDName.contains(targetDocName) ||
                  targetDocName.contains(cleanDName)) {
                resolvedDoctorId = doc.id;
                break;
              }
            }
          }
        }
      } catch (_) {}
    }

    final chatId =
        'chat_${_cleanId(resolvedPatientId)}_${_cleanId(resolvedDoctorId)}';
    final resolvedPatientName =
        patientName ??
        (currentUser?.displayName?.isNotEmpty == true
            ? currentUser!.displayName!
            : 'Pasien HeartCare');

    final now = _now;
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}";

    final existingCachedRoom = _localRooms[chatId];
    final linkedBooking = _bookingService.getBookingForChat(chatId);
    final resolvedStartAt =
        linkedBooking?.startAt ??
        (linkedBooking != null
            ? BookingService.computeSlotDateTime(
                linkedBooking.dateKey,
                linkedBooking.startMinutes,
              )
            : null) ??
        existingCachedRoom?.startAt;
    final resolvedEndAt =
        linkedBooking?.endAt ??
        (resolvedStartAt != null
            ? resolvedStartAt.add(
                const Duration(minutes: BookingService.requiredDurationMinutes),
              )
            : existingCachedRoom?.endAt);
    final resolvedBookingId =
        linkedBooking?.id ?? existingCachedRoom?.bookingId;
    final resolvedStatus =
        (linkedBooking?.status.isNotEmpty == true
            ? linkedBooking!.status
            : existingCachedRoom?.status);

    // Simpan ke local cache ruangan langsung tanpa menghilangkan metadata booking
    final initialRoom = ChatRoom(
      id: chatId,
      patientId: resolvedPatientId,
      patientName: resolvedPatientName,
      patientPhoto: patientPhoto ?? '',
      doctorId: resolvedDoctorId,
      doctorName: doctorName,
      doctorPhoto: doctorPhoto,
      doctorSpecialty: doctorSpecialty,
      lastMessage:
          existingCachedRoom?.lastMessage ??
          'Halo $resolvedPatientName, Selamat datang di layanan konsultasi HeartCare. Ada yang bisa saya bantu?',
      lastMessageTime: existingCachedRoom?.lastMessageTime ?? now,
      lastSenderRole: existingCachedRoom?.lastSenderRole ?? 'doctor',
      unreadCountDoctor: existingCachedRoom?.unreadCountDoctor ?? 0,
      unreadCountPatient: existingCachedRoom?.unreadCountPatient ?? 0,
      updatedAt: now,
      bookingId: resolvedBookingId,
      startAt: resolvedStartAt,
      endAt: resolvedEndAt,
      status: resolvedStatus,
    );
    _localRooms[chatId] = initialRoom;
    _saveRoomToLocal(initialRoom);

    // Simpan ke Firestore
    try {
      final chatDocRef = _firestore.collection('chats').doc(chatId);
      DocumentSnapshot<Map<String, dynamic>>? docSnap;
      try {
        docSnap = await chatDocRef.get();
      } catch (_) {}

      final currentUid = currentUser?.uid.trim() ?? '';
      final bool isPatientCreator =
          currentUid.isNotEmpty &&
          resolvedPatientId.isNotEmpty &&
          resolvedDoctorId.isNotEmpty &&
          resolvedPatientId != resolvedDoctorId &&
          currentUid == resolvedPatientId;

      if (docSnap == null || !docSnap.exists) {
        if (isPatientCreator) {
          await chatDocRef.set({
            'chatId': chatId,
            'patientId': resolvedPatientId,
            'patientName': resolvedPatientName,
            'patientPhoto': patientPhoto ?? '',
            'doctorId': resolvedDoctorId,
            'doctorName': doctorName,
            'doctorPhoto': doctorPhoto,
            'doctorSpecialty': doctorSpecialty,
            if (resolvedBookingId != null && resolvedBookingId.isNotEmpty)
              'bookingId': resolvedBookingId,
            if (resolvedStartAt != null) ...{
              'startAt': Timestamp.fromDate(resolvedStartAt),
              'startAtMillis': resolvedStartAt.millisecondsSinceEpoch,
            },
            if (resolvedEndAt != null) ...{
              'endAt': Timestamp.fromDate(resolvedEndAt),
              'endAtMillis': resolvedEndAt.millisecondsSinceEpoch,
            },
            if (resolvedStatus != null && resolvedStatus.isNotEmpty) ...{
              'status': resolvedStatus,
              'bookingStatus': resolvedStatus,
            },
            'lastMessage': '',
            'lastMessageTime': FieldValue.serverTimestamp(),
            'lastMessageLocalTime': now.millisecondsSinceEpoch,
            'lastSenderRole': 'patient',
            'lastSenderId': currentUid,
            'unreadCountDoctor': 0,
            'unreadCountPatient': 0,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }

        _addLocalMessage(
          chatId,
          ChatMessage(
            id: 'welcome_msg',
            senderId: resolvedDoctorId,
            senderRole: 'doctor',
            senderName: doctorName,
            message:
                'Halo $resolvedPatientName, Selamat datang di layanan konsultasi HeartCare!\nSaya $doctorName, ada yang bisa saya bantu hari ini?',
            timestamp: now,
            timeFormatted: timeStr,
            isRead: false,
          ),
        );
      } else {
        final firestoreRoom = ChatRoom.fromFirestore(docSnap);
        final inMem = _localRooms[chatId] ?? initialRoom;
        final mergedRoom = inMem.copyWith(
          patientId: firestoreRoom.patientId.isNotEmpty
              ? firestoreRoom.patientId
              : inMem.patientId,
          patientName: (patientName != null && patientName.trim().isNotEmpty)
              ? patientName.trim()
              : (firestoreRoom.patientName.isNotEmpty
                    ? firestoreRoom.patientName
                    : inMem.patientName),
          patientPhoto: (patientPhoto != null && patientPhoto.trim().isNotEmpty)
              ? patientPhoto.trim()
              : firestoreRoom.patientPhoto,
          doctorId: firestoreRoom.doctorId.isNotEmpty
              ? firestoreRoom.doctorId
              : inMem.doctorId,
          doctorName: firestoreRoom.doctorName.isNotEmpty
              ? firestoreRoom.doctorName
              : inMem.doctorName,
          bookingId: firestoreRoom.bookingId ?? inMem.bookingId,
          startAt: firestoreRoom.startAt ?? inMem.startAt,
          endAt: firestoreRoom.endAt ?? inMem.endAt,
          status: firestoreRoom.status ?? inMem.status,
          updatedAt: now,
        );
        _localRooms[chatId] = mergedRoom;
        _saveRoomToLocal(mergedRoom);

        // Dokumen chat sudah ada: perbarui foto/nama pasien hanya jika pemanggil adalah pasien pemilik
        if (currentUid == resolvedPatientId) {
          final existingData = docSnap.data();
          final currentPhotoInDoc =
              (existingData?['patientPhoto'] as String?)?.trim() ?? '';
          final currentNameInDoc =
              (existingData?['patientName'] as String?)?.trim() ?? '';

          final Map<String, dynamic> updates = {};
          if (patientPhoto != null &&
              patientPhoto.trim().isNotEmpty &&
              patientPhoto.trim() != currentPhotoInDoc) {
            updates['patientPhoto'] = patientPhoto.trim();
          }
          if (patientName != null &&
              patientName.trim().isNotEmpty &&
              patientName.trim() != currentNameInDoc) {
            updates['patientName'] = patientName.trim();
          }

          if (updates.isNotEmpty) {
            updates['updatedAt'] = FieldValue.serverTimestamp();
            await chatDocRef.update(updates);
          }
        }
      }
    } catch (e) {
      debugPrint('[ChatService] getOrCreateChatRoom error: $e');
    }

    return chatId;
  }

  /// Memeriksa apakah pesan bot awal sudah pernah dikirim untuk kombinasi pasien & dokter ini.
  Future<bool> hasInitialBotReplied({
    required String chatId,
    String? patientId,
    String? doctorId,
    String? doctorName,
  }) async {
    final cleanDoc = cleanDoctorName(doctorName ?? '');
    final cleanPat = (patientId ?? '').trim().toLowerCase();

    // 1. Cek dari SharedPreferences (instan dan persisten lokal)
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('bot_replied_$chatId') == true) {
        return true;
      }
      if (cleanDoc.isNotEmpty && cleanPat.isNotEmpty) {
        if (prefs.getBool('bot_replied_${cleanPat}_$cleanDoc') == true) {
          return true;
        }
      }
    } catch (_) {}

    // 2. Cek Firestore pada dokumen chat
    try {
      final doc = await _firestore.collection('chats').doc(chatId).get();
      if (doc.exists) {
        final data = doc.data();
        if (data != null && data['hasInitialBotReplied'] == true) {
          return true;
        }
      }
    } catch (_) {}

    // 3. Periksa riwayat pesan: jika pasien sudah pernah mengirim pesan sebelumnya,
    // maka ini BUKAN chat pertama kali.
    final localMsgs = await _loadLocalMessages(chatId);
    final patientMsgs = localMsgs
        .where((m) => m.senderRole == 'patient')
        .toList();
    if (patientMsgs.isNotEmpty) {
      return true;
    }

    return false;
  }

  /// Menandai bahwa bot awal sudah membalas, sehingga pesan balasan berikutnya dari pasien
  /// tidak akan memicu pesan bot otomatis lagi.
  Future<void> markInitialBotReplied({
    required String chatId,
    String? patientId,
    String? doctorId,
    String? doctorName,
  }) async {
    final cleanDoc = cleanDoctorName(doctorName ?? '');
    final cleanPat = (patientId ?? '').trim().toLowerCase();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('bot_replied_$chatId', true);
      if (cleanDoc.isNotEmpty && cleanPat.isNotEmpty) {
        await prefs.setBool('bot_replied_${cleanPat}_$cleanDoc', true);
      }
    } catch (_) {}

    try {
      String authUid = '';
      try {
        authUid = _auth.currentUser?.uid.trim() ?? '';
      } catch (_) {}
      if (authUid.isEmpty || _activeRole == 'doctor') return;
      await _firestore.collection('chats').doc(chatId).update({
        'hasInitialBotReplied': true,
      });
    } catch (_) {}
  }

  void _removeLocalMessage(String chatId, String msgId) {
    final list = _localMessages[chatId];
    if (list == null) return;
    list.removeWhere((m) => m.id == msgId);
    _localMessages[chatId] = list;
    _saveMessagesToLocal(chatId, list);
  }

  void _addLocalMessage(String chatId, ChatMessage msg) {
    final list = _localMessages[chatId] ?? [];
    list.removeWhere((m) => m.id == msg.id);
    list.add(msg);
    _localMessages[chatId] = list;
    _saveMessagesToLocal(chatId, list);
  }

  Future<void> _saveMessagesToLocal(
    String chatId,
    List<ChatMessage> list,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = list.map((m) => jsonEncode(m.toJson())).toList();
      await prefs.setStringList('$_prefPrefixMessages$chatId', encoded);
    } catch (_) {}
  }

  Future<List<ChatMessage>> _loadLocalMessages(String chatId) async {
    if (_localMessages.containsKey(chatId) &&
        _localMessages[chatId]!.isNotEmpty) {
      return _localMessages[chatId]!;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList('$_prefPrefixMessages$chatId') ?? [];
      final result = <ChatMessage>[];
      for (final item in list) {
        try {
          result.add(
            ChatMessage.fromJson(jsonDecode(item) as Map<String, dynamic>),
          );
        } catch (_) {}
      }
      _localMessages[chatId] = result;
      return result;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveRoomToLocal(ChatRoom room) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_prefKeyRooms) ?? [];
      final decoded = <Map<String, dynamic>>[];
      for (final item in list) {
        try {
          decoded.add(jsonDecode(item) as Map<String, dynamic>);
        } catch (_) {}
      }
      decoded.removeWhere((r) => r['id'] == room.id || r['chatId'] == room.id);
      decoded.add(room.toJson());
      await prefs.setStringList(
        _prefKeyRooms,
        decoded.map((e) => jsonEncode(e)).toList(),
      );
    } catch (_) {}
  }

  /// Mengirim pesan baru ke ruang chat real-time
  Future<bool> sendMessage({
    required String chatId,
    required String message,
    required String senderRole, // 'patient' atau 'doctor'
    required String senderName,
    String? attachmentType,
    String? imagePath,
    String? patientId,
    String? patientName,
    String? patientPhoto,
    String? doctorId,
    String? doctorName,
    String? bookingId,
    DateTime? nowOverride,
  }) async {
    User? currentUser;
    try {
      currentUser = _auth.currentUser;
    } catch (_) {}
    final effectiveNow = nowOverride ?? _now;

    final sessionCheck = await fetchAndValidateChatSessionAccess(
      chatId: chatId,
      bookingId: bookingId,
      actingUserId: currentUser?.uid,
      senderRole: senderRole,
      patientId: patientId,
      doctorId: doctorId,
      now: effectiveNow,
    );
    if (!sessionCheck.canSend) {
      debugPrint(
        '[ChatService] sendMessage ditolak ($chatId): ${sessionCheck.reason}',
      );
      return false;
    }

    final senderId =
        currentUser?.uid ??
        (senderRole == 'doctor' ? 'doctor_user' : 'patient_user');

    final now = effectiveNow;
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}";
    final seq = ++_messageSeq;
    final msgId = 'msg_${now.millisecondsSinceEpoch}_${now.microsecond % 1000}_$seq';

    final localMsg = ChatMessage(
      id: msgId,
      senderId: senderId,
      senderRole: senderRole,
      senderName: senderName,
      message: message,
      attachmentType: attachmentType,
      imagePath: imagePath,
      timestamp: now,
      timeFormatted: timeStr,
      isRead: false,
    );

    // 1. Tambahkan ke memori lokal seketika (Optimistic UI)
    _addLocalMessage(chatId, localMsg);

    // 2. Perbarui ringkasan room lokal
    final snippet = message.isNotEmpty
        ? message
        : (imagePath != null && imagePath.isNotEmpty
              ? (attachmentType != null && attachmentType.isNotEmpty
                    ? '📷 $attachmentType'
                    : '📷 Mengirim foto medis')
              : (attachmentType == 'screening'
                    ? '📊 Mengirim hasil skrining jantung'
                    : '📄 Mengirim lampiran'));

    final existingRoom = _localRooms[chatId];
    final resolvedPhoto = (patientPhoto != null && patientPhoto.isNotEmpty)
        ? patientPhoto
        : (existingRoom?.patientPhoto ?? '');

    if (existingRoom != null) {
      final updatedRoom = existingRoom.copyWith(
        patientPhoto: resolvedPhoto,
        lastMessage: snippet,
        lastMessageTime: now,
        lastSenderRole: senderRole,
        unreadCountDoctor: senderRole == 'patient'
            ? existingRoom.unreadCountDoctor + 1
            : existingRoom.unreadCountDoctor,
        unreadCountPatient: senderRole == 'doctor'
            ? existingRoom.unreadCountPatient + 1
            : existingRoom.unreadCountPatient,
        updatedAt: now,
      );
      _localRooms[chatId] = updatedRoom;
      _saveRoomToLocal(updatedRoom);
    }

    // Trigger notifikasi real-time & simpan riwayat notifikasi lokal
    final docName =
        doctorName ?? existingRoom?.doctorName ?? 'Dokter Spesialis Jantung';
    final docPhoto = existingRoom?.doctorPhoto ?? '';
    final docSpec = existingRoom?.doctorSpecialty ?? 'Spesialis Jantung';
    final pName =
        patientName ?? existingRoom?.patientName ?? 'Pasien HeartCare';

    ChatNotificationService.instance.notifyIncomingMessage(
      chatId: chatId,
      messageId: msgId,
      patientId: patientId ?? existingRoom?.patientId,
      doctorId: doctorId ?? existingRoom?.doctorId,
      conversationDoctorName: docName,
      doctorPhoto: docPhoto,
      doctorSpecialty: docSpec,
      patientName: pName,
      senderRole: senderRole == 'doctor'
          ? ChatSenderRole.doctor
          : ChatSenderRole.patient,
      senderName: senderName,
      message: message.isNotEmpty
          ? message
          : (attachmentType == 'image'
                ? '📷 Mengirim foto keluhan'
                : (attachmentType == 'screening'
                      ? '📊 Mengirim hasil skrining jantung'
                      : '📄 Mengirim lampiran')),
      time: timeStr,
    );

    // 3. Simpan ke Firestore secara background jika terautentikasi dan role valid
    bool isCloudSuccess = false;
    final authUid = (currentUser?.uid ?? '').trim();
    final isSpoofedDoctorReplyFromPatient =
        senderRole == 'doctor' &&
        (_activeRole != 'doctor' ||
            ((doctorId ?? '').trim().isNotEmpty &&
                doctorId!.trim() != authUid));
    final isSpoofedPatientFromDoctor =
        senderRole == 'patient' &&
        (_activeRole == 'doctor' ||
            ((patientId ?? '').trim().isNotEmpty &&
                patientId!.trim() != authUid));
    final isValidSenderRole = senderRole == 'patient' || senderRole == 'doctor';

    if (authUid.isNotEmpty &&
        isValidSenderRole &&
        !isSpoofedDoctorReplyFromPatient &&
        !isSpoofedPatientFromDoctor) {
      try {
        final roomRef = _firestore.collection('chats').doc(chatId);
        final msgRef = roomRef.collection('messages').doc(msgId);

        final resolvedPId = (patientId ?? existingRoom?.patientId ?? '').trim();
        final resolvedDId = (doctorId ?? existingRoom?.doctorId ?? '').trim();
        final roomSnap = await roomRef.get();

        final Map<String, dynamic> updatePayload = {
          'lastMessage': snippet,
          'lastMessageTime': FieldValue.serverTimestamp(),
          'lastMessageLocalTime': now.millisecondsSinceEpoch,
          'lastSenderRole': senderRole,
          'lastSenderId': authUid,
          'lastSenderName': senderName,
          'lastMessageId': msgId,
          'senderSessionId': instanceSessionId,
          'updatedAt': FieldValue.serverTimestamp(),
          if (senderRole == 'patient')
            'unreadCountDoctor': FieldValue.increment(1),
          if (senderRole == 'doctor')
            'unreadCountPatient': FieldValue.increment(1),
        };

        if (senderRole == 'patient') {
          final pNameVal =
              (patientName != null && patientName.trim().isNotEmpty)
              ? patientName.trim()
              : (existingRoom?.patientName ?? '').trim();
          if (pNameVal.isNotEmpty) {
            updatePayload['patientName'] = pNameVal;
          }
          if (resolvedPhoto.trim().isNotEmpty) {
            updatePayload['patientPhoto'] = resolvedPhoto.trim();
          }
        } else {
          final dNameVal = (doctorName != null && doctorName.trim().isNotEmpty)
              ? doctorName.trim()
              : (existingRoom?.doctorName ?? '').trim();
          if (dNameVal.isNotEmpty) {
            updatePayload['doctorName'] = dNameVal;
          }
          if (existingRoom != null) {
            if (existingRoom.doctorPhoto.trim().isNotEmpty) {
              updatePayload['doctorPhoto'] = existingRoom.doctorPhoto.trim();
            }
            if (existingRoom.doctorSpecialty.trim().isNotEmpty) {
              updatePayload['doctorSpecialty'] = existingRoom.doctorSpecialty
                  .trim();
            }
          }
        }

        if (!roomSnap.exists) {
          if (resolvedPId.isEmpty ||
              resolvedDId.isEmpty ||
              resolvedPId == resolvedDId ||
              authUid != resolvedPId) {
            return false;
          }
          await roomRef.set({
            ...updatePayload,
            'chatId': chatId,
            'patientId': resolvedPId,
            'doctorId': resolvedDId,
            if ((doctorName ?? existingRoom?.doctorName ?? '')
                .trim()
                .isNotEmpty)
              'doctorName': (doctorName ?? existingRoom?.doctorName ?? '')
                  .trim(),
            if ((existingRoom?.doctorPhoto ?? '').trim().isNotEmpty)
              'doctorPhoto': existingRoom!.doctorPhoto.trim(),
            if ((existingRoom?.doctorSpecialty ?? '').trim().isNotEmpty)
              'doctorSpecialty': existingRoom!.doctorSpecialty.trim(),
            'unreadCountDoctor': 1,
            'unreadCountPatient': 0,
            'createdAt': FieldValue.serverTimestamp(),
          });
        } else {
          await roomRef.update(updatePayload);
        }

        await msgRef.set({
          'id': msgId,
          'senderId': authUid,
          'senderRole': senderRole,
          'senderName': senderName,
          'message': message,
          'attachmentType': attachmentType,
          'imagePath': imagePath,
          'timestamp': FieldValue.serverTimestamp(),
          'localTimestamp': now.millisecondsSinceEpoch,
          'clientTime': timeStr,
          'isRead': false,
        });

        isCloudSuccess = true;
        debugPrint('[ChatService] Sukses kirim pesan ke Firestore: $chatId');
      } catch (e) {
        final errText = e.toString().toLowerCase();
        if (errText.contains('permission-denied') ||
            errText.contains('permission_denied')) {
          _removeLocalMessage(chatId, msgId);
          if (existingRoom != null) {
            _localRooms[chatId] = existingRoom;
            await _saveRoomToLocal(existingRoom);
          }
          unawaited(fetchChatRoom(chatId));
          debugPrint(
            '[ChatService] sendMessage ditolak Firestore Rules ($chatId): $e',
          );
          return false;
        }
        debugPrint(
          '[ChatService] sendMessage Firestore warning (tersimpan di lokal): $e',
        );
      }
    }

    return isCloudSuccess;
  }

  /// Memperbarui foto profil pasien di seluruh ruang chat lokal dan Firestore
  Future<void> updatePatientPhotoInAllChats(
    String patientId,
    String newPhoto,
  ) async {
    if (patientId.isEmpty) return;

    final cleanPId = _cleanId(patientId);

    // 1. Perbarui semua room di memori lokal
    for (final key in _localRooms.keys.toList()) {
      final room = _localRooms[key]!;
      if (_cleanId(room.patientId).contains(cleanPId) ||
          cleanPId.contains(_cleanId(room.patientId))) {
        final updated = room.copyWith(
          patientPhoto: newPhoto,
          updatedAt: DateTime.now(),
        );
        _localRooms[key] = updated;
        _saveRoomToLocal(updated);
      }
    }

    // 2. Perbarui dokumen chats di Firestore milik pasien terautentikasi
    try {
      String authUid = '';
      try {
        authUid = _auth.currentUser?.uid.trim() ?? '';
      } catch (_) {}
      if (authUid.isEmpty || authUid != patientId.trim()) return;

      final querySnap = await _firestore
          .collection('chats')
          .where('patientId', isEqualTo: authUid)
          .get()
          .timeout(const Duration(seconds: 4));

      for (final doc in querySnap.docs) {
        await doc.reference.update({
          'patientPhoto': newPhoto,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (e) {
      debugPrint('[ChatService] updatePatientPhotoInAllChats error: $e');
    }
  }

  /// Helper deterministik untuk menghitung chatId
  String computeChatId({required String patientId, required String doctorId}) {
    return 'chat_${_cleanId(patientId)}_${_cleanId(doctorId)}';
  }

  /// Ambil daftar ruang chat yang tersimpan di cache lokal (sinkron, tanpa menunggu jaringan)
  List<ChatRoom> getCachedRooms() {
    final list = _localRooms.values.toList();
    list.sort((a, b) => b.lastMessageTime.compareTo(a.lastMessageTime));
    return list;
  }

  /// Ambil daftar pesan yang tersimpan di cache lokal untuk room tertentu (sinkron)
  List<ChatMessage> getCachedMessages(String chatId) {
    final list = _localMessages[chatId] ?? [];
    list.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return list;
  }

  /// Real-time stream pesan untuk room chat tertentu (instan dengan cache lokal + Firestore)
  Stream<List<ChatMessage>> getMessagesStream(String chatId) async* {
    // 0. Validasi peserta booking sebelum membuka riwayat atau stream pesan
    final room = _localRooms[chatId] ?? await fetchChatRoom(chatId);
    final access = validateChatSessionAccess(chatId: chatId, room: room);
    if (!access.canRead) {
      yield const [];
      return;
    }

    // 1. Emit data lokal secara instan pada milidetik ke-0 agar tidak pernah stuck loading
    final initialList = await _loadLocalMessages(chatId);
    initialList.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    yield initialList;

    // 2. Stream real-time Firestore dan gabungkan secara mulus
    try {
      final firestoreStream = _firestore
          .collection('chats')
          .doc(chatId)
          .collection('messages')
          .snapshots()
          .handleError((err) {
            debugPrint('[ChatService] getMessagesStream Firestore error: $err');
          });

      await for (final snapshot in firestoreStream) {
        final Map<String, ChatMessage> map = {};

        // Masukkan lokal dulu
        final inMem = _localMessages[chatId] ?? [];
        for (final m in inMem) {
          map[m.id] = m;
        }

        // Timpa dengan data Firestore yang terkonfirmasi
        for (final doc in snapshot.docs) {
          try {
            final m = ChatMessage.fromFirestore(doc);
            map[m.id] = m;
          } catch (_) {}
        }

        final list = map.values.toList();
        list.sort((a, b) => a.timestamp.compareTo(b.timestamp));

        _localMessages[chatId] = list;
        _saveMessagesToLocal(chatId, list);

        yield list;
      }
    } catch (e) {
      debugPrint('[ChatService] getMessagesStream fallback to local cache: $e');
      final fallbackList = await _loadLocalMessages(chatId);
      fallbackList.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      yield fallbackList;
    }
  }

  static List<ChatRoom> filterDoctorRooms(
    List<ChatRoom> allRooms,
    String doctorName, {
    String? doctorId,
  }) {
    final cleanTargetId = (doctorId ?? '').trim().toLowerCase();
    final cleanTargetName = cleanDoctorName(doctorName);

    // Identifikasi dokter target secara spesifik (2 dokter aktif utama HeartCare)
    final isTargetAsya =
        cleanTargetName.contains('asya') ||
        cleanTargetName.contains('catherine') ||
        cleanTargetId.contains('asya');
    final isTargetValent =
        cleanTargetName.contains('valent') ||
        cleanTargetName.contains('kavalera') ||
        cleanTargetId.contains('valent') ||
        cleanTargetId.contains('kavalera');

    final filtered = allRooms.where((room) {
      final rDoctorId = room.doctorId.trim().toLowerCase();
      final rRoomId = room.id.trim().toLowerCase();
      final rDoctorName = cleanDoctorName(room.doctorName);

      final isRoomAsya =
          rDoctorName.contains('asya') ||
          rDoctorName.contains('catherine') ||
          rDoctorId.contains('asya') ||
          rRoomId.contains('asya');

      final isRoomValent =
          rDoctorName.contains('valent') ||
          rDoctorName.contains('kavalera') ||
          rDoctorId.contains('valent') ||
          rDoctorId.contains('kavalera') ||
          rRoomId.contains('valent') ||
          rRoomId.contains('kavalera');

      // 1. Jika dokter saat ini adalah dr. Asya:
      if (isTargetAsya) {
        // Jangan pernah tampilkan percakapan pasien untuk dr. Valent
        if (isRoomValent && !isRoomAsya) {
          return false;
        }
        // Tampilkan jika room memang untuk dr. Asya
        if (isRoomAsya) return true;
        // Atau jika ID dokter pada room cocok dengan ID dr. Asya
        if (cleanTargetId.isNotEmpty &&
            (rDoctorId == cleanTargetId ||
                rDoctorId.contains(cleanTargetId) ||
                cleanTargetId.contains(rDoctorId) ||
                rRoomId.contains(cleanTargetId))) {
          return true;
        }
        return false;
      }

      // 2. Jika dokter saat ini adalah dr. Valent:
      if (isTargetValent) {
        // Jangan pernah tampilkan percakapan pasien untuk dr. Asya
        if (isRoomAsya && !isRoomValent) {
          return false;
        }
        // Tampilkan jika room memang untuk dr. Valent
        if (isRoomValent) return true;
        // Atau jika ID dokter pada room cocok dengan ID dr. Valent
        if (cleanTargetId.isNotEmpty &&
            (rDoctorId == cleanTargetId ||
                rDoctorId.contains(cleanTargetId) ||
                cleanTargetId.contains(rDoctorId) ||
                rRoomId.contains(cleanTargetId))) {
          return true;
        }
        return false;
      }

      // 3. Untuk dokter lainnya secara umum (pencocokan ketat ID atau nama lengkap):
      if (cleanTargetId.isNotEmpty && rDoctorId.isNotEmpty) {
        if (rDoctorId == cleanTargetId ||
            rDoctorId.contains(cleanTargetId) ||
            cleanTargetId.contains(rDoctorId) ||
            rRoomId.contains(cleanTargetId)) {
          return true;
        }
      }

      if (cleanTargetName.isNotEmpty && rDoctorName.isNotEmpty) {
        if (rDoctorName == cleanTargetName ||
            rDoctorName.contains(cleanTargetName) ||
            cleanTargetName.contains(rDoctorName)) {
          return true;
        }
      }

      return false;
    }).toList();

    filtered.sort((a, b) => b.lastMessageTime.compareTo(a.lastMessageTime));
    return filtered;
  }

  // Alias private untuk kompatibilitas internal
  List<ChatRoom> _filterDoctorRooms(
    List<ChatRoom> allRooms,
    String doctorName, {
    String? doctorId,
  }) => filterDoctorRooms(allRooms, doctorName, doctorId: doctorId);

  /// Real-time stream daftar chat untuk dokter tertentu (instan tanpa jeda loading)
  Stream<List<ChatRoom>> getDoctorChatsStream(
    String doctorName, {
    String? doctorId,
  }) async* {
    String currentUid = '';
    try {
      currentUid = _auth.currentUser?.uid.trim() ?? '';
    } catch (_) {}
    final effectiveId = currentUid.isNotEmpty
        ? currentUid
        : (doctorId ?? '').trim();

    // 1. Emit data lokal seketika pada milidetik ke-0 agar dokter dashboard tidak loading
    yield _filterDoctorRooms(
      _localRooms.values.toList(),
      doctorName,
      doctorId: effectiveId,
    );

    if (effectiveId.isEmpty) {
      return;
    }

    // 2. Stream real-time Firestore dibatasi query doctorId sesuai Rules Stage 1B-1.2B
    try {
      await for (final snapshot
          in _firestore
              .collection('chats')
              .where('doctorId', isEqualTo: effectiveId)
              .snapshots()) {
        final Map<String, ChatRoom> map = {};

        // Inisialisasi dari cache lokal
        for (final r in _localRooms.values) {
          map[r.id] = r;
        }

        // Timpa / tambahkan dari dokumen Firestore real-time
        for (final doc in snapshot.docs) {
          try {
            final r = ChatRoom.fromFirestore(doc);
            map[r.id] = r;
            _localRooms[r.id] = r;
          } catch (e) {
            debugPrint('[ChatService] Error parsing room ${doc.id}: $e');
          }
        }

        final filtered = _filterDoctorRooms(
          map.values.toList(),
          doctorName,
          doctorId: effectiveId,
        );
        yield filtered;
      }
    } catch (e) {
      debugPrint('[ChatService] getDoctorChatsStream error: $e');
      yield _filterDoctorRooms(
        _localRooms.values.toList(),
        doctorName,
        doctorId: effectiveId,
      );
    }
  }

  /// Real-time stream daftar chat untuk pasien tertentu
  Stream<List<ChatRoom>> getPatientChatsStream(String patientId) {
    // Query berdasarkan patientId (UID Firebase pasien) - sesuai security rules
    return _firestore
        .collection('chats')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) {
          final Map<String, ChatRoom> map = {};

          // Tambah data lokal dulu
          final cleanPId = _cleanId(patientId);
          for (final r in _localRooms.values) {
            if (_cleanId(r.patientId).contains(cleanPId) ||
                cleanPId.contains(_cleanId(r.patientId))) {
              map[r.id] = r;
            }
          }

          // Timpa dengan data Firestore
          for (final doc in snapshot.docs) {
            try {
              final r = ChatRoom.fromFirestore(doc);
              map[r.id] = r;
              _localRooms[r.id] = r;
            } catch (_) {}
          }

          final list = map.values.toList();
          list.sort((a, b) => b.lastMessageTime.compareTo(a.lastMessageTime));
          return list;
        });
  }

  /// Menandai pesan telah dibaca (mereset unread counter)
  Future<void> markMessagesAsRead(String chatId, String currentRole) async {
    try {
      final room = _localRooms[chatId];
      if (room != null) {
        final access = validateChatSessionAccess(chatId: chatId, room: room);
        if (!access.canRead) return;

        final updated = room.copyWith(
          lastSenderRole: currentRole == 'doctor'
              ? 'doctor_read'
              : 'patient_read',
          unreadCountDoctor: currentRole == 'doctor'
              ? 0
              : room.unreadCountDoctor,
          unreadCountPatient: currentRole == 'patient'
              ? 0
              : room.unreadCountPatient,
          updatedAt: DateTime.now(),
        );
        _localRooms[chatId] = updated;
        _saveRoomToLocal(updated);

        // Sinkronkan ke ChatNotificationService
        ChatNotificationService.instance.markAsRead(
          room.doctorName,
          viewerRole: currentRole == 'doctor'
              ? ChatSenderRole.doctor
              : ChatSenderRole.patient,
          patientId: room.patientId,
          doctorId: room.doctorId,
        );
      }

      String authUid = '';
      try {
        authUid = _auth.currentUser?.uid.trim() ?? '';
      } catch (_) {}
      if (authUid.isEmpty ||
          (currentRole != 'doctor' && currentRole != 'patient')) {
        return;
      }

      final roomRef = _firestore.collection('chats').doc(chatId);
      if (currentRole == 'doctor') {
        await roomRef.update({
          'unreadCountDoctor': 0,
          'lastSenderRole': 'doctor_read',
        });
      } else {
        await roomRef.update({
          'unreadCountPatient': 0,
          'lastSenderRole': 'patient_read',
        });
      }
    } catch (_) {}
  }
}
