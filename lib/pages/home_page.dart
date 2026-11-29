import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'screening_intro_page.dart';
import 'dokter_page.dart';
import 'emergency_page.dart';
import 'education_page.dart';
import 'artikel_kesehatan_page.dart';
import 'article_detail_page.dart';
import 'pengingat_kesehatan_page.dart';
import 'riwayat_page.dart';
import 'profil_page.dart';
import '../services/profile_service.dart';
import '../services/theme_service.dart';
import '../services/user_profile_service.dart';
import '../services/notification_service.dart';
import '../services/chat_service.dart';
import '../services/language_service.dart';
import '../services/chat_notification_service.dart';
import '../services/article_service.dart';
import '../pages/admin/models/admin_models.dart';
import '../widgets/chat_notification_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const Color brandPrimary = Color(0xFF0284C7);
  int _selectedIndex = 0;
  final HealthReminderController _reminderController =
      HealthReminderController();

  bool _isLoadingFeaturedArticles = true;
  String? _featuredArticlesError;
  List<AdminArticleModel> _featuredArticles = [];

  Future<void> _loadFeaturedArticles() async {
    setState(() {
      _isLoadingFeaturedArticles = true;
      _featuredArticlesError = null;
    });

    try {
      final results = await ArticleService.instance
          .getPublishedFeaturedArticles(limit: 2);
      if (mounted) {
        setState(() {
          _featuredArticles = results;
          _isLoadingFeaturedArticles = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _featuredArticlesError = e.toString();
          _isLoadingFeaturedArticles = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    ChatService.instance.setActiveRole('patient');
    ChatNotificationService.instance.currentAppRole = ChatSenderRole.patient;
    UserProfileService.instance.addListener(_onProfileChanged);
    _reminderController.addListener(_onReminderChanged);
    _loadFeaturedArticles();

    // Otomatis munculkan notifikasi pop-up melayang di atas layar HP saat aplikasi dibuka
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) {
          NotificationService.instance.showHealthEducationNotification(
            context: context,
            title: "Tips Jantung Hari Ini",
            message: "Jaga elastisitas arteri jantung dengan aktivitas aerobik 30 menit sehari & batasi asupan garam.",
          );
        }
      });
    });
  }

  @override
  void dispose() {
    if (ChatNotificationService.instance.currentAppRole ==
        ChatSenderRole.patient) {
      ChatNotificationService.instance.currentAppRole = null;
    }
    UserProfileService.instance.removeListener(_onProfileChanged);
    _reminderController.removeListener(_onReminderChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) setState(() {});
  }

  void _onReminderChanged() {
    if (mounted) setState(() {});
  }

  void _onItemTapped(int index) {
    if (index == 0) {
      setState(() {
        _selectedIndex = 0;
      });
      return;
    }

    if (index == 1) {
      setState(() {
        _selectedIndex = 1;
      });
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const ScreeningIntroPage()),
      );
      return;
    }

    if (index == 2) {
      setState(() {
        _selectedIndex = 2;
      });
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const PilihDokterPage()),
      );
      return;
    }

    if (index == 3) {
      setState(() {
        _selectedIndex = 3;
      });
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const RiwayatPage()),
      );
      return;
    }

    if (index == 4) {
      setState(() {
        _selectedIndex = 4;
      });
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => const ProfilPage()),
      );
      return;
    }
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

            return Scaffold(
              backgroundColor: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF8FAFC),
              body: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.28, 0.65, 1.0],
                    colors: isDark
                        ? const [
                            Color(0xFF1E293B),
                            Color(0xFF162032),
                            Color(0xFF111927),
                            Color(0xFF0F172A),
                          ]
                        : const [
                            Color(0xFFE0F2FE),
                            Color(0xFFEDF6FD),
                            Color(0xFFF3F8FD),
                            Color(0xFFF8FAFC),
                          ],
                  ),
                ),
                child: SafeArea(
                  child: Stack(
                    children: [
                      // Ornamen ambient glow lembut agar layar tidak monoton putih
                      Positioned(
                        top: -40,
                        right: -30,
                        child: Container(
                          width: 220,
                          height: 220,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF38BDF8)
                                .withValues(alpha: isDark ? 0.04 : 0.16),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 280,
                        left: -60,
                        child: Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0EA5E9)
                                .withValues(alpha: isDark ? 0.03 : 0.08),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 140,
                        right: -50,
                        child: Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: isDark ? 0.03 : 0.06),
                          ),
                        ),
                      ),
                      Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                18,
                                20,
                                20,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 1. HEADER (PROFIL & EMERGENCY SOS)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      GestureDetector(
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  const ProfilPage(),
                                            ),
                                          );
                                        },
                                        child: Container(
                                          width: 54,
                                          height: 54,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isDark
                                                ? const Color(0xFF1E293B)
                                                : const Color(0xFFD8F1F8),
                                            border: Border.all(
                                              color:
                                                  (isDark
                                                          ? const Color(
                                                              0xFF38BDF8,
                                                            )
                                                          : const Color(
                                                              0xFF079BC1,
                                                            ))
                                                      .withValues(alpha: 0.3),
                                              width: 2,
                                            ),
                                          ),
                                          child: ClipOval(
                                            child: ValueListenableBuilder<String?>(
                                              valueListenable: ProfileService
                                                  .profileImageNotifier,
                                              builder: (context, imagePath, _) {
                                                final provider =
                                                    ProfileService.getImageProvider(
                                                      imagePath,
                                                    );
                                                if (provider != null) {
                                                  return Image(
                                                    image: provider,
                                                    fit: BoxFit.cover,
                                                    errorBuilder:
                                                        (
                                                          context,
                                                          error,
                                                          stackTrace,
                                                        ) {
                                                          return Image.asset(
                                                            'assets/images/profile_woman.png',
                                                            fit: BoxFit.cover,
                                                          );
                                                        },
                                                  );
                                                }
                                                return Image.asset(
                                                  'assets/images/profile_woman.png',
                                                  fit: BoxFit.cover,
                                                  errorBuilder:
                                                      (
                                                        context,
                                                        error,
                                                        stackTrace,
                                                      ) {
                                                        return Icon(
                                                          Icons.person,
                                                          size: 34,
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFF38BDF8,
                                                                )
                                                              : const Color(
                                                                  0xFF079BC1,
                                                                ),
                                                        );
                                                      },
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: GestureDetector(
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const ProfilPage(),
                                              ),
                                            );
                                          },
                                          child: Builder(
                                            builder: (context) {
                                              final profile = UserProfileService
                                                  .instance
                                                  .currentProfile;
                                              final firstName =
                                                  profile.nama.trim().isNotEmpty
                                                  ? profile.nama
                                                        .trim()
                                                        .split(' ')
                                                        .first
                                                  : tr('Pengguna', 'User');
                                              return Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          tr(
                                                            'Hallo, $firstName...',
                                                            'Hello, $firstName...',
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 19,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: isDark
                                                                ? Colors.white
                                                                : const Color(
                                                                    0xFF0F172A,
                                                                  ),
                                                          ),
                                                        ),
                                                      ),
                                                      if (!profile
                                                          .isProfileFullyComplete) ...[
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 8,
                                                                vertical: 2.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF7C2D12,
                                                                  ).withValues(
                                                                    alpha: 0.3,
                                                                  )
                                                                : const Color(
                                                                    0xFFFFF7ED,
                                                                  ),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  20,
                                                                ),
                                                            border: Border.all(
                                                              color:
                                                                  const Color(
                                                                    0xFFFDBA74,
                                                                  ),
                                                              width: 1,
                                                            ),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              const Icon(
                                                                Icons
                                                                    .edit_note_rounded,
                                                                size: 13,
                                                                color: Color(
                                                                  0xFFEA580C,
                                                                ),
                                                              ),
                                                              const SizedBox(
                                                                width: 3,
                                                              ),
                                                              Text(
                                                                tr(
                                                                  'Lengkapi data',
                                                                  'Complete profile',
                                                                ),
                                                                style: const TextStyle(
                                                                  fontSize: 10,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: Color(
                                                                    0xFFEA580C,
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    tr(
                                                      'Yuk cek kesehatan jantungmu!',
                                                      "Let's check your heart health!",
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF94A3B8,
                                                            )
                                                          : const Color(
                                                              0xFF64748B,
                                                            ),
                                                    ),
                                                  ),
                                                ],
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                      // TOMBOL PUSAT NOTIFIKASI CHAT
                                      AnimatedBuilder(
                                        animation:
                                            ChatNotificationService.instance,
                                        builder: (context, _) {
                                          final authUser =
                                              FirebaseAuth.instance.currentUser;
                                          final profile = UserProfileService
                                              .instance
                                              .currentProfile;
                                          final patientId =
                                              authUser?.uid ??
                                              authUser?.email ??
                                              profile.nama;
                                          final patientName =
                                              profile.nama.isNotEmpty
                                              ? profile.nama
                                              : (authUser?.displayName ??
                                                    'Pasien');
                                          final unreadCount =
                                              ChatNotificationService.instance
                                                  .getUnreadCountForPatientAccount(
                                                    patientId: patientId,
                                                    patientName: patientName,
                                                  );

                                          return Padding(
                                            padding: const EdgeInsets.only(
                                              right: 8,
                                            ),
                                            child: Material(
                                              color: Colors.transparent,
                                              child: InkWell(
                                                onTap: () {
                                                  ChatNotificationSheet.show(
                                                    context,
                                                    viewerRole:
                                                        ChatSenderRole.patient,
                                                    patientId: patientId,
                                                    patientName: patientName,
                                                  );
                                                },
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                child: Stack(
                                                  clipBehavior: Clip.none,
                                                  children: [
                                                    Container(
                                                      width: 40,
                                                      height: 40,
                                                      decoration: BoxDecoration(
                                                        color: isDark
                                                            ? const Color(
                                                                0xFF1E293B,
                                                              )
                                                            : Colors.white,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              14,
                                                            ),
                                                        border: Border.all(
                                                          color: isDark
                                                              ? const Color(
                                                                  0xFF334155,
                                                                )
                                                              : const Color(
                                                                  0xFFE2E8F0,
                                                                ),
                                                          width: 1.2,
                                                        ),
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Colors.black
                                                                .withValues(
                                                                  alpha: isDark
                                                                      ? 0.2
                                                                      : 0.04,
                                                                ),
                                                            blurRadius: 6,
                                                            offset:
                                                                const Offset(
                                                                  0,
                                                                  2,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      child: Icon(
                                                        Icons
                                                            .notifications_active_outlined,
                                                        size: 20,
                                                        color: isDark
                                                            ? const Color(
                                                                0xFF38BDF8,
                                                              )
                                                            : const Color(
                                                                0xFF0284C7,
                                                              ),
                                                      ),
                                                    ),
                                                    if (unreadCount > 0)
                                                      Positioned(
                                                        top: -3,
                                                        right: -3,
                                                        child: Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 5,
                                                                vertical: 1.5,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: const Color(
                                                              0xFFEF4444,
                                                            ),
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  10,
                                                                ),
                                                            border: Border.all(
                                                              color: isDark
                                                                  ? const Color(
                                                                      0xFF0F172A,
                                                                    )
                                                                  : Colors
                                                                        .white,
                                                              width: 1.5,
                                                            ),
                                                            boxShadow: [
                                                              BoxShadow(
                                                                color:
                                                                    const Color(
                                                                      0xFFEF4444,
                                                                    ).withValues(
                                                                      alpha:
                                                                          0.4,
                                                                    ),
                                                                blurRadius: 4,
                                                              ),
                                                            ],
                                                          ),
                                                          constraints:
                                                              const BoxConstraints(
                                                                minWidth: 18,
                                                                minHeight: 18,
                                                              ),
                                                          child: Center(
                                                            child: Text(
                                                              unreadCount > 99
                                                                  ? '99+'
                                                                  : '$unreadCount',
                                                              style: const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 9.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                height: 1,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      // TOMBOL PANGGILAN DARURAT (TELEPON SOS)
                                      Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const EmergencyPage(),
                                              ),
                                            );
                                          },
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 11,
                                              vertical: 7,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                begin: Alignment.topLeft,
                                                end: Alignment.bottomRight,
                                                colors: isDark
                                                    ? const [
                                                        Color(0xFF3B1219),
                                                        Color(0xFF501320),
                                                      ]
                                                    : const [
                                                        Color(0xFFFFF1F2),
                                                        Color(0xFFFFE4E6),
                                                      ],
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: isDark
                                                    ? const Color(0xFF881337)
                                                    : const Color(0xFFFECDD3),
                                                width: 1.2,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: const Color(0xFFE11D48)
                                                      .withValues(
                                                        alpha: isDark
                                                            ? 0.25
                                                            : 0.12,
                                                      ),
                                                  blurRadius: 8,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.phone_in_talk_rounded,
                                                  color: isDark
                                                      ? const Color(0xFFFB7185)
                                                      : const Color(0xFFE11D48),
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2.5,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    gradient:
                                                        const LinearGradient(
                                                          colors: [
                                                            Color(0xFFF43F5E),
                                                            Color(0xFFE11D48),
                                                          ],
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color:
                                                            const Color(
                                                              0xFFE11D48,
                                                            ).withValues(
                                                              alpha: 0.35,
                                                            ),
                                                        blurRadius: 5,
                                                        offset: const Offset(
                                                          0,
                                                          2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  child: const Text(
                                                    'SOS',
                                                    style: TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      letterSpacing: 0.5,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 14),

                                  // CARD INTERAKTIF UJI COBA NOTIFIKASI POP-UP DI ATAS HP
                                  _buildNotificationTestBanner(isDark),

                                  const SizedBox(height: 4),

                                  // 2. QUICK SEARCH BAR
                                  GestureDetector(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) =>
                                              const PilihDokterPage(),
                                        ),
                                      );
                                    },
                                    child: Container(
                                      height: 46,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1E293B)
                                            : Colors.white,
                                        borderRadius: BorderRadius.circular(13),
                                        border: Border.all(
                                          color: isDark
                                              ? const Color(0xFF334155)
                                              : const Color(0xFFE2E8F0),
                                          width: 1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color:
                                                (isDark
                                                        ? Colors.black
                                                        : const Color(
                                                            0xFF079BC1,
                                                          ))
                                                    .withValues(
                                                      alpha: isDark
                                                          ? 0.2
                                                          : 0.05,
                                                    ),
                                            blurRadius: 8,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.search_rounded,
                                            size: 20,
                                            color: Color(0xFF94A3B8),
                                          ),
                                          const SizedBox(width: 10),
                                          const Expanded(
                                            child: Text(
                                              'Cari dokter, artikel edukasi, atau obat...',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: Color(0xFF94A3B8),
                                              ),
                                            ),
                                          ),
                                          Icon(
                                            Icons.tune_rounded,
                                            size: 18,
                                            color: isDark
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF079BC1),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),

                                  // 3. HERO BANNER: SKRINING RISIKO JANTUNG
                                  Container(
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF38BDF8),
                                          Color(0xFF0EA5E9),
                                          Color(0xFF0284C7),
                                        ],
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF0EA5E9)
                                              .withValues(alpha: 0.25),
                                          blurRadius: 16,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Stack(
                                      children: [
                                        // Background decorative circles
                                        Positioned(
                                          right: -25,
                                          top: -25,
                                          child: Container(
                                            width: 140,
                                            height: 140,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Colors.white.withValues(
                                                alpha: 0.10,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned(
                                          right: 35,
                                          bottom: -35,
                                          child: Container(
                                            width: 100,
                                            height: 100,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Colors.white.withValues(
                                                alpha: 0.08,
                                              ),
                                            ),
                                          ),
                                        ),
                                        // Soft glow circle behind heart asset
                                        Positioned(
                                          right: 10,
                                          bottom: 10,
                                          child: Container(
                                            width: 92,
                                            height: 92,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: Colors.white.withValues(
                                                alpha: 0.18,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.22),
                                                  blurRadius: 18,
                                                  spreadRadius: 6,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),

                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            18,
                                            18,
                                            102,
                                            18,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 9,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.22),
                                                  borderRadius:
                                                      BorderRadius.circular(20),
                                                  border: Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.45,
                                                        ),
                                                    width: 1,
                                                  ),
                                                ),
                                                child: const Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Icon(
                                                      Icons.auto_awesome,
                                                      size: 12,
                                                      color: Colors.white,
                                                    ),
                                                    SizedBox(width: 5),
                                                    Text(
                                                      'AI Screening Assessment',
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: Colors.white,
                                                        letterSpacing: 0.2,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                tr(
                                                  'Skrining Risiko Jantung',
                                                  'Heart Risk Screening',
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 18,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white,
                                                  letterSpacing: -0.2,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                tr(
                                                  'Kenali faktor risiko jantung Anda melalui skrining kesehatan sederhana menggunakan aplikasi.',
                                                  'Identify your heart risk factors through a simple health screening in the app.',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  height: 1.38,
                                                  color: Colors.white
                                                      .withValues(alpha: 0.92),
                                                ),
                                              ),
                                              const SizedBox(height: 14),
                                              SizedBox(
                                                height: 38,
                                                child: ElevatedButton(
                                                  onPressed: () {
                                                    Navigator.push(
                                                      context,
                                                      MaterialPageRoute(
                                                        builder: (context) =>
                                                            const ScreeningIntroPage(),
                                                      ),
                                                    );
                                                  },
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        Colors.white,
                                                    foregroundColor:
                                                        const Color(0xFF0284C7),
                                                    elevation: 2,
                                                    shadowColor: Colors.black
                                                        .withValues(
                                                          alpha: 0.15,
                                                        ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 16,
                                                        ),
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            10,
                                                          ),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        tr(
                                                          'Mulai Skrining',
                                                          'Start Screening',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      const Icon(
                                                        Icons
                                                            .arrow_forward_rounded,
                                                        size: 15,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Positioned(
                                          right: 8,
                                          bottom: 10,
                                          child: SizedBox(
                                            width: 96,
                                            height: 104,
                                            child: Image.asset(
                                              'assets/images/screening_jantung.png',
                                              fit: BoxFit.contain,
                                              errorBuilder:
                                                  (context, error, stackTrace) {
                                                    return const Icon(
                                                      Icons.favorite,
                                                      color: Colors.red,
                                                      size: 64,
                                                    );
                                                  },
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 20),

                                  // 4. LAYANAN KESEHATAN (4 MENU PENUNJANG DENGAN LOGO KONSISTEN)
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        tr(
                                          'Layanan Kesehatan',
                                          'Health Services',
                                        ),
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                      ),
                                      Text(
                                        tr('Fitur Utama', 'Main Features'),
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : Colors.grey.shade500,
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 12),

                                  // BARIS 1 LAYANAN
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: _serviceCard(
                                          icon: Icons.alarm_rounded,
                                          title: tr(
                                            'Pengingat Obat',
                                            'Medication Reminder',
                                          ),
                                          description: tr(
                                            'Atur alarm dan jadwal minum obat tepat waktu.',
                                            'Set alarms and schedules to take meds on time.',
                                          ),
                                          isDark: isDark,
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const PengingatKesehatanPage(),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: _serviceCard(
                                          icon: Icons.medical_services_rounded,
                                          title: tr(
                                            'Konsultasi Dokter',
                                            'Doctor Consultation',
                                          ),
                                          description: tr(
                                            'Konsultasikan kondisi kesehatan Anda dengan dokter.',
                                            'Consult your health conditions with doctors.',
                                          ),
                                          isDark: isDark,
                                          onTap: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    const PilihDokterPage(),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 10),

                                  // BARIS 2 LAYANAN: SATU CARD EDUKASI KESEHATAN
                                  _horizontalServiceCard(
                                    icon: Icons.menu_book_rounded,
                                    title: tr(
                                      'Edukasi Kesehatan',
                                      'Health Education',
                                    ),
                                    description: tr(
                                      'Dapatkan informasi dan tips menjaga kesehatan Anda.',
                                      'Get information and tips to stay healthy.',
                                    ),
                                    isDark: isDark,
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (context) =>
                                              const EducationPage(),
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 22),

                                  // 6. JADWAL & PENGINGAT TERDEKAT
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        tr(
                                          'Pengingat Jadwal Terdekat',
                                          'Upcoming Reminders',
                                        ),
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  const PengingatKesehatanPage(),
                                            ),
                                          );
                                        },
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(
                                          tr('Lihat Semua', 'View All'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF0284C7),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 10),

                                  Builder(
                                    builder: (context) {
                                      final nextAlarm =
                                          _reminderController.nextAlarmItem;
                                      final hasReminder = nextAlarm != null;
                                      final nextMed = nextAlarm?.medicine;
                                      final timeRaw = nextAlarm?.time ?? '';
                                      final timeFormatted = timeRaw.isNotEmpty
                                          ? (timeRaw.contains('WIB')
                                                ? timeRaw
                                                : '$timeRaw WIB')
                                          : '';

                                      return Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: isDark
                                                ? const [
                                                    Color(0xFF1E293B),
                                                    Color(0xFF0E2536),
                                                  ]
                                                : const [
                                                    Color(0xFFEBF6FE),
                                                    Color(0xFFD4ECFC),
                                                  ],
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: isDark
                                                ? const Color(0xFF1E3A5F)
                                                : const Color(0xFFBAE6FD),
                                            width: 1.2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color:
                                                  (isDark
                                                          ? const Color(
                                                              0xFF38BDF8,
                                                            )
                                                          : const Color(
                                                              0xFF0284C7,
                                                            ))
                                                      .withValues(alpha: 0.08),
                                              blurRadius: 10,
                                              offset: const Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: hasReminder && nextMed != null
                                            ? Row(
                                                children: [
                                                  Container(
                                                    width: 44,
                                                    height: 44,
                                                    decoration: BoxDecoration(
                                                      gradient:
                                                          const LinearGradient(
                                                            begin: Alignment
                                                                .topLeft,
                                                            end: Alignment
                                                                .bottomRight,
                                                            colors: [
                                                              Color(0xFF38BDF8),
                                                              Color(0xFF0284C7),
                                                            ],
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            12,
                                                          ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color:
                                                              const Color(
                                                                0xFF0284C7,
                                                              ).withValues(
                                                                alpha: 0.28,
                                                              ),
                                                          blurRadius: 6,
                                                          offset: const Offset(
                                                            0,
                                                            2,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    child: const Icon(
                                                      Icons.medication_rounded,
                                                      color: Colors.white,
                                                      size: 24,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Flexible(
                                                              child: Text(
                                                                nextMed.name,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: TextStyle(
                                                                  fontSize:
                                                                      13.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  color: isDark
                                                                      ? Colors
                                                                            .white
                                                                      : const Color(
                                                                          0xFF0F172A,
                                                                        ),
                                                                ),
                                                              ),
                                                            ),
                                                            if (timeFormatted
                                                                .isNotEmpty) ...[
                                                              const SizedBox(
                                                                width: 6,
                                                              ),
                                                              Text(
                                                                '• $timeFormatted',
                                                                style: TextStyle(
                                                                  fontSize: 11,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color: isDark
                                                                      ? const Color(
                                                                          0xFF38BDF8,
                                                                        )
                                                                      : const Color(
                                                                          0xFF0284C7,
                                                                        ),
                                                                ),
                                                              ),
                                                            ],
                                                          ],
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          nextMed
                                                                  .schedule
                                                                  .isNotEmpty
                                                              ? '${nextMed.amount} ${nextMed.unit} ${nextMed.schedule}'
                                                              : (nextMed
                                                                        .note
                                                                        .isNotEmpty
                                                                    ? nextMed
                                                                          .note
                                                                    : '${nextMed.amount} ${nextMed.unit}'),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF94A3B8,
                                                                  )
                                                                : const Color(
                                                                    0xFF475569,
                                                                  ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      gradient:
                                                          const LinearGradient(
                                                            colors: [
                                                              Color(0xFF0EA5E9),
                                                              Color(0xFF0284C7),
                                                            ],
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color:
                                                              const Color(
                                                                0xFF0284C7,
                                                              ).withValues(
                                                                alpha: 0.25,
                                                              ),
                                                          blurRadius: 6,
                                                          offset: const Offset(
                                                            0,
                                                            2,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    child: ElevatedButton(
                                                      onPressed: () {
                                                        Navigator.push(
                                                          context,
                                                          MaterialPageRoute(
                                                            builder: (context) =>
                                                                const PengingatKesehatanPage(),
                                                          ),
                                                        );
                                                      },
                                                      style: ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            Colors.transparent,
                                                        shadowColor:
                                                            Colors.transparent,
                                                        foregroundColor:
                                                            Colors.white,
                                                        elevation: 0,
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 14,
                                                              vertical: 8,
                                                            ),
                                                        minimumSize: Size.zero,
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                        shape: RoundedRectangleBorder(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                8,
                                                              ),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        tr(
                                                          'Jadwal',
                                                          'Schedule',
                                                        ),
                                                        style: const TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Row(
                                                children: [
                                                  Container(
                                                    width: 44,
                                                    height: 44,
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF1E293B,
                                                            )
                                                          : const Color(
                                                              0xFF0284C7,
                                                            ).withValues(
                                                              alpha: 0.12,
                                                            ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            11,
                                                          ),
                                                    ),
                                                    child: Icon(
                                                      Icons.alarm_off_rounded,
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF38BDF8,
                                                            )
                                                          : const Color(
                                                              0xFF0284C7,
                                                            ),
                                                      size: 24,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          tr(
                                                            'Belum ada jadwal obat',
                                                            'No medication schedule yet',
                                                          ),
                                                          style: TextStyle(
                                                            fontSize: 13.5,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: isDark
                                                                ? Colors.white
                                                                : const Color(
                                                                    0xFF1E293B,
                                                                  ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          tr(
                                                            'Atur pengingat agar minum obat tepat waktu',
                                                            'Set reminders to take medicines on time',
                                                          ),
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: isDark
                                                                ? const Color(
                                                                    0xFF94A3B8,
                                                                  )
                                                                : const Color(
                                                                    0xFF64748B,
                                                                  ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      gradient:
                                                          const LinearGradient(
                                                            colors: [
                                                              Color(0xFF0EA5E9),
                                                              Color(0xFF0284C7),
                                                            ],
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                      boxShadow: [
                                                        BoxShadow(
                                                          color:
                                                              const Color(
                                                                0xFF0284C7,
                                                              ).withValues(
                                                                alpha: 0.25,
                                                              ),
                                                          blurRadius: 6,
                                                          offset: const Offset(
                                                            0,
                                                            2,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    child: ElevatedButton(
                                                      onPressed: () {
                                                        Navigator.push(
                                                          context,
                                                          MaterialPageRoute(
                                                            builder: (context) =>
                                                                const PengingatKesehatanPage(),
                                                          ),
                                                        );
                                                      },
                                                      style: ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            Colors.transparent,
                                                        shadowColor:
                                                            Colors.transparent,
                                                        foregroundColor:
                                                            Colors.white,
                                                        elevation: 0,
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 14,
                                                              vertical: 8,
                                                            ),
                                                        minimumSize: Size.zero,
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                        shape: RoundedRectangleBorder(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                8,
                                                              ),
                                                        ),
                                                      ),
                                                      child: Text(
                                                        tr('Atur', 'Set Up'),
                                                        style: const TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                      );
                                    },
                                  ),

                                  const SizedBox(height: 22),

                                  // 8. EDUKASI & ARTIKEL KESEHATAN JANTUNG
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        tr(
                                          'Artikel Edukasi Populer',
                                          'Popular Articles',
                                        ),
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF0F172A),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  const ArtikelKesehatanPage(),
                                            ),
                                          );
                                        },
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        child: Text(
                                          tr('Lihat Semua', 'View All'),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: isDark
                                                ? const Color(0xFF38BDF8)
                                                : const Color(0xFF0284C7),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),

                                  const SizedBox(height: 10),

                                  if (_isLoadingFeaturedArticles)
                                    _buildFeaturedArticlesLoading(isDark)
                                  else if (_featuredArticlesError != null)
                                    _buildFeaturedArticlesError(isDark)
                                  else if (_featuredArticles.isEmpty)
                                    _buildFeaturedArticlesEmpty(isDark)
                                  else
                                    for (
                                      int i = 0;
                                      i < _featuredArticles.length;
                                      i++
                                    ) ...[
                                      _featuredArticleItem(
                                        context,
                                        imageUrl: _featuredArticles[i].imageUrl,
                                        category: _featuredArticles[i].category,
                                        title: _featuredArticles[i].title,
                                        duration:
                                            '${_featuredArticles[i].readDuration} menit baca',
                                        description:
                                            _featuredArticles[i].summary,
                                        content: _featuredArticles[i].content,
                                        articleId: _featuredArticles[i].id,
                                        status: _featuredArticles[i].status,
                                        dateFormatted:
                                            _featuredArticles[i].dateFormatted,
                                        isDark: isDark,
                                      ),
                                      if (i < _featuredArticles.length - 1)
                                        const SizedBox(height: 10),
                                    ],

                                  const SizedBox(height: 18),

                                  // 9. TIPS SEHAT HARIAN
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: isDark
                                            ? const [
                                                Color(0xFF1E293B),
                                                Color(0xFF2D1F0E),
                                              ]
                                            : const [
                                                Color(0xFFFFFDF5),
                                                Color(0xFFFEF3C7),
                                              ],
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isDark
                                            ? const Color(0xFF78350F)
                                                  .withValues(alpha: 0.5)
                                            : const Color(0xFFFDE68A),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color:
                                              (isDark
                                                      ? Colors.black
                                                      : const Color(0xFFD97706))
                                                  .withValues(
                                                    alpha: isDark ? 0.2 : 0.08,
                                                  ),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                Color(0xFFFBBF24),
                                                Color(0xFFD97706),
                                              ],
                                            ),
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFFD97706)
                                                    .withValues(alpha: 0.3),
                                                blurRadius: 6,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: const Icon(
                                            Icons.lightbulb_rounded,
                                            color: Colors.white,
                                            size: 19,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr(
                                                  'Tips Jantung Sehat Hari Ini',
                                                  "Today's Healthy Heart Tip",
                                                ),
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: isDark
                                                      ? const Color(0xFFFBBF24)
                                                      : const Color(0xFF92400E),
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                tr(
                                                  'Batasi konsumsi garam maksimal 1 sendok teh (5 gram) per hari dan rutin jalan santai 30 menit untuk menjaga elastisitas pembuluh darah.',
                                                  'Limit salt intake to max 1 teaspoon (5 grams) per day and walk briskly for 30 minutes to maintain blood vessel elasticity.',
                                                ),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  height: 1.35,
                                                  color: isDark
                                                      ? const Color(0xFFFDE68A)
                                                      : const Color(0xFF78350F),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 12),
                                ],
                              ),
                            ),
                          ),

                          // BOTTOM NAVIGATION
                          Container(
                            height: 62,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : Colors.white,
                              border: Border(
                                top: BorderSide(
                                  color: isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFF1F5F9),
                                  width: 1,
                                ),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.3 : 0.04,
                                  ),
                                  blurRadius: 8,
                                  offset: const Offset(0, -2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                _bottomItem(
                                  icon: Icons.home,
                                  label: tr('Home', 'Home'),
                                  index: 0,
                                  isDark: isDark,
                                ),
                                _bottomItem(
                                  icon: Icons.favorite_border,
                                  label: tr('Skrining', 'Screening'),
                                  index: 1,
                                  isDark: isDark,
                                ),
                                _bottomItem(
                                  icon: Icons.medical_services_outlined,
                                  label: tr('Dokter', 'Doctors'),
                                  index: 2,
                                  isDark: isDark,
                                ),
                                _bottomItem(
                                  icon: Icons.description_outlined,
                                  label: tr('Riwayat', 'History'),
                                  index: 3,
                                  isDark: isDark,
                                ),
                                _bottomItem(
                                  icon: Icons.person_outline,
                                  label: tr('Profil', 'Profile'),
                                  index: 4,
                                  isDark: isDark,
                                ),
                              ],
                            ),
                          ),
                        ],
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

  // WIDGET HELPER: SERVICE CARDS (GRADASI BIRU ELEGAN)
  Widget _serviceCard({
    required IconData icon,
    required String title,
    required String description,
    VoidCallback? onTap,
    bool isDark = false,
  }) {
    final Color borderColor = isDark
        ? const Color(0xFF1E3A5F)
        : const Color(0xFFBAE6FD);
    final LinearGradient cardGradient = isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E293B), Color(0xFF0E2536)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFEBF6FE), Color(0xFFD4ECFC)],
          );

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 172,
        decoration: BoxDecoration(
          gradient: cardGradient,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: (isDark ? const Color(0xFF38BDF8) : brandPrimary)
                  .withValues(alpha: 0.10),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              // Ornamen aksen lingkaran lembut di sudut kartu
              Positioned(
                right: -12,
                bottom: -12,
                child: Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: isDark ? 0.03 : 0.38),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(13),
                            boxShadow: [
                              BoxShadow(
                                color: (isDark ? Colors.black : brandPrimary)
                                    .withValues(alpha: 0.12),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            icon,
                            size: 25,
                            color: isDark
                                ? const Color(0xFF38BDF8)
                                : brandPrimary,
                          ),
                        ),
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : Colors.white.withValues(alpha: 0.95),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: brandPrimary.withValues(alpha: 0.12),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 14,
                            color: isDark
                                ? const Color(0xFF38BDF8)
                                : brandPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        height: 1.22,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Text(
                        description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // WIDGET HELPER: HORIZONTAL SERVICE CARD (FULL WIDTH)
  Widget _horizontalServiceCard({
    required IconData icon,
    required String title,
    required String description,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final Color borderColor = isDark
        ? const Color(0xFF1E3A5F)
        : const Color(0xFFBAE6FD);
    final LinearGradient cardGradient = isDark
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E293B), Color(0xFF0E2536)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFEBF6FE), Color(0xFFD4ECFC)],
          );

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        decoration: BoxDecoration(
          gradient: cardGradient,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: (isDark ? const Color(0xFF38BDF8) : brandPrimary)
                  .withValues(alpha: 0.10),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              // Ornamen aksen lingkaran lembut di sudut kartu
              Positioned(
                right: -15,
                bottom: -20,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: isDark ? 0.03 : 0.38),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : Colors.white,
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                            color: (isDark ? Colors.black : brandPrimary)
                                .withValues(alpha: 0.12),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        icon,
                        size: 25,
                        color: isDark ? const Color(0xFF38BDF8) : brandPrimary,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              height: 1.3,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : Colors.white.withValues(alpha: 0.95),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: brandPrimary.withValues(alpha: 0.12),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 15,
                        color: isDark ? const Color(0xFF38BDF8) : brandPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturedArticlesLoading(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24),
      alignment: Alignment.center,
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0098B9),
        ),
      ),
    );
  }

  Widget _buildFeaturedArticlesEmpty(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        tr('Belum ada artikel pilihan', 'No featured articles yet'),
        style: TextStyle(
          fontSize: 12.5,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
      ),
    );
  }

  Widget _buildFeaturedArticlesError(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Text(
            tr(
              'Gagal memuat artikel pilihan',
              'Failed to load featured articles',
            ),
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _loadFeaturedArticles,
            child: Text(
              tr('Coba Lagi', 'Retry'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF0098B9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // WIDGET HELPER: FEATURED ARTICLE ITEM
  Widget _featuredArticleItem(
    BuildContext context, {
    required String imageUrl,
    required String category,
    required String title,
    required String duration,
    required String content,
    String? description,
    String? articleId,
    String status = 'published',
    String? dateFormatted,
    bool isDark = false,
  }) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ArticleDetailPage(
              articleId: articleId,
            ),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: imageUrl.isNotEmpty && imageUrl.startsWith('http')
                  ? Image.network(
                      imageUrl,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          width: 72,
                          height: 72,
                          color: isDark
                              ? const Color(0xFF0F2B3E)
                              : const Color(0xFFE8F7FB),
                          child: Icon(
                            Icons.article_outlined,
                            color: isDark
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF0098B9),
                          ),
                        );
                      },
                    )
                  : imageUrl.isNotEmpty
                  ? Image.asset(
                      imageUrl,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          width: 72,
                          height: 72,
                          color: isDark
                              ? const Color(0xFF0F2B3E)
                              : const Color(0xFFE8F7FB),
                          child: Icon(
                            Icons.article_outlined,
                            color: isDark
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF0098B9),
                          ),
                        );
                      },
                    )
                  : Container(
                      width: 72,
                      height: 72,
                      color: isDark
                          ? const Color(0xFF0F2B3E)
                          : const Color(0xFFE8F7FB),
                      child: Icon(
                        Icons.article_outlined,
                        color: isDark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF0098B9),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F2B3E)
                          : const Color(0xFFE8F7FB),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      category,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF0098B9),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.bold,
                      height: 1.25,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(
                        Icons.access_time_rounded,
                        size: 11,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        duration,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // WIDGET HELPER: BOTTOM NAV ITEM
  Widget _bottomItem({
    required IconData icon,
    required String label,
    required int index,
    bool isDark = false,
  }) {
    final bool active = _selectedIndex == index;
    final Color activeColor = isDark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF1479F5);
    final Color inactiveColor = isDark
        ? const Color(0xFF94A3B8)
        : Colors.black87;

    return GestureDetector(
      onTap: () => _onItemTapped(index),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 55,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 23, color: active ? activeColor : inactiveColor),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.bold : FontWeight.normal,
                color: active ? activeColor : inactiveColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // WIDGET HELPER: BANNER UJI NOTIFIKASI POP-UP DI ATAS HP
  Widget _buildNotificationTestBanner(bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFBAE6FD),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7)
                .withValues(alpha: isDark ? 0.2 : 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.notifications_active_rounded,
                  color: Color(0xFF0284C7),
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Tes Notifikasi Pop-up Di Atas HP",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  "Pop-Up",
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF10B981),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildQuickNotifPill(
                  icon: Icons.medical_services_rounded,
                  label: "Chat Dokter",
                  color: const Color(0xFF0284C7),
                  onTap: () {
                    NotificationService.instance.showDoctorChatNotification(
                      context: context,
                      doctorName: "dr. Nurlitta Dwi, Sp.JP",
                      message: "Halo! Tolong resep obat kardio diminum teratur pagi ini ya.",
                      doctorPhoto: "assets/images/dokter_nurlitta.jpg",
                      doctorSpecialty: "Spesialis Jantung",
                    );
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 6),
                _buildQuickNotifPill(
                  icon: Icons.person_pin_rounded,
                  label: "Chat Pasien",
                  color: const Color(0xFF0284C7),
                  onTap: () {
                    NotificationService.instance.showPatientChatNotification(
                      context: context,
                      patientName: "Valentino (Pasien)",
                      message: "Dok, tekanan darah saya pagi ini 128/82 mmHg.",
                      patientPhoto: "assets/images/profile_woman.png",
                    );
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 6),
                _buildQuickNotifPill(
                  icon: Icons.medication_rounded,
                  label: "Minum Obat",
                  color: const Color(0xFFD97706),
                  onTap: () {
                    NotificationService.instance
                        .showMedicineReminderNotification(
                          context: context,
                          medicineName: "Aspirin Kardio 100 mg",
                          dosage: "1 Tablet",
                          instruction: "Setelah sarapan pagi",
                          time: "08.00",
                        );
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 6),
                _buildQuickNotifPill(
                  icon: Icons.event_available_rounded,
                  label: "Jadwal",
                  color: const Color(0xFF0D9488),
                  onTap: () {
                    NotificationService.instance
                        .showConsultationReminderNotification(
                          context: context,
                          doctorName: "dr. Nurlitta Dwi, Sp.JP",
                          scheduledTime:
                              "Jumat, 18 September 2026 pukul 10:00 WIB",
                          doctorPhoto: "assets/images/dokter_nurlitta.jpg",
                          doctorSpecialty: "Spesialis Jantung",
                        );
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 6),
                _buildQuickNotifPill(
                  icon: Icons.health_and_safety_rounded,
                  label: "Edukasi",
                  color: const Color(0xFF7C3AED),
                  onTap: () {
                    NotificationService.instance
                        .showHealthEducationNotification(
                          context: context,
                          title: "Kiat Jantung Hari Ini",
                          message: "Batasi konsumsi garam < 5g per hari untuk elastisitas arteri jantung.",
                        );
                  },
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickNotifPill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.2 : 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: color.withValues(alpha: isDark ? 0.35 : 0.25),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
