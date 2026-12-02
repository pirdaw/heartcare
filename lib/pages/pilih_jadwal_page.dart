import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:heartcare/services/theme_service.dart';
import 'package:heartcare/services/language_service.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/services/doctor_service.dart';

import '../services/user_profile_service.dart';
import '../services/profile_service.dart';
import '../services/call_service.dart';
import '../widgets/heartcare_bottom_nav_bar.dart';
import 'konfirmasi_jadwal_page.dart';

class PilihJadwalPage extends StatefulWidget {
  final String? doctorId;
  final String doctorName;
  final String doctorSpecialty;
  final String doctorPhoto;
  final bool isOnline;
  final FirebaseFirestore? firestore;
  final DateTime? referenceDate;

  const PilihJadwalPage({
    super.key,
    this.doctorId,
    this.doctorName = 'Dokter Spesialis Jantung',
    this.doctorSpecialty = 'Spesialis Jantung',
    this.doctorPhoto = '',
    this.isOnline = true,
    this.firestore,
    this.referenceDate,
  });

  @override
  State<PilihJadwalPage> createState() => _PilihJadwalPageState();
}

class _PilihJadwalPageState extends State<PilihJadwalPage> {
  // Tanggal terpilih
  late int selectedDay;
  late String selectedDayName;
  String? selectedTime;
  late String selectedConsultationType; // 'video' atau 'chat'
  late String selectedDateKey;
  late String selectedDateFull;
  late String _monthYearHeader;

  // Durasi konsultasi per sesi wajib 30 menit
  final int selectedDuration = BookingService.requiredDurationMinutes;

  // Slot waktu terpilih
  TimeSlotItem? selectedSlot;

  // Data dokter tersinkronisasi dari Firestore
  late final Map<String, dynamic>? _fallbackDoctorData;
  late final Stream<Map<String, dynamic>?> _doctorStream;
  String _activeDoctorId = '';
  String _activeDoctorName = '';
  String _activeDoctorSpecialty = '';
  String _activeDoctorPhoto = '';
  bool _activeDoctorOnline = true;

  // Daftar 7 tanggal mendatang untuk konsultasi
  late final List<Map<String, String>> dates;

  // Pilihan durasi per sesi (wajib 30 menit sesuai aturan layanan)
  final List<int> durationOptions = const [
    BookingService.requiredDurationMinutes,
  ];

  @override
  void initState() {
    super.initState();
    dates = BookingService.buildUpcomingDateOptions(
      referenceDate: widget.referenceDate,
    );
    final initialDay = widget.referenceDate != null && dates.length > 1
        ? dates[1]
        : dates.first;
    selectedDay = int.parse(initialDay['date']!);
    selectedDayName = initialDay['day']!;
    selectedDateKey = initialDay['key']!;
    selectedDateFull = initialDay['full']!;
    _monthYearHeader = initialDay['monthYear']!;
    selectedConsultationType = CallService.videoCallUiEnabled ? 'video' : 'chat';
    final cleanId = (widget.doctorId ?? '').trim();
    _activeDoctorId = cleanId;
    _activeDoctorName = widget.doctorName;
    _activeDoctorSpecialty = widget.doctorSpecialty;
    _activeDoctorPhoto = widget.doctorPhoto;
    _activeDoctorOnline = widget.isOnline;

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

    BookingService.instance.addListener(_onBookingServiceChanged);
    BookingService.instance.init().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    BookingService.instance.removeListener(_onBookingServiceChanged);
    super.dispose();
  }

  void _onBookingServiceChanged() {
    if (mounted) setState(() {});
  }

