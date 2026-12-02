import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'doctor_service.dart';
import 'reminder_notification_service.dart';

class _SlotAlreadyBookedException implements Exception {
  const _SlotAlreadyBookedException();
}

class _BookingValidationException implements Exception {
  const _BookingValidationException(this.message);
  final String message;
}

/// Model untuk menyimpan data booking jadwal konsultasi dokter
class DoctorBooking {
  final String id;
  final String doctorId;
  final String doctorName;
  final String doctorSpecialty;
  final String doctorPhoto;
  final String dateKey; // Format: "YYYY-MM-DD" e.g. "2026-09-02"
  final String dateDisplay; // Contoh: "Sel, 2 September 2026"
  final int startMinutes; // Menit sejak tengah malam (contoh: 08:00 = 480)
  final int endMinutes; // Menit sejak tengah malam (contoh: 08.30 = 510)
  final int durationMinutes; // Wajib 30 menit
  final String timeSlot; // Contoh: "08.00–08.30"
  final String status; // "Menunggu Konfirmasi", "Diterima", "Ditolak", "Selesai", "Dibatalkan"
  final String? patientId;
  final String? patientName;
  final String? patientPhoto;
  final String? patientPhone;
  final String? rejectionReason;
  final String? notes;
  final String chatId;
  final DateTime? startAt;
  final DateTime? endAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  DoctorBooking({
    required this.id,
    required this.doctorId,
    required this.doctorName,
    required this.doctorSpecialty,
    required this.doctorPhoto,
    required this.dateKey,
    required this.dateDisplay,
    required this.startMinutes,
    required this.endMinutes,
    this.durationMinutes = 30,
    required this.timeSlot,
    this.status = 'Menunggu Konfirmasi',
    this.patientId,
    this.patientName,
    this.patientPhoto,
    this.patientPhone,
    this.rejectionReason,
    this.notes,
    String? chatId,
    DateTime? startAt,
    DateTime? endAt,
    DateTime? createdAt,
    this.updatedAt,
  }) : chatId = (chatId != null && chatId.trim().isNotEmpty)
           ? chatId.trim()
           : BookingService.resolveChatIdForParticipants(
               patientId: patientId,
               doctorId: doctorId,
               doctorName: doctorName,
             ),
       startAt =
           startAt ?? BookingService.computeSlotDateTime(dateKey, startMinutes),
       endAt =
           endAt ??
           ((startAt ??
                   BookingService.computeSlotDateTime(dateKey, startMinutes))
               ?.add(Duration(minutes: durationMinutes))),
       createdAt = createdAt ?? DateTime.now();

  DoctorBooking copyWith({
    String? id,
    String? doctorId,
    String? doctorName,
    String? doctorSpecialty,
    String? doctorPhoto,
    String? dateKey,
    String? dateDisplay,
    int? startMinutes,
    int? endMinutes,
    int? durationMinutes,
    String? timeSlot,
    String? status,
    String? patientId,
    String? patientName,
    String? patientPhoto,
    String? patientPhone,
    String? rejectionReason,
    String? notes,
    String? chatId,
    DateTime? startAt,
    DateTime? endAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final nextPatientId = patientId ?? this.patientId;
    final nextDoctorId = doctorId ?? this.doctorId;
    final nextDoctorName = doctorName ?? this.doctorName;
    final resolvedChatId =
        (chatId != null && chatId.trim().isNotEmpty)
        ? chatId.trim()
        : (this.chatId.isNotEmpty
              ? this.chatId
              : BookingService.resolveChatIdForParticipants(
                  patientId: nextPatientId,
                  doctorId: nextDoctorId,
                  doctorName: nextDoctorName,
                ));

    return DoctorBooking(
      id: id ?? this.id,
      doctorId: nextDoctorId,
      doctorName: nextDoctorName,
      doctorSpecialty: doctorSpecialty ?? this.doctorSpecialty,
      doctorPhoto: doctorPhoto ?? this.doctorPhoto,
      dateKey: dateKey ?? this.dateKey,
      dateDisplay: dateDisplay ?? this.dateDisplay,
      startMinutes: startMinutes ?? this.startMinutes,
      endMinutes: endMinutes ?? this.endMinutes,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      timeSlot: timeSlot ?? this.timeSlot,
      status: status ?? this.status,
      patientId: nextPatientId,
      patientName: patientName ?? this.patientName,
      patientPhoto: patientPhoto ?? this.patientPhoto,
      patientPhone: patientPhone ?? this.patientPhone,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      notes: notes ?? this.notes,
      chatId: resolvedChatId,
      startAt: startAt ?? this.startAt,
      endAt: endAt ?? this.endAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => toMap();
  factory DoctorBooking.fromJson(Map<String, dynamic> json) =>
      DoctorBooking.fromMap(json);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'doctorId': doctorId,
      'doctorName': doctorName,
      'doctorSpecialty': doctorSpecialty,
      'doctorPhoto': doctorPhoto,
      'dateKey': dateKey,
      'dateDisplay': dateDisplay,
      'startMinutes': startMinutes,
      'endMinutes': endMinutes,
      'durationMinutes': durationMinutes,
      'timeSlot': timeSlot,
      'status': status,
      'patientId': patientId,
      'patientName': patientName,
      'patientPhoto': patientPhoto,
      'patientPhone': patientPhone,
      'rejectionReason': rejectionReason,
      'notes': notes,
      'chatId': chatId,
      if (startAt != null) 'startAt': startAt!.toIso8601String(),
      if (endAt != null) 'endAt': endAt!.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    };
  }

  factory DoctorBooking.fromMap(Map<String, dynamic> map) {
    final doctorId = map['doctorId'] as String? ?? '';
    final doctorName = map['doctorName'] as String? ?? '';
    final patientId = map['patientId'] as String?;
    final rawChatId = (map['chatId'] as String? ?? '').trim();
    final dateKey = map['dateKey'] as String? ?? '';
    final startMinutes = (map['startMinutes'] as num?)?.toInt() ?? 0;
    final durationMinutes = (map['durationMinutes'] as num?)?.toInt() ?? 30;
    final parsedStartAt =
        BookingService.parseDateTimeValue(map['startAt']) ??
        BookingService.parseDateTimeValue(map['startAtMillis']) ??
        BookingService.computeSlotDateTime(dateKey, startMinutes);
    final parsedEndAt =
        BookingService.parseDateTimeValue(map['endAt']) ??
        BookingService.parseDateTimeValue(map['endAtMillis']) ??
        parsedStartAt?.add(Duration(minutes: durationMinutes));

    return DoctorBooking(
      id: map['id'] as String? ?? '',
      doctorId: doctorId,
      doctorName: doctorName,
      doctorSpecialty: map['doctorSpecialty'] as String? ?? '',
      doctorPhoto: map['doctorPhoto'] as String? ?? '',
      dateKey: dateKey,
      dateDisplay: map['dateDisplay'] as String? ?? '',
      startMinutes: startMinutes,
      endMinutes: (map['endMinutes'] as num?)?.toInt() ?? 0,
      durationMinutes: durationMinutes,
      timeSlot: map['timeSlot'] as String? ?? '',
      status: map['status'] as String? ?? 'Menunggu Konfirmasi',
      patientId: patientId,
      patientName: map['patientName'] as String?,
      patientPhoto: map['patientPhoto'] as String?,
      patientPhone: map['patientPhone'] as String?,
      rejectionReason: map['rejectionReason'] as String?,
      notes: map['notes'] as String?,
      chatId: rawChatId.isNotEmpty
          ? rawChatId
          : BookingService.resolveChatIdForParticipants(
              patientId: patientId,
              doctorId: doctorId,
              doctorName: doctorName,
            ),
      startAt: parsedStartAt,
      endAt: parsedEndAt,
      createdAt:
          BookingService.parseDateTimeValue(map['createdAt']) ?? DateTime.now(),
      updatedAt: BookingService.parseDateTimeValue(map['updatedAt']),
    );
  }
}

/// Model jadwal praktik yang ditentukan oleh dokter sendiri
class DoctorPracticeSchedule {
  final String id;
  final String doctorId;
  final String doctorName;
  final String dateKey; // Format: "YYYY-MM-DD" e.g. "2026-09-02"
  final String dateDisplay; // "Sel, 2 September 2026"
  final String dayName; // "Sen", "Sel", "Rab", "Kam", "Jum", "Sab", "Min"
  final String dayNumber; // "1", "2", "3", dst.
  final int startMinutes; // default 480 (08.00)
  final int endMinutes; // default 720 (12.00)
  final int durationMinutes; // 15, 30, 45, atau 60
  final bool hasBreak;
  final int? breakStartMinutes; // e.g. 720 (12.00)
  final int? breakEndMinutes; // e.g. 780 (13.00)
  final bool isActive; // true = Praktik dibuka, false = Libur / Ditutup
  final DateTime createdAt;
  final DateTime? updatedAt;

  DoctorPracticeSchedule({
    required this.id,
    required this.doctorId,
    required this.doctorName,
    required this.dateKey,
    required this.dateDisplay,
    this.dayName = '',
    this.dayNumber = '',
    this.startMinutes = 480,
    this.endMinutes = 720,
    this.durationMinutes = 30,
    this.hasBreak = false,
    this.breakStartMinutes,
    this.breakEndMinutes,
    this.isActive = true,
    DateTime? createdAt,
    this.updatedAt,
  }) : createdAt = createdAt ?? DateTime.now();

