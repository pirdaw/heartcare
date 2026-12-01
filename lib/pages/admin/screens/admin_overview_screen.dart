import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../services/article_service.dart';
import '../../../services/auth_service.dart';
import '../../../services/doctor_service.dart';
import '../models/admin_models.dart';
import '../widgets/metric_summary_card.dart';
import '../widgets/status_badge_chip.dart';
import 'add_doctor_page.dart';
import 'create_article_page.dart';
import 'doctor_detail_page.dart';
import 'article_preview_page.dart';

/// Layar 1: Admin Dashboard / Overview (`AdminOverviewScreen`)
/// Menampilkan metrik utama operasional, kartu identitas sesi admin,
/// dan aksi cepat untuk tata kelola dokter dan artikel kesehatan.
/// Data dokter dan artikel tersinkronisasi secara real-time dengan Firestore.
class AdminOverviewScreen extends StatefulWidget {
  final VoidCallback onNavigateToDoctors;
  final VoidCallback onNavigateToArticles;
  final FirebaseFirestore? firestore;

  const AdminOverviewScreen({
    super.key,
    required this.onNavigateToDoctors,
    required this.onNavigateToArticles,
    this.firestore,
  });

  @override
  State<AdminOverviewScreen> createState() => _AdminOverviewScreenState();
}

class _AdminOverviewScreenState extends State<AdminOverviewScreen> {
  List<AdminArticleModel> _articles = [];
  bool _isLoadingArticles = true;
  String? _articlesErrorMessage;
  late final Stream<List<AdminDoctorModel>> _doctorsStream;

  @override
  void initState() {
    super.initState();
    _doctorsStream = DoctorService.instance.watchAllDoctorsForAdmin(
      firestore: widget.firestore,
    );
    _loadArticles();
  }

