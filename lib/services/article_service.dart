import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../pages/admin/models/admin_models.dart';
import 'auth_service.dart';

/// Lapisan akses data tunggal untuk seluruh operasi artikel edukasi kesehatan HeartCare
/// pada koleksi Firestore `articles/{articleId}`.
///
/// Pada Stage 3C-1:
/// - Fondasi read, parsing model, dan validasi diaktifkan penuh.
/// - Seluruh operasi tulis ke Firestore production DIKUNCI (`isWriteEnabled = false`)
///   untuk mencegah modifikasi tanpa sengaja pada database Firebase production.
/// - Pengujian dapat mengaktifkan `isWriteEnabled = true` hanya melalui instance test/mock.
class ArticleService {
  ArticleService._({
    this.firestore,
    this.isWriteEnabled = false,
    this.mockStore,
  });

  /// Singleton instance default untuk aplikasi produksi HeartCare.
  /// Memiliki `isWriteEnabled = false` secara permanen pada Stage 3C-1 & 3C-2.
  static final ArticleService _defaultInstance = ArticleService._();
  static ArticleService? _mockInstance;

  /// Instance aktif ArticleService (dapat di-override pada pengujian widget)
  static ArticleService get instance => _mockInstance ?? _defaultInstance;

  @visibleForTesting
  static set mockInstance(ArticleService? mock) => _mockInstance = mock;

  /// Instance Firestore (hanya digunakan jika `mockStore` bernilai null)
  final FirebaseFirestore? firestore;

  /// Penjaga keamanan tulis: jika false, operasi create/update/delete melempar StateError
  final bool isWriteEnabled;

  /// In-memory mock store terisolasi untuk unit testing tanpa koneksi Firebase
  final Map<String, Map<String, dynamic>>? mockStore;

  FirebaseFirestore get _effectiveFirestore =>
      firestore ?? FirebaseFirestore.instance;

  // ===========================================================================
  // IDENTIFIER & DUMMY ARTIKEL GUARDS
  // ===========================================================================

  /// Daftar ID artikel dummy legacy yang tidak boleh dimigrasikan ke Firestore
  static const Set<String> legacyDummyArticleIds = {
    'art_koroner_001',
    'art_nutrisi_002',
    'art_olahraga_003',
    'art_hipertensi_004',
    'art_darurat_005',
  };

  /// Memeriksa apakah suatu ID merupakan ID artikel dummy bawaan
  static bool isLegacyDummyArticleId(String id) {
    final clean = id.trim().toLowerCase();
    return legacyDummyArticleIds.contains(clean) || clean.startsWith('dummy_');
  }