  DoctorPracticeSchedule copyWith({
    String? id,
    String? doctorId,
    String? doctorName,
    String? dateKey,
    String? dateDisplay,
    String? dayName,
    String? dayNumber,
    int? startMinutes,
    int? endMinutes,
    int? durationMinutes,
    bool? hasBreak,
    int? breakStartMinutes,
    int? breakEndMinutes,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DoctorPracticeSchedule(
      id: id ?? this.id,
      doctorId: doctorId ?? this.doctorId,
      doctorName: doctorName ?? this.doctorName,
      dateKey: dateKey ?? this.dateKey,
      dateDisplay: dateDisplay ?? this.dateDisplay,
      dayName: dayName ?? this.dayName,
      dayNumber: dayNumber ?? this.dayNumber,
      startMinutes: startMinutes ?? this.startMinutes,
      endMinutes: endMinutes ?? this.endMinutes,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      hasBreak: hasBreak ?? this.hasBreak,
      breakStartMinutes: breakStartMinutes ?? this.breakStartMinutes,
      breakEndMinutes: breakEndMinutes ?? this.breakEndMinutes,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => toMap();
  factory DoctorPracticeSchedule.fromJson(Map<String, dynamic> json) =>
      DoctorPracticeSchedule.fromMap(json);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'doctorId': doctorId,
      'doctorName': doctorName,
      'dateKey': dateKey,
      'dateDisplay': dateDisplay,
      'dayName': dayName,
      'dayNumber': dayNumber,
      'startMinutes': startMinutes,
      'endMinutes': endMinutes,
      'durationMinutes': durationMinutes,
      'hasBreak': hasBreak,
      'breakStartMinutes': breakStartMinutes,
      'breakEndMinutes': breakEndMinutes,
      'isActive': isActive,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  factory DoctorPracticeSchedule.fromMap(Map<String, dynamic> map) {
    return DoctorPracticeSchedule(
      id: map['id'] as String? ?? '',
      doctorId: map['doctorId'] as String? ?? '',
      doctorName: map['doctorName'] as String? ?? '',
      dateKey: map['dateKey'] as String? ?? '',
      dateDisplay: map['dateDisplay'] as String? ?? '',
      dayName: map['dayName'] as String? ?? '',
      dayNumber: map['dayNumber'] as String? ?? '',
      startMinutes: (map['startMinutes'] as num?)?.toInt() ?? 480,
      endMinutes: (map['endMinutes'] as num?)?.toInt() ?? 720,
      durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 30,
      hasBreak: map['hasBreak'] as bool? ?? false,
      breakStartMinutes: (map['breakStartMinutes'] as num?)?.toInt(),
      breakEndMinutes: (map['breakEndMinutes'] as num?)?.toInt(),
      isActive: map['isActive'] as bool? ?? true,
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'].toString())
          : null,
    );
  }
}

/// Model representasi slot waktu konsultasi pada UI
class TimeSlotItem {
  final int startMinutes;
  final int endMinutes;
  final String label; // "08.00–08.30"
  final String startTime; // "08.00"
  final String endTime; // "08.30"
  final String period; // "Pagi", "Siang", "Sore"
  final bool isBooked;
  final bool isBreak;
  final DoctorBooking? booking;

  const TimeSlotItem({
    required this.startMinutes,
    required this.endMinutes,
    required this.label,
    required this.startTime,
    required this.endTime,
    required this.period,
    required this.isBooked,
    this.isBreak = false,
    this.booking,
  });
}

/// Layanan terpusat manajemen jadwal praktik dokter dan booking pasien
class BookingService extends ChangeNotifier {
  BookingService._();
  static final BookingService instance = BookingService._();

  static const int requiredDurationMinutes = 30;
  static const String _prefKeyBookings = 'heartcare_doctor_bookings_v2';
  static const String _prefKeySchedules = 'heartcare_doctor_schedules_v2';
  static const String _prefKeyNotifKeys = 'heartcare_booking_notif_keys_v1';

  final List<DoctorBooking> _bookings = [];
  final List<DoctorPracticeSchedule> _schedules = [];
  final Set<String> _firestoreBookingIds = {};
  final Set<String> _firestorePatientBookingIds = {};
  final Set<String> _firestoreDoctorBookingIds = {};
  final Set<String> _firestoreScheduleIds = {};
  final Map<String, Map<String, dynamic>> _remoteSlotLocks = {};
  final Set<String> _dispatchedNotificationKeys = {};
  final Map<String, Future<void>> _inFlightSlotLocks = {};

  bool _initialized = false;
  static int _bookingSeq = 0;

  FirebaseFirestore? _firestoreOverride;
  FirebaseAuth? _authOverride;
  Future<void> Function(DoctorBooking booking, String eventType)?
      _notificationDispatcherOverride;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _bookingsPatientSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _bookingsDoctorSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _schedulesSub;
  StreamSubscription<User?>? _authStateSub;
  String _listeningBookingsUid = '';

  FirebaseFirestore get _effectiveFirestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _effectiveAuth => _authOverride ?? FirebaseAuth.instance;

  bool get _canUseFirestore {
    if (_firestoreOverride != null) return true;
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  User? get _currentAuthUser {
    try {
      return _effectiveAuth.currentUser;
    } catch (_) {
      return null;
    }
  }

  static bool _isFirestoreUnavailableError(Object e) {
    if (e is MissingPluginException || e is UnimplementedError) return true;
    final msg = e.toString();
    return msg.contains('no-app') ||
        msg.contains('MissingPluginException') ||
        msg.contains('No Firebase App') ||
        msg.contains("type 'Null' is not a subtype of");
  }

  @visibleForTesting
  Set<String> get dispatchedNotificationKeys =>
      Set.unmodifiable(_dispatchedNotificationKeys);

  void _startAuthStateListener() {
    _authStateSub?.cancel();
    _authStateSub = null;
    if (!_canUseFirestore) return;
    try {
      _authStateSub = _effectiveAuth.authStateChanges().listen((user) {
        final nextUid = (user?.uid ?? '').trim();
        if (nextUid != _listeningBookingsUid) {
          _listenToFirestoreBookings();
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  @visibleForTesting
  void configureForTesting({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    Future<void> Function(DoctorBooking booking, String eventType)? onNotify,
  }) {
    _firestoreOverride = firestore;
    _authOverride = auth;
    _notificationDispatcherOverride = onNotify;
    if (firestore != null) {
      _startAuthStateListener();
      _listenToFirestoreBookings();
      _listenToFirestoreSchedules();
    }
  }

  @visibleForTesting
  Future<void> resetForTesting({bool clearPrefs = true}) async {
    await _bookingsPatientSub?.cancel();
    await _bookingsDoctorSub?.cancel();
    await _schedulesSub?.cancel();
    await _authStateSub?.cancel();
    _bookingsPatientSub = null;
    _bookingsDoctorSub = null;
    _schedulesSub = null;
    _authStateSub = null;
    _listeningBookingsUid = '';
    _firestoreOverride = null;
    _authOverride = null;
    _notificationDispatcherOverride = null;
    _bookings.clear();
    _schedules.clear();
    _firestoreBookingIds.clear();
    _firestorePatientBookingIds.clear();
    _firestoreDoctorBookingIds.clear();
    _firestoreScheduleIds.clear();
    _remoteSlotLocks.clear();
    _dispatchedNotificationKeys.clear();
    _inFlightSlotLocks.clear();
    _initialized = false;
    if (clearPrefs) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_prefKeyBookings);
        await prefs.remove(_prefKeySchedules);
        await prefs.remove(_prefKeyNotifKeys);
      } catch (_) {}
    }
    notifyListeners();
  }

  List<DoctorBooking> get bookings => List.unmodifiable(_bookings);
  List<DoctorPracticeSchedule> get schedules => List.unmodifiable(_schedules);

  static String _cleanId(String input) {
    return input.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_').toLowerCase();
  }

  /// Menghitung chatId deterministik agar pasien & dokter masuk ke room yang sama.
  static String computeBookingChatId({
    required String patientId,
    required String doctorId,
  }) {
    return 'chat_${_cleanId(patientId)}_${_cleanId(doctorId)}';
  }

  static String resolveChatIdForParticipants({
    String? patientId,
    required String doctorId,
    String? doctorName,
  }) {
    final pId = (patientId ?? '').trim();
    final dId = doctorId.trim().isNotEmpty
        ? doctorId.trim()
        : (doctorName ?? '').trim();
    if (pId.isEmpty || dId.isEmpty) return '';
    return computeBookingChatId(patientId: pId, doctorId: dId);
  }

  static String buildSlotLockId({
    required String doctorId,
    required String dateKey,
    required int startMinutes,
  }) {
    return 'slot_${_cleanId(doctorId)}_${_cleanId(dateKey)}_$startMinutes';
  }

  static const List<String> _shortWeekdays = [
    'Sen',
    'Sel',
    'Rab',
    'Kam',
    'Jum',
    'Sab',
    'Min',
  ];

  static const List<String> _monthNamesId = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  /// Membuat daftar tanggal konsultasi 7 hari ke depan dari [referenceDate] (default: hari ini).
  static List<Map<String, String>> buildUpcomingDateOptions({
    DateTime? referenceDate,
    int daysCount = 7,
  }) {
    final raw = referenceDate ?? DateTime.now();
    final base = DateTime(raw.year, raw.month, raw.day);
    return List<Map<String, String>>.generate(daysCount, (index) {
      final dt = base.add(Duration(days: index));
      final dayShort = _shortWeekdays[dt.weekday - 1];
      final monthName = _monthNamesId[dt.month - 1];
      final key =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
      return {
        'day': dayShort,
        'date': '${dt.day}',
        'num': '${dt.day}',
        'key': key,
        'full': '$dayShort, ${dt.day} $monthName ${dt.year}',
        'monthYear': '$monthName ${dt.year}',
      };
    });
  }

  /// Konversi `dateKey` ("YYYY-MM-DD") + menit sejak 00:00 menjadi [DateTime] lokal.
  static DateTime? computeSlotDateTime(String dateKey, int minutes) {
    final match = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(dateKey);
    if (match == null) return null;
    final year = int.tryParse(match.group(1)!);
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateTime(year, month, day).add(Duration(minutes: minutes));
  }

  static DateTime? parseDateTimeValue(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is Timestamp) return raw.toDate();
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  static bool isConfirmedChatStatus(String? rawStatus) {
    final s = (rawStatus ?? '').trim().toLowerCase();
    return s == 'confirmed' ||
        s == 'in_progress' ||
        s == 'diterima' ||
        s == 'accepted' ||
        s == 'booked';
  }

  static bool isWithinSessionWindow(
    DateTime now,
    DateTime startAt,
    DateTime endAt,
  ) {
    return !now.isBefore(startAt) && now.isBefore(endAt);
  }

  static bool isBlockingStatus(String? rawStatus) {
    final status = (rawStatus ?? '').trim().toLowerCase();
    return status == 'menunggu konfirmasi' ||
        status == 'diterima' ||
        status == 'booked' ||
        status == 'pending' ||
        status == 'accepted' ||
        status == 'confirmed' ||
        status == 'in_progress';
  }

  static bool isCancelledStatus(String? rawStatus) {
    final status = (rawStatus ?? '').trim().toLowerCase();
    return status == 'dibatalkan' ||
        status == 'cancelled' ||
        status == 'canceled';
  }

  static bool isTerminalStatus(String? rawStatus) {
    final status = (rawStatus ?? '').trim().toLowerCase();
    return isCancelledStatus(status) ||
        status == 'ditolak' ||
        status == 'rejected' ||
        status == 'selesai' ||
        status == 'completed';
  }

  static bool isValidStatusTransition(String currentStatus, String nextStatus) {
    if (isTerminalStatus(currentStatus)) return false;
    final curr = currentStatus.trim().toLowerCase();
    final next = nextStatus.trim().toLowerCase();
    if (next == 'in_progress') {
      return curr == 'confirmed' ||
          curr == 'diterima' ||
          curr == 'accepted' ||
          curr == 'booked';
    }
    if (curr == 'in_progress' &&
        (next == 'diterima' || next == 'accepted' || next == 'confirmed')) {
      return false;
    }
    return next == 'diterima' ||
        next == 'accepted' ||
        next == 'ditolak' ||
        next == 'rejected' ||
        next == 'selesai' ||
        next == 'completed' ||
        isCancelledStatus(next);
  }

  /// Menentukan status terjadwal booking berdasarkan rentang waktu [startAt, endAt).
  /// - `confirmed` -> `in_progress` ketika `now` berada di `[startAt, endAt)`.
  /// - `confirmed` / `in_progress` -> `completed` ketika `now >= endAt` (tetap berakhir sesuai jadwal meski terlambat atau tidak hadir).
  static String resolveScheduledStatus(DoctorBooking booking, {DateTime? now}) {
    if (isTerminalStatus(booking.status)) return booking.status;
    if (!isConfirmedChatStatus(booking.status)) return booking.status;

    final current = now ?? DateTime.now();
    final DateTime? startAt =
        booking.startAt ?? computeSlotDateTime(booking.dateKey, booking.startMinutes);
    if (startAt == null) return booking.status;
    final DateTime endAt =
        booking.endAt ?? startAt.add(const Duration(minutes: requiredDurationMinutes));

    if (!current.isBefore(endAt)) {
      return 'completed';
    }
    if (!current.isBefore(startAt)) {
      final curr = booking.status.trim().toLowerCase();
      if (curr == 'confirmed' ||
          curr == 'diterima' ||
          curr == 'accepted' ||
          curr == 'booked') {
        return 'in_progress';
      }
    }
    return booking.status;
  }

  static bool _isDemoSeedBooking(DoctorBooking booking) {
    return booking.doctorId.isEmpty &&
        (booking.id.startsWith('seed_') ||
            booking.id == 'booking_pending_1' ||
            booking.id == 'booking_completed_1');
  }

  static bool _isDemoSeedSchedule(DoctorPracticeSchedule schedule) {
    return schedule.doctorId.isEmpty && schedule.id.startsWith('sched_default_');
  }

  /// Helper konversi menit sejak 00:00 ke format string jam (HH.mm)
  static String formatMinutes(int minutes) {
    final int h = minutes ~/ 60;
    final int m = minutes % 60;
    final String hStr = h.toString().padLeft(2, '0');
    final String mStr = m.toString().padLeft(2, '0');
    return '$hStr.$mStr';
  }

  /// Mengecek apakah dua rentang waktu saling bertabrakan (overlap)
  /// Matematika overlap: max(startA, startB) < min(endA, endB)
  static bool checkOverlap(int startA, int endA, int startB, int endB) {
    final int maxStart = startA > startB ? startA : startB;
    final int minEnd = endA < endB ? endA : endB;
    return maxStart < minEnd;
  }

  static const Set<String> _legacyDummyBookingIds = {
    'booking_pending_1',
    'seed_booked_morning',
    'booking_completed_1',
  };

  /// Inisialisasi data dari lokal cache & sinkronisasi Firestore
  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. Muat data booking (saring booking dummy lama dengan doctorId kosong)
      final String? rawBookings = prefs.getString(_prefKeyBookings);
      if (rawBookings != null && rawBookings.isNotEmpty) {
        final List decoded = jsonDecode(rawBookings) as List;
        _bookings.clear();
        bool removedDummy = false;
        for (final item in decoded) {
          final map = item is Map<String, dynamic>
              ? item
              : (item is Map ? Map<String, dynamic>.from(item) : null);
          if (map == null) continue;
          final booking = DoctorBooking.fromMap(map);
          if (_legacyDummyBookingIds.contains(booking.id) ||
              !DoctorService.isValidDoctorId(booking.doctorId)) {
            removedDummy = true;
            continue;
          }
          _bookings.add(booking);
        }
        if (removedDummy) {
          await _persistBookings();
        }
      }

      // 2. Muat data jadwal praktik dokter (saring jadwal dummy lama)
      final String? rawSchedules = prefs.getString(_prefKeySchedules);
      if (rawSchedules != null && rawSchedules.isNotEmpty) {
        final List decoded = jsonDecode(rawSchedules) as List;
        _schedules.clear();
        bool removedDummySched = false;
        for (final item in decoded) {
          final map = item is Map<String, dynamic>
              ? item
              : (item is Map ? Map<String, dynamic>.from(item) : null);
          if (map == null) continue;
          final sched = DoctorPracticeSchedule.fromMap(map);
          if (sched.id.startsWith('sched_default_') ||
              !DoctorService.isValidDoctorId(sched.doctorId)) {
            removedDummySched = true;
            continue;
          }
          _schedules.add(sched);
        }
        if (removedDummySched) {
          await _persistSchedules();
        }
      }

      // 3. Muat riwayat key notifikasi yang sudah terkirim agar tidak berulang
      final List<String> savedNotifKeys =
          prefs.getStringList(_prefKeyNotifKeys) ?? const [];
      _dispatchedNotificationKeys.addAll(savedNotifKeys);

      // 4. Sinkronkan status booking yang jadwalnya berjalan/berakhir saat app sempat tertutup
      try {
        await syncScheduledBookingStatuses();
      } catch (e) {
        debugPrint('[BookingService] Gagal sinkronisasi status awal: $e');
      }

      // 5. Sinkronkan ke/dari Firestore di background jika online
      _startAuthStateListener();
      _listenToFirestoreBookings();
      _listenToFirestoreSchedules();
    } catch (e) {
      debugPrint('[BookingService] Inisialisasi: $e');
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  Future<void> _persistBookings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _bookings.map((b) => b.toMap()).toList();
      await prefs.setString(_prefKeyBookings, jsonEncode(list));
    } catch (e) {
      debugPrint('[BookingService] Gagal simpan booking lokal: $e');
    }
  }

  Future<void> _persistSchedules() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _schedules.map((s) => s.toMap()).toList();
      await prefs.setString(_prefKeySchedules, jsonEncode(list));
    } catch (e) {
      debugPrint('[BookingService] Gagal simpan jadwal lokal: $e');
    }
  }

  Future<void> _persistNotifKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = _dispatchedNotificationKeys.toList();
      final trimmed = keys.length > 200
          ? keys.sublist(keys.length - 200)
          : keys;
      await prefs.setStringList(_prefKeyNotifKeys, trimmed);
    } catch (e) {
      debugPrint('[BookingService] Gagal simpan riwayat notifikasi: $e');
    }
  }

