import 'package:flutter/material.dart';

import '../models/admin_models.dart';
import '../widgets/status_badge_chip.dart';

/// Layar 9: Article Preview (`ArticlePreviewPage`)
/// Pratinjau WYSIWYG yang menjamin tampilan artikel identik 100%
/// dengan apa yang dilihat pasien di `ArticleDetailPage`.
class ArticlePreviewPage extends StatelessWidget {
  final AdminArticleModel article;
  final bool isDraftPreview;
  final VoidCallback? onPublishFromPreview;

  const ArticlePreviewPage({
    super.key,
    required this.article,
    this.isDraftPreview = false,
    this.onPublishFromPreview,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      body: SafeArea(
        child: Column(
          children: [
            // Floating Top Banner Mode Pratinjau Admin
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                color: Color(0xFF1E293B),
                border: Border(bottom: BorderSide(color: Color(0xFF334155))),
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mode Pratinjau Administrator',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Tampilan WYSIWYG pasien (ArticleDetailPage)',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF38BDF8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isDraftPreview &&
                      article.status == 'draft' &&
                      onPublishFromPreview != null)
                    ElevatedButton(
                      onPressed: onPublishFromPreview,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Terbitkan',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Content WYSIWYG Pasien
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Gambar Sampul Utama (Mengikuti logika ArticleDetailPage)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: article.imageUrl.trim().isEmpty
                          ? _imageErrorPlaceholder()
                          : (article.imageUrl.trim().startsWith('http')
                                ? Image.network(
                                    article.imageUrl.trim(),
                                    width: double.infinity,
                                    height: 200,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) =>
                                        _imageErrorPlaceholder(),
                                  )
                                : Image.asset(
                                    article.imageUrl.trim(),
                                    width: double.infinity,
                                    height: 200,
                                    fit: BoxFit.cover,
                                    errorBuilder: (context, error, stackTrace) =>
                                        _imageErrorPlaceholder(),
                                  )),
                    ),

                    const SizedBox(height: 16),

                    // 2. Badges Kategori, Durasi, dan Status Admin
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0284C7)
                                .withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            article.category,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF38BDF8),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF334155)
                                .withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${article.readDuration} menit baca',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                        StatusBadgeChip(
                          type: article.status == 'published'
                              ? AdminStatusType.published
                              : (article.status == 'draft'
                                    ? AdminStatusType.draft
                                    : AdminStatusType.archived),
                          fontSize: 10.5,
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // 3. Judul Artikel
                    Text(
                      article.title,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.3,
                      ),
                    ),

                    const SizedBox(height: 8),

                    // 4. Tanggal Terbit & Penulis
                    Row(
                      children: [
                        const Icon(
                          Icons.calendar_today_outlined,
                          size: 14,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          article.dateFormatted,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: Color(0xFF10B981),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            article.authorName,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF10B981),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),
                    const Divider(color: Color(0xFF334155), height: 1),
                    const SizedBox(height: 16),

                    // 5. Excerpt Ringkasan
                    if (article.summary.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Text(
                          article.summary,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontStyle: FontStyle.italic,
                            height: 1.5,
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                    ],

                    // 6. Konten Lengkap
                    Text(
                      article.content,
                      style: const TextStyle(
                        fontSize: 14.5,
                        height: 1.65,
                        color: Color(0xFFCBD5E1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _imageErrorPlaceholder() {
    return Container(
      width: double.infinity,
      height: 200,
      color: const Color(0xFF1E293B),
      child: const Center(
        child: Icon(Icons.favorite_rounded, color: Color(0xFF0284C7), size: 64),
      ),
    );
  }
}