  /// Menghasilkan Document ID baru yang unik dan aman untuk artikel
  static String generateArticleId() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final randomSuffix = Random().nextInt(900000) + 100000;
    return 'art_${now}_$randomSuffix';
  }

  // ===========================================================================
  // OTORISASI ADMIN (CUSTOM CLAIMS VERIFICATION)
  // ===========================================================================

  /// Memverifikasi hak akses administratif berdasarkan Firebase Custom Claim `admin == true`.
  /// TIDAK PERNAH mempercayai atribut Firestore `role: admin` atau input client.
  Future<bool> verifyAdminAccess() async {
    try {
      final role = await AuthService.instance.getUserRoleType();
      return role == UserRole.admin;
    } catch (e) {
      debugPrint(
        '[ArticleService] Gagal memverifikasi custom claims admin: $e',
      );
      return false;
    }
  }

  // ===========================================================================
  // READ OPERATIONS (PASIEN & DOKTER)
  // ===========================================================================

  /// Mengambil daftar artikel yang berstatus 'published' untuk portal pasien dan dokter.
  /// Query selalu memfilter status 'published' secara ketat sesuai batasan Firestore Security.
  Future<List<AdminArticleModel>> getPublishedArticles({
    String? category,
    String? searchQuery,
    int? limit,
  }) async {
    List<AdminArticleModel> articles = [];
    final store = mockStore;

    if (store != null) {
      // In-memory mock read
      articles = store.entries
          .where((entry) => entry.value['status'] == 'published')
          .map((entry) => AdminArticleModel.fromMap(entry.value, id: entry.key))
          .toList();
    } else {
      // Firestore production read
      Query<Map<String, dynamic>> query = _effectiveFirestore
          .collection('articles')
          .where('status', isEqualTo: 'published');

      if (category != null &&
          category.isNotEmpty &&
          category.trim() != 'Semua') {
        query = query.where('category', isEqualTo: category.trim());
      }

      if (limit != null && limit > 0) {
        query = query.limit(limit);
      }

      final snapshot = await query.get();
      articles = snapshot.docs
          .map((doc) => AdminArticleModel.fromFirestore(doc))
          .toList();
    }

    // Urutkan berdasarkan tanggal terbit terbaru
    articles.sort((a, b) {
      final aDate = a.publishedAt ?? a.createdAt;
      final bDate = b.publishedAt ?? b.createdAt;
      return bDate.compareTo(aDate);
    });

    // Filter tambahan untuk kategori pada in-memory mock jika diberikan
    if (store != null &&
        category != null &&
        category.isNotEmpty &&
        category.trim() != 'Semua') {
      articles = articles
          .where((art) => art.category == category.trim())
          .toList();
    }

    // Filter pencarian teks lokal (judul, kategori, ringkasan)
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      articles = articles.where((art) {
        final inTitle = art.title.toLowerCase().contains(q);
        final inCategory = art.category.toLowerCase().contains(q);
        final inSummary = art.summary.toLowerCase().contains(q);
        return inTitle || inCategory || inSummary;
      }).toList();
    }

    if (limit != null && limit > 0 && articles.length > limit) {
      articles = articles.sublist(0, limit);
    }

    return articles;
  }

  /// Mengambil artikel unggulan berstatus 'published' (misal untuk beranda pasien).
  Future<List<AdminArticleModel>> getPublishedFeaturedArticles({
    int limit = 2,
  }) async {
    return getPublishedArticles(limit: limit);
  }

  /// Mengambil satu artikel berdasarkan ID dokumen.
  Future<AdminArticleModel?> getArticleById(String id) async {
    final normalizedId = id.trim();
    if (normalizedId.isEmpty) return null;

    final store = mockStore;
    if (store != null) {
      final data = store[normalizedId];
      if (data == null) return null;
      return AdminArticleModel.fromMap(data, id: normalizedId);
    }

    final doc = await _effectiveFirestore
        .collection('articles')
        .doc(normalizedId)
        .get();
    if (!doc.exists) return null;
    return AdminArticleModel.fromFirestore(doc);
  }

  /// Mengambil satu artikel berstatus 'published' khusus untuk pasien/dokter.
  /// Jika artikel tidak ditemukan, atau berstatus 'draft' / 'archived', mengembalikan null.
  Future<AdminArticleModel?> getPublishedArticleById(String id) async {
    final article = await getArticleById(id);
    if (article == null) return null;
    if (article.status != 'published') {
      debugPrint(
        '[ArticleService] Akses ditolak: artikel $id berstatus "${article.status}" (bukan published).',
      );
      return null;
    }
    return article;
  }

  // ===========================================================================
  // READ OPERATIONS (ADMINISTRATOR)
  // ===========================================================================

  /// Mengambil semua artikel untuk katalog Admin Dashboard (mencakup draft, published, archived).
  /// Dapat difilter berdasarkan status tab ('published', 'draft', 'archived') dan pencarian kata kunci.
  Future<List<AdminArticleModel>> getAllArticlesForAdmin({
    String? status,
    String? searchQuery,
  }) async {
    List<AdminArticleModel> articles = [];
    final store = mockStore;

    if (store != null) {
      articles = store.entries
          .map((entry) => AdminArticleModel.fromMap(entry.value, id: entry.key))
          .toList();
    } else {
      Query<Map<String, dynamic>> query = _effectiveFirestore.collection(
        'articles',
      );

      if (status != null &&
          status.isNotEmpty &&
          status.trim() != 'Semua' &&
          status.trim() != 'all') {
        query = query.where('status', isEqualTo: status.trim().toLowerCase());
      }

      final snapshot = await query.get();
      articles = snapshot.docs
          .map((doc) => AdminArticleModel.fromFirestore(doc))
          .toList();
    }

    // Filter status pada in-memory mock jika diperlukan
    if (store != null &&
        status != null &&
        status.isNotEmpty &&
        status.trim() != 'Semua' &&
        status.trim() != 'all') {
      final targetStatus = status.trim().toLowerCase();
      articles = articles.where((a) => a.status == targetStatus).toList();
    }

    // Filter teks pencarian Admin (judul, ringkasan, penulis)
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      articles = articles.where((art) {
        return art.title.toLowerCase().contains(q) ||
            art.summary.toLowerCase().contains(q) ||
            art.authorName.toLowerCase().contains(q) ||
            art.category.toLowerCase().contains(q);
      }).toList();
    }

    // Urutkan berdasarkan updatedAt terbaru
    articles.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return articles;
  }

  // ===========================================================================
  // WRITE OPERATIONS (DILINDUNGI PENJAGA PRODUCTION WRITE)
  // ===========================================================================

  void _assertWriteAllowed() {
    if (!isWriteEnabled) {
      throw StateError(
        'Operasi tulis Firestore untuk artikel dinonaktifkan pada Stage 3C-1 '
        'untuk mencegah modifikasi Firebase production.',
      );
    }
  }

  /// Membuat artikel baru di Firestore.
  /// Wajib lolos validasi field dan tidak menggunakan ID artikel dummy legacy.
  Future<void> createArticle(AdminArticleModel article) async {
    _assertWriteAllowed();

    // 1. Larangan migrasi artikel dummy
    if (isLegacyDummyArticleId(article.id)) {
      throw ArgumentError(
        'Artikel dummy (${article.id}) dilarang dimigrasikan ke Firestore.',
      );
    }

    // 2. Validasi field wajib
    final validationErrors = AdminArticleModel.validateArticle(article);
    if (validationErrors.isNotEmpty) {
      throw ArgumentError(validationErrors.join(', '));
    }

    final payload = article.toFirestore();
    final store = mockStore;

    if (store != null) {
      store[article.id] = payload;
      return;
    }

    await _effectiveFirestore
        .collection('articles')
        .doc(article.id)
        .set(payload);
  }

  /// Memperbarui informasi artikel yang sudah ada.
  Future<void> updateArticle(AdminArticleModel article) async {
    _assertWriteAllowed();

    final normalizedId = article.id.trim();
    if (normalizedId.isEmpty) {
      throw StateError('ID artikel tidak boleh kosong.');
    }

    final validationErrors = AdminArticleModel.validateArticle(article);
    if (validationErrors.isNotEmpty) {
      throw ArgumentError(validationErrors.join(', '));
    }

    final payload = article.toFirestore();
    final store = mockStore;

    if (store != null) {
      if (!store.containsKey(normalizedId)) {
        throw StateError('Artikel dengan ID $normalizedId tidak ditemukan.');
      }
      store[normalizedId] = payload;
      return;
    }

    await _effectiveFirestore
        .collection('articles')
        .doc(normalizedId)
        .update(payload);
  }

  /// Menerbitkan artikel (mengubah status ke 'published' dan mencatat publishedAt).
  /// Hanya artikel berstatus 'draft' yang dapat diterbitkan.
  Future<void> publishArticle(String id) async {
    _assertWriteAllowed();

    final normalizedId = id.trim();
    if (normalizedId.isEmpty) {
      throw StateError('ID artikel tidak boleh kosong.');
    }

    final existing = await getArticleById(normalizedId);
    if (existing == null) {
      throw StateError('Artikel dengan ID $normalizedId tidak ditemukan.');
    }

    if (existing.status == 'published') {
      throw StateError(
        'Artikel dengan ID $normalizedId sudah berstatus "published" dan tidak dapat diterbitkan ulang.',
      );
    }

    if (existing.status != 'draft') {
      throw StateError(
        'Hanya artikel dengan status "draft" yang dapat diterbitkan. '
        'Status saat ini: "${existing.status}".',
      );
    }

    final now = DateTime.now();
    final firstPublishedAt = existing.publishedAt ?? now;
    final firstDateFormatted = existing.publishedAt == null
        ? AdminArticleModel.formatIndonesianDate(firstPublishedAt)
        : existing.dateFormatted;

    final updated = existing.copyWith(
      status: 'published',
      publishedAt: firstPublishedAt,
      dateFormatted: firstDateFormatted,
      updatedAt: now,
    );

    await updateArticle(updated);
  }

  /// Mengarsipkan artikel (menarik dari peredaran publik pasien).
  /// Hanya artikel berstatus 'published' yang dapat diarsipkan.
  Future<void> archiveArticle(String id) async {
    _assertWriteAllowed();

    final normalizedId = id.trim();
    if (normalizedId.isEmpty) {
      throw StateError('ID artikel tidak boleh kosong.');
    }

    final existing = await getArticleById(normalizedId);
    if (existing == null) {
      throw StateError('Artikel dengan ID $normalizedId tidak ditemukan.');
    }

    if (existing.status == 'draft') {
      throw StateError(
        'Artikel berstatus "draft" (ID: $normalizedId) tidak dapat diarsipkan langsung. '
        'Hanya artikel dengan status "published" yang dapat diarsipkan.',
      );
    }

    if (existing.status == 'archived') {
      throw StateError(
        'Artikel dengan ID $normalizedId sudah berstatus "archived" dan tidak dapat diarsipkan ulang.',
      );
    }

    if (existing.status != 'published') {
      throw StateError(
        'Hanya artikel dengan status "published" yang dapat diarsipkan. '
        'Status saat ini: "${existing.status}".',
      );
    }

    final now = DateTime.now();
    final updated = existing.copyWith(status: 'archived', updatedAt: now);

    await updateArticle(updated);
  }

  /// Menghapus artikel permanen.
  /// HANYA diizinkan jika artikel saat ini sudah berstatus 'archived' (pencegahan salah hapus).
  Future<void> deleteArchivedArticle(String id) async {
    _assertWriteAllowed();

    final normalizedId = id.trim();
    if (normalizedId.isEmpty) {
      throw StateError('ID artikel tidak boleh kosong.');
    }

    final existing = await getArticleById(normalizedId);
    if (existing == null) {
      throw StateError('Artikel dengan ID $normalizedId tidak ditemukan.');
    }

    if (existing.status != 'archived') {
      throw StateError(
        'Hanya artikel dengan status "archived" yang boleh dihapus permanen. '
        'Status saat ini: "${existing.status}".',
      );
    }

    final store = mockStore;
    if (store != null) {
      store.remove(normalizedId);
      return;
    }

    await _effectiveFirestore.collection('articles').doc(normalizedId).delete();
  }

  // ===========================================================================
  // FACTORY CONSTRUCTOR UNTUK PENGUJIAN UNIT
  // ===========================================================================

  /// Membuat instance ArticleService khusus pengujian dengan in-memory store terisolasi.
  /// Tidak pernah terhubung ke Firebase production.
  factory ArticleService.test({
    FirebaseFirestore? firestore,
    bool isWriteEnabled = false,
    Map<String, Map<String, dynamic>>? mockStore,
  }) {
    return ArticleService._(
      firestore: firestore,
      isWriteEnabled: isWriteEnabled,
      mockStore: mockStore,
    );
  }
}