  void _mergeScopedBookingsSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
    Set<String> scopedIds,
  ) {
    bool changed = false;
    final seenIds = <String>{};

    for (final doc in snapshot.docs) {
      final data = Map<String, dynamic>.from(doc.data());
      if ((data['id'] as String? ?? '').trim().isEmpty) {
        data['id'] = doc.id;
      }
      final booking = DoctorBooking.fromMap(data);
      seenIds.add(booking.id);
      scopedIds.add(booking.id);
      _firestoreBookingIds.add(booking.id);

      final idx = _bookings.indexWhere((b) => b.id == booking.id);
      if (idx >= 0) {
        _bookings[idx] = booking;
        changed = true;
      } else {
        _bookings.insert(0, booking);
        changed = true;
      }
    }

    final removedIds = scopedIds.difference(seenIds);
    if (removedIds.isNotEmpty) {
      scopedIds.removeAll(removedIds);
      for (final id in removedIds) {
        if (!_firestorePatientBookingIds.contains(id) &&
            !_firestoreDoctorBookingIds.contains(id)) {
          _bookings.removeWhere((b) => b.id == id);
          _firestoreBookingIds.remove(id);
          changed = true;
        }
      }
    }

    if (changed) {
      _persistBookings();
      notifyListeners();
    }
  }

