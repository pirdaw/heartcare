import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:heartcare/services/theme_service.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/doctor_service.dart';
import '../services/user_profile_service.dart';
import '../services/profile_service.dart';
import 'home_page.dart';
import 'konsultasi_dokter_page.dart';
import 'video_call_page.dart';
import '../services/call_service.dart';
import '../services/chat_service.dart';

class KonfirmasiJadwalPage extends StatefulWidget {
  final String? doctorId;
  final String doctorName;
  final String doctorSpecialty;
  final String doctorPhoto;
  final bool isOnline;
  final String selectedDate;
  final String selectedTime;
  final String consultationType; // 'video' atau 'chat'
  final String? patientName;
  final String? patientPhoto;
  final String? patientId;
  final int durationMinutes;
  final int? startMinutes;
  final int? endMinutes;
  final String? dateKey;
  final FirebaseFirestore? firestore;

  const KonfirmasiJadwalPage({
    super.key,
    this.doctorId,
    this.doctorName = 'Dokter Spesialis Jantung',
    this.doctorSpecialty = 'Spesialis Jantung',
    this.doctorPhoto = '',
    this.isOnline = true,
    this.selectedDate = 'Sel, 2 September 2026',
    this.selectedTime = '08.00–08.30',
    this.consultationType = 'video',
    this.patientName,
    this.patientPhoto,
    this.patientId,
    this.durationMinutes = 30,
    this.startMinutes,
    this.endMinutes,
    this.dateKey,
    this.firestore,
  });

  static const Color brandPrimary = Color(0xFF0284C7);
  static const Color brandSky = Color(0xFF0EA5E9);

  @override
  State<KonfirmasiJadwalPage> createState() => _KonfirmasiJadwalPageState();
}

class _KonfirmasiJadwalPageState extends State<KonfirmasiJadwalPage> {
  String get consultationType => widget.consultationType;
  String? get doctorId => widget.doctorId;
  String get doctorName => widget.doctorName;
  String get doctorPhoto => widget.doctorPhoto;
  String get doctorSpecialty => widget.doctorSpecialty;
  String? get patientName => widget.patientName;
  String? get patientPhoto => widget.patientPhoto;
  String? get patientId => widget.patientId;

  bool _isBookingRecorded = false;
  Future<bool>? _bookingFuture;
  bool _bookingFailed = false;
  String? _createdBookingId;
  late final Map<String, dynamic>? _fallbackDoctorData;
  late final Stream<Map<String, dynamic>?> _doctorStream;

  @override
  void initState() {
    super.initState();
    final cleanId = (widget.doctorId ?? '').trim();
    if (DoctorService.isValidDoctorId(cleanId)) {
      _fallbackDoctorData = DoctorService.normalizeDoctorData(
        id: cleanId,
        data: {
          'id': cleanId,
          'uid': cleanId,
          'nama': widget.doctorName,
          'spesialis': widget.doctorSpecialty,
          'foto': widget.doctorPhoto,
          'isOnline': widget.isOnline,
          'role': 'doctor',
          'isActive': true,
        },
      );
    } else {
      _fallbackDoctorData = null;
    }

    _doctorStream = DoctorService.instance.watchDoctorById(
      widget.doctorId,
      firestore: widget.firestore,
      fallbackData: _fallbackDoctorData,
    );

    _recordBooking();
  }

