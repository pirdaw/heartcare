import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'system_notification_service.dart';
import 'booking_service.dart';
import 'chat_service.dart';
import '../pages/pengingat_kesehatan_page.dart';

/// Tipe pengingat notifikasi bergaya Gojek
enum ReminderType {
  consultation, // Pengingat Jadwal Konsultasi Dokter
  medicine,     // Pengingat Minum Obat
  general,      // Pengingat Pola Hidup / Skrining
}

/// Model data pengingat HeartCare
class HeartCareReminder {
  final String id;
  final ReminderType type;
  final String title;
  final String body;
  final String time; // Misal: "10.00 WIB" atau "Dalam 15 menit"
  final String? doctorName;
  final String? doctorSpecialty;
  final String? doctorPhoto;
  final String? doctorId;
  final String? chatId;
  final String? patientName;
  final String? patientId;
  final bool isDoctorView;
  final String? bookingId;
  final String? targetRole; // 'patient' atau 'doctor'
  final DateTime? startAt;
  final DateTime? endAt;
  final String? medicineName;
  final String? medicineDosage;
  final String? actionLabel;
  final DateTime timestamp;

  HeartCareReminder({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.time,
    this.doctorName,
    this.doctorSpecialty,
    this.doctorPhoto,
    this.doctorId,
    this.chatId,
    this.patientName,
    this.patientId,
    this.isDoctorView = false,
    this.bookingId,
    this.targetRole,
    this.startAt,
    this.endAt,
    this.medicineName,
    this.medicineDosage,
    this.actionLabel,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'title': title,
        'body': body,
        'time': time,
        'doctorName': doctorName,
        'doctorSpecialty': doctorSpecialty,
        'doctorPhoto': doctorPhoto,
        'doctorId': doctorId,
        'chatId': chatId,
        'patientName': patientName,
        'patientId': patientId,
        'isDoctorView': isDoctorView,
        'bookingId': bookingId,
        'targetRole': targetRole,
        'startAt': startAt?.toIso8601String(),
        'endAt': endAt?.toIso8601String(),
        'medicineName': medicineName,
        'medicineDosage': medicineDosage,
        'actionLabel': actionLabel,
        'timestamp': timestamp.toIso8601String(),
      };

  factory HeartCareReminder.fromJson(Map<String, dynamic> json) {
    return HeartCareReminder(
      id: json['id'] as String? ?? DateTime.now().millisecondsSinceEpoch.toString(),
      type: ReminderType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => ReminderType.consultation,
      ),
      title: json['title'] as String? ?? 'Pengingat HeartCare',
      body: json['body'] as String? ?? '',
      time: json['time'] as String? ?? '',
      doctorName: json['doctorName'] as String?,
      doctorSpecialty: json['doctorSpecialty'] as String?,
      doctorPhoto: json['doctorPhoto'] as String?,
      doctorId: json['doctorId'] as String?,
      chatId: json['chatId'] as String?,
      patientName: json['patientName'] as String?,
      patientId: json['patientId'] as String?,
      isDoctorView: json['isDoctorView'] as bool? ?? false,
      bookingId: json['bookingId'] as String?,
      targetRole: json['targetRole'] as String?,
      startAt: json['startAt'] != null
          ? DateTime.tryParse(json['startAt'] as String)
          : null,
      endAt: json['endAt'] != null
          ? DateTime.tryParse(json['endAt'] as String)
          : null,
      medicineName: json['medicineName'] as String?,
      medicineDosage: json['medicineDosage'] as String?,
      actionLabel: json['actionLabel'] as String?,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp']) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// Layanan terpusat untuk mengelola notifikasi reminder bergaya Gojek SECARA 100% OTOMATIS
/// tanpa mengharuskan pengguna mengatur notifikasi sendiri.
class ReminderNotificationService {
  ReminderNotificationService._internal();
  static final ReminderNotificationService instance =
      ReminderNotificationService._internal();
  factory ReminderNotificationService() => instance;

  static const String _prefKeyReminders = 'heartcare_saved_reminders_v1';
  static const String _prefKeyTriggeredKeys = 'heartcare_triggered_reminder_keys_v1';
  static const String _prefKeyCancelledBookings = 'heartcare_cancelled_reminder_bookings_v1';
  final StreamController<HeartCareReminder> _reminderStreamController =
      StreamController<HeartCareReminder>.broadcast();

  Stream<HeartCareReminder> get onReminder => _reminderStreamController.stream;

  final List<HeartCareReminder> _activeReminders = [];
  List<HeartCareReminder> get activeReminders => List.unmodifiable(_activeReminders);

  HeartCareReminder? _latestReminder;
  HeartCareReminder? get latestReminder => _latestReminder;

  // Set pencatat trigger notifikasi idempoten (disimpan persisten agar tahan restart)
  final Set<String> _triggeredKeys = {};
  final Set<String> _cancelledBookingIds = {};

  @visibleForTesting
  Set<String> get triggeredKeysForTesting => Set.unmodifiable(_triggeredKeys);

  @visibleForTesting
  Set<String> get cancelledBookingIdsForTesting =>
      Set.unmodifiable(_cancelledBookingIds);

  Timer? _autoEngineTimer;
  bool _isInitialized = false;

  /// Inisialisasi service reminder dan mulai mesin otomatisasi latar belakang
  Future<void> init() async {
    if (_isInitialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedTriggered = prefs.getStringList(_prefKeyTriggeredKeys);
      if (savedTriggered != null) {
        _triggeredKeys
          ..clear()
          ..addAll(savedTriggered.where((e) => e.trim().isNotEmpty));
      }

      final savedCancelled = prefs.getStringList(_prefKeyCancelledBookings);
      if (savedCancelled != null) {
        _cancelledBookingIds
          ..clear()
          ..addAll(savedCancelled.where((e) => e.trim().isNotEmpty));
      }

      final savedStr = prefs.getString(_prefKeyReminders);
      if (savedStr != null && savedStr.isNotEmpty) {
        final List decoded = jsonDecode(savedStr) as List;
        _activeReminders.clear();
        for (var item in decoded) {
          HeartCareReminder? parsed;
          if (item is Map<String, dynamic>) {
            parsed = HeartCareReminder.fromJson(item);
          } else if (item is Map) {
            parsed = HeartCareReminder.fromJson(Map<String, dynamic>.from(item));
          }
          if (parsed != null &&
              (parsed.bookingId == null ||
                  !_cancelledBookingIds.contains(parsed.bookingId))) {
            _activeReminders.add(parsed);
          }
        }
        if (_activeReminders.isNotEmpty) {
          _latestReminder = _activeReminders.first;
        }
      }

      // 1. Hubungkan pemantau pengingat obat dari HealthReminderController
      _listenToHealthReminderController();

      // 2. Mulai mesin pengingat otomatis berkala (konsultasi & obat)
      final isTest = WidgetsBinding.instance.runtimeType.toString().contains('Test');
      if (!isTest) {
        _startAutomaticReminderEngine();
        // Beri sapaan reminder otomatis saat aplikasi baru dibuka jika ada jadwal
        _checkAndTriggerInitialUpcomingReminder();
      }

      _isInitialized = true;
      debugPrint('[ReminderNotificationService] Berhasil diinisialisasi otomatis');
    } catch (e) {
      debugPrint('[ReminderNotificationService] Gagal inisialisasi: $e');
    }
  }

  /// Reset state internal khusus pengujian unit/widget.
  @visibleForTesting
  Future<void> resetForTesting() async {
    _autoEngineTimer?.cancel();
    _autoEngineTimer = null;
    _activeReminders.clear();
    _latestReminder = null;
    _triggeredKeys.clear();
    _cancelledBookingIds.clear();
    _isInitialized = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefKeyReminders);
      await prefs.remove(_prefKeyTriggeredKeys);
      await prefs.remove(_prefKeyCancelledBookings);
    } catch (_) {}
  }

  /// Mesin otomatisasi berkala (Auto Reminder Engine) yang memantau jadwal konsultasi & obat
  /// secara otomatis tanpa perlu pengguna melakukan pengaturan manual.
  void _startAutomaticReminderEngine() {
    _autoEngineTimer?.cancel();
    _autoEngineTimer = Timer.periodic(const Duration(seconds: 25), (timer) {
      unawaited(_checkAutomaticReminders());
    });
  }

  @visibleForTesting
  Future<List<HeartCareReminder>> checkAutomaticRemindersForTesting({
    DateTime? nowOverride,
    BookingService? bookingServiceOverride,
  }) {
    return _checkAutomaticReminders(
      nowOverride: nowOverride,
      bookingServiceOverride: bookingServiceOverride,
    );
  }

  Future<List<HeartCareReminder>> _checkAutomaticReminders({
    DateTime? nowOverride,
    BookingService? bookingServiceOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    final String currentMinuteKey = '${now.year}_${now.month}_${now.day}_${now.hour}_${now.minute}';
    final List<HeartCareReminder> dispatchedNow = [];
    final bookingService = bookingServiceOverride ?? BookingService.instance;

    // A. SINKRONKAN STATUS BOOKING TERJADWAL (confirmed -> in_progress -> completed)
    try {
      await bookingService.syncScheduledBookingStatuses(now: now);
    } catch (e) {
      debugPrint('[ReminderNotificationService] Gagal sinkronisasi status booking: $e');
    }

    // B. CEK JADWAL KONSULTASI DOKTER OTOMATIS
    final bookings = bookingService.bookings;
    for (final booking in bookings) {
      if (_cancelledBookingIds.contains(booking.id)) continue;
      if (BookingService.isCancelledStatus(booking.status) ||
          BookingService.isTerminalStatus(booking.status)) {
        continue;
      }
      if (!BookingService.isConfirmedChatStatus(booking.status)) {
        continue;
      }

      final DateTime? startAt =
          booking.startAt ?? BookingService.computeSlotDateTime(booking.dateKey, booking.startMinutes);
      if (startAt == null) continue;
      final DateTime endAt =
          booking.endAt ?? startAt.add(const Duration(minutes: BookingService.requiredDurationMinutes));

      final int secondsToStart = startAt.difference(now).inSeconds;
      final int secondsToEnd = endAt.difference(now).inSeconds;
      final String resolvedChatId = booking.chatId.isNotEmpty
          ? booking.chatId
          : BookingService.resolveChatIdForParticipants(
              patientId: booking.patientId,
              doctorId: booking.doctorId,
              doctorName: booking.doctorName,
            );
      final String patientDisplay =
          (booking.patientName ?? '').trim().isNotEmpty ? booking.patientName!.trim() : 'Pasien';

      // 1. Pengingat 15 menit sebelum konsultasi dimulai (pasien & dokter)
      if (secondsToStart > 0 && secondsToStart <= 15 * 60) {
        final int minsLeft = (secondsToStart / 60).ceil().clamp(1, 15);
        final keyPatient = 'cons_${booking.id}_15m_start_patient';
        if (_markTriggeredKey(keyPatient)) {
          final r = HeartCareReminder(
            id: keyPatient,
            type: ReminderType.consultation,
            title: 'Pengingat Konsultasi 15 Menit Lagi',
            body:
                'Sesi konsultasi Anda bersama ${booking.doctorName} dimulai dalam $minsLeft menit (${booking.timeSlot}). Masuk ke ruang chat agar siap berkonsultasi.',
            time: booking.timeSlot,
            doctorName: booking.doctorName,
            doctorSpecialty: booking.doctorSpecialty,
            doctorPhoto: booking.doctorPhoto,
            doctorId: booking.doctorId,
            chatId: resolvedChatId,
            patientId: booking.patientId,
            patientName: patientDisplay,
            isDoctorView: false,
            bookingId: booking.id,
            targetRole: 'patient',
            startAt: startAt,
            endAt: endAt,
            actionLabel: 'Buka Chat',
          );
          dispatchedNow.add(r);
          await triggerReminder(r);
        }

        final keyDoctor = 'cons_${booking.id}_15m_start_doctor';
        if (_markTriggeredKey(keyDoctor)) {
          final r = HeartCareReminder(
            id: keyDoctor,
            type: ReminderType.consultation,
            title: 'Pengingat Jadwal Konsultasi Pasien',
            body:
                'Sesi konsultasi dengan $patientDisplay dimulai dalam $minsLeft menit (${booking.timeSlot}). Bersiap membuka ruang chat pasien.',
            time: booking.timeSlot,
            doctorName: booking.doctorName,
            doctorSpecialty: booking.doctorSpecialty,
            doctorPhoto: booking.doctorPhoto,
            doctorId: booking.doctorId,
            chatId: resolvedChatId,
            patientId: booking.patientId,
            patientName: patientDisplay,
            isDoctorView: true,
            bookingId: booking.id,
            targetRole: 'doctor',
            startAt: startAt,
            endAt: endAt,
            actionLabel: 'Buka Chat',
          );
          dispatchedNow.add(r);
          await triggerReminder(r);
        }
      }

      // 2. Pengingat 5 menit sebelum konsultasi berakhir (pasien & dokter)
      if (secondsToEnd > 0 && secondsToEnd <= 5 * 60) {
        final int minsLeft = (secondsToEnd / 60).ceil().clamp(1, 5);
        final keyEndPatient = 'cons_${booking.id}_5m_end_patient';
        if (_markTriggeredKey(keyEndPatient)) {
          final r = HeartCareReminder(
            id: keyEndPatient,
            type: ReminderType.consultation,
            title: 'Sesi Konsultasi Berakhir 5 Menit Lagi',
            body:
                'Sesi konsultasi Anda bersama ${booking.doctorName} berakhir dalam $minsLeft menit (${booking.timeSlot}). Selesaikan pertanyaan sebelum chat menjadi read-only.',
            time: booking.timeSlot,
            doctorName: booking.doctorName,
            doctorSpecialty: booking.doctorSpecialty,
            doctorPhoto: booking.doctorPhoto,
            doctorId: booking.doctorId,
            chatId: resolvedChatId,
            patientId: booking.patientId,
            patientName: patientDisplay,
            isDoctorView: false,
            bookingId: booking.id,
            targetRole: 'patient',
            startAt: startAt,
            endAt: endAt,
            actionLabel: 'Buka Chat',
          );
          dispatchedNow.add(r);
          await triggerReminder(r);
        }

        final keyEndDoctor = 'cons_${booking.id}_5m_end_doctor';
        if (_markTriggeredKey(keyEndDoctor)) {
          final r = HeartCareReminder(
            id: keyEndDoctor,
            type: ReminderType.consultation,
            title: 'Sesi Konsultasi Berakhir 5 Menit Lagi',
            body:
                'Sesi konsultasi bersama $patientDisplay berakhir dalam $minsLeft menit (${booking.timeSlot}). Sampaikan ringkasan akhir sebelum sesi ditutup otomatis.',
            time: booking.timeSlot,
            doctorName: booking.doctorName,
            doctorSpecialty: booking.doctorSpecialty,
            doctorPhoto: booking.doctorPhoto,
            doctorId: booking.doctorId,
            chatId: resolvedChatId,
            patientId: booking.patientId,
            patientName: patientDisplay,
            isDoctorView: true,
            bookingId: booking.id,
            targetRole: 'doctor',
            startAt: startAt,
            endAt: endAt,
            actionLabel: 'Buka Chat',
          );
          dispatchedNow.add(r);
          await triggerReminder(r);
        }
      }
    }

    // C. CEK JADWAL MINUM OBAT OTOMATIS
    final currentFormattedTime =
        '${now.hour.toString().padLeft(2, '0')}.${now.minute.toString().padLeft(2, '0')}';
    final currentFormattedColon =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final controller = HealthReminderController();
    for (final med in controller.medicines) {
      if (!med.isAlarmEnabled || med.isTaken) continue;
      for (final timeStr in med.reminderTimes) {
        final cleanTime = timeStr.trim().replaceAll(':', '.');
        if (cleanTime == currentFormattedTime ||
            cleanTime == currentFormattedColon.replaceAll(':', '.')) {
          final medKey = 'med_${med.id}_$currentMinuteKey';
          if (_markTriggeredKey(medKey)) {
            await triggerMedicineReminder(
              medicineName: med.name,
              dosage: '${med.amount} ${med.unit}',
              scheduleInfo: med.schedule,
              time: timeStr.contains('WIB') ? timeStr : '$timeStr WIB',
              note: med.note,
            );
          }
        }
      }
    }

    return dispatchedNow;
  }

  /// Cek saat aplikasi baru dibuka untuk menampilkan pengingat aktif hari ini secara otomatis
  void _checkAndTriggerInitialUpcomingReminder() {
    Future.delayed(const Duration(seconds: 3), () {
      final activeUpcoming = BookingService.instance.bookings.where((b) {
        if (_cancelledBookingIds.contains(b.id)) return false;
        if (!BookingService.isConfirmedChatStatus(b.status)) return false;
        if (BookingService.isTerminalStatus(b.status)) return false;
        return true;
      }).toList();
      if (activeUpcoming.isNotEmpty) {
        final booking = activeUpcoming.first;
        final initialKey = 'initial_auto_booking_${booking.id}';
        if (_markTriggeredKey(initialKey)) {
          triggerReminder(
            HeartCareReminder(
              id: initialKey,
              type: ReminderType.consultation,
              title: 'Pengingat Otomatis Konsultasi',
              body: 'Jadwal konsultasi Anda bersama ${booking.doctorName} pukul ${booking.timeSlot} (${booking.dateDisplay}) aktif otomatis.',
              time: booking.timeSlot,
              doctorName: booking.doctorName,
              doctorSpecialty: booking.doctorSpecialty,
              doctorPhoto: booking.doctorPhoto,
              doctorId: booking.doctorId,
              chatId: booking.chatId.isNotEmpty ? booking.chatId : null,
              patientId: booking.patientId,
              patientName: booking.patientName,
              bookingId: booking.id,
              targetRole: ChatService.instance.activeRole,
              isDoctorView: ChatService.instance.activeRole == 'doctor',
              startAt: booking.startAt,
              endAt: booking.endAt,
              actionLabel: 'Masuk Chat',
            ),
          );
        }
      }
    });
  }

  /// Pantau trigger pengingat obat dari controller agar memicu notifikasi bergaya Gojek secara global
  void _listenToHealthReminderController() {
    HealthReminderController controller = HealthReminderController();
    controller.onReminderTriggered = (med, timeStr) {
      triggerMedicineReminder(
        medicineName: med.name,
        dosage: '${med.amount} ${med.unit}',
        scheduleInfo: med.schedule,
        time: timeStr.contains('WIB') ? timeStr : '$timeStr WIB',
        note: med.note,
      );
    };
  }

  bool _markTriggeredKey(String key) {
    if (_triggeredKeys.contains(key)) return false;
    _triggeredKeys.add(key);
    unawaited(_saveTrackingState());
    return true;
  }

  bool _shouldShowOsNotification(HeartCareReminder reminder) {
    final targetRole = reminder.targetRole?.trim().toLowerCase();
    if (targetRole == null || targetRole.isEmpty) return true;
    final activeRole = ChatService.instance.activeRole.trim().toLowerCase();
    return activeRole == targetRole;
  }

  /// Batalkan semua pengingat aktif & hentikan trigger otomatis untuk booking yang dibatalkan/ditolak.
  Future<void> cancelRemindersForBooking({
    required String bookingId,
    String? chatId,
  }) async {
    final cleanBookingId = bookingId.trim();
    if (cleanBookingId.isEmpty) return;

    _cancelledBookingIds.add(cleanBookingId);

    final Set<String> idsToCancel = {
      'cons_${cleanBookingId}_15m_start_patient',
      'cons_${cleanBookingId}_15m_start_doctor',
      'cons_${cleanBookingId}_5m_end_patient',
      'cons_${cleanBookingId}_5m_end_doctor',
      'cons_sched_${cleanBookingId}_patient',
      'cons_sched_${cleanBookingId}_doctor',
      'cons_sched_${cleanBookingId}_all',
      'initial_auto_booking_$cleanBookingId',
    };

    _activeReminders.removeWhere((r) {
      final matches =
          r.bookingId == cleanBookingId ||
          (chatId != null && chatId.trim().isNotEmpty && r.chatId == chatId.trim()) ||
          r.id.contains('_${cleanBookingId}_') ||
          r.id.endsWith('_$cleanBookingId');
      if (matches) {
        idsToCancel.add(r.id);
      }
      return matches;
    });

    _latestReminder = _activeReminders.isNotEmpty ? _activeReminders.first : null;
    await _saveReminders();
    await _saveTrackingState();

    for (final id in idsToCancel) {
      try {
        await SystemNotificationService.instance.cancelReminderNotification(id);
      } catch (e) {
        debugPrint('[ReminderNotificationService] Gagal batal notif sistem ($id): $e');
      }
    }
  }

  /// Picu notifikasi reminder secara langsung (banner melayang di semua halaman + notifikasi status bar)
  Future<void> triggerReminder(HeartCareReminder reminder) async {
    if (reminder.bookingId != null &&
        _cancelledBookingIds.contains(reminder.bookingId)) {
      return;
    }
    if (reminder.id.startsWith('cons_') &&
        _activeReminders.any((r) => r.id == reminder.id)) {
      return;
    }

    _latestReminder = reminder;
    _activeReminders.insert(0, reminder);
    if (_activeReminders.length > 30) {
      _activeReminders.removeLast();
    }
    await _saveReminders();

    final showOsBanner = _shouldShowOsNotification(reminder);
    if (showOsBanner) {
      // Haptic & suara peringatan ramah ala aplikasi Gojek
      try {
        HapticFeedback.mediumImpact();
        SystemSound.play(SystemSoundType.alert);
      } catch (_) {}
    }

    // 1. Pancarkan ke stream agar listener / UI test & In-App Banner menerimanya
    _reminderStreamController.add(reminder);

    // 2. Tampilkan di Status Bar / Notification Tray HP sesuai target portal aktif
    if (showOsBanner) {
      try {
        await SystemNotificationService.instance.showReminderNotification(reminder);
      } catch (e) {
        debugPrint('[ReminderNotificationService] Gagal kirim notif sistem: $e');
      }
    }
  }

  /// Daftarkan pengingat jadwal konsultasi secara otomatis dan idempoten.
  Future<void> scheduleConsultationReminder({
    required String doctorName,
    required String doctorSpecialty,
    required String timeSlot,
    required String dateDisplay,
    String? doctorPhoto,
    String? doctorId,
    String? chatId,
    String? patientId,
    String? patientName,
    String? bookingId,
    String? targetRole,
    bool isDoctorView = false,
    DateTime? startAt,
    DateTime? endAt,
    String? timingLabel,
    bool notifyImmediately = true,
  }) async {
    final cleanBookingId = bookingId?.trim() ?? '';
    if (cleanBookingId.isNotEmpty) {
      if (_cancelledBookingIds.contains(cleanBookingId)) return;
      final roleSuffix = (targetRole ?? 'all').trim().toLowerCase();
      final dedupeKey = 'cons_sched_${cleanBookingId}_$roleSuffix';
      if (!_markTriggeredKey(dedupeKey)) return;
    }

    final cleanTiming = timingLabel ?? 'Otomatis Aktif';
    final reminderId = cleanBookingId.isNotEmpty
        ? 'cons_sched_${cleanBookingId}_${(targetRole ?? 'all').trim().toLowerCase()}'
        : 'rem_cons_${DateTime.now().millisecondsSinceEpoch}';
    final patientDisplay =
        (patientName ?? '').trim().isNotEmpty ? patientName!.trim() : 'Pasien';

    final reminder = HeartCareReminder(
      id: reminderId,
      type: ReminderType.consultation,
      title: isDoctorView
          ? 'Jadwal Konsultasi Baru: $patientDisplay'
          : 'Pengingat Konsultasi: $doctorName',
      body: isDoctorView
          ? 'Konsultasi terkonfirmasi bersama $patientDisplay ($cleanTiming) pada $dateDisplay pukul $timeSlot. Pengingat 15 menit sebelum mulai & 5 menit sebelum berakhir aktif otomatis.'
          : 'Jadwal konsultasi ($cleanTiming) pada $dateDisplay pukul $timeSlot. Notifikasi akan otomatis mengingatkan Anda.',
      time: timeSlot.contains('WIB') ? timeSlot : '$timeSlot WIB',
      doctorName: doctorName,
      doctorSpecialty: doctorSpecialty,
      doctorPhoto: doctorPhoto ?? '',
      doctorId: doctorId,
      chatId: chatId,
      patientId: patientId,
      patientName: patientDisplay,
      isDoctorView: isDoctorView,
      bookingId: cleanBookingId.isNotEmpty ? cleanBookingId : null,
      targetRole: targetRole,
      startAt: startAt,
      endAt: endAt,
      actionLabel: 'Buka Chat',
    );

    if (notifyImmediately) {
      await triggerReminder(reminder);
    } else {
      _activeReminders.insert(0, reminder);
      await _saveReminders();
    }
  }

  /// Picu pengingat minum obat secara otomatis
  Future<void> triggerMedicineReminder({
    required String medicineName,
    required String dosage,
    required String scheduleInfo,
    required String time,
    String? note,
  }) async {
    final reminder = HeartCareReminder(
      id: 'rem_med_${DateTime.now().millisecondsSinceEpoch}',
      type: ReminderType.medicine,
      title: 'Waktunya Minum Obat!',
      body: '$medicineName ($dosage) - $scheduleInfo${note != null && note.isNotEmpty ? ". Catatan: $note" : ""}',
      time: time,
      medicineName: medicineName,
      medicineDosage: dosage,
      actionLabel: 'Sudah Minum',
    );

    await triggerReminder(reminder);
  }

  /// Tandai obat sudah diminum dari banner
  void markMedicineTaken(String medicineName) {
    try {
      final controller = HealthReminderController();
      final med = controller.medicines.firstWhere(
        (m) => m.name.toLowerCase().contains(medicineName.toLowerCase()),
        orElse: () => controller.medicines.first,
      );
      controller.markAsTaken(med.id);
    } catch (_) {}
  }

  /// Simulasikan contoh notifikasi pengingat ala Gojek untuk pengetesan langsung
  Future<void> simulateGojekReminderDemo({ReminderType type = ReminderType.consultation}) async {
    if (type == ReminderType.consultation) {
      await triggerReminder(
        HeartCareReminder(
          id: 'demo_cons_${DateTime.now().millisecondsSinceEpoch}',
          type: ReminderType.consultation,
          title: 'Pengingat Otomatis Konsultasi',
          body: 'Dokter Spesialis Jantung siap berkonsultasi. Sesi Anda dimulai dalam 15 menit (Pukul 09.00 WIB).',
          time: '09.00 WIB',
          doctorName: 'Dokter Spesialis Jantung',
          doctorSpecialty: 'Spesialis Jantung',
          doctorPhoto: '',
          actionLabel: 'Masuk Chat',
        ),
      );
    } else {
      await triggerReminder(
        HeartCareReminder(
          id: 'demo_med_${DateTime.now().millisecondsSinceEpoch}',
          type: ReminderType.medicine,
          title: 'Waktunya Minum Obat!',
          body: 'Amlodipine 5 mg (1 Tablet) - Setelah makan siang untuk menjaga kestabilan tekanan darah Anda.',
          time: '13.00 WIB',
          medicineName: 'Amlodipine 5 mg',
          medicineDosage: '1 Tablet',
          actionLabel: 'Sudah Minum',
        ),
      );
    }
  }

  Future<void> _saveReminders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _activeReminders.map((r) => r.toJson()).toList();
      await prefs.setString(_prefKeyReminders, jsonEncode(list));
    } catch (_) {}
  }

  Future<void> _saveTrackingState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefKeyTriggeredKeys, _triggeredKeys.toList());
      await prefs.setStringList(
        _prefKeyCancelledBookings,
        _cancelledBookingIds.toList(),
      );
    } catch (_) {}
  }

  void dispose() {
    _autoEngineTimer?.cancel();
    _reminderStreamController.close();
  }
}
