import 'package:flutter/material.dart';
import '../pages/home_page.dart';
import '../pages/screening_intro_page.dart';
import '../pages/dokter_page.dart';
import '../pages/riwayat_page.dart';
import '../pages/profil_page.dart';
import '../services/theme_service.dart';
import '../services/language_service.dart';

/// Bottom Navigation Bar terpusat untuk seluruh halaman utama dan subhalaman HeartCare.
/// Menjamin warna, ikon, ukuran, dan perilaku navigasi yang konsisten di semua menu.
class HeartCareBottomNavBar extends StatelessWidget {
  final int currentIndex;
  final bool isSubpage;
  final ValueChanged<int>? onTap;
  final Color? activeColor;

  const HeartCareBottomNavBar({
    super.key,
    this.currentIndex = 0,
    this.isSubpage = false,
    this.onTap,
    this.activeColor,
  });

  static const Color primaryActiveBlue = Color(0xFF1479F5);
  static const Color darkActiveCyan = Color(0xFF38BDF8);
  static const Color inactiveColorLight = Color(0xFF64748B);
  static const Color inactiveColorDark = Color(0xFF94A3B8);

  void _onItemTapped(BuildContext context, int index) {
    if (onTap != null) {
      onTap!(index);
      return;
    }

    if (index == currentIndex && !isSubpage) {
      return;
    }

    if (index == 0) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const HomePage()),
        (route) => false,
      );
      return;
    }

    late final Widget targetPage;
    switch (index) {
      case 1:
        targetPage = const ScreeningIntroPage();
        break;
      case 2:
        targetPage = const PilihDokterPage();
        break;
      case 3:
        targetPage = const RiwayatPage();
        break;
      case 4:
        targetPage = const ProfilPage();
        break;
      default:
        return;
    }

    if (currentIndex == 0 && !isSubpage) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => targetPage),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => targetPage),
      );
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
            final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;
            final borderColor =
                isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

            return Container(
              decoration: BoxDecoration(
                color: bgColor,
                border: Border(
                  top: BorderSide(color: borderColor, width: 0.8),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.04),
                    blurRadius: 8,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 62,
                  child: Row(
                    children: [
                      _buildNavItem(
                        context,
                        index: 0,
                        activeIcon: Icons.home,
                        inactiveIcon: Icons.home_outlined,
                        label: tr('Home', 'Home'),
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        context,
                        index: 1,
                        activeIcon: Icons.favorite,
                        inactiveIcon: Icons.favorite_border,
                        label: tr('Skrining', 'Screening'),
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        context,
                        index: 2,
                        activeIcon: Icons.medical_services,
                        inactiveIcon: Icons.medical_services_outlined,
                        label: tr('Dokter', 'Doctors'),
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        context,
                        index: 3,
                        activeIcon: Icons.description_rounded,
                        inactiveIcon: Icons.description_outlined,
                        label: tr('Riwayat', 'History'),
                        isDark: isDark,
                      ),
                      _buildNavItem(
                        context,
                        index: 4,
                        activeIcon: Icons.person_rounded,
                        inactiveIcon: Icons.person_outline,
                        label: tr('Profil', 'Profile'),
                        isDark: isDark,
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

  Widget _buildNavItem(
    BuildContext context, {
    required int index,
    required IconData activeIcon,
    required IconData inactiveIcon,
    required String label,
    required bool isDark,
  }) {
    final bool isSelected = currentIndex == index;
    final Color selectedColor = isDark ? darkActiveCyan : primaryActiveBlue;
    final Color unselectedColor =
        isDark ? inactiveColorDark : inactiveColorLight;
    final Color itemColor = isSelected ? selectedColor : unselectedColor;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _onItemTapped(context, index),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isSelected ? activeIcon : inactiveIcon,
                size: 23,
                color: itemColor,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: itemColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