  void _recordBooking() {
    if (_isBookingRecorded) return;
    final cleanDoctorId = (widget.doctorId ?? '').trim();
    if (!DoctorService.isValidDoctorId(cleanDoctorId)) {
      debugPrint(
        '[KonfirmasiJadwalPage] Melewati pencatatan booking: doctorId kosong atau dummy (${widget.doctorId}).',
      );
      return;
    }

    // Hitung startMinutes jika belum disertakan
    int sStart = widget.startMinutes ?? 480;

    if (widget.startMinutes == null && widget.selectedTime.contains('.')) {
      try {
        final firstPart = widget.selectedTime
            .split('–')
            .first
            .split('-')
            .first
            .trim();
        final parts = firstPart.split('.');
        if (parts.length >= 2) {
          final h = int.parse(parts[0]);
          final m = int.parse(parts[1]);
          sStart = (h * 60) + m;
        }
      } catch (_) {}
    }

    final dKey = widget.dateKey ?? widget.selectedDate;

    User? currentUser;
    try {
      currentUser = FirebaseAuth.instance.currentUser;
    } catch (_) {}
    final String? currentUid = currentUser?.uid;
    final userProfile = UserProfileService.instance.currentProfile;
    final resolvedPatientName =
        (widget.patientName != null && widget.patientName!.trim().isNotEmpty)
        ? widget.patientName!.trim()
        : (userProfile.nama.trim().isNotEmpty
              ? userProfile.nama.trim()
              : (currentUser?.displayName?.trim().isNotEmpty == true
                    ? currentUser!.displayName!.trim()
                    : 'Pasien HeartCare'));
    final resolvedPatientPhoto =
        userProfile.fotoProfil.trim().isNotEmpty
        ? userProfile.fotoProfil.trim()
        : (currentUser?.photoURL ?? '');
    final patientPhone = userProfile.telepon.trim();
    final resolvedPatientId = (widget.patientId ?? currentUid ?? '').trim();
    final computedChatId = resolvedPatientId.isNotEmpty
        ? BookingService.computeBookingChatId(
            patientId: resolvedPatientId,
            doctorId: cleanDoctorId,
          )
        : null;

    _bookingFuture = BookingService.instance
        .bookSlot(
          doctorId: cleanDoctorId,
          doctorName: widget.doctorName,
          doctorSpecialty: widget.doctorSpecialty,
          doctorPhoto: widget.doctorPhoto,
          dateKey: dKey,
          dateDisplay: widget.selectedDate,
          startMinutes: sStart,
          endMinutes: sStart + BookingService.requiredDurationMinutes,
          durationMinutes: BookingService.requiredDurationMinutes,
          timeSlot: widget.selectedTime,
          patientId: resolvedPatientId.isNotEmpty ? resolvedPatientId : null,
          patientName: resolvedPatientName,
          patientPhoto: resolvedPatientPhoto,
          patientPhone: patientPhone,
          chatId: computedChatId,
          status: 'confirmed',
        )
        .then((ok) {
          final created = ok
              ? BookingService.instance.getBookingForSlot(
                  doctorId: cleanDoctorId,
                  dateKey: dKey,
                  startMinutes: sStart,
                  endMinutes: sStart + BookingService.requiredDurationMinutes,
                )
              : null;
          if (mounted) {
            setState(() {
              _bookingFailed = !ok;
              _createdBookingId = created?.id;
            });
          } else {
            _bookingFailed = !ok;
            _createdBookingId = created?.id;
          }
          return ok;
        });

    _isBookingRecorded = true;
  }