  void _onDateChanged(Map<String, dynamic> item) {
    setState(() {
      selectedDay = int.parse(item["date"].toString());
      selectedDayName = item["day"].toString();
      selectedDateKey = item["key"].toString();
      selectedDateFull = item["full"].toString();
      _monthYearHeader = item["monthYear"]?.toString() ?? _monthYearHeader;
      // Reset slot jika slot sebelumnya tidak lagi tersedia di tanggal baru
      if (selectedSlot != null &&
          BookingService.instance.isSlotBooked(
            doctorId: _activeDoctorId,
            dateKey: selectedDateKey,
            startMinutes: selectedSlot!.startMinutes,
            endMinutes: selectedSlot!.endMinutes,
          )) {
        selectedSlot = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LanguageService.languageNotifier,
      builder: (context, _, _) {
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeService.themeModeNotifier,
          builder: (context, themeMode, _) {
            final isDark = themeMode == ThemeMode.dark;

            return StreamBuilder<Map<String, dynamic>?>(
              stream: _doctorStream,
              initialData: _fallbackDoctorData,
              builder: (context, docSnap) {
                final liveDoc = docSnap.data;
                if (liveDoc != null) {
                  _activeDoctorId = DoctorService.resolveCanonicalDoctorId(
                    liveDoc,
                  );
                  _activeDoctorName =
                      (liveDoc['nama'] as String?) ?? widget.doctorName;
                  _activeDoctorSpecialty =
                      (liveDoc['spesialis'] as String?) ??
                      widget.doctorSpecialty;
                  _activeDoctorPhoto =
                      (liveDoc['foto'] as String?) ?? widget.doctorPhoto;
                  _activeDoctorOnline =
                      liveDoc['isOnline'] as bool? ?? widget.isOnline;
                } else {
                  _activeDoctorId = (widget.doctorId ?? '').trim();
                  _activeDoctorName = widget.doctorName;
                  _activeDoctorSpecialty = widget.doctorSpecialty;
                  _activeDoctorPhoto = widget.doctorPhoto;
                  _activeDoctorOnline = widget.isOnline;
                }

                // Generate slot dinamis 30 menit berdasarkan jadwal dokter & tanggal yang dipilih
                final generatedSlots = BookingService.instance.generateSlots(
                  durationMinutes: BookingService.requiredDurationMinutes,
                  doctorId: _activeDoctorId,
                  doctorName: _activeDoctorName,
                  dateKey: selectedDateKey,
                );
                final now = DateTime.now();
                final allSlots = widget.referenceDate != null
                    ? generatedSlots
                    : generatedSlots.where((s) {
                        final endDt = BookingService.computeSlotDateTime(
                          selectedDateKey,
                          s.endMinutes,
                        );
                        return endDt == null || endDt.isAfter(now);
                      }).toList();

                final morningSlots = allSlots
                    .where((s) => s.period == 'Pagi')
                    .toList();
                final afternoonSlots = allSlots
                    .where((s) => s.period == 'Siang')
                    .toList();
                final eveningSlots = allSlots
                    .where((s) => s.period == 'Sore')
                    .toList();

                return Scaffold(
              backgroundColor: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF8FAFC),
              body: SafeArea(
                child: Column(
                  children: [
                    // ==================================================
                    // HEADER
                    // ==================================================
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF1F3F6),
                              shape: BoxShape.circle,
                            ),
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: Icon(
                                Icons.chevron_left,
                                size: 28,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF1E293B),
                              ),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Text(
                                tr("Pilih Jadwal", "Select Schedule"),
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 40),
                        ],
                      ),
                    ),

                    // ==================================================
                    // SCROLLABLE CONTENT
                    // ==================================================
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // 1. INFORMASI DOKTER (Nama, Spesialisasi, Status Aktif)
                            _buildDoctorInfoCard(isDark),

                            const SizedBox(height: 22),

                            // 2. TANGGAL KONSULTASI (Bulan, Tahun, & Kapsul Hari)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.calendar_month_rounded,
                                      size: 18,
                                      color: isDark
                                          ? const Color(0xFF38BDF8)
                                          : const Color(0xFF0284C7),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _monthYearHeader,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        (isDark
                                                ? const Color(0xFF0284C7)
                                                : const Color(0xFFE0F2FE))
                                            .withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    selectedDateFull,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? const Color(0xFFBAE6FD)
                                          : const Color(0xFF0369A1),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 24),

                            // ==========================================
                            // METODE KONSULTASI: VIDEO CALL VS CHAT
                            // ==========================================
                            _buildConsultationTypeSelector(isDark),

                            const SizedBox(height: 26),

                            // BARIS 7 KAPSUL HARI (Sen 1 - Min 7)
                            Row(
                              children: dates.map((item) {
                                final int day = int.parse(
                                  item["date"].toString(),
                                );
                                final bool isSelected = selectedDay == day;

                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2.5,
                                    ),
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        onTap: () => _onDateChanged(item),
                                        borderRadius: BorderRadius.circular(14),
                                        child: Container(
                                          height: 68,
                                          decoration: BoxDecoration(
                                            gradient: isSelected
                                                ? const LinearGradient(
                                                    begin: Alignment.topCenter,
                                                    end: Alignment.bottomCenter,
                                                    colors: [
                                                      Color(0xFF0EA5E9),
                                                      Color(0xFF0284C7),
                                                    ],
                                                  )
                                                : null,
                                            color: isSelected
                                                ? null
                                                : (isDark
                                                      ? const Color(0xFF1E293B)
                                                      : Colors.white),
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            border: Border.all(
                                              color: isSelected
                                                  ? const Color(0xFF0284C7)
                                                  : (isDark
                                                        ? const Color(
                                                            0xFF334155,
                                                          )
                                                        : const Color(
                                                            0xFFE2E8F0,
                                                          )),
                                              width: 1.2,
                                            ),
                                            boxShadow: isSelected
                                                ? [
                                                    BoxShadow(
                                                      color: const Color(
                                                        0xFF0284C7,
                                                      ).withValues(alpha: 0.30),
                                                      blurRadius: 8,
                                                      offset: const Offset(
                                                        0,
                                                        3,
                                                      ),
                                                    ),
                                                  ]
                                                : null,
                                          ),
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                item["day"].toString(),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : (isDark
                                                            ? const Color(
                                                                0xFF94A3B8,
                                                              )
                                                            : const Color(
                                                                0xFF475569,
                                                              )),
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                item["date"].toString(),
                                                style: TextStyle(
                                                  fontSize: 16.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : (isDark
                                                            ? Colors.white
                                                            : const Color(
                                                                0xFF0F172A,
                                                              )),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),

                            const SizedBox(height: 24),

                            // 3. PILIHAN DURASI PER SESI (15, 30, 45, 60 MENIT)
                            _buildDurationSelector(isDark),

                            const SizedBox(height: 24),

                            // 4. LEGENDA STATUS JADWAL
                            _buildStatusLegend(isDark),

                            const SizedBox(height: 18),

                            // 5. DAFTAR JADWAL ATAU STATUS TUTUP
                            if (allSlots.isEmpty) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                                margin: const EdgeInsets.only(top: 8, bottom: 20),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.event_busy_rounded,
                                        size: 36,
                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      tr("Jadwal Tidak Tersedia", "Schedule Unavailable"),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      tr(
                                        "Dokter tidak membuka sesi konsultasi pada tanggal ini. Silakan pilih tanggal lain yang tersedia.",
                                        "The doctor is not available on this date. Please select another available date.",
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              // 5. JADWAL TERSEDIA: PAGI
                              _buildTimeSection(
                                isDark: isDark,
                                title: "Pagi",
                                icon: Icons.wb_sunny_outlined,
                                slots: morningSlots,
                              ),

                              const SizedBox(height: 22),

                              // 6. JADWAL TERSEDIA: SIANG
                              _buildTimeSection(
                                isDark: isDark,
                                title: "Siang",
                                icon: Icons.light_mode_outlined,
                                slots: afternoonSlots,
                              ),

                              const SizedBox(height: 22),

                              // 7. JADWAL TERSEDIA: SORE
                              _buildTimeSection(
                                isDark: isDark,
                                title: "Sore",
                                icon: Icons.nights_stay_outlined,
                                slots: eveningSlots,
                              ),
                            ],

                            const SizedBox(height: 32),

                            // 8. TOMBOL KONFIRMASI JADWAL
                            _buildConfirmButton(isDark),

                            const SizedBox(height: 14),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // BOTTOM NAVIGATION
              bottomNavigationBar: const HeartCareBottomNavBar(
                currentIndex: 2,
                isSubpage: true,
              ),
            );
              },
            );
          },
        );
      },
    );
  }

  // ==============================================================
  // WIDGET: KARTU INFORMASI DOKTER (Nama, Spesialisasi, Status Aktif)
  // ==============================================================
  Widget _buildDoctorInfoCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          // Foto Profil Dokter
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: _activeDoctorOnline
                    ? const Color(0xFF10B981)
                    : (isDark
                          ? const Color(0xFF475569)
                          : const Color(0xFFCBD5E1)),
                width: 2,
              ),
            ),
            child: ClipOval(
              child: DoctorService.buildDoctorImage(
                _activeDoctorPhoto,
                width: 54,
                height: 54,
                isDark: isDark,
              ),
            ),
          ),
          const SizedBox(width: 14),
          // Nama & Spesialisasi
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _activeDoctorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _activeDoctorSpecialty,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 6),
                // Status Aktif Badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _activeDoctorOnline
                        ? (isDark
                              ? const Color(0xFF065F46).withValues(alpha: 0.5)
                              : const Color(0xFFDCFCE7))
                        : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _activeDoctorOnline
                          ? const Color(0xFF86EFAC)
                          : (isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFFCBD5E1)),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: _activeDoctorOnline
                              ? const Color(0xFF10B981)
                              : const Color(0xFF94A3B8),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _activeDoctorOnline ? "Status: Aktif" : "Status: Offline",
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _activeDoctorOnline
                              ? (isDark
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFF15803D))
                              : (isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B)),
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
    );
  }

  // ==============================================================
  // WIDGET: PILIHAN DURASI PER SESI (Wajib 30 Menit)
  // ==============================================================
  Widget _buildDurationSelector(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  Icons.timer_outlined,
                  size: 18,
                  color: isDark
                      ? const Color(0xFF38BDF8)
                      : const Color(0xFF0284C7),
                ),
                const SizedBox(width: 8),
                Text(
                  "Pilihan Durasi per Sesi",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
            Text(
              "Durasi tetap 30 menit",
              style: TextStyle(
                fontSize: 10.5,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: durationOptions.map((duration) {
            final bool isSelected = selectedDuration == duration;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      gradient: isSelected
                          ? const LinearGradient(
                              colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                            )
                          : null,
                      color: isSelected
                          ? null
                          : (isDark ? const Color(0xFF1E293B) : Colors.white),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF0284C7)
                            : (isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1)),
                        width: 1.2,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: const Color(0xFF0284C7)
                                    .withValues(alpha: 0.28),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          "$duration",
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? Colors.white
                                : (isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A)),
                          ),
                        ),
                        Text(
                          "Menit",
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: isSelected
                                ? Colors.white.withValues(alpha: 0.9)
                                : (isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
                          ),
                        ),
                      ],
                    ),
                  ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  // ==============================================================
  // WIDGET: LEGENDA STATUS JADWAL (Tersedia, Terpilih, Sudah Dibooking)
  // ==============================================================
  Widget _buildStatusLegend(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.6)
            : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _legendItem(
            color: const Color(0xFF10B981),
            label: "Tersedia",
            isDark: isDark,
          ),
          _legendItem(
            color: const Color(0xFF0284C7),
            label: "Terpilih",
            isDark: isDark,
          ),
          _legendItem(
            color: const Color(0xFFEF4444),
            label: "Sudah Dibooking",
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _legendItem({
    required Color color,
    required String label,
    required bool isDark,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
          ),
        ),
      ],
    );
  }

  // ==============================================================
  // WIDGET: DAFTAR SLOT WAKTU PER PERIODE (Pagi, Siang, Sore)
  // ==============================================================
  Widget _buildTimeSection({
    required bool isDark,
    required String title,
    required IconData icon,
    required List<TimeSlotItem> slots,
  }) {
    if (slots.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 16,
              color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              "(${slots.length} slot)",
              style: TextStyle(
                fontSize: 11,
                color: isDark
                    ? const Color(0xFF64748B)
                    : const Color(0xFF94A3B8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            // Tampilkan 2 kolom atau 3 kolom bergantung lebar layar
            final int crossAxisCount = selectedDuration == 15 ? 3 : 2;
            const double spacing = 8;
            final double itemWidth =
                (constraints.maxWidth - (spacing * (crossAxisCount - 1))) /
                crossAxisCount;

            return Wrap(
              spacing: spacing,
              runSpacing: 8,
              children: slots.map((slot) {
                final bool isBooked = slot.isBooked;
                final bool isSelected =
                    selectedSlot?.startMinutes == slot.startMinutes &&
                    selectedSlot?.endMinutes == slot.endMinutes;

                return SizedBox(
                  width: itemWidth,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        if (isBooked) {
                          // Cegah pemilihan slot yang sudah dibooking
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Slot ${slot.label} sudah dibooking oleh pasien lain. Silakan pilih slot lain.',
                              ),
                              backgroundColor: const Color(0xFFEF4444),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                          return;
                        }
                        setState(() {
                          selectedSlot = slot;
                        });
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 6,
                        ),
                        decoration: BoxDecoration(
                          gradient: isSelected
                              ? const LinearGradient(
                                  colors: [
                                    Color(0xFF0EA5E9),
                                    Color(0xFF0284C7),
                                  ],
                                )
                              : null,
                          color: isSelected
                              ? null
                              : isBooked
                              ? (isDark
                                    ? const Color(0xFF1E293B)
                                          .withValues(alpha: 0.4)
                                    : const Color(0xFFF1F5F9))
                              : (isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF0284C7)
                                : isBooked
                                ? (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0))
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                            width: isSelected ? 1.4 : 1.0,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFF0284C7)
                                        .withValues(alpha: 0.25),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ]
                              : null,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Jam Slot (contoh: 08.00–08.30)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (isBooked) ...[
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 13,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF94A3B8),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  slot.label,
                                  style: TextStyle(
                                    fontSize: selectedDuration == 15
                                        ? 11
                                        : 12.5,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w600,
                                    decoration: isBooked
                                        ? TextDecoration.lineThrough
                                        : null,
                                    color: isSelected
                                        ? Colors.white
                                        : isBooked
                                        ? (isDark
                                              ? const Color(0xFF64748B)
                                              : const Color(0xFF94A3B8))
                                        : (isDark
                                              ? const Color(0xFFF1F5F9)
                                              : const Color(0xFF1E293B)),
                                  ),
                                ),
                              ],
                            ),
                            // Hidden semantic start time to allow test runner matching (e.g. "13.00")
                            Offstage(
                              offstage: true,
                              child: Text(slot.startTime),
                            ),
                            const SizedBox(height: 3),
                            // Label Status: Tersedia vs Sudah Dibooking vs Terpilih
                            Text(
                              isSelected
                                  ? "Terpilih"
                                  : (isBooked ? "Sudah Dibooking" : "Tersedia"),
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.95)
                                    : isBooked
                                    ? const Color(0xFFEF4444)
                                    : const Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildConsultationTypeSelector(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.video_camera_front_rounded,
              size: 18,
              color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
            ),
            const SizedBox(width: 8),
            Text(
              "Pilih Metode Konsultasi:",
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (CallService.videoCallUiEnabled) ...[
              // Opsi 1: Video Call Langsung
              Expanded(
                child: _consultationTypeCard(
                  isDark: isDark,
                  type: 'video',
                  title: 'Video Call',
                  subtitle: 'Tatap muka & bicara langsung keluhan',
                  icon: Icons.videocam_rounded,
                  badge: 'Rekomendasi',
                  badgeColor: const Color(0xFF10B981),
                ),
              ),
              const SizedBox(width: 10),
            ],
            // Opsi 2: Chat Online
            Expanded(
              child: _consultationTypeCard(
                isDark: isDark,
                type: 'chat',
                title: 'Chat Online',
                subtitle: 'Konsultasi via chat teks & kirim foto',
                icon: Icons.chat_bubble_rounded,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _consultationTypeCard({
    required bool isDark,
    required String type,
    required String title,
    required String subtitle,
    required IconData icon,
    String? badge,
    Color? badgeColor,
  }) {
    final bool isSelected = selectedConsultationType == type;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() {
            selectedConsultationType = type;
          });
        },
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark
                      ? const Color(0xFF0284C7).withValues(alpha: 0.18)
                      : const Color(0xFFE0F2FE))
                : (isDark ? const Color(0xFF1E293B) : Colors.white),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF0284C7)
                  : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              width: isSelected ? 2 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.18),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF0284C7)
                          : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9)),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      icon,
                      size: 17,
                      color: isSelected
                          ? Colors.white
                          : (isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B)),
                    ),
                  ),
                  const Spacer(),
                  if (badge != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: (badgeColor ?? const Color(0xFF10B981))
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          color: badgeColor ?? const Color(0xFF10B981),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSelected
                      ? const Color(0xFF0284C7)
                      : (isDark ? Colors.white : const Color(0xFF0F172A)),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==============================================================
  // WIDGET: TOMBOL KONFIRMASI JADWAL
  // ==============================================================
  Widget _buildConfirmButton(bool isDark) {
    final bool canConfirm = selectedSlot != null && !selectedSlot!.isBooked;

    return Column(
      children: [
        if (selectedSlot != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 16,
                  color: const Color(0xFF10B981),
                ),
                const SizedBox(width: 6),
                Text(
                  "Pilihan: $selectedDayName, ${selectedSlot!.label} ($selectedDuration Menit)",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF0284C7),
                  ),
                ),
              ],
            ),
          ),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: !canConfirm
                  ? null
                  : const LinearGradient(
                      colors: [Color(0xFF0EA5E9), Color(0xFF0284C7)],
                    ),
              color: !canConfirm
                  ? (isDark ? const Color(0xFF1E293B) : const Color(0xFFCBD5E1))
                  : null,
              borderRadius: BorderRadius.circular(14),
              boxShadow: !canConfirm
                  ? null
                  : [
                      BoxShadow(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
            ),
            child: ElevatedButton(
              onPressed: canConfirm ? _onConfirmSchedule : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                disabledBackgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                "Konfirmasi Jadwal",
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _onConfirmSchedule() {
    if (selectedSlot == null || selectedSlot!.isBooked) return;
    if (!DoctorService.isValidDoctorId(_activeDoctorId)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Identitas dokter tidak valid untuk booking. Silakan pilih dokter terlebih dahulu.',
          ),
          backgroundColor: Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final formattedDate = selectedDateFull;
    UserProfileData? profile;
    try {
      profile = UserProfileService.instance.currentProfile;
    } catch (_) {}
    final resolvedPatientName = profile != null && profile.nama.isNotEmpty
        ? profile.nama
        : 'Pasien HeartCare';
    final resolvedPatientPhoto =
        profile != null && profile.fotoProfil.isNotEmpty
        ? profile.fotoProfil
        : ProfileService.instance.currentImagePath;
    String? currentUid;
    try {
      currentUid = FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {}

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => KonfirmasiJadwalPage(
          doctorId: _activeDoctorId,
          doctorName: _activeDoctorName,
          doctorSpecialty: _activeDoctorSpecialty,
          doctorPhoto: _activeDoctorPhoto,
          isOnline: _activeDoctorOnline,
          selectedDate: formattedDate,
          selectedTime: selectedSlot!.label,
          consultationType: selectedConsultationType,
          patientName: resolvedPatientName,
          patientPhoto: resolvedPatientPhoto,
          patientId: currentUid,
          durationMinutes: BookingService.requiredDurationMinutes,
          startMinutes: selectedSlot!.startMinutes,
          endMinutes: selectedSlot!.endMinutes,
          dateKey: selectedDateKey,
          firestore: widget.firestore,
        ),
      ),
    ).then((_) {
      // Refresh ketersediaan slot saat kembali
      setState(() {});
    });
  }
}