  Future<void> _loadArticles() async {
    if (mounted) {
      setState(() {
        _isLoadingArticles = true;
        _articlesErrorMessage = null;
      });
    }

    try {
      final arts = await ArticleService.instance.getAllArticlesForAdmin();
      if (!mounted) return;
      setState(() {
        _articles = arts;
        _isLoadingArticles = false;
        _articlesErrorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _articles = [];
        _isLoadingArticles = false;
        _articlesErrorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final email = user?.email ?? 'admin@heartcare.id';
    final uid = user?.uid ?? 'admin_uid';

    return StreamBuilder<List<AdminDoctorModel>>(
      stream: _doctorsStream,
      builder: (context, snapshot) {
        final doctors = snapshot.data ?? const <AdminDoctorModel>[];
        final articles = _articles;
        final totalDoctors = doctors.length;
        final readyDoctors = doctors
            .where((d) => d.isActive && d.verifiedByAdmin)
            .length;
        final pendingReviewDoctors = doctors
            .where((d) => !d.verifiedByAdmin || !d.isActive)
            .toList();
            final publishedArticles = articles
                .where((a) => a.status == 'published')
                .length;

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 20.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Sesi Admin & Custom Claims Badge
                  _buildSessionCard(email: email, uid: uid),

                  const SizedBox(height: 20),

                  // 2. Metrik Utama Operasional (4 Kartu) - Responsive mainAxisExtent
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 720;
                      return GridView.count(
                        crossAxisCount: isWide ? 4 : 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                        mainAxisExtent: 132,
                        children: [
                          MetricSummaryCard(
                            title: 'Total Dokter',
                            value: '$totalDoctors',
                            subtitle: 'Terdaftar di Sistem',
                            icon: Icons.people_alt_rounded,
                            accentColor: const Color(0xFF0284C7),
                            onTap: widget.onNavigateToDoctors,
                          ),
                          MetricSummaryCard(
                            title: 'Dokter Siap Praktik',
                            value: '$readyDoctors',
                            subtitle: 'Aktif & SIP Valid',
                            icon: Icons.verified_user_rounded,
                            accentColor: const Color(0xFF10B981),
                            onTap: widget.onNavigateToDoctors,
                          ),
                          MetricSummaryCard(
                            title: 'Butuh Review SIP',
                            value: '${pendingReviewDoctors.length}',
                            subtitle: 'Perlu Verifikasi',
                            icon: Icons.pending_actions_rounded,
                            accentColor: const Color(0xFFF59E0B),
                            onTap: widget.onNavigateToDoctors,
                          ),
                          MetricSummaryCard(
                            title: 'Artikel Edukasi',
                            value: _isLoadingArticles
                                ? '...'
                                : (_articlesErrorMessage != null
                                      ? '!'
                                      : '$publishedArticles'),
                            subtitle: _isLoadingArticles
                                ? 'Memuat data...'
                                : (_articlesErrorMessage != null
                                      ? 'Gagal memuat data'
                                      : 'Dari ${articles.length} Konten'),
                            icon: Icons.article_rounded,
                            accentColor: _articlesErrorMessage != null
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF0284C7),
                            onTap: widget.onNavigateToArticles,
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 24),

                  // 3. Quick Actions Bar
                  const Text(
                    'Aksi Cepat Administratif',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF0EA5E9),
                                Color(0xFF0284C7),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0284C7)
                                    .withValues(alpha: 0.25),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => AddDoctorPage(
                                    firestore: widget.firestore,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.person_add_alt_1_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Tambah Dokter',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const CreateArticlePage(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.post_add_rounded, size: 18),
                          label: const Text(
                            'Tulis Artikel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0284C7),
                            elevation: 0,
                            side: const BorderSide(
                              color: Color(0xFFBAE6FD),
                              width: 1.2,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 14,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 28),

                  // 4. Seksi Perhatian Khusus: Dokter Butuh Verifikasi SIP / Review
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Perhatian Khusus Dokter',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onNavigateToDoctors,
                        child: const Text(
                          'Lihat Semua',
                          style: TextStyle(
                            color: Color(0xFF0284C7),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (pendingReviewDoctors.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            color: Color(0xFF10B981),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Seluruh dokter terdaftar telah aktif dan SIP terverifikasi.',
                              style: TextStyle(
                                color: Color(0xFF475569),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: pendingReviewDoctors.map((doc) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFFE0F2FE),
                                child: Icon(
                                  Icons.person_rounded,
                                  color: Color(0xFF0284C7),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      doc.nama,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0F172A),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'SIP: ${doc.sip}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              StatusBadgeChip(
                                type: !doc.verifiedByAdmin
                                    ? AdminStatusType.unverified
                                    : AdminStatusType.inactive,
                                fontSize: 10,
                              ),
                              const SizedBox(width: 2),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Color(0xFF64748B),
                                  size: 20,
                                ),
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => DoctorDetailPage(
                                        doctorId: doc.uid,
                                        firestore: widget.firestore,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),

                  const SizedBox(height: 24),

                  // 5. Seksi Artikel Edukasi Populer
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Artikel Edukasi Aktif',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onNavigateToArticles,
                        child: const Text(
                          'Kelola Artikel',
                          style: TextStyle(
                            color: Color(0xFF0284C7),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (_isLoadingArticles)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16.0),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Color(0xFF0284C7),
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (_articlesErrorMessage != null)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFEF4444),
                              ),
                              const SizedBox(width: 10),
                              const Expanded(
                                child: Text(
                                  'Gagal memuat daftar artikel',
                                  style: TextStyle(
                                    color: Color(0xFF0F172A),
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _articlesErrorMessage!,
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 12,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton.icon(
                            onPressed: _loadArticles,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Coba Lagi'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (articles.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            color: Color(0xFF64748B),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Belum ada artikel edukasi terdaftar di katalog.',
                              style: TextStyle(
                                color: Color(0xFF64748B),
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Column(
                      children: articles.take(3).map((art) {
                        return InkWell(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    ArticlePreviewPage(article: art),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border:
                                  Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE0F2FE),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.menu_book_rounded,
                                    color: Color(0xFF0284C7),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        art.title,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F172A),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '${art.category} • ${art.readDuration} mnt baca',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                StatusBadgeChip(
                                  type: art.status == 'published'
                                      ? AdminStatusType.published
                                      : (art.status == 'draft'
                                          ? AdminStatusType.draft
                                          : AdminStatusType.archived),
                                  fontSize: 10,
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            );
          },
        );
  }

  Widget _buildSessionCard({required String email, required String uid}) {
    return Container(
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
            color: const Color(0xFF0EA5E9).withValues(alpha: 0.25),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            Positioned(
              right: -25,
              top: -25,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
            ),
            Positioned(
              right: 40,
              bottom: -35,
              child: Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.45),
                        width: 1,
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_user_rounded,
                          color: Colors.white,
                          size: 14,
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Akses Administrator Terverifikasi (Custom Claims)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const CircleAvatar(
                        radius: 20,
                        backgroundColor: Colors.white,
                        child: Icon(
                          Icons.admin_panel_settings_rounded,
                          color: Color(0xFF0284C7),
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              email,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'UID: $uid',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: 0.90),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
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
}
