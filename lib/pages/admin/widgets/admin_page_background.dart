import 'package:flutter/material.dart';

/// Latar belakang gradien biru langit + ornamen glow lembut ala menu Home HeartCare.
/// Digunakan di seluruh halaman Admin agar palet warna konsisten dengan tema utama aplikasi.
class AdminPageBackground extends StatelessWidget {
  final Widget child;
  final bool useSafeArea;

  const AdminPageBackground({
    super.key,
    required this.child,
    this.useSafeArea = false,
  });

  /// Hiasan AppBar agar menyatu mulus dengan puncak gradien `#E0F2FE`.
  static const Color topBarBackgroundColor = Color(0xFFE0F2FE);

  @override
  Widget build(BuildContext context) {
    final content = Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: -40,
          right: -30,
          child: Container(
            width: 220,
            height: 220,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF38BDF8).withValues(alpha: 0.16),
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
              color: const Color(0xFF0EA5E9).withValues(alpha: 0.08),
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
              color: const Color(0xFF0284C7).withValues(alpha: 0.06),
            ),
          ),
        ),
        child,
      ],
    );

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0.0, 0.28, 0.65, 1.0],
          colors: [
            Color(0xFFE0F2FE),
            Color(0xFFEDF6FD),
            Color(0xFFF3F8FD),
            Color(0xFFF8FAFC),
          ],
        ),
      ),
      child: ClipRect(
        child: useSafeArea ? SafeArea(child: content) : content,
      ),
    );
  }
}