  void _listenToFirestoreBookings() {
    _bookingsPatientSub?.cancel();
    _bookingsDoctorSub?.cancel();
    _bookingsPatientSub = null;
    _bookingsDoctorSub = null;
    _firestorePatientBookingIds.clear();
    _firestoreDoctorBookingIds.clear();

    if (!_canUseFirestore) {
      _listeningBookingsUid = '';
      return;
    }

    final authUid = (_currentAuthUser?.uid ?? '').trim();
    _listeningBookingsUid = authUid;
    if (authUid.isEmpty) return;

    try {
      _bookingsPatientSub = _effectiveFirestore
          .collection('consultation_bookings')
          .where('patientId', isEqualTo: authUid)
          .snapshots()
          .listen(
            (snap) => _mergeScopedBookingsSnapshot(
              snap,
              _firestorePatientBookingIds,
            ),
            onError: (_) {},
          );
    } catch (_) {}

    try {
      _bookingsDoctorSub = _effectiveFirestore
          .collection('consultation_bookings')
          .where('doctorId', isEqualTo: authUid)
          .snapshots()
          .listen(
            (snap) => _mergeScopedBookingsSnapshot(
              snap,
              _firestoreDoctorBookingIds,
            ),
            onError: (_) {},
          );
    } catch (_) {}
  }

  /// Query booking pasien yang terfilter langsung berdasarkan `patientId`.
  Future<List<DoctorBooking>> fetchBookingsForPatient(String patientId) async {
    final cleanId = patientId.trim();
    if (cleanId.isEmpty) return const [];
    if (_canUseFirestore) {
      try {
        final snap = await _effectiveFirestore
            .collection('consultation_bookings')
            .where('patientId', isEqualTo: cleanId)
            .get();
        _mergeScopedBookingsSnapshot(snap, _firestorePatientBookingIds);
      } catch (e) {
        if (!_isFirestoreUnavailableError(e)) {
          debugPrint('[BookingService] Gagal muat booking pasien: $e');
        }
      }
    }
    return _bookings.where((b) => (b.patientId ?? '').trim() == cleanId).toList();
  }

  /// Query booking dokter yang terfilter langsung berdasarkan `doctorId`.
  Future<List<DoctorBooking>> fetchBookingsForDoctor(String doctorId) async {
    final cleanId = doctorId.trim();
    if (cleanId.isEmpty) return const [];
    if (_canUseFirestore) {
      try {
        final snap = await _effectiveFirestore
            .collection('consultation_bookings')
            .where('doctorId', isEqualTo: cleanId)
            .get();
        _mergeScopedBookingsSnapshot(snap, _firestoreDoctorBookingIds);
      } catch (e) {
        if (!_isFirestoreUnavailableError(e)) {
          debugPrint('[BookingService] Gagal muat booking dokter: $e');
        }
      }
    }
    return getDoctorBookings(cleanId);
  }

  void _listenToFirestoreSchedules() {
    if (!_canUseFirestore) return;
    _schedulesSub?.cancel();
    _schedulesSub = null;
    try {
      _schedulesSub = _effectiveFirestore
          .collection('doctor_schedules')
          .snapshots()
          .listen((snapshot) {
            bool changed = false;
            final seenIds = <String>{};

            for (final doc in snapshot.docs) {
              final data = Map<String, dynamic>.from(doc.data());
              if ((data['id'] as String? ?? '').trim().isEmpty) {
                data['id'] = doc.id;
              }
              final schedule = DoctorPracticeSchedule.fromMap(data);
              seenIds.add(schedule.id);
              _firestoreScheduleIds.add(schedule.id);

              final idx = _schedules.indexWhere((s) => s.id == schedule.id);
              if (idx >= 0) {
                _schedules[idx] = schedule;
                changed = true;
              } else {
                _schedules.add(schedule);
                changed = true;
              }
            }

            final removedIds = _firestoreScheduleIds.difference(seenIds);
            if (removedIds.isNotEmpty) {
              _schedules.removeWhere((s) => removedIds.contains(s.id));
              _firestoreScheduleIds.removeAll(removedIds);
              changed = true;
            }

            if (changed) {
              _persistSchedules();
              notifyListeners();
            }
          }, onError: (_) {});
    } catch (_) {}
  }

  // ==========================================================================
  // MANAJEMEN BOOKING PASIEN
  // ==========================================================================

