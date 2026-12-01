import 'package:flutter/material.dart';

import '../../../services/article_service.dart';
import '../models/admin_models.dart';
import '../widgets/admin_page_background.dart';
import 'article_preview_page.dart';

/// Layar 8: Edit Article (`EditArticlePage`)
/// Pembaruan artikel kesehatan yang sudah ada dan perubahan status publikasi.
/// Memuat data artikel resmi berdasarkan ID melalui `ArticleService.instance.getArticleById()`
/// dan menyimpan pembaruan via `ArticleService.instance.updateArticle()`.
class EditArticlePage extends StatefulWidget {
  final AdminArticleModel? article;
  final String? articleId;

  const EditArticlePage({
    super.key,
    this.article,
    this.articleId,
  }) : assert(
         article != null || articleId != null,
         'Minimal salah satu dari article atau articleId harus disediakan.',
       );

  @override
  State<EditArticlePage> createState() => _EditArticlePageState();
}

class _EditArticlePageState extends State<EditArticlePage> {
  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();
  final _summaryController = TextEditingController();
  final _contentController = TextEditingController();
  final _imageController = TextEditingController();
  final _durationController = TextEditingController();

  String _selectedCategory = 'Penyakit Jantung';
  String _selectedStatus = 'draft';

  AdminArticleModel? _originalArticle;
  bool _isLoading = false;
  bool _isSaving = false;
  bool _notFound = false;
  String? _loadError;

  static const List<String> _categories = [
    'Penyakit Jantung',
    'Pola Hidup',
    'Pencegahan',
    'Nutrisi Sehat',
    'Olahraga',
  ];

  static const List<String> _statuses = ['published', 'draft', 'archived'];

  List<String> get _allowedStatusesForOriginal {
    final currentStatus = _originalArticle?.status;
    switch (currentStatus) {
      case 'draft':
        // Draft hanya dapat tetap draft atau dipublikasikan
        return const ['draft', 'published'];
      case 'published':
        // Published tidak boleh dikembalikan ke draft; pengarsipan dilakukan via aksi Arsipkan dengan konfirmasi
        return const ['published'];
      case 'archived':
        // Archived hanya boleh tetap archived (tidak dapat kembali ke draft atau published)
        return const ['archived'];
      default:
        return const ['draft', 'published'];
    }
  }

  String? _validateStatusTransition({
    required String fromStatus,
    required String toStatus,
  }) {
    if (fromStatus == 'draft') {
      if (toStatus == 'draft' || toStatus == 'published') return null;
      if (toStatus == 'archived') {
        return 'Artikel berstatus draf tidak dapat langsung diarsipkan.';
      }
      return 'Transisi status dari draf ke "$toStatus" tidak diizinkan.';
    }
    if (fromStatus == 'published') {
      if (toStatus == 'published') return null;
      if (toStatus == 'draft') {
        return 'Artikel yang sudah diterbitkan tidak dapat dikembalikan ke draf.';
      }
      if (toStatus == 'archived') {
        return 'Gunakan aksi Arsipkan pada katalog artikel untuk mengarsipkan artikel terbit.';
      }
      return 'Transisi status dari diterbitkan ke "$toStatus" tidak diizinkan.';
    }
    if (fromStatus == 'archived') {
      if (toStatus == 'archived') return null;
      if (toStatus == 'draft') {
        return 'Artikel yang diarsipkan tidak dapat dikembalikan ke draf.';
      }
      if (toStatus == 'published') {
        return 'Artikel yang diarsipkan tidak dapat diterbitkan kembali melalui editor ini.';
      }
      return 'Transisi status dari arsip ke "$toStatus" tidak diizinkan.';
    }
    return toStatus == fromStatus
        ? null
        : 'Transisi status dari "$fromStatus" ke "$toStatus" tidak diizinkan.';
  }

  @override
  void initState() {
    super.initState();
    final targetId = (widget.articleId ?? widget.article?.id ?? '').trim();
    if (widget.article != null) {
      _applyArticleToForm(widget.article!);
    }

    if (widget.articleId != null) {
      _isLoading = true;
      _loadArticleById(targetId);
    } else if (targetId.isNotEmpty) {
      _loadArticleById(targetId, keepFallbackOnNull: true);
    }
  }

