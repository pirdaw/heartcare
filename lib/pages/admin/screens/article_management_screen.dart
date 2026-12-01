import 'package:flutter/material.dart';

import '../../../services/article_service.dart';
import '../models/admin_models.dart';
import '../widgets/article_card_item.dart';
import '../widgets/custom_confirmation_dialog.dart';
import '../widgets/search_and_filter_bar.dart';
import 'create_article_page.dart';
import 'edit_article_page.dart';
import 'article_preview_page.dart';

/// Layar 6: Article Management (`ArticleManagementScreen`)
/// Katalog dan tata kelola siklus hidup artikel edukasi kesehatan jantung.
/// Mengambil data terpusat melalui `ArticleService.instance.getAllArticlesForAdmin()`.
class ArticleManagementScreen extends StatefulWidget {
  const ArticleManagementScreen({super.key});

  @override
  State<ArticleManagementScreen> createState() =>
      _ArticleManagementScreenState();
}

class _ArticleManagementScreenState extends State<ArticleManagementScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'Semua';

  bool _isLoading = true;
  bool _isMutating = false;
  String? _errorMessage;
  List<AdminArticleModel> _allArticles = [];

  static const List<String> _filters = [
    'Semua',
    'Diterbitkan',
    'Draf',
    'Diarsipkan',
  ];

  @override
  void initState() {
    super.initState();
    _loadArticles();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadArticles() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final articles = await ArticleService.instance.getAllArticlesForAdmin();
      if (!mounted) return;
      setState(() {
        _allArticles = articles;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString();
      });
    }
  }

  List<AdminArticleModel> _applyFilters(List<AdminArticleModel> allArticles) {
    final query = _searchController.text.trim().toLowerCase();

    return allArticles.where((art) {
      // 1. Filter Kategori Tab
      bool matchesTab = true;
      if (_selectedFilter == 'Diterbitkan') {
        matchesTab = art.status == 'published';
      } else if (_selectedFilter == 'Draf') {
        matchesTab = art.status == 'draft';
      } else if (_selectedFilter == 'Diarsipkan') {
        matchesTab = art.status == 'archived';
      }

      // 2. Filter Search Query
      bool matchesQuery = true;
      if (query.isNotEmpty) {
        matchesQuery =
            art.title.toLowerCase().contains(query) ||
            art.category.toLowerCase().contains(query) ||
            art.summary.toLowerCase().contains(query);
      }

      return matchesTab && matchesQuery;
    }).toList();
  }

  Future<void> _handlePublish(AdminArticleModel article) async {
    if (_isMutating) return;

    if (article.status != 'draft') {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            article.status == 'published'
                ? 'Artikel "${article.title}" sudah berstatus diterbitkan.'
                : 'Hanya artikel berstatus draf yang dapat diterbitkan.',
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    _isMutating = true;
    try {
      await ArticleService.instance.publishArticle(article.id);
      if (!mounted) return;
      await _loadArticles();
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Artikel "${article.title}" berhasil diterbitkan.'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menerbitkan artikel: ${e.message}'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menerbitkan artikel: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      _isMutating = false;
    }
  }

  Future<void> _handleArchive(AdminArticleModel article) async {
    if (_isMutating) return;

    if (article.status != 'published') {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            article.status == 'archived'
                ? 'Artikel "${article.title}" sudah berstatus diarsipkan.'
                : 'Hanya artikel berstatus diterbitkan yang dapat diarsipkan.',
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    _isMutating = true;
    try {
      final confirm = await CustomConfirmationDialog.show(
        context,
        title: 'Arsipkan Artikel Edukasi',
        message:
            'Artikel "${article.title}" akan diarsipkan dan ditarik dari dashboard pasien. Artikel yang diarsipkan tidak dapat dikembalikan ke draf atau diterbitkan kembali, namun masih dapat disunting atau dihapus permanen.',
        confirmLabel: 'Ya, Arsipkan',
        cancelLabel: 'Batal',
        isDanger: false,
        icon: Icons.archive_rounded,
      );

      if (confirm != true || !mounted) {
        return;
      }

      await ArticleService.instance.archiveArticle(article.id);
      if (!mounted) return;
      await _loadArticles();
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Artikel "${article.title}" berhasil dipindahkan ke arsip.',
          ),
          backgroundColor: const Color(0xFFF59E0B),
        ),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengarsipkan artikel: ${e.message}'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengarsipkan artikel: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      _isMutating = false;
    }
  }

  Future<void> _handleDelete(AdminArticleModel article) async {
    if (_isMutating) return;

    if (article.status != 'archived') {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Artikel "${article.title}" berstatus "${article.status}". Hanya artikel berstatus diarsipkan yang dapat dihapus permanen.',
          ),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    _isMutating = true;
    try {
      final confirm = await CustomConfirmationDialog.show(
        context,
        title: 'Hapus Permanen Artikel',
        message:
            'Artikel "${article.title}" akan dihapus secara permanen. Tindakan ini tidak dapat dibatalkan.',
        confirmLabel: 'Ya, Hapus Permanen',
        cancelLabel: 'Batal',
        isDanger: true,
        barrierDismissible: false,
        icon: Icons.delete_forever_rounded,
      );

      if (confirm != true || !mounted) {
        return;
      }

      await ArticleService.instance.deleteArchivedArticle(article.id);
      if (!mounted) return;
      await _loadArticles();
      if (!mounted) return;

      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Artikel "${article.title}" telah dihapus permanen.'),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
    } on StateError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus artikel: ${e.message}'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus artikel: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      _isMutating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredArticles = _applyFilters(_allArticles);

    final filterCounts = {
      'Semua': _allArticles.length,
      'Diterbitkan': _allArticles.where((a) => a.status == 'published').length,
      'Draf': _allArticles.where((a) => a.status == 'draft').length,
      'Diarsipkan': _allArticles.where((a) => a.status == 'archived').length,
    };

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Bar & Tombol Tulis (Responsive)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Katalog Artikel Edukasi',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        _isLoading
                            ? 'Memuat data artikel...'
                            : '${filterCounts['Diterbitkan']} artikel aktif dibaca pasien',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CreateArticlePage(),
                      ),
                    );
                    _loadArticles();
                  },
                  icon: const Icon(Icons.post_add_rounded, size: 16),
                  label: const Text('Tulis Artikel'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Search & Filter Bar
            SearchAndFilterBar(
              searchController: _searchController,
              searchHint: 'Cari judul artikel, topik, kata kunci...',
              onSearchChanged: (_) => setState(() {}),
              onSearchClear: () => setState(() {}),
              filters: _filters,
              selectedFilter: _selectedFilter,
              onFilterSelected: (filter) =>
                  setState(() => _selectedFilter = filter),
              filterCounts: filterCounts,
            ),

            const SizedBox(height: 16),

            // Content Area: Loading / Error / Empty / Success List
            Expanded(child: _buildContent(filteredArticles)),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(List<AdminArticleModel> filteredArticles) {
    if (_isLoading) {
      return _buildLoadingState();
    }

    if (_errorMessage != null) {
      return _buildErrorState();
    }

    if (_allArticles.isEmpty) {
      return _buildInitialEmptyState();
    }

    if (filteredArticles.isEmpty) {
      return _buildFilterEmptyState();
    }

    return _buildArticleList(filteredArticles);
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0284C7)),
            ),
          ),
          SizedBox(height: 16),
          Text(
            'Memuat katalog artikel edukasi...',
            style: TextStyle(
              fontSize: 13.5,
              color: Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.3),
                ),
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: Color(0xFFEF4444),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Gagal Memuat Katalog Artikel',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'Terjadi kesalahan pada layanan artikel.',
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF64748B),
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _loadArticles,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Coba Lagi'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInitialEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Icon(
                Icons.article_outlined,
                size: 48,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Belum Ada Artikel',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Mulai susun dan terbitkan artikel edukasi kesehatan jantung.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CreateArticlePage()),
                );
                _loadArticles();
              },
              icon: const Icon(Icons.post_add_rounded, size: 16),
              label: const Text('Tulis Artikel Pertama'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Icon(
              Icons.article_outlined,
              size: 48,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Artikel Ditemukan',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Sesuaikan kata kunci pencarian atau filter tab.',
            style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _searchController.clear();
                _selectedFilter = 'Semua';
              });
            },
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Reset Filter'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF0284C7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArticleList(List<AdminArticleModel> filteredArticles) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: filteredArticles.length,
      itemBuilder: (context, index) {
        final art = filteredArticles[index];
        return ArticleCardItem(
          article: art,
          onPreview: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ArticlePreviewPage(
                  article: art,
                  isDraftPreview: art.status == 'draft',
                  onPublishFromPreview: art.status == 'draft'
                      ? () async {
                          Navigator.pop(context);
                          await _handlePublish(art);
                        }
                      : null,
                ),
              ),
            );
          },
          onEdit: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => EditArticlePage(articleId: art.id),
              ),
            );
            _loadArticles();
          },
          onPublish: art.status == 'draft' ? () => _handlePublish(art) : null,
          onArchive: () => _handleArchive(art),
          onDelete: () => _handleDelete(art),
        );
      },
    );
  }
}
