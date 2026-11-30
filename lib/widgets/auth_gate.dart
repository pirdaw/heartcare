import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../services/auth_service.dart';
import '../services/chat_service.dart';
import '../services/call_service.dart';
import '../services/chat_notification_service.dart';
import '../pages/welcome_page.dart';
import '../pages/home_page.dart';
import '../pages/doctor_dashboard_page.dart';
import '../pages/admin/admin_dashboard_page.dart';
import '../pages/admin/screens/admin_email_verification_page.dart';

/// Gerbang autentikasi terpadu (Single Source of Truth) yang mengarahkan pengguna
/// ke dashboard yang sesuai (Admin, Doctor, atau Pasien) berdasarkan Firebase Custom Claims
/// dan kredensial Firestore terverifikasi.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      initialData: AuthService.instance.currentUser,
      stream: AuthService.instance.authStateChanges,
      builder: (context, snapshot) {
        // Jika masih menunggu koneksi stream dan belum ada data user sama sekali
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData &&
            AuthService.instance.currentUser == null) {
          return const _AuthLoadingView();
        }

        final user = snapshot.data ?? AuthService.instance.currentUser;
        if (user == null) {
          return const WelcomePage();
        }

        // ValueKey(user.uid) menjamin state resolver langsung dibuang dan di-reset
        // secara bersih jika akun berganti atau sesi diperbarui.
        return _RoleDashboardResolver(key: ValueKey(user.uid), user: user);
      },
    );
  }
}

class _RoleDashboardResolver extends StatefulWidget {
  final User user;

  const _RoleDashboardResolver({super.key, required this.user});

  @override
  State<_RoleDashboardResolver> createState() => _RoleDashboardResolverState();
}

class _RoleDashboardResolverState extends State<_RoleDashboardResolver> {
  late Future<UserRole> _roleFuture;

  @override
  void initState() {
    super.initState();
    _roleFuture = _fetchRole(forceRefresh: false);
  }

  @override
  void didUpdateWidget(covariant _RoleDashboardResolver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      _roleFuture = _fetchRole(forceRefresh: false);
    }
  }

  Future<UserRole> _fetchRole({required bool forceRefresh}) {
    return AuthService.instance.getUserRoleType(forceRefresh: forceRefresh);
  }

  void _retry() {
    setState(() {
      _roleFuture = _fetchRole(forceRefresh: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserRole>(
      future: _roleFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _AuthLoadingView();
        }

        // Jika terjadi error pada Future atau hasilnya UserRole.error
        if (snapshot.hasError || snapshot.data == UserRole.error) {
          return _AuthErrorView(
            errorMessage: snapshot.error?.toString(),
            onRetry: _retry,
          );
        }

        final role = snapshot.data ?? UserRole.patient;

        switch (role) {
          case UserRole.admin:
            // Admin TIDAK diberi peran chat/call demi keamanan privasi pasien-dokter.
            // Pastikan listener chat/call sebelumnya dibersihkan secara eksplisit.
            ChatService.instance.setActiveRole('');
            CallService.instance.setActiveRole('');
            ChatNotificationService.instance.currentAppRole = null;

            final currentUser = AuthService.instance.currentUser ?? widget.user;
            if (!currentUser.emailVerified) {
              return AdminEmailVerificationPage(
                user: currentUser,
                onVerified: _retry,
              );
            }
            return const AdminDashboardPage();

          case UserRole.doctor:
            ChatService.instance.setActiveRole('doctor');
            CallService.instance.setActiveRole('doctor');
            return const DoctorDashboardPage();

          case UserRole.patient:
            ChatService.instance.setActiveRole('patient');
            CallService.instance.setActiveRole('patient');
            return const HomePage();

          case UserRole.disabled:
            ChatService.instance.setActiveRole('');
            CallService.instance.setActiveRole('');
            ChatNotificationService.instance.currentAppRole = null;
            return const AccountDisabledPage();

          case UserRole.unauthenticated:
            ChatService.instance.setActiveRole('');
            CallService.instance.setActiveRole('');
            ChatNotificationService.instance.currentAppRole = null;
            return const WelcomePage();

          case UserRole.error:
            ChatService.instance.setActiveRole('');
            CallService.instance.setActiveRole('');
            ChatNotificationService.instance.currentAppRole = null;
            return _AuthErrorView(onRetry: _retry);
        }
      },
    );
  }
}

class _AuthLoadingView extends StatelessWidget {
  const _AuthLoadingView();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFF0F172A),
      body: Center(child: CircularProgressIndicator(color: Color(0xFF0284C7))),
    );
  }
}

class _AuthErrorView extends StatelessWidget {
  final String? errorMessage;
  final VoidCallback onRetry;

  const _AuthErrorView({this.errorMessage, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.cloud_off_rounded,
                      size: 36,
                      color: Color(0xFFEF4444),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Gagal Memverifikasi Akses Akun',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  errorMessage ?? 'Terjadi kendala saat memeriksa hak akses akun Anda. Mohon pastikan perangkat terhubung ke internet.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 26),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    label: const Text(
                      'Coba Lagi',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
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
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: TextButton.icon(
                    onPressed: () async {
                      await AuthService.instance.signOut();
                    },
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text(
                      'Keluar / Ganti Akun',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Halaman pemberitahuan bahwa akses akun dokter telah dinonaktifkan oleh administrator.
class AccountDisabledPage extends StatelessWidget {
  const AccountDisabledPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.person_off_rounded,
                      size: 38,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Akses Akun Dinonaktifkan',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Akun dokter Anda saat ini dinonaktifkan oleh administrator HeartCare. Anda tidak dapat mengakses dashboard dokter saat ini.\n\nSilakan hubungi pihak manajemen atau administrator sistem untuk informasi aktivasi kembali.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      await AuthService.instance.signOut();
                    },
                    icon: const Icon(Icons.logout_rounded, size: 20),
                    label: const Text(
                      'Keluar dari Akun',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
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
        ),
      ),
    );
  }
}