  @override
  void didUpdateWidget(EditArticlePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.articleId != widget.articleId && widget.articleId != null) {
      _loadArticleById(widget.articleId!.trim());
    }
  }

  void _applyArticleToForm(AdminArticleModel article) {
    _originalArticle = article;
    _titleController.text = article.title;
    _summaryController.text = article.summary;
    _contentController.text = article.content;
    _imageController.text = article.imageUrl;
    _durationController.text = '${article.readDuration}';
    _selectedCategory = _categories.contains(article.category)
        ? article.category
        : _categories.first;
    _selectedStatus = _statuses.contains(article.status)
        ? article.status
        : 'draft';
  }

  Future<void> _loadArticleById(
    String id, {
    bool keepFallbackOnNull = false,
  }) async {
    if (id.isEmpty) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _notFound = !keepFallbackOnNull;
      });
      return;
    }

    if (!keepFallbackOnNull) {
      setState(() {
        _isLoading = true;
        _loadError = null;
        _notFound = false;
      });
    }

    try {
      final fetched = await ArticleService.instance.getArticleById(id);
      if (!mounted) return;
      if (fetched == null) {
        if (keepFallbackOnNull && _originalArticle != null) {
          setState(() => _isLoading = false);
          return;
        }
        setState(() {
          _isLoading = false;
          _notFound = true;
          _originalArticle = null;
        });
        return;
      }

      setState(() {
        _applyArticleToForm(fetched);
        _isLoading = false;
        _notFound = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (keepFallbackOnNull && _originalArticle != null) {
        setState(() => _isLoading = false);
        return;
      }
      setState(() {
        _isLoading = false;
        _loadError = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    _contentController.dispose();
    _imageController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    final original = _originalArticle;
    if (original == null) return;
    if (!_formKey.currentState!.validate()) return;

    final transitionError = _validateStatusTransition(
      fromStatus: original.status,
      toStatus: _selectedStatus,
    );
    if (transitionError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(transitionError),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    final now = DateTime.now();
    final isFirstPublish =
        _selectedStatus == 'published' && original.publishedAt == null;
    final effectivePublishedAt = _selectedStatus == 'published'
        ? (original.publishedAt ?? now)
        : original.publishedAt;
    final effectiveDateFormatted = isFirstPublish
        ? AdminArticleModel.formatIndonesianDate(effectivePublishedAt!)
        : original.dateFormatted;

    final updated = AdminArticleModel(
      id: original.id,
      title: _titleController.text.trim(),
      category: _selectedCategory,
      summary: _summaryController.text.trim(),
      content: _contentController.text.trim(),
      imageUrl: _imageController.text.trim(),
      readDuration:
          int.tryParse(_durationController.text.trim()) ?? original.readDuration,
      status: _selectedStatus,
      authorName: original.authorName,
      authorUid: original.authorUid,
      dateFormatted: effectiveDateFormatted,
      createdAt: original.createdAt,
      publishedAt: effectivePublishedAt,
      updatedAt: now,
    );

    final validationErrors = AdminArticleModel.validateArticle(updated);
    if (validationErrors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(validationErrors.first),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      await ArticleService.instance.updateArticle(updated);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Perubahan artikel berhasil disimpan.'),
          backgroundColor: Color(0xFF10B981),
        ),
      );

      Navigator.pop(context, true);
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memperbarui artikel: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  void _openPreview() {
    final original = _originalArticle;
    if (original == null) return;
    final previewData = original.copyWith(
      title: _titleController.text.trim(),
      category: _selectedCategory,
      summary: _summaryController.text.trim(),
      content: _contentController.text.trim(),
      imageUrl: _imageController.text.trim(),
      readDuration:
          int.tryParse(_durationController.text.trim()) ?? original.readDuration,
      status: _selectedStatus,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ArticlePreviewPage(article: previewData),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isReady =
        !_isLoading &&
        _loadError == null &&
        !_notFound &&
        _originalArticle != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: AdminPageBackground.topBarBackgroundColor,
        foregroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Edit Artikel Edukasi',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Pratinjau',
            icon: const Icon(
              Icons.remove_red_eye_outlined,
              color: Color(0xFF0284C7),
            ),
            onPressed: isReady && !_isSaving ? _openPreview : null,
          ),
          TextButton(
            onPressed: isReady && !_isSaving ? _saveChanges : null,
            child: const Text(
              'Simpan',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0284C7),
              ),
            ),
          ),
        ],
      ),
      body: AdminPageBackground(
        useSafeArea: true,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF0284C7)),
            ),
            SizedBox(height: 16),
            Text(
              'Memuat data artikel...',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 13.5),
            ),
          ],
        ),
      );
    }

    if (_loadError != null) {
      final retryId = (widget.articleId ?? widget.article?.id ?? '').trim();
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 48,
                color: Color(0xFFEF4444),
              ),
              const SizedBox(height: 14),
              const Text(
                'Gagal Memuat Artikel',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _loadError!,
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => _loadArticleById(retryId),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Coba Lagi'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_notFound || _originalArticle == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.article_outlined,
                size: 48,
                color: Color(0xFF64748B),
              ),
              SizedBox(height: 14),
              Text(
                'Artikel Tidak Ditemukan',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              SizedBox(height: 6),
              Text(
                'Dokumen artikel tidak tersedia atau telah dihapus.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildFieldLabel('Judul Artikel'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _titleController,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Judul wajib diisi'
                        : null,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildFieldLabel('Kategori'),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedCategory,
                                isExpanded: true,
                                dropdownColor: Colors.white,
                                icon: const Icon(
                                  Icons.arrow_drop_down_rounded,
                                  color: Color(0xFF64748B),
                                ),
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: Color(0xFF0F172A),
                                ),
                                items: _categories
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c,
                                        child: Text(c),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) =>
                                    setState(() => _selectedCategory = val!),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 1,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildFieldLabel('Durasi (Mnt)'),
                          const SizedBox(height: 6),
                          _buildContainerField(
                            child: TextFormField(
                              controller: _durationController,
                              keyboardType: TextInputType.number,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF0F172A),
                              ),
                              validator: (v) {
                                final n = int.tryParse(v ?? '');
                                if (n == null || n <= 0) return 'Format salah';
                                return null;
                              },
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.all(14),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Status Publikasi Kontrol
                _buildFieldLabel('Status Publikasi'),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedStatus,
                      isExpanded: true,
                      dropdownColor: Colors.white,
                      icon: const Icon(
                        Icons.arrow_drop_down_rounded,
                        color: Color(0xFF64748B),
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: Color(0xFF0F172A),
                      ),
                      items: _allowedStatusesForOriginal.map((s) {
                        String label = s == 'published'
                            ? 'Diterbitkan (Published)'
                            : (s == 'draft'
                                  ? 'Draf (Draft)'
                                  : 'Diarsipkan (Archived)');
                        return DropdownMenuItem(value: s, child: Text(label));
                      }).toList(),
                      onChanged: (val) =>
                          setState(() => _selectedStatus = val!),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                _buildFieldLabel('Gambar Sampul (URL / Asset)'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _imageController,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                _buildFieldLabel('Ringkasan Singkat / Excerpt'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _summaryController,
                    maxLines: 2,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Ringkasan wajib diisi'
                        : null,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                _buildFieldLabel('Isi Artikel Lengkap'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _contentController,
                    maxLines: 8,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.5,
                      color: Color(0xFF0F172A),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Isi artikel tidak boleh kosong'
                        : null,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _saveChanges,
                    icon: const Icon(Icons.save_rounded, size: 20),
                    label: const Text(
                      'Simpan Perubahan',
                      style: TextStyle(fontWeight: FontWeight.bold),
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
              ],
            ),
          ),
        );
  }

  Widget _buildFieldLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: Color(0xFF475569),
      ),
    );
  }

  Widget _buildContainerField({required Widget child}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: child,
    );
  }
}