  DoctorBooking? getBookingById(String bookingId) {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx < 0) return null;
    return _bookings[idx];
  }

  String? getChatIdForBooking(String bookingId) {
    final booking = getBookingById(bookingId);
    if (booking == null) return null;
    if (booking.chatId.isNotEmpty) return booking.chatId;
    return resolveChatIdForParticipants(
      patientId: booking.patientId,
      doctorId: booking.doctorId,
      doctorName: booking.doctorName,
    );
  }

  /// Cek apakah peserta berhak mengakses chat untuk booking tertentu.
  bool isParticipantOfBooking({
    required DoctorBooking booking,
    required String userId,
  }) {
    final cleanUid = userId.trim();
    if (cleanUid.isEmpty) return false;
    final pId = (booking.patientId ?? '').trim();
    final dId = booking.doctorId.trim();
    if (pId.isNotEmpty && pId == cleanUid) return true;
    if (dId.isNotEmpty && dId == cleanUid) return true;
    return false;
  }

  /// Cari booking terbaru (prioritas yang aktif/confirmed) yang terhubung ke [chatId].
  DoctorBooking? getBookingForChat(String chatId, {String? bookingId}) {
    final cleanBookingId = (bookingId ?? '').trim();
    if (cleanBookingId.isNotEmpty) {
      final direct = getBookingById(cleanBookingId);
      if (direct != null) return direct;
    }

    final cleanChatId = chatId.trim();
    if (cleanChatId.isEmpty) return null;

    final matches = _bookings.where((b) => b.chatId == cleanChatId).toList();
    if (matches.isEmpty) return null;

    matches.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final active = matches.where((b) => isConfirmedChatStatus(b.status));
    if (active.isNotEmpty) return active.first;
    return matches.first;
  }

  /// Cek apakah suatu slot bertabrakan dengan booking aktif atau lock slot di Firestore.
  bool isSlotBooked({
    String? doctorId,
    required String dateKey,
    required int startMinutes,
    required int endMinutes,
  }) {
    if (getBookingForSlot(
          doctorId: doctorId,
          dateKey: dateKey,
          startMinutes: startMinutes,
          endMinutes: endMinutes,
        ) !=
        null) {
      return true;
    }

    final cleanTargetDoctorId = (doctorId ?? '').trim();
    for (final lock in _remoteSlotLocks.values) {
      if (lock['isBlocked'] != true) continue;
      if (!isBlockingStatus(lock['status'] as String?)) continue;
      final lockDoctorId = (lock['doctorId'] as String? ?? '').trim();
      if (cleanTargetDoctorId.isNotEmpty && lockDoctorId != cleanTargetDoctorId) {
        continue;
      }
      final lockDateKey = (lock['dateKey'] as String? ?? '').trim();
      if (lockDateKey != dateKey) continue;
      final rStart = (lock['startMinutes'] as num?)?.toInt() ?? -1;
      final rEnd = (lock['endMinutes'] as num?)?.toInt() ?? -1;
      if (rStart >= 0 &&
          rEnd > rStart &&
          checkOverlap(startMinutes, endMinutes, rStart, rEnd)) {
        return true;
      }
    }
    return false;
  }

  /// Ambil objek booking yang menduduki slot tertentu (jika ada)
  DoctorBooking? getBookingForSlot({
    String? doctorId,
    required String dateKey,
    required int startMinutes,
    required int endMinutes,
  }) {
    final cleanTargetDoctorId = (doctorId ?? '').trim();

    for (final booking in _bookings) {
      if (!isBlockingStatus(booking.status)) continue;

      // Filter ketat kesesuaian dokter
      if (cleanTargetDoctorId.isNotEmpty) {
        if (booking.doctorId.trim() != cleanTargetDoctorId) {
          continue;
        }
      } else if (booking.doctorId.trim().isNotEmpty) {
        continue;
      }

      if (cleanTargetDoctorId.isNotEmpty && _isDemoSeedBooking(booking)) {
        continue;
      }

      final bool matchesDate =
          booking.dateKey == 'default' ||
          booking.dateKey == dateKey ||
          booking.dateKey.contains(dateKey) ||
          dateKey.contains(booking.dateKey);

      if (matchesDate) {
        if (checkOverlap(
          startMinutes,
          endMinutes,
          booking.startMinutes,
          booking.endMinutes,
        )) {
          return booking;
        }
      }
    }
    return null;
  }

  /// Ambil daftar booking khusus dokter tertentu (diurutkan dari yang terbaru)
  List<DoctorBooking> getDoctorBookings(String doctorId, {String? doctorName}) {
    final cleanDocId = doctorId.trim().toLowerCase();
    final cleanDocName = (doctorName ?? '').trim().toLowerCase();

    final result = _bookings.where((b) {
      final bDocId = b.doctorId.trim().toLowerCase();
      // Cocokkan UID / Document ID dokter yang sebenarnya
      if (cleanDocId.isNotEmpty && bDocId.isNotEmpty) {
        return bDocId == cleanDocId;
      }
      // Hanya cocokkan berdasarkan nama jika booking lama tidak memiliki doctorId
      if (bDocId.isEmpty &&
          cleanDocName.isNotEmpty &&
          b.doctorName.trim().isNotEmpty) {
        final bName = b.doctorName.trim().toLowerCase();
        if (bName.contains(cleanDocName) || cleanDocName.contains(bName)) {
          return true;
        }
      }

      return false;
    }).toList();

    result.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  /// Hitung jumlah permintaan booking yang berstatus 'Menunggu Konfirmasi'
  int getPendingBookingsCount(String doctorId, {String? doctorName}) {
    final list = getDoctorBookings(doctorId, doctorName: doctorName);
    return list.where((b) {
      final s = b.status.trim().toLowerCase();
      return s == 'menunggu konfirmasi' || s == 'pending';
    }).length;
  }

  /// Membatalkan booking oleh pasien atau dokter sehingga slot kembali tersedia.
  Future<bool> cancelBooking(
    String bookingId, {
    String? reason,
    String? actorId,
  }) {
    return updateBookingStatus(
      bookingId,
      'Dibatalkan',
      rejectionReason: reason,
      actorId: actorId,
    );
  }

  /// Sinkronkan status booking terjadwal (`confirmed` -> `in_progress` -> `completed`)
  /// berdasarkan waktu aktual tanpa menggeser jadwal apabila peserta terlambat atau tidak hadir.
  Future<int> syncScheduledBookingStatuses({
    DateTime? now,
    String? actorId,
  }) async {
    final effectiveNow = now ?? DateTime.now();
    int updatedCount = 0;
    final snapshot = List<DoctorBooking>.from(_bookings);
    for (final booking in snapshot) {
      final nextStatus = resolveScheduledStatus(booking, now: effectiveNow);
      if (nextStatus != booking.status) {
        final ok = await updateBookingStatus(
          booking.id,
          nextStatus,
          actorId: actorId,
          evaluatedAt: effectiveNow,
        );
        if (ok) {
          updatedCount++;
        }
      }
    }
    return updatedCount;
  }

  /// Update status booking (Terima, Tolak, Sedang Berlangsung, Selesai, Dibatalkan) secara atomik
  Future<bool> updateBookingStatus(
    String bookingId,
    String newStatus, {
    String? rejectionReason,
    String? actorId,
    DateTime? evaluatedAt,
  }) async {
    int idx = _bookings.indexWhere((b) => b.id == bookingId);
    DoctorBooking? current = idx >= 0 ? _bookings[idx] : null;

    if (current == null && _canUseFirestore) {
      try {
        final snap = await _effectiveFirestore
            .collection('consultation_bookings')
            .doc(bookingId)
            .get();
        if (snap.exists && snap.data() != null) {
          final map = Map<String, dynamic>.from(snap.data()!);
          if ((map['id'] as String? ?? '').trim().isEmpty) {
            map['id'] = snap.id;
          }
          current = DoctorBooking.fromMap(map);
        }
      } catch (e) {
        if (!_isFirestoreUnavailableError(e)) {
          debugPrint('[BookingService] Gagal membaca booking $bookingId: $e');
        }
      }
    }

    if (current == null) return false;
    if (!isValidStatusTransition(current.status, newStatus)) {
      return false;
    }

    final effectiveActorId = (actorId ?? _currentAuthUser?.uid ?? '').trim();
    if (_authOverride != null && effectiveActorId.isEmpty) {
      return false;
    }

    if (effectiveActorId.isNotEmpty) {
      final bool isCancel = isCancelledStatus(newStatus);
      final String normalizedNext = newStatus.trim().toLowerCase();
      final bool isScheduledCompleted =
          (normalizedNext == 'completed' || normalizedNext == 'selesai') &&
          resolveScheduledStatus(current, now: evaluatedAt ?? DateTime.now()) ==
              'completed';
      final bool isParticipantTimeSync =
          normalizedNext == 'in_progress' || isScheduledCompleted;
      final String docId = current.doctorId.trim();
      final String patId = (current.patientId ?? '').trim();

      if (isCancel || isParticipantTimeSync) {
        final bool hasParticipantIds = docId.isNotEmpty || patId.isNotEmpty;
        if (hasParticipantIds &&
            effectiveActorId != docId &&
            effectiveActorId != patId) {
          return false;
        }
      } else {
        // Terima / Tolak / Selesai manual sebelum endAt hanya boleh oleh dokter terkait
        if (docId.isNotEmpty && effectiveActorId != docId) {
          return false;
        }
      }
    }

    final updated = current.copyWith(
      status: newStatus,
      rejectionReason: rejectionReason ?? current.rejectionReason,
      updatedAt: DateTime.now(),
    );

    if (_canUseFirestore) {
      final String effectiveDoctorId = updated.doctorId.trim().isNotEmpty
          ? updated.doctorId.trim()
          : updated.doctorName.trim();
      final String lockId = buildSlotLockId(
        doctorId: effectiveDoctorId,
        dateKey: updated.dateKey,
        startMinutes: updated.startMinutes,
      );
      final bookingsCol = _effectiveFirestore.collection('consultation_bookings');
      final locksCol = _effectiveFirestore.collection('consultation_slot_locks');
      final chatsCol = _effectiveFirestore.collection('chats');
      final bookingRef = bookingsCol.doc(bookingId);
      final lockRef = locksCol.doc(lockId);
      final chatRef = updated.chatId.isNotEmpty
          ? chatsCol.doc(updated.chatId)
          : null;

      try {
        await _effectiveFirestore.runTransaction((tx) async {
          final bookingSnap = await tx.get(bookingRef);
          final lockSnap = await tx.get(lockRef);
          final chatSnap = chatRef != null ? await tx.get(chatRef) : null;

          if (bookingSnap.exists && bookingSnap.data() != null) {
            final serverStatus =
                bookingSnap.data()!['status'] as String? ?? current!.status;
            if (!isValidStatusTransition(serverStatus, newStatus)) {
              throw const _BookingValidationException(
                'Transisi status booking tidak valid.',
              );
            }
          }

          tx.set(
            bookingRef,
            {
              'status': newStatus,
              if (updated.rejectionReason != null)
                'rejectionReason': updated.rejectionReason,
              'updatedAt': (updated.updatedAt ?? DateTime.now()).toIso8601String(),
            },
            SetOptions(merge: true),
          );

          if (!isBlockingStatus(newStatus) && lockSnap.exists) {
            final lockData = lockSnap.data() ?? const <String, dynamic>{};
            final lockBookingId = (lockData['bookingId'] as String? ?? '').trim();
            if (lockBookingId.isEmpty ||
                lockBookingId == bookingId ||
                isBlockingStatus(lockData['status'] as String?)) {
              tx.set(lockRef, {
                'lockId': lockId,
                'bookingId': bookingId,
                'doctorId': effectiveDoctorId,
                'dateKey': updated.dateKey,
                'startMinutes': updated.startMinutes,
                'endMinutes': updated.endMinutes,
                'status': newStatus,
                'isBlocked': false,
                'releasedAt': DateTime.now().toIso8601String(),
                'updatedAt': DateTime.now().toIso8601String(),
              }, SetOptions(merge: true));
            }
          }

          if (chatRef != null && chatSnap != null && chatSnap.exists) {
            final chatBookingId =
                (chatSnap.data()?['bookingId'] as String? ?? '').trim();
            if (chatBookingId.isEmpty || chatBookingId == bookingId) {
              tx.set(chatRef, {
                'bookingId': bookingId,
                'status': newStatus,
                'bookingStatus': newStatus,
                'updatedAt': Timestamp.fromDate(DateTime.now()),
              }, SetOptions(merge: true));
            }
          }
        });
      } on _BookingValidationException {
        return false;
      } catch (e) {
        if (!_isFirestoreUnavailableError(e) || _firestoreOverride != null) {
          debugPrint('[BookingService] Gagal update status transaksi: $e');
          return false;
        }
      }

      if (!isBlockingStatus(newStatus)) {
        _remoteSlotLocks[lockId] = {
          'lockId': lockId,
          'bookingId': bookingId,
          'doctorId': effectiveDoctorId,
          'dateKey': updated.dateKey,
          'startMinutes': updated.startMinutes,
          'endMinutes': updated.endMinutes,
          'status': newStatus,
          'isBlocked': false,
        };
      }
    }

    idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      _bookings[idx] = updated;
    } else {
      _bookings.insert(0, updated);
    }
    await _persistBookings();
    notifyListeners();

    await _dispatchBookingNotificationSafely(
      updated,
      'status_${newStatus.trim().toLowerCase()}',
    );

    return true;
  }

  Future<T> _withSlotLock<T>(
    String lockKey,
    Future<T> Function() action,
  ) async {
    while (_inFlightSlotLocks.containsKey(lockKey)) {
      await _inFlightSlotLocks[lockKey];
    }
    final completer = Completer<void>();
    _inFlightSlotLocks[lockKey] = completer.future;
    try {
      return await action();
    } finally {
      _inFlightSlotLocks.remove(lockKey);
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> _dispatchBookingNotificationSafely(
    DoctorBooking booking,
    String eventType,
  ) async {
    final normalizedEvent = eventType.trim().toLowerCase();
    final isCancelOrReject =
        isCancelledStatus(booking.status) ||
        booking.status.trim().toLowerCase() == 'ditolak' ||
        booking.status.trim().toLowerCase() == 'rejected' ||
        normalizedEvent.contains('dibatalkan') ||
        normalizedEvent.contains('cancel') ||
        normalizedEvent.contains('ditolak') ||
        normalizedEvent.contains('reject');

    if (isCancelOrReject) {
      try {
        await ReminderNotificationService.instance.cancelRemindersForBooking(
          bookingId: booking.id,
          chatId: booking.chatId.isNotEmpty ? booking.chatId : null,
        );
      } catch (e) {
        debugPrint(
          '[BookingService] Gagal membatalkan reminder booking ${booking.id}: $e',
        );
      }
    }

    final String dedupeKey = 'booking_${booking.id}_$eventType';
    if (_dispatchedNotificationKeys.contains(dedupeKey)) {
      return;
    }
    _dispatchedNotificationKeys.add(dedupeKey);
    await _persistNotifKeys();

    try {
      if (_notificationDispatcherOverride != null) {
        await _notificationDispatcherOverride!(booking, eventType);
        return;
      }

      if (eventType == 'created') {
        final chatIdValue = booking.chatId.isNotEmpty ? booking.chatId : null;
        await ReminderNotificationService.instance.scheduleConsultationReminder(
          doctorName: booking.doctorName,
          doctorSpecialty: booking.doctorSpecialty,
          doctorPhoto: booking.doctorPhoto,
          doctorId: booking.doctorId,
          chatId: chatIdValue,
          patientId: booking.patientId,
          patientName: booking.patientName,
          bookingId: booking.id,
          targetRole: 'patient',
          isDoctorView: false,
          startAt: booking.startAt,
          endAt: booking.endAt,
          timeSlot: booking.timeSlot,
          dateDisplay: booking.dateDisplay,
          timingLabel: 'Otomatis Aktif',
          notifyImmediately: true,
        );
        await ReminderNotificationService.instance.scheduleConsultationReminder(
          doctorName: booking.doctorName,
          doctorSpecialty: booking.doctorSpecialty,
          doctorPhoto: booking.doctorPhoto,
          doctorId: booking.doctorId,
          chatId: chatIdValue,
          patientId: booking.patientId,
          patientName: booking.patientName,
          bookingId: booking.id,
          targetRole: 'doctor',
          isDoctorView: true,
          startAt: booking.startAt,
          endAt: booking.endAt,
          timeSlot: booking.timeSlot,
          dateDisplay: booking.dateDisplay,
          timingLabel: 'Otomatis Aktif',
          notifyImmediately: true,
        );
      }
    } catch (e) {
      // Kegagalan notifikasi tidak boleh membatalkan booking
      debugPrint('[BookingService] Notifikasi booking gagal (booking tetap valid): $e');
    }
  }

  /// Membuat pesanan slot baru dari pasien secara atomik (otomatis confirmed, wajib durasi 30 menit).
  Future<bool> bookSlot({
    required String doctorId,
    required String doctorName,
    required String doctorSpecialty,
    required String doctorPhoto,
    required String dateKey,
    required String dateDisplay,
    required int startMinutes,
    required int endMinutes,
    required int durationMinutes,
    required String timeSlot,
    String? patientId,
    String? patientName,
    String? patientPhoto,
    String? patientPhone,
    String? notes,
    String? chatId,
    DateTime? startAt,
    DateTime? endAt,
    String status = 'confirmed',
  }) async {
    // 1. Durasi konsultasi wajib tepat 30 menit
    if (durationMinutes != requiredDurationMinutes ||
        (endMinutes - startMinutes) != requiredDurationMinutes ||
        startMinutes < 0 ||
        endMinutes > 1440 ||
        dateKey.trim().isEmpty) {
      return false;
    }

    final DateTime? resolvedStartAt =
        startAt ?? computeSlotDateTime(dateKey, startMinutes);
    final DateTime? resolvedEndAt =
        endAt ??
        resolvedStartAt?.add(const Duration(minutes: requiredDurationMinutes));
    if (resolvedStartAt != null &&
        resolvedEndAt != null &&
        resolvedEndAt.difference(resolvedStartAt).inMinutes !=
            requiredDurationMinutes) {
      return false;
    }

    // Booking otomatis confirmed setelah slot berhasil dipesan
    final String normalizedStatus =
        (status.trim().isEmpty ||
            status.trim().toLowerCase() == 'menunggu konfirmasi')
        ? 'confirmed'
        : status.trim();

    // 2. Validasi ID dokter asli (bukan kosong/dummy) & peserta booking
    final String cleanDoctorId = doctorId.trim();
    if (!DoctorService.isValidDoctorId(cleanDoctorId)) {
      debugPrint(
        '[BookingService] Booking ditolak: doctorId tidak valid atau dummy ($doctorId).',
      );
      return false;
    }
    final String cleanDoctorName = doctorName.trim();
    final String effectiveDoctorId = cleanDoctorId;

    final authUser = _currentAuthUser;
    if (_authOverride != null && authUser == null) {
      return false;
    }

    final String rawPatientId = (patientId ?? '').trim();
    final String rawPatientName = (patientName ?? '').trim();
    late final String effectivePatientId;

    if (authUser != null && authUser.uid.trim().isNotEmpty) {
      final authUid = authUser.uid.trim();
      if (rawPatientId.isNotEmpty && rawPatientId != authUid) {
        return false; // Dilarang memesan atas nama UID pasien lain
      }
      effectivePatientId = authUid;
    } else {
      effectivePatientId = rawPatientId;
      if (effectivePatientId.isEmpty && rawPatientName.isEmpty) {
        return false;
      }
    }

    // Pasien dan dokter tidak boleh merupakan identitas yang sama
    if (effectivePatientId.isNotEmpty &&
        effectivePatientId == effectiveDoctorId) {
      return false;
    }

    // 3. Resolusi & validasi chat room deterministik untuk satu booking
    final String canonicalChatId = effectivePatientId.isNotEmpty
        ? computeBookingChatId(
            patientId: effectivePatientId,
            doctorId: effectiveDoctorId,
          )
        : (chatId ?? '').trim();
    if (chatId != null &&
        chatId.trim().isNotEmpty &&
        canonicalChatId.isNotEmpty &&
        chatId.trim() != canonicalChatId) {
      return false;
    }

    final String lockId = buildSlotLockId(
      doctorId: effectiveDoctorId,
      dateKey: dateKey.trim(),
      startMinutes: startMinutes,
    );

    return _withSlotLock<bool>(lockId, () async {
      DoctorPracticeSchedule? schedule = getDoctorScheduleForDate(
        cleanDoctorId,
        dateKey,
        doctorName: cleanDoctorName,
      );

      // Sinkronkan jadwal & validasi akun dokter dari Firestore jika tersedia
      if (_canUseFirestore && cleanDoctorId.isNotEmpty) {
        try {
          final doctorSnap = await _effectiveFirestore
              .collection('doctors')
              .doc(cleanDoctorId)
              .get();
          if (doctorSnap.exists && doctorSnap.data() != null) {
            final docData = doctorSnap.data()!;
            if (DoctorService.isDoctorDeactivated(docData) ||
                (docData['role'] as String? ?? '').trim().toLowerCase() ==
                    'patient') {
              return false;
            }
          }

          final firestoreSched = await fetchDoctorScheduleFromFirestore(
            doctorId: cleanDoctorId,
            dateKey: dateKey,
            doctorName: cleanDoctorName,
          );
          if (firestoreSched != null) {
            schedule = firestoreSched;
          }
        } catch (e) {
          if (!_isFirestoreUnavailableError(e) && _firestoreOverride != null) {
            debugPrint('[BookingService] Gagal verifikasi dokter/jadwal: $e');
          }
        }
      }

      // Validasi kesesuaian slot terhadap jadwal praktik dokter spesifik
      if (schedule != null && schedule.doctorId.trim().isNotEmpty) {
        if (!schedule.isActive) return false;
        if (startMinutes < schedule.startMinutes ||
            endMinutes > schedule.endMinutes) {
          return false;
        }
        if (schedule.hasBreak &&
            schedule.breakStartMinutes != null &&
            schedule.breakEndMinutes != null &&
            checkOverlap(
              startMinutes,
              endMinutes,
              schedule.breakStartMinutes!,
              schedule.breakEndMinutes!,
            )) {
          return false;
        }
      }

      final now = DateTime.now();
      final booking = DoctorBooking(
        id: 'booking_${now.microsecondsSinceEpoch}_${++_bookingSeq}',
        doctorId: cleanDoctorId,
        doctorName: doctorName,
        doctorSpecialty: doctorSpecialty,
        doctorPhoto: doctorPhoto,
        dateKey: dateKey,
        dateDisplay: dateDisplay,
        startMinutes: startMinutes,
        endMinutes: endMinutes,
        durationMinutes: requiredDurationMinutes,
        timeSlot: timeSlot,
        status: normalizedStatus,
        patientId: effectivePatientId.isNotEmpty ? effectivePatientId : null,
        patientName: patientName,
        patientPhoto: patientPhoto,
        patientPhone: patientPhone,
        notes: notes,
        chatId: canonicalChatId,
        startAt: resolvedStartAt,
        endAt: resolvedEndAt,
        createdAt: now,
      );

      bool handledByFirestore = false;
      if (_canUseFirestore) {
        final bookingsCol = _effectiveFirestore.collection(
          'consultation_bookings',
        );
        final locksCol = _effectiveFirestore.collection(
          'consultation_slot_locks',
        );
        final schedulesCol = _effectiveFirestore.collection('doctor_schedules');
        final chatsCol = _effectiveFirestore.collection('chats');

        try {
          // Cek ketersediaan slot via consultation_slot_locks (kompatibel dengan participant-only booking Rules)
          final existingLockQuery = await locksCol
              .where('doctorId', isEqualTo: cleanDoctorId)
              .where('dateKey', isEqualTo: dateKey)
              .get();

          for (final doc in existingLockQuery.docs) {
            final data = doc.data();
            final isBlocked = data['isBlocked'] == true;
            final remoteStatus = data['status'] as String?;
            if (!isBlocked || !isBlockingStatus(remoteStatus)) continue;
            final rStart = (data['startMinutes'] as num?)?.toInt() ?? -1;
            final rEnd = (data['endMinutes'] as num?)?.toInt() ?? -1;
            if (rStart >= 0 &&
                rEnd > rStart &&
                checkOverlap(startMinutes, endMinutes, rStart, rEnd)) {
              return false;
            }
          }

          final lockRef = locksCol.doc(lockId);
          final bookingRef = bookingsCol.doc(booking.id);
          final scheduleRef =
              (schedule != null &&
                  schedule.id.isNotEmpty &&
                  !_isDemoSeedSchedule(schedule))
              ? schedulesCol.doc(schedule.id)
              : null;
          final chatRef = booking.chatId.isNotEmpty
              ? chatsCol.doc(booking.chatId)
              : null;

          await _effectiveFirestore.runTransaction((tx) async {
            final lockSnap = await tx.get(lockRef);

            if (lockSnap.exists && lockSnap.data() != null) {
              final lockData = lockSnap.data()!;
              final bool lockFlag = lockData['isBlocked'] == true;
              final bool lockStatusBlocking = isBlockingStatus(
                lockData['status'] as String?,
              );
              if (lockFlag && lockStatusBlocking) {
                throw const _SlotAlreadyBookedException();
              }

              final existingBookingId =
                  (lockData['bookingId'] as String? ?? '').trim();
              final lockPatientId =
                  (lockData['patientId'] as String? ?? '').trim();
              if (existingBookingId.isNotEmpty &&
                  (effectivePatientId.isEmpty ||
                      lockPatientId == effectivePatientId)) {
                final existingBookingSnap = await tx.get(
                  bookingsCol.doc(existingBookingId),
                );
                if (existingBookingSnap.exists) {
                  final existingStatus =
                      existingBookingSnap.data()?['status'] as String?;
                  if (isBlockingStatus(existingStatus)) {
                    throw const _SlotAlreadyBookedException();
                  }
                }
              }
            }

            if (scheduleRef != null) {
              final schedSnap = await tx.get(scheduleRef);
              if (schedSnap.exists && schedSnap.data() != null) {
                final remoteSched = DoctorPracticeSchedule.fromMap(
                  schedSnap.data()!,
                );
                if (!remoteSched.isActive ||
                    startMinutes < remoteSched.startMinutes ||
                    endMinutes > remoteSched.endMinutes ||
                    (remoteSched.hasBreak &&
                        remoteSched.breakStartMinutes != null &&
                        remoteSched.breakEndMinutes != null &&
                        checkOverlap(
                          startMinutes,
                          endMinutes,
                          remoteSched.breakStartMinutes!,
                          remoteSched.breakEndMinutes!,
                        ))) {
                  throw const _BookingValidationException(
                    'Slot tidak lagi sesuai jadwal praktik dokter.',
                  );
                }
              }
            }

            final chatSnap = chatRef != null ? await tx.get(chatRef) : null;

            tx.set(bookingRef, booking.toMap());
            tx.set(lockRef, {
              'lockId': lockId,
              'bookingId': booking.id,
              'doctorId': effectiveDoctorId,
              'patientId': booking.patientId ?? '',
              'dateKey': dateKey,
              'startMinutes': startMinutes,
              'endMinutes': endMinutes,
              'durationMinutes': requiredDurationMinutes,
              'status': booking.status,
              'isBlocked': true,
              'chatId': booking.chatId,
              'updatedAt': now.toIso8601String(),
            });

            if (chatRef != null && chatSnap != null) {
              final Map<String, dynamic> chatSessionPayload = {
                'chatId': booking.chatId,
                'bookingId': booking.id,
                'patientId': booking.patientId ?? '',
                'patientName': (booking.patientName ?? '').trim().isNotEmpty
                    ? booking.patientName!.trim()
                    : 'Pasien HeartCare',
                'patientPhoto': booking.patientPhoto ?? '',
                'doctorId': booking.doctorId,
                'doctorName': booking.doctorName,
                'doctorPhoto': booking.doctorPhoto,
                'doctorSpecialty': booking.doctorSpecialty,
                if (booking.startAt != null) ...{
                  'startAt': Timestamp.fromDate(booking.startAt!),
                  'startAtMillis': booking.startAt!.millisecondsSinceEpoch,
                },
                if (booking.endAt != null) ...{
                  'endAt': Timestamp.fromDate(booking.endAt!),
                  'endAtMillis': booking.endAt!.millisecondsSinceEpoch,
                },
                'dateKey': booking.dateKey,
                'startMinutes': booking.startMinutes,
                'endMinutes': booking.endMinutes,
                'durationMinutes': requiredDurationMinutes,
                'status': booking.status,
                'bookingStatus': booking.status,
                'updatedAt': Timestamp.fromDate(now),
              };

              if (!chatSnap.exists) {
                tx.set(chatRef, {
                  ...chatSessionPayload,
                  'lastMessage': '',
                  'lastMessageTime': Timestamp.fromDate(now),
                  'lastMessageLocalTime': now.millisecondsSinceEpoch,
                  'lastSenderRole': 'patient',
                  'lastSenderId': effectivePatientId,
                  'unreadCountDoctor': 0,
                  'unreadCountPatient': 0,
                  'createdAt': Timestamp.fromDate(now),
                });
              } else {
                tx.set(chatRef, chatSessionPayload, SetOptions(merge: true));
              }
            }
          });

          _firestoreBookingIds.add(booking.id);
          _remoteSlotLocks[lockId] = {
            'lockId': lockId,
            'bookingId': booking.id,
            'doctorId': effectiveDoctorId,
            'patientId': booking.patientId ?? '',
            'dateKey': dateKey,
            'startMinutes': startMinutes,
            'endMinutes': endMinutes,
            'durationMinutes': requiredDurationMinutes,
            'status': booking.status,
            'isBlocked': true,
            'chatId': booking.chatId,
          };
          handledByFirestore = true;
        } on _SlotAlreadyBookedException {
          return false;
        } on _BookingValidationException {
          return false;
        } catch (e) {
          if (!_isFirestoreUnavailableError(e) || _firestoreOverride != null) {
            debugPrint('[BookingService] Transaksi booking gagal: $e');
            return false;
          }
        }
      }

      if (!handledByFirestore) {
        // Fallback lokal terproteksi mutex ketika Firestore tidak tersedia (offline/widget test)
        if (isSlotBooked(
          doctorId: cleanDoctorId,
          dateKey: dateKey,
          startMinutes: startMinutes,
          endMinutes: endMinutes,
        )) {
          return false;
        }
      }

      _bookings.insert(0, booking);
      await _persistBookings();
      notifyListeners();

      await _dispatchBookingNotificationSafely(booking, 'created');

      return true;
    });
  }

  // ==========================================================================
  // MANAJEMEN ATUR JADWAL PRAKTIK DOKTER
  // ==========================================================================

  /// Ambil seluruh jadwal yang telah diatur oleh dokter
  List<DoctorPracticeSchedule> getDoctorSchedules(String doctorId, {String? doctorName}) {
    final cleanDocId = doctorId.trim().toLowerCase();
    final cleanDocName = (doctorName ?? '').trim().toLowerCase();

    final result = _schedules.where((s) {
      final sDocId = s.doctorId.trim().toLowerCase();
      if (cleanDocId.isNotEmpty && sDocId.isNotEmpty) {
        return sDocId == cleanDocId;
      }
      if (cleanDocId.isEmpty &&
          sDocId.isEmpty &&
          cleanDocName.isNotEmpty &&
          s.doctorName.trim().isNotEmpty) {
        final sName = s.doctorName.toLowerCase();
        if (sName.contains(cleanDocName) || cleanDocName.contains(sName)) {
          return true;
        }
      }

      return false;
    }).toList();

    result.sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return result;
  }

  /// Ambil jadwal praktik dokter untuk tanggal tertentu.
  /// Prioritas: jadwal spesifik dokter (doctorId non-empty) > template default.
  DoctorPracticeSchedule? getDoctorScheduleForDate(
    String doctorId,
    String dateKey, {
    String? doctorName,
  }) {
    final list = getDoctorSchedules(doctorId, doctorName: doctorName);
    final specificSchedules = list
        .where((s) => !_isDemoSeedSchedule(s) && s.doctorId.trim().isNotEmpty)
        .toList();
    final fallbackTemplates = list
        .where((s) => _isDemoSeedSchedule(s) || s.doctorId.trim().isEmpty)
        .toList();

    for (final group in [specificSchedules, fallbackTemplates]) {
      // 1. Cari yang cocok persis dengan dateKey
      for (final s in group) {
        if (s.dateKey == dateKey) return s;
      }
      // 2. Cari berdasarkan kecocokan substring tanggal
      for (final s in group) {
        if (dateKey.contains(s.dateKey) || s.dateKey.contains(dateKey)) {
          return s;
        }
      }
    }
    return null;
  }

  /// Ambil jadwal praktik dokter terbaru langsung dari Firestore untuk tanggal tertentu.
  Future<DoctorPracticeSchedule?> fetchDoctorScheduleFromFirestore({
    required String doctorId,
    required String dateKey,
    String? doctorName,
  }) async {
    final cleanDocId = doctorId.trim();
    if (_canUseFirestore && cleanDocId.isNotEmpty) {
      try {
        final snap = await _effectiveFirestore
            .collection('doctor_schedules')
            .where('doctorId', isEqualTo: cleanDocId)
            .get();

        bool changed = false;
        final seenForDoc = <String>{};

        for (final doc in snap.docs) {
          final data = Map<String, dynamic>.from(doc.data());
          if ((data['id'] as String? ?? '').trim().isEmpty) {
            data['id'] = doc.id;
          }
          final schedule = DoctorPracticeSchedule.fromMap(data);
          seenForDoc.add(schedule.id);
          _firestoreScheduleIds.add(schedule.id);

          final idx = _schedules.indexWhere((s) => s.id == schedule.id);
          if (idx >= 0) {
            _schedules[idx] = schedule;
          } else {
            _schedules.add(schedule);
          }
          changed = true;
        }

        // Bersihkan jadwal dokter ini yang sudah dihapus di Firestore
        final removedForDoc = _schedules
            .where(
              (s) =>
                  s.doctorId == cleanDocId &&
                  _firestoreScheduleIds.contains(s.id) &&
                  !seenForDoc.contains(s.id),
            )
            .map((s) => s.id)
            .toSet();
        if (removedForDoc.isNotEmpty) {
          _schedules.removeWhere((s) => removedForDoc.contains(s.id));
          _firestoreScheduleIds.removeAll(removedForDoc);
          changed = true;
        }

        if (changed) {
          await _persistSchedules();
          notifyListeners();
        }
      } catch (e) {
        if (!_isFirestoreUnavailableError(e)) {
          debugPrint('[BookingService] Gagal muat jadwal Firestore: $e');
        }
      }
    }

    return getDoctorScheduleForDate(
      cleanDocId,
      dateKey,
      doctorName: doctorName,
    );
  }

  /// Muat ulang jadwal praktik dan booking dari Firestore lalu kembalikan slot terbaru.
  Future<List<TimeSlotItem>> fetchSlotsFromFirestore({
    String? doctorId,
    String? doctorName,
    required String dateKey,
    bool availableOnly = false,
  }) async {
    final cleanDocId = (doctorId ?? '').trim();
    if (_canUseFirestore) {
      if (cleanDocId.isNotEmpty) {
        await fetchDoctorScheduleFromFirestore(
          doctorId: cleanDocId,
          dateKey: dateKey,
          doctorName: doctorName,
        );
      }

      try {
        // 1. Query ketersediaan slot melalui consultation_slot_locks
        final lockQuery = cleanDocId.isNotEmpty
            ? _effectiveFirestore
                  .collection('consultation_slot_locks')
                  .where('doctorId', isEqualTo: cleanDocId)
                  .where('dateKey', isEqualTo: dateKey)
            : _effectiveFirestore
                  .collection('consultation_slot_locks')
                  .where('dateKey', isEqualTo: dateKey);

        final lockSnap = await lockQuery.get();
        final seenLockIds = <String>{};
        for (final doc in lockSnap.docs) {
          final data = Map<String, dynamic>.from(doc.data());
          final lockKey = (data['lockId'] as String? ?? doc.id).trim();
          seenLockIds.add(lockKey);
          _remoteSlotLocks[lockKey] = data;
        }

        _remoteSlotLocks.removeWhere((key, value) {
          final docMatches =
              cleanDocId.isEmpty ||
              (value['doctorId'] as String? ?? '').trim() == cleanDocId;
          final dateMatches =
              (value['dateKey'] as String? ?? '').trim() == dateKey;
          return docMatches && dateMatches && !seenLockIds.contains(key);
        });

        // 2. Sinkronkan hanya booking milik peserta yang terautentikasi
        final authUid = (_currentAuthUser?.uid ?? '').trim();
        if (authUid.isNotEmpty) {
          await fetchBookingsForPatient(authUid);
          if (cleanDocId.isEmpty || authUid == cleanDocId) {
            await fetchBookingsForDoctor(authUid);
          }
        }
      } catch (e) {
        if (!_isFirestoreUnavailableError(e)) {
          debugPrint('[BookingService] Gagal muat slot/booking Firestore: $e');
        }
      }
    }

    final slots = generateSlots(
      durationMinutes: requiredDurationMinutes,
      doctorId: doctorId,
      doctorName: doctorName,
      dateKey: dateKey,
    );
    return availableOnly
        ? slots.where((s) => !s.isBooked && !s.isBreak).toList()
        : slots;
  }

  /// Tambah atau perbarui jadwal praktik dokter (durasi sesi dinormalisasi ke 30 menit).
  Future<void> savePracticeSchedule(DoctorPracticeSchedule schedule) async {
    final normalized = schedule.copyWith(
      durationMinutes: requiredDurationMinutes,
      updatedAt: schedule.updatedAt ?? DateTime.now(),
    );

    final idx = _schedules.indexWhere((s) {
      if (s.id == normalized.id) return true;
      if (s.doctorId == normalized.doctorId && s.dateKey == normalized.dateKey) {
        return true;
      }
      return false;
    });

    if (idx >= 0) {
      _schedules[idx] = normalized;
    } else {
      _schedules.add(normalized);
    }

    await _persistSchedules();
    notifyListeners();

    if (_canUseFirestore) {
      try {
        await _effectiveFirestore
            .collection('doctor_schedules')
            .doc(normalized.id)
            .set(normalized.toMap(), SetOptions(merge: true));
        _firestoreScheduleIds.add(normalized.id);
      } catch (_) {}
    }
  }

  /// Hapus jadwal praktik dokter
  Future<void> deletePracticeSchedule(String scheduleId) async {
    _schedules.removeWhere((s) => s.id == scheduleId);
    _firestoreScheduleIds.remove(scheduleId);
    await _persistSchedules();
    notifyListeners();

    if (_canUseFirestore) {
      try {
        await _effectiveFirestore
            .collection('doctor_schedules')
            .doc(scheduleId)
            .delete();
      } catch (_) {}
    }
  }

  /// Aktifkan / Liburkan jadwal praktik pada tanggal tertentu
  Future<void> toggleScheduleActive(String scheduleId, bool isActive) async {
    final idx = _schedules.indexWhere((s) => s.id == scheduleId);
    if (idx < 0) return;

    final updated = _schedules[idx].copyWith(
      isActive: isActive,
      durationMinutes: requiredDurationMinutes,
      updatedAt: DateTime.now(),
    );
    _schedules[idx] = updated;

    await _persistSchedules();
    notifyListeners();

    if (_canUseFirestore) {
      try {
        await _effectiveFirestore
            .collection('doctor_schedules')
            .doc(scheduleId)
            .set(updated.toMap(), SetOptions(merge: true));
        _firestoreScheduleIds.add(scheduleId);
      } catch (_) {}
    }
  }

  // ==========================================================================
  // PEMBAGIAN SLOT KONSULTASI DINAMIS (INTEGRASI PASIEN & DOKTER)
  // ==========================================================================

  List<TimeSlotItem> _buildRangeSlots({
    required int start,
    required int end,
    required String? doctorId,
    required String dateKey,
    String? forcedPeriod,
    bool hasBreak = false,
    int? breakStartMinutes,
    int? breakEndMinutes,
  }) {
    final List<TimeSlotItem> items = [];
    const int dur = requiredDurationMinutes;
    int current = start;

    while (current + dur <= end) {
      final int sStart = current;
      final int sEnd = current + dur;

      final bool isBreak =
          hasBreak &&
          breakStartMinutes != null &&
          breakEndMinutes != null &&
          checkOverlap(sStart, sEnd, breakStartMinutes, breakEndMinutes);

      if (!isBreak) {
        final String startFormatted = formatMinutes(sStart);
        final String endFormatted = formatMinutes(sEnd);
        final String label = '$startFormatted–$endFormatted';

        final matchedBooking = getBookingForSlot(
          doctorId: doctorId,
          dateKey: dateKey,
          startMinutes: sStart,
          endMinutes: sEnd,
        );
        final bool booked = matchedBooking != null;

        final String period =
            forcedPeriod ??
            (sStart >= 900
                ? 'Sore'
                : (sStart >= 720 ? 'Siang' : 'Pagi'));

        items.add(
          TimeSlotItem(
            startMinutes: sStart,
            endMinutes: sEnd,
            label: label,
            startTime: startFormatted,
            endTime: endFormatted,
            period: period,
            isBooked: booked,
            isBreak: false,
            booking: matchedBooking,
          ),
        );
      }

      current += dur;
    }

    return items;
  }

  /// Mengembalikan hanya slot yang masih tersedia (tidak dibooking & bukan istirahat).
  List<TimeSlotItem> getAvailableSlots({
    String? doctorId,
    String? doctorName,
    required String dateKey,
  }) {
    return generateSlots(
      durationMinutes: requiredDurationMinutes,
      doctorId: doctorId,
      doctorName: doctorName,
      dateKey: dateKey,
    ).where((s) => !s.isBooked && !s.isBreak).toList();
  }

  /// Generate daftar slot waktu konsultasi (wajib durasi 30 menit per sesi).
  List<TimeSlotItem> generateSlots({
    required int durationMinutes,
    String? doctorId,
    String? doctorName,
    required String dateKey,
  }) {
    final customSchedule = getDoctorScheduleForDate(
      doctorId ?? '',
      dateKey,
      doctorName: doctorName,
    );

    if (customSchedule != null) {
      if (!customSchedule.isActive) {
        return [];
      }

      return _buildRangeSlots(
        start: customSchedule.startMinutes,
        end: customSchedule.endMinutes,
        doctorId: doctorId,
        dateKey: dateKey,
        hasBreak: customSchedule.hasBreak,
        breakStartMinutes: customSchedule.breakStartMinutes,
        breakEndMinutes: customSchedule.breakEndMinutes,
      );
    }

    // Default Fallback: template 3 periode standar (durasi tetap 30 menit)
    final periods = [
      {'name': 'Pagi', 'start': 480, 'end': 690},
      {'name': 'Siang', 'start': 780, 'end': 930},
      {'name': 'Sore', 'start': 960, 'end': 1080},
    ];

    final List<TimeSlotItem> result = [];
    for (final period in periods) {
      result.addAll(
        _buildRangeSlots(
          start: period['start'] as int,
          end: period['end'] as int,
          doctorId: doctorId,
          dateKey: dateKey,
          forcedPeriod: period['name'] as String,
        ),
      );
    }

    return result;
  }

  /// Helper untuk pengujian unit testing
  @visibleForTesting
  void simulateScheduleForTesting(DoctorPracticeSchedule schedule) {
    _schedules.removeWhere((s) =>
        s.id == schedule.id ||
        (s.doctorId == schedule.doctorId && s.dateKey == schedule.dateKey));
    _schedules.add(schedule);
    notifyListeners();
  }

  /// Helper untuk pengujian unit testing
  @visibleForTesting
  void simulateBookingForTesting(DoctorBooking booking) {
    _bookings.removeWhere((b) =>
        b.id == booking.id ||
        (b.doctorId == booking.doctorId &&
            b.dateKey == booking.dateKey &&
            b.timeSlot == booking.timeSlot));
    _bookings.add(booking);
    notifyListeners();
  }
}
