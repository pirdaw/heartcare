import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:permission_handler/permission_handler.dart';

import 'firebase_options.dart';
import 'widgets/auth_gate.dart';
import 'services/auth_service.dart';
import 'services/session_service.dart';
import 'services/theme_service.dart';
import 'services/notification_service.dart';
import 'services/chat_service.dart';
import 'services/call_service.dart';
import 'services/webrtc_view_factory.dart';
import 'services/language_service.dart';
import 'services/doctor_service.dart';
import 'services/chat_notification_service.dart';
import 'services/booking_service.dart';
import 'services/reminder_notification_service.dart';
import 'services/health_reminder_scheduler_service.dart';
import 'widgets/chat_notification_banner.dart';
import 'widgets/gojek_reminder_banner.dart';

final GlobalKey<NavigatorState> rootNavigatorKey =
    NotificationService.navigatorKey;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Daftarkan view factory kamera WebRTC (Web)
  registerWebRtcViewFactories();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  await SessionService.init();

  // Hanya tutup sesi saat startup jika pengguna menonaktifkan "Simpan Sesi Login"
  if (!SessionService.isSaveSessionEnabled) {
    try {
      await AuthService.instance.signOut();
    } catch (_) {}
  }

  await LanguageService.init();

  if (!kIsWeb) {
    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
      );
    } catch (_) {}
  }

  // Bersihkan akun dokter lama / duplikat secara otomatis
  DoctorService.instance.cleanupDummyDoctors();

  // Inisialisasi service percakapan dan notifikasi chat
  await ChatNotificationService.instance.init();

  // Aktifkan listener notifikasi chat real-time multi-port & multi-device
  ChatService.instance.initGlobalChatNotificationListener();

  // Aktifkan listener panggilan video masuk hanya jika UI video call diaktifkan
  if (CallService.videoCallUiEnabled) {
    CallService.instance.initGlobalCallListener();
  }

  // Minta izin notifikasi sistem pada Android (Android 13/14+)
  if (!kIsWeb) {
    try {
      await Permission.notification.request();
    } catch (_) {}
  }

  // Muat & sinkronkan booking sebelum mesin pengingat dimulai
  await BookingService.instance.init();

  // Inisialisasi service pengingat notifikasi ala Gojek (di semua halaman & status bar)
  await ReminderNotificationService.instance.init();

  // Inisialisasi & aktifkan otomatis jadwal reminder lokal Android (air putih, olahraga, kiat jantung)
  await HealthReminderSchedulerService.instance.init();

  runApp(const HeartCareApp());
}

class HeartCareApp extends StatefulWidget {
  const HeartCareApp({super.key});

  @override
  State<HeartCareApp> createState() => _HeartCareAppState();
}

class _HeartCareAppState extends State<HeartCareApp> {
  StreamSubscription<ChatNotificationItem>? _notifSub;
  StreamSubscription<HeartCareReminder>? _reminderSub;

  @override
  void initState() {
    super.initState();
    // Dengarkan event notifikasi chat baru secara global untuk menampilkan banner in-app
    _notifSub = ChatNotificationService.instance.onNewNotification.listen((
      notif,
    ) {
      if (!mounted) return;
      if (!ChatNotificationService.instance.isNotificationForCurrentAccount(
        notif,
      )) {
        return;
      }
      ChatNotificationBannerManager.showWithNavigatorKey(
        navigatorKey: rootNavigatorKey,
        notification: notif,
      );
    });

    // Dengarkan event pengingat notifikasi ala Gojek di seluruh halaman aplikasi
    _reminderSub = ReminderNotificationService.instance.onReminder.listen((reminder) {
      if (!mounted) return;
      final targetRole = reminder.targetRole?.trim().toLowerCase();
      if (targetRole != null &&
          targetRole.isNotEmpty &&
          targetRole != ChatService.instance.activeRole.trim().toLowerCase()) {
        return;
      }
      GojekReminderBannerManager.showWithNavigatorKey(
        navigatorKey: rootNavigatorKey,
        reminder: reminder,
      );
    });
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    _reminderSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, themeMode, _) {
        return ValueListenableBuilder<String>(
          valueListenable: LanguageService.languageNotifier,
          builder: (context, lang, _) {
            return MaterialApp(
              navigatorKey: rootNavigatorKey,
              builder: (context, child) {
                NotificationService.setContext(context);
                return child ?? const SizedBox();
              },
              debugShowCheckedModeBanner: false,
              title: 'HeartCare',
              locale: LanguageService.isEnglish
                  ? const Locale('en', 'US')
                  : const Locale('id', 'ID'),
              themeMode: themeMode,
              theme: ThemeData(
                brightness: Brightness.light,
                scaffoldBackgroundColor: const Color(0xFFF8FAFC),
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF0284C7),
                  brightness: Brightness.light,
                ),
                useMaterial3: true,
              ),
              darkTheme: ThemeData(
                brightness: Brightness.dark,
                scaffoldBackgroundColor: const Color(0xFF0F172A),
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF0284C7),
                  brightness: Brightness.dark,
                ),
                useMaterial3: true,
              ),
              home: const AuthGate(),
            );
          },
        );
      },
    );
  }
}
