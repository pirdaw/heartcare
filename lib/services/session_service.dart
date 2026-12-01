import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mengelola preferensi penyimpanan sesi login ("Save Session").
/// Default bernilai `true` agar akun terakhir tetap login meski aplikasi
/// ditutup, di-Force Close, atau di-Swipe Away.
class SessionService {
  SessionService._();

  static const String _prefKeySaveSession = 'heartcare_save_session';

  static final ValueNotifier<bool> saveSessionNotifier = ValueNotifier<bool>(
    true,
  );

  static bool get isSaveSessionEnabled => saveSessionNotifier.value;

  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      saveSessionNotifier.value = prefs.getBool(_prefKeySaveSession) ?? true;
    } catch (_) {
      saveSessionNotifier.value = true;
    }
  }

  static Future<void> setSaveSession(bool enabled) async {
    saveSessionNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKeySaveSession, enabled);
    } catch (_) {}
  }
}