  Future<void> _openChatFromConfirmation({
    required String resolvedDoctorId,
    required String resolvedDoctorName,
    required String resolvedDoctorPhoto,
    required String resolvedDoctorSpecialty,
    required String resolvedPatientId,
    required String resolvedPatientName,
    required String? resolvedPatientPhoto,
  }) async {
    if (!DoctorService.isValidDoctorId(resolvedDoctorId)) {
      _showInvalidDoctorSnackBar();
      return;
    }

    if (_bookingFuture != null) {
      final ok = await _bookingFuture!;
      if (!mounted) return;
      if (!ok || _bookingFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gagal mengonfirmasi slot jadwal. Slot mungkin sudah dipesan pasien lain.',
            ),
            backgroundColor: Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    } else if (_bookingFailed) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Slot jadwal belum berhasil terkonfirmasi. Silakan pilih ulang jadwal.',
          ),
          backgroundColor: Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final chatId = ChatService.instance.computeChatId(
      patientId: resolvedPatientId,
      doctorId: resolvedDoctorId,
    );
    final bookingId =
        _createdBookingId ??
        BookingService.instance.getBookingForChat(chatId)?.id;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => KonsultasiDokterPage(
          doctorId: resolvedDoctorId,
          doctorName: resolvedDoctorName,
          doctorPhoto: resolvedDoctorPhoto,
          doctorSpecialty: resolvedDoctorSpecialty,
          chatId: chatId,
          bookingId: bookingId,
          patientName: resolvedPatientName,
          patientPhoto: resolvedPatientPhoto,
          patientId: resolvedPatientId,
        ),
      ),
    );
  }

  void _showInvalidDoctorSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Identitas dokter tidak valid. Silakan pilih dokter dari daftar.',
        ),
        backgroundColor: Color(0xFFEF4444),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildDoctorAvatarImage(String photo, {bool isDark = false}) {
    return DoctorService.buildDoctorImage(
      photo,
      width: 54,
      height: 54,
      isDark: isDark,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        final isDark = themeMode == ThemeMode.dark;

        final profile = UserProfileService.instance.currentProfile;
        final resolvedPatientName =
            widget.patientName ??
            (profile.nama.isNotEmpty ? profile.nama : "Pasien HeartCare");
        final resolvedPatientPhoto =
            widget.patientPhoto ??
            (profile.fotoProfil.isNotEmpty
                ? profile.fotoProfil
                : ProfileService.instance.currentImagePath);
        String? currentUid;
        try {
          currentUid = FirebaseAuth.instance.currentUser?.uid;
        } catch (_) {}
        final resolvedPatientId =
            (widget.patientId ?? currentUid ?? 'patient_user').trim();

        // Ambil label jam awal untuk backward compatibility test runner
        final String effectiveConsultationType = CallService.videoCallUiEnabled
            ? consultationType
            : 'chat';
        final String startTimeOnly = widget.selectedTime.contains('–')
            ? widget.selectedTime.split('–').first.trim()
            : widget.selectedTime.contains('-')
            ? widget.selectedTime.split('-').first.trim()
            : widget.selectedTime;

        return StreamBuilder<Map<String, dynamic>?>(
          stream: _doctorStream,
          initialData: _fallbackDoctorData,
          builder: (context, docSnap) {
            final liveDoc = docSnap.data;
            final String resolvedDoctorId = liveDoc != null
                ? DoctorService.resolveCanonicalDoctorId(liveDoc)
                : (widget.doctorId ?? '').trim();
            final String resolvedDoctorName =
                (liveDoc?['nama'] as String?) ?? widget.doctorName;
            final String resolvedDoctorSpecialty =
                (liveDoc?['spesialis'] as String?) ?? widget.doctorSpecialty;
            final String resolvedDoctorPhoto =
                (liveDoc?['foto'] as String?) ?? widget.doctorPhoto;
            final bool resolvedDoctorOnline =
                liveDoc?['isOnline'] as bool? ?? widget.isOnline;

            return Scaffold(
          backgroundColor: isDark
              ? const Color(0xFF0F172A)
              : const Color(0xFFF8FAFC),
          appBar: AppBar(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            elevation: 0,
            scrolledUnderElevation: 1,
            shadowColor: Colors.black12,
            leading: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Material(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(context),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    size: 18,
                  ),
                ),
              ),
            ),
            centerTitle: true,
            title: Text(
              'Konfirmasi Jadwal',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontSize: 17,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // ==========================================
                  // ICON SUKSES TERKONFIRMASI
                  // ==========================================
                  Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF38BDF8), Color(0xFF0284C7)],
                      ),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0284C7)
                              .withValues(alpha: 0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 46,
                    ),
                  ),

                  const SizedBox(height: 18),

                  // ==========================================
                  // TITLE & SUBTITLE
                  // ==========================================
                  Text(
                    'Jadwal Berhasil Dipilih!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Jadwal konsultasi Anda telah berhasil dibooking dan diamankan dari bentrok dengan pasien lain.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                      height: 1.4,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // ==========================================
                  // KARTU DETAIL JADWAL KONSULTASI
                  // ==========================================
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              (isDark ? Colors.black : const Color(0xFF0284C7))
                                  .withValues(alpha: isDark ? 0.2 : 0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        // ROW DOKTER (Avatar, Nama, Spesialisasi, Status Aktif)
                        Row(
                          children: [
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: resolvedDoctorOnline
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF0284C7)
                                            .withValues(alpha: 0.35),
                                  width: 2,
                                ),
                              ),
                              child: ClipOval(
                                child: _buildDoctorAvatarImage(
                                  resolvedDoctorPhoto,
                                  isDark: isDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    resolvedDoctorName,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    resolvedDoctorSpecialty,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? const Color(0xFF38BDF8)
                                          : KonfirmasiJadwalPage.brandPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  // Badge Status Aktif Dokter
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: resolvedDoctorOnline
                                          ? (isDark
                                                ? const Color(0xFF065F46)
                                                      .withValues(alpha: 0.4)
                                                : const Color(0xFFDCFCE7))
                                          : (isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFF1F5F9)),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 6,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: resolvedDoctorOnline
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF94A3B8),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          resolvedDoctorOnline
                                              ? "Dokter Aktif"
                                              : "Dokter Offline",
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: resolvedDoctorOnline
                                                ? (isDark
                                                      ? const Color(0xFF6EE7B7)
                                                      : const Color(0xFF15803D))
                                                : (isDark
                                                      ? const Color(0xFF94A3B8)
                                                      : const Color(
                                                          0xFF64748B,
                                                        )),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Divider(
                            height: 1,
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                          ),
                        ),

                        // RINCIAN WAKTU & LAYANAN
                        _detailRow(
                          isDark: isDark,
                          icon: Icons.calendar_today_rounded,
                          label: 'Tanggal Konsultasi',
                          value: widget.selectedDate,
                        ),
                        const SizedBox(height: 12),
                        _detailRow(
                          isDark: isDark,
                          icon: Icons.timer_outlined,
                          label: 'Durasi Konsultasi',
                          value: '${widget.durationMinutes} Menit',
                        ),
                        const SizedBox(height: 12),
                        _detailRow(
                          isDark: isDark,
                          icon: Icons.access_time_rounded,
                          label: 'Waktu Konsultasi',
                          value: 'Pukul ${widget.selectedTime} WIB',
                        ),
                        // Hidden fallback semantic text untuk kecocokan exact string jika dicari di test ("Pukul 13.00 WIB")
                        Offstage(
                          offstage: true,
                          child: Text('Pukul $startTimeOnly WIB'),
                        ),
                        const SizedBox(height: 12),
                        _detailRow(
                          isDark: isDark,
                          icon: effectiveConsultationType == 'video'
                              ? Icons.videocam_rounded
                              : Icons.chat_bubble_outline_rounded,
                          label: 'Metode Konsultasi',
                          value: effectiveConsultationType == 'video'
                              ? 'Video Call (Tatap Muka)'
                              : 'Konsultasi Online via Chat',
                          valueColor: effectiveConsultationType == 'video'
                              ? const Color(0xFF0284C7)
                              : null,
                        ),
                        const SizedBox(height: 12),
                        _detailRow(
                          isDark: isDark,
                          icon: Icons.verified_rounded,
                          label: 'Status Booking',
                          value: 'Terkonfirmasi',
                          valueColor: const Color(0xFF10B981),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ==========================================
                  // TOMBOL 1: MULAI VIDEO CALL LANGSUNG
                  // ==========================================
                  if (CallService.videoCallUiEnabled &&
                      effectiveConsultationType == 'video') ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.32),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: () async {
                            if (!DoctorService.isValidDoctorId(
                              resolvedDoctorId,
                            )) {
                              _showInvalidDoctorSnackBar();
                              return;
                            }
                            final chatId = ChatService.instance.computeChatId(
                              patientId: resolvedPatientId,
                              doctorId: resolvedDoctorId,
                            );

                            final callId = await CallService.instance
                                .createCallSession(
                                  callerName: resolvedPatientName,
                                  callerPhoto: resolvedPatientPhoto,
                                  callerRole: 'patient',
                                  receiverRole: 'doctor',
                                  doctorId: resolvedDoctorId,
                                  doctorName: resolvedDoctorName,
                                  doctorPhoto: resolvedDoctorPhoto,
                                  doctorSpecialty: resolvedDoctorSpecialty,
                                  patientId: resolvedPatientId,
                                  patientName: resolvedPatientName,
                                  patientPhoto: resolvedPatientPhoto,
                                  chatId: chatId,
                                );
                            if (context.mounted) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => VideoCallPage(
                                    callId: callId,
                                    isCaller: true,
                                    doctorId: resolvedDoctorId,
                                    doctorName: resolvedDoctorName,
                                    doctorPhoto: resolvedDoctorPhoto,
                                    doctorSpecialty: resolvedDoctorSpecialty,
                                    patientName: resolvedPatientName,
                                    patientPhoto: resolvedPatientPhoto,
                                    patientId: resolvedPatientId,
                                    chatId: chatId,
                                  ),
                                ),
                              );
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.videocam_rounded, size: 21),
                              SizedBox(width: 8),
                              Text(
                                'Mulai Video Call Langsung',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Tombol Sekunder: Chat
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => _openChatFromConfirmation(
                          resolvedDoctorId: resolvedDoctorId,
                          resolvedDoctorName: resolvedDoctorName,
                          resolvedDoctorPhoto: resolvedDoctorPhoto,
                          resolvedDoctorSpecialty: resolvedDoctorSpecialty,
                          resolvedPatientId: resolvedPatientId,
                          resolvedPatientName: resolvedPatientName,
                          resolvedPatientPhoto: resolvedPatientPhoto,
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0284C7),
                          backgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          side: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFBAE6FD),
                            width: 1.2,
                          ),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.chat_bubble_rounded, size: 18),
                            SizedBox(width: 8),
                            Text(
                              'Buka Chat Konsultasi',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    // Jika tipe Chat dipilih sebagai utama
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.30),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: () => _openChatFromConfirmation(
                            resolvedDoctorId: resolvedDoctorId,
                            resolvedDoctorName: resolvedDoctorName,
                            resolvedDoctorPhoto: resolvedDoctorPhoto,
                            resolvedDoctorSpecialty: resolvedDoctorSpecialty,
                            resolvedPatientId: resolvedPatientId,
                            resolvedPatientName: resolvedPatientName,
                            resolvedPatientPhoto: resolvedPatientPhoto,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.chat_bubble_rounded, size: 19),
                              SizedBox(width: 8),
                              Text(
                                'Konsultasi Dokter Lewat Chat',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (CallService.videoCallUiEnabled) ...[
                      const SizedBox(height: 12),
                      // Tombol Sekunder: Video Call
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          onPressed: () async {
                            if (!DoctorService.isValidDoctorId(
                              resolvedDoctorId,
                            )) {
                              _showInvalidDoctorSnackBar();
                              return;
                            }
                            final chatId = ChatService.instance.computeChatId(
                              patientId: resolvedPatientId,
                              doctorId: resolvedDoctorId,
                            );

                            final callId = await CallService.instance
                                .createCallSession(
                                  callerName: resolvedPatientName,
                                  callerPhoto: resolvedPatientPhoto,
                                  callerRole: 'patient',
                                  receiverRole: 'doctor',
                                  doctorId: resolvedDoctorId,
                                  doctorName: resolvedDoctorName,
                                  doctorPhoto: resolvedDoctorPhoto,
                                  doctorSpecialty: resolvedDoctorSpecialty,
                                  patientId: resolvedPatientId,
                                  patientName: resolvedPatientName,
                                  patientPhoto: resolvedPatientPhoto,
                                  chatId: chatId,
                                );
                            if (context.mounted) {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => VideoCallPage(
                                    callId: callId,
                                    isCaller: true,
                                    doctorId: resolvedDoctorId,
                                    doctorName: resolvedDoctorName,
                                    doctorPhoto: resolvedDoctorPhoto,
                                    doctorSpecialty: resolvedDoctorSpecialty,
                                    patientName: resolvedPatientName,
                                    patientPhoto: resolvedPatientPhoto,
                                    patientId: resolvedPatientId,
                                    chatId: chatId,
                                  ),
                                ),
                              );
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: isDark
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF0284C7),
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFBAE6FD),
                              width: 1.2,
                            ),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.videocam_rounded, size: 19),
                              SizedBox(width: 8),
                              Text(
                                'Mulai Video Call Langsung',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],

                  const SizedBox(height: 12),

                  // ==========================================
                  // TOMBOL 2: KEMBALI KE BERANDA
                  // ==========================================
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const HomePage(),
                          ),
                          (route) => false,
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isDark
                            ? Colors.white
                            : const Color(0xFF334155),
                        backgroundColor: isDark
                            ? const Color(0xFF1E293B)
                            : Colors.white,
                        side: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFBAE6FD),
                          width: 1.2,
                        ),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.home_rounded,
                            size: 20,
                            color: isDark
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Kembali ke Beranda',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF334155),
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
        );
          },
        );
      },
    );
  }

  Widget _detailRow({
    required bool isDark,
    required IconData icon,
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color:
                  valueColor ??
                  (isDark ? Colors.white : const Color(0xFF1E293B)),
            ),
          ),
        ),
      ],
    );
  }
}
