import 'package:flutter/material.dart';

import '../../../services/article_service.dart';
import '../../../services/auth_service.dart';
import '../models/admin_models.dart';
import '../widgets/admin_page_background.dart';
import 'article_preview_page.dart';

/// Layar 7: Create Article (`CreateArticlePage`)
/// Editor penyusunan artikel edukasi kesehatan jantung baru.
class CreateArticlePage extends StatefulWidget {
  const CreateArticlePage({super.key});

  @override
  State<CreateArticlePage> createState() => _CreateArticlePageState();
}

class _CreateArticlePageState extends State<CreateArticlePage> {
  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();
  final _summaryController = TextEditingController();
  final _contentController = TextEditingController();
  final _imageController = TextEditingController(
    text: 'assets/images/jantung_koroner_edukasi.jpg',
  );
  final _durationController = TextEditingController(text: '5');

  late final String _articleId = ArticleService.generateArticleId();
  String _selectedCategory = 'Penyakit Jantung';
  bool _isSaving = false;

  static const List<String> _categories = [
    'Penyakit Jantung',
    'Pola Hidup',
    'Pencegahan',
    'Nutrisi Sehat',
    'Olahraga',
  ];

  static const List<String> _presetImages = [
    'assets/images/jantung_koroner_edukasi.jpg',
    'https://images.unsplash.com/photo-1490645935967-10de6ba17061?w=800',
    'https://images.unsplash.com/photo-1552674605-db6ffd4facb5?w=800',
    'https://images.unsplash.com/photo-1576091160399-112ba8d25d1d?w=800',
  ];

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    _contentController.dispose();
    _imageController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  AdminArticleModel _buildDraftArticle({required String status}) {
    final now = DateTime.now();
    final currentUser = AuthService.instance.currentUser;
    final authorUid = (currentUser?.uid ?? '').trim().isNotEmpty
        ? currentUser!.uid.trim()
        : 'admin_uid';
    final rawDisplayName = (currentUser?.displayName ?? '').trim();
    final authorName = rawDisplayName.isNotEmpty
        ? rawDisplayName
        : 'Tim Medis HeartCare';

    return AdminArticleModel(
      id: _articleId,
      title: _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : 'Draf Artikel Tanpa Judul',
      category: _selectedCategory,
      summary: _summaryController.text.trim(),
      content: _contentController.text.trim(),
      imageUrl: _imageController.text.trim(),
      readDuration: int.tryParse(_durationController.text.trim()) ?? 5,
      status: status,
      authorName: authorName,
      authorUid: authorUid,
      dateFormatted: AdminArticleModel.formatIndonesianDate(now),
      createdAt: now,
      publishedAt: status == 'published' ? now : null,
      updatedAt: now,
    );
  }

  Future<void> _saveArticle({required String status}) async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final article = _buildDraftArticle(status: status);
    final validationErrors = AdminArticleModel.validateArticle(article);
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
      await ArticleService.instance.createArticle(article);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'published'
                ? 'Artikel berhasil diterbitkan dan siap dibaca pasien.'
                : 'Artikel berhasil disimpan sebagai draf.',
          ),
          backgroundColor: status == 'published'
              ? const Color(0xFF10B981)
              : const Color(0xFFF59E0B),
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
          content: Text('Gagal menyimpan artikel: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  void _openPreview() {
    final tempArticle = _buildDraftArticle(status: 'draft');
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ArticlePreviewPage(
          article: tempArticle,
          isDraftPreview: true,
          onPublishFromPreview: () {
            Navigator.pop(context); // Pop preview
            _saveArticle(status: 'published');
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: AdminPageBackground.topBarBackgroundColor,
        foregroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Tulis Artikel Baru',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: _isSaving ? null : _openPreview,
            icon: const Icon(
              Icons.remove_red_eye_outlined,
              size: 16,
              color: Color(0xFF0284C7),
            ),
            label: const Text(
              'Pratinjau',
              style: TextStyle(color: Color(0xFF0284C7)),
            ),
          ),
        ],
      ),
      body: AdminPageBackground(
        useSafeArea: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Judul Artikel
                _buildFieldLabel('Judul Artikel Edukasi'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _titleController,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Judul wajib diisi'
                        : null,
                    decoration: const InputDecoration(
                      hintText:
                          'Contoh: Mengenal Gejala Aritmia dan Pencegahan Dini',
                      hintStyle: TextStyle(
                        fontSize: 14,
                        color: Color(0xFF94A3B8),
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                // Kategori & Estimasi Durasi Baca
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildFieldLabel('Kategori Edukasi'),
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
                                items: _categories.map((cat) {
                                  return DropdownMenuItem(
                                    value: cat,
                                    child: Text(cat),
                                  );
                                }).toList(),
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
                          _buildFieldLabel('Durasi (Menit)'),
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
                                hintText: '5',
                                hintStyle: TextStyle(color: Color(0xFF94A3B8)),
                                suffixText: 'mnt',
                                suffixStyle: TextStyle(
                                  color: Color(0xFF64748B),
                                ),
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

                // Gambar Sampul (Preset / URL)
                _buildFieldLabel('Gambar Sampul (Preset / URL HTTPS)'),
                const SizedBox(height: 6),
                _buildContainerField(
                  child: TextFormField(
                    controller: _imageController,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
                    ),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'assets/images/... atau https://...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF94A3B8),
                      ),
                      prefixIcon: Icon(
                        Icons.image_outlined,
                        color: Color(0xFF64748B),
                        size: 20,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _presetImages.map((img) {
                      final isSelected = _imageController.text == img;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: InkWell(
                          onTap: () =>
                              setState(() => _imageController.text = img),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFE0F2FE)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF0284C7)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.photo_library_outlined,
                                  size: 14,
                                  color: isSelected
                                      ? const Color(0xFF0284C7)
                                      : const Color(0xFF64748B),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  img.startsWith('http')
                                      ? 'Preset Remote'
                                      : 'Asset Koroner',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? const Color(0xFF0284C7)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 18),

                // Ringkasan Singkat / Excerpt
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
                      hintText: 'Ringkasan 1-2 kalimat yang tampil pada kartu artikel di dashboard pasien...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF94A3B8),
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                // Konten Lengkap Artikel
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
                      hintText: 'Tulis uraian medis, panduan klinis, dan edukasi kesehatan kardiovaskular secara terstruktur...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF94A3B8),
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.all(14),
                    ),
                  ),
                ),

                const SizedBox(height: 28),

                // Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _isSaving
                            ? null
                            : () => _saveArticle(status: 'draft'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFF59E0B),
                          side: const BorderSide(color: Color(0xFFF59E0B)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Simpan Draf',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _isSaving
                            ? null
                            : () => _saveArticle(status: 'published'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Terbitkan',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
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
