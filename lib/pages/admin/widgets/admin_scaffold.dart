import 'package:flutter/material.dart';

import '../../../services/auth_service.dart';
import '../../../widgets/auth_gate.dart';
import 'custom_confirmation_dialog.dart';

/// Scaffold adaptif utama untuk Admin Dashboard HeartCare.
/// Mendukung layout responsif:
/// - Mobile (< 600dp): BottomNavigationBar (3 Tab: Overview, Dokter, Artikel)
/// - Tablet (600..1024dp): NavigationRail di sisi kiri
/// - Desktop / Web (>= 1024dp): Sidebar permanen di sisi kiri
class AdminScaffold extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onNavigationChanged;
  final Widget body;
  final String? title;
  final List<Widget>? actions;
  final FloatingActionButton? floatingActionButton;

  const AdminScaffold({
    super.key,
    required this.currentIndex,
    required this.onNavigationChanged,
    required this.body,
    this.title,
    this.actions,
    this.floatingActionButton,
  });

  Future<void> _handleLogout(BuildContext context) async {
    final confirm = await CustomConfirmationDialog.show(
      context,
      title: 'Keluar dari Akun Admin',
      message: 'Anda akan keluar dari sesi administrator HeartCare. Pastikan semua perubahan lokal telah selesai.',
      confirmLabel: 'Ya, Keluar',
      cancelLabel: 'Batal',
      isDanger: true,
      icon: Icons.logout_rounded,
    );

    if (confirm == true) {
      await AuthService.instance.signOut();
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const AuthGate()),
          (route) => false,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final email = user?.email ?? 'admin@heartcare.id';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final isDesktop = constraints.maxWidth >= 1024;

        if (isMobile) {
          // Layout Mobile dengan AppBar dan BottomNavigationBar
          return Scaffold(
            backgroundColor: const Color(0xFF0F172A),
            appBar: AppBar(
              backgroundColor: const Color(0xFF1E293B),
              elevation: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Admin Dashboard HeartCare',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    email,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              actions: [
                ...?actions,
                IconButton(
                  tooltip: 'Keluar Akun Admin',
                  icon: const Icon(
                    Icons.logout_rounded,
                    color: Color(0xFFEF4444),
                  ),
                  onPressed: () => _handleLogout(context),
                ),
              ],
            ),
            body: SafeArea(child: body),
            floatingActionButton: floatingActionButton,
            bottomNavigationBar: NavigationBarTheme(
              data: NavigationBarThemeData(
                indicatorColor: const Color(0xFF0284C7).withValues(alpha: 0.25),
                labelTextStyle: WidgetStateProperty.resolveWith((states) {
                  final isSelected = states.contains(WidgetState.selected);
                  return TextStyle(
                    fontSize: 11.5,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF94A3B8),
                  );
                }),
                iconTheme: WidgetStateProperty.resolveWith((states) {
                  final isSelected = states.contains(WidgetState.selected);
                  return IconThemeData(
                    color: isSelected
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFF94A3B8),
                    size: 22,
                  );
                }),
              ),
              child: NavigationBar(
                backgroundColor: const Color(0xFF1E293B),
                selectedIndex: currentIndex,
                onDestinationSelected: onNavigationChanged,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.dashboard_outlined),
                    selectedIcon: Icon(Icons.dashboard_rounded),
                    label: 'Overview',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.people_outline_rounded),
                    selectedIcon: Icon(Icons.people_rounded),
                    label: 'Dokter',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.article_outlined),
                    selectedIcon: Icon(Icons.article_rounded),
                    label: 'Artikel',
                  ),
                ],
              ),
            ),
          );
        }

        // Layout Tablet / Desktop dengan NavigationRail / Sidebar
        return Scaffold(
          backgroundColor: const Color(0xFF0F172A),
          body: Row(
            children: [
              // Sidebar Navigation
              Container(
                width: isDesktop ? 250 : 76,
                decoration: const BoxDecoration(
                  color: Color(0xFF1E293B),
                  border: Border(right: BorderSide(color: Color(0xFF334155))),
                ),
                child: Column(
                  children: [
                    // Brand Header
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isDesktop ? 18 : 8,
                        vertical: 20,
                      ),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0284C7)
                                  .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.favorite_rounded,
                              color: Color(0xFF0284C7),
                              size: 22,
                            ),
                          ),
                          if (isDesktop) ...[
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'HeartCare Admin',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    'Control Center',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF94A3B8),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const Divider(color: Color(0xFF334155), height: 1),

                    // Navigation Items
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        children: [
                          _navItem(
                            index: 0,
                            icon: Icons.dashboard_rounded,
                            label: 'Overview',
                            isDesktop: isDesktop,
                          ),
                          _navItem(
                            index: 1,
                            icon: Icons.people_rounded,
                            label: 'Manajemen Dokter',
                            isDesktop: isDesktop,
                          ),
                          _navItem(
                            index: 2,
                            icon: Icons.article_rounded,
                            label: 'Manajemen Artikel',
                            isDesktop: isDesktop,
                          ),
                        ],
                      ),
                    ),

                    const Divider(color: Color(0xFF334155), height: 1),

                    // Footer Akun Admin & Logout
                    Padding(
                      padding: EdgeInsets.all(isDesktop ? 16 : 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isDesktop) ...[
                            Text(
                              email,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Custom Claims Verified',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF34D399),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => _handleLogout(context),
                              icon: const Icon(Icons.logout_rounded, size: 16),
                              label: isDesktop
                                  ? const Text('Keluar')
                                  : const SizedBox.shrink(),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFEF4444),
                                side: const BorderSide(
                                  color: Color(0xFFEF4444),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: isDesktop ? 12 : 8,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Main Content Area
              Expanded(
                child: Column(
                  children: [
                    // Top Bar Header
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 14,
                      ),
                      decoration: const BoxDecoration(
                        color: Color(0xFF1E293B),
                        border: Border(
                          bottom: BorderSide(color: Color(0xFF334155)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              title ?? 'Admin Dashboard HeartCare',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          ...?actions,
                        ],
                      ),
                    ),
                    Expanded(child: body),
                  ],
                ),
              ),
            ],
          ),
          floatingActionButton: floatingActionButton,
        );
      },
    );
  }

  Widget _navItem({
    required int index,
    required IconData icon,
    required String label,
    required bool isDesktop,
  }) {
    final isSelected = currentIndex == index;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 12 : 6,
        vertical: 4,
      ),
      child: InkWell(
        onTap: () => onNavigationChanged(index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isDesktop ? 14 : 10,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? const Color(0xFF0284C7).withValues(alpha: 0.18)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: isSelected
                ? Border.all(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.5),
                  )
                : null,
          ),
          child: Row(
            mainAxisAlignment: isDesktop
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 20,
                color: isSelected
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFF94A3B8),
              ),
              if (isDesktop) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? Colors.white
                          : const Color(0xFF94A3B8),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
