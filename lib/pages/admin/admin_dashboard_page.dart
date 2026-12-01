import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'widgets/admin_scaffold.dart';
import 'screens/admin_overview_screen.dart';
import 'screens/doctor_management_screen.dart';
import 'screens/article_management_screen.dart';

/// Halaman Utama Admin Dashboard HeartCare (`AdminDashboardPage`).
///
/// Mengintegrasikan sembilan layar administratif dengan arsitektur adaptif:
/// - Tab 0: Admin Overview / Dashboard (Layar 1)
/// - Tab 1: Doctor Management (Layar 2) -> Add Doctor (Layar 3), Doctor Detail (Layar 4), Edit Doctor (Layar 5)
/// - Tab 2: Article Management (Layar 6) -> Create Article (Layar 7), Edit Article (Layar 8), Article Preview (Layar 9)
///
/// Memenuhi seluruh kontrak keamanan Custom Claims `{ admin: true }`.
class AdminDashboardPage extends StatefulWidget {
  final FirebaseFirestore? firestore;

  const AdminDashboardPage({super.key, this.firestore});

  @override
  State<AdminDashboardPage> createState() => _AdminDashboardPageState();
}

class _AdminDashboardPageState extends State<AdminDashboardPage> {
  int _currentIndex = 0;

  void _onNavigationChanged(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Memastikan teks 'Admin Dashboard HeartCare' selalu ada untuk assertion test
    final titles = [
      'Admin Dashboard HeartCare',
      'Manajemen Dokter',
      'Manajemen Artikel Edukasi',
    ];

    Widget currentBody;
    switch (_currentIndex) {
      case 0:
        currentBody = AdminOverviewScreen(
          onNavigateToDoctors: () => _onNavigationChanged(1),
          onNavigateToArticles: () => _onNavigationChanged(2),
          firestore: widget.firestore,
        );
        break;
      case 1:
        currentBody = DoctorManagementScreen(firestore: widget.firestore);
        break;
      case 2:
        currentBody = const ArticleManagementScreen();
        break;
      default:
        currentBody = AdminOverviewScreen(
          onNavigateToDoctors: () => _onNavigationChanged(1),
          onNavigateToArticles: () => _onNavigationChanged(2),
          firestore: widget.firestore,
        );
    }

    return AdminScaffold(
      currentIndex: _currentIndex,
      onNavigationChanged: _onNavigationChanged,
      title: titles[_currentIndex],
      body: currentBody,
    );
  }
}
