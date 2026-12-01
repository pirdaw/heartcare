import 'package:flutter/material.dart';

import '../models/admin_models.dart';
import 'status_badge_chip.dart';

/// Kartu baris artikel kesehatan kardiovaskular untuk Article Management.
class ArticleCardItem extends StatelessWidget {
  final AdminArticleModel article;
  final VoidCallback onPreview;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback? onPublish;
  final VoidCallback? onDelete;
  final ValueChanged<String>? onStatusChange;

  const ArticleCardItem({
    super.key,
    required this.article,
    required this.onPreview,
    required this.onEdit,
    required this.onArchive,
    this.onPublish,
    this.onDelete,
    this.onStatusChange,
  });

  AdminStatusType _resolveStatusType(String status) {
    switch (status) {
      case 'published':
        return AdminStatusType.published;
      case 'draft':
        return AdminStatusType.draft;
      case 'archived':
      default:
        return AdminStatusType.archived;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7).withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPreview,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Thumbnail Gambar Cover
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: article.imageUrl.startsWith('http')
                        ? Image.network(
                            article.imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                _imageFallback(),
                          )
                        : Image.asset(
                            article.imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                _imageFallback(),
                          ),
                  ),
                ),

                const SizedBox(width: 14),

                // Deskripsi & Info Artikel
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Kategori + Durasi + Status Badge
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F2FE),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              article.category,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0284C7),
                              ),
                            ),
                          ),
                          Text(
                            '${article.readDuration} mnt',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          StatusBadgeChip(
                            type: _resolveStatusType(article.status),
                            fontSize: 10,
                          ),
                        ],
                      ),

                      const SizedBox(height: 6),

                      // Judul Artikel
                      Text(
                        article.title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                          height: 1.3,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),

                      const SizedBox(height: 4),

                      // Excerpt Ringkasan
                      Text(
                        article.summary,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          height: 1.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),

                      const SizedBox(height: 10),

                      // Footer: Tanggal + Tombol Aksi
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Text(
                            article.dateFormatted,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              TextButton(
                                onPressed: onPreview,
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF0284C7),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Pratinjau',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: onEdit,
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFF334155),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Edit',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                              if (article.status == 'draft' && onPublish != null)
                                TextButton(
                                  onPressed: onPublish,
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF10B981),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Terbitkan',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              if (article.status == 'published')
                                TextButton(
                                  onPressed: onArchive,
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFF59E0B),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Arsipkan',
                                    style: TextStyle(fontSize: 11.5),
                                  ),
                                ),
                              if (article.status == 'archived' &&
                                  onDelete != null)
                                TextButton(
                                  onPressed: onDelete,
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFEF4444),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: const Text(
                                    'Hapus',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _imageFallback() {
    return Container(
      color: const Color(0xFFE0F2FE),
      child: const Center(
        child: Icon(Icons.article_rounded, color: Color(0xFF0284C7), size: 32),
      ),
    );
  }
}
