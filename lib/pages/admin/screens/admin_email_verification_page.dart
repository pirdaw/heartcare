import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../services/auth_service.dart';
import '../../../widgets/auth_gate.dart';

/// Halaman Verifikasi Email Administrator (`AdminEmailVerificationPage`).
///
/// Ditampilkan oleh `AuthGate` ketika akun memiliki Custom Claim `{ admin: true }`
/// tetapi properti `emailVerified` pada Firebase Authentication masih bernilai `false`.
///
/// Menyediakan mekanisme:
/// - Informasi alamat email akun admin yang sedang login.
/// - Pengiriman ulang email verifikasi dengan cooldown timer anti-spam.
/// - Pemeriksaan ulang status verifikasi via `user.reload()`.
/// - Logout aman untuk keluar dari sesi.
class AdminEmailVerificationPage extends StatefulWidget {
  final User? user;
  final VoidCallback? onVerified;
  final int cooldownDurationSeconds;

  const AdminEmailVerificationPage({
    super.key,
    this.user,
    this.onVerified,
    this.cooldownDurationSeconds = 60,
  });

  @override
  State<AdminEmailVerificationPage> createState() =>
      _AdminEmailVerificationPageState();
}

class _AdminEmailVerificationPageState
    extends State<AdminEmailVerificationPage> {
  bool _isSending = false;
  bool _isChecking = false;
  int _cooldownSeconds = 0;
  Timer? _cooldownTimer;

  String? _successMessage;
  String? _errorMessage;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown() {
    setState(() {
      _cooldownSeconds = widget.cooldownDurationSeconds;
    });
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() {
          _cooldownSeconds = 0;
        });
      } else {
        setState(() {
          _cooldownSeconds--;
        });
      }
    });
  }

  Future<void> _sendVerificationEmail() async {
    if (_isSending || _cooldownSeconds > 0) return;

    setState(() {
      _isSending = true;
      _errorMessage = null;
      _successMessage = null;
    });

    final error = await AuthService.instance.sendEmailVerification();

    if (!mounted) return;

    setState(() {
      _isSending = false;
    });

    if (error != null) {
      setState(() {
        _errorMessage = error;
      });
    } else {
      final email =
          widget.user?.email ??
          AuthService.instance.currentUser?.email ??
          'email Anda';
      setState(() {
        _successMessage =
            'Tautan verifikasi berhasil dikirim ke $email. Silakan periksa kotak masuk atau folder spam Anda.';
      });
      _startCooldown();
    }
  }

  Future<void> _checkVerificationStatus() async {
    if (_isChecking) return;

    setState(() {
      _isChecking = true;
      _errorMessage = null;
      _successMessage = null;
    });

    // Muat ulang data user dari server Firebase Auth
    final isVerified = await AuthService.instance.reloadCurrentUser();

    if (!mounted) return;

    setState(() {
      _isChecking = false;
    });

    if (isVerified) {
      setState(() {
        _successMessage =
            'Email berhasil diverifikasi! Mengalihkan ke Admin Dashboard...';
      });
      // Panggil callback agar AuthGate merender AdminDashboardPage
      widget.onVerified?.call();
    } else {
      setState(() {
        _errorMessage = 'Email Anda belum terverifikasi di server. Silakan buka tautan verifikasi yang telah dikirimkan ke email Anda terlebih dahulu, lalu tekan tombol ini kembali.';
      });
    }
  }

  Future<void> _handleSignOut() async {
    _cooldownTimer?.cancel();
    await AuthService.instance.signOut();
    if (mounted) {
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthGate()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user ?? AuthService.instance.currentUser;
    final email = user?.email ?? '(Email tidak terdaftar)';

    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Icon Header Shield / Lock
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        width: 2,
                      ),
                    ),
                    child: const Center(
                      child: Icon(
                        Icons.mark_email_unread_rounded,
                        size: 40,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  const Text(
                    'Verifikasi Email Administrator',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),

                  const SizedBox(height: 10),

                  const Text(
                    'Untuk alasan keamanan klinis dan integritas sistem HeartCare, akun dengan hak Administrator wajib memverifikasi alamat email resmi sebelum dapat mengakses Admin Dashboard.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: Color(0xFF94A3B8),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Kartu Informasi Email Target
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF334155)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.email_outlined,
                              size: 16,
                              color: Color(0xFF38BDF8),
                            ),
                            SizedBox(width: 8),
                            Text(
                              'Alamat Email Akun:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                email,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B),
                                  width: 1,
                                ),
                              ),
                              child: const Text(
                                'Belum Terverifikasi',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Banner Pesan Sukses
                  if (_successMessage != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF10B981)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF10B981),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _successMessage!,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: Color(0xFFD1FAE5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Banner Pesan Error
                  if (_errorMessage != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEF4444)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            color: Color(0xFFEF4444),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.4,
                                color: Color(0xFFFEE2E2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // Tombol Utama: Saya Sudah Verifikasi
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _isChecking ? null : _checkVerificationStatus,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFF0284C7)
                            .withValues(alpha: 0.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: _isChecking
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.verified_user_rounded, size: 20),
                                SizedBox(width: 10),
                                Text(
                                  'Saya Sudah Verifikasi',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Tombol Sekunder: Kirim Email Verifikasi / Cooldown
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: (_isSending || _cooldownSeconds > 0)
                          ? null
                          : _sendVerificationEmail,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                        side: BorderSide(
                          color: _cooldownSeconds > 0
                              ? const Color(0xFF334155)
                              : const Color(0xFF0284C7),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: _isSending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Color(0xFF38BDF8),
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  _cooldownSeconds > 0
                                      ? Icons.timer_outlined
                                      : Icons.send_rounded,
                                  size: 18,
                                  color: _cooldownSeconds > 0
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF38BDF8),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _cooldownSeconds > 0
                                      ? 'Kirim Ulang ($_cooldownSeconds detik)'
                                      : 'Kirim Email Verifikasi',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _cooldownSeconds > 0
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF38BDF8),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Tombol Logout / Keluar
                  TextButton.icon(
                    onPressed: _handleSignOut,
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 18,
                      color: Color(0xFFEF4444),
                    ),
                    label: const Text(
                      'Keluar dari Akun',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFEF4444),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
