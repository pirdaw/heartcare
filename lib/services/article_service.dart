import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../pages/admin/models/admin_models.dart';
import 'auth_service.dart';

/// Lapisan akses data tunggal untuk seluruh operasi artikel edukasi kesehatan HeartCare
/// pada koleksi Firestore `articles/{articleId}`.
///
/// Seluruh operasi tulis (`create`, `update`, `publish`, `archive`, `delete`) wajib
/// melewati verifikasi Firebase Custom Claims `admin == true` sebelum menyentuh Firestore.
class ArticleService {
  ArticleService._({
    this.firestore,
    this.isWriteEnabled = true,
    this.mockStore,
    FirebaseAuth? auth,
    bool enforceAdminClaim = false,
    Future<bool> Function()? adminVerifier,
  }) : _authOverride = auth,
       _enforceAdminClaim = enforceAdminClaim,
       _adminVerifier = adminVerifier;

  /// Singleton instance default untuk aplikasi produksi HeartCare.
  static final ArticleService _defaultInstance = ArticleService._(
    isWriteEnabled: true,
  );
  static ArticleService? _mockInstance;

  /// Instance aktif ArticleService (dapat di-override pada pengujian widget)
  static ArticleService get instance => _mockInstance ?? _defaultInstance;

  @visibleForTesting
  static set mockInstance(ArticleService? mock) => _mockInstance = mock;

  /// Instance Firestore (hanya digunakan jika `mockStore` bernilai null)
  final FirebaseFirestore? firestore;

  /// Penjaga tulis untuk pengujian terisolasi (`ArticleService.test(isWriteEnabled: false)`).
  final bool isWriteEnabled;

  /// In-memory mock store terisolasi untuk unit testing tanpa koneksi Firebase
  final Map<String, Map<String, dynamic>>? mockStore;

  final FirebaseAuth? _authOverride;
  final bool _enforceAdminClaim;
  final Future<bool> Function()? _adminVerifier;

  FirebaseFirestore get _effectiveFirestore =>
      firestore ?? FirebaseFirestore.instance;

  User? get _effectiveUser => _authOverride != null
      ? _authOverride.currentUser
      : AuthService.instance.currentUser;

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
  Future<bool> verifyAdminAccess({bool forceRefresh = false}) async {
    try {
      if (_adminVerifier != null) {
        return await _adminVerifier();
      }
      if (_authOverride != null) {
        final user = _authOverride.currentUser;
        if (user == null) return false;
        final tokenResult = await user.getIdTokenResult(forceRefresh);
        if (_authOverride.currentUser?.uid != user.uid) {
          return false;
        }
        return tokenResult.claims?['admin'] == true;
      }
      final role = await AuthService.instance.getUserRoleType(
        forceRefresh: forceRefresh,
      );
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

      try {
        final snapshot = await query.get();
        articles = snapshot.docs
            .map((doc) => AdminArticleModel.fromFirestore(doc))
            .toList();
      } on FirebaseException catch (e) {
        throw _mapFirebaseException('memuat artikel terpublikasi', e);
      }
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

    try {
      final doc = await _effectiveFirestore
          .collection('articles')
          .doc(normalizedId)
          .get();
      if (!doc.exists) return null;
      return AdminArticleModel.fromFirestore(doc);
    } on FirebaseException catch (e) {
      throw _mapFirebaseException('memuat detail artikel', e);
    }
  }

  /// Mengambil satu artikel berstatus 'published' khusus untuk pasien/dokter.
  /// Jika artikel tidak ditemukan, atau berstatus 'draft' / 'archived', mengembalikan null.
  Future<AdminArticleModel?> getPublishedArticleById(String id) async {
    final normalizedId = id.trim();
    if (normalizedId.isEmpty) return null;

    if (mockStore != null) {
      final article = await getArticleById(normalizedId);
      if (article == null || article.status != 'published') {
        debugPrint(
          '[ArticleService] Akses ditolak: artikel $normalizedId berstatus "${article?.status}" (bukan published).',
        );
        return null;
      }
      return article;
    }

    try {
      final doc = await _effectiveFirestore
          .collection('articles')
          .doc(normalizedId)
          .get();
      if (!doc.exists) return null;
      final article = AdminArticleModel.fromFirestore(doc);
      if (article.status != 'published') {
        debugPrint(
          '[ArticleService] Akses ditolak: artikel $normalizedId berstatus "${article.status}" (bukan published).',
        );
        return null;
      }
      return article;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        debugPrint(
          '[ArticleService] Akses ditolak Firestore untuk artikel $normalizedId (kemungkinan belum published).',
        );
        return null;
      }
      throw _mapFirebaseException('memuat detail artikel pasien', e);
    }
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

      try {
        final snapshot = await query.get();
        articles = snapshot.docs
            .map((doc) => AdminArticleModel.fromFirestore(doc))
            .toList();
      } on FirebaseException catch (e) {
        throw _mapFirebaseException('memuat katalog artikel admin', e);
      }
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
  // WRITE OPERATIONS (TERPROTEKSI CUSTOM CLAIMS ADMIN == TRUE)
  // ===========================================================================

  void _assertWriteAllowed() {
    if (!isWriteEnabled) {
      throw StateError(
        'Operasi tulis untuk layanan artikel dinonaktifkan pada instance pengujian ini.',
      );
    }
  }

  Future<void> _assertAdminAuthorized() async {
    _assertWriteAllowed();
    final mustVerifyClaims =
        mockStore == null ||
        _enforceAdminClaim ||
        _adminVerifier != null ||
        _authOverride != null;
    if (!mustVerifyClaims) return;

    final isAdmin = await verifyAdminAccess();
    if (!isAdmin) {
      throw StateError(
        'Akses ditolak: hanya Administrator terverifikasi (Firebase Custom Claims admin == true) '
        'yang dapat mengelola artikel.',
      );
    }
  }

  StateError _mapFirebaseException(String action, FirebaseException e) {
    switch (e.code) {
      case 'permission-denied':
        return StateError(
          'Izin Firestore ditolak saat $action. Pastikan akun memiliki Custom Claims admin yang sah.',
        );
      case 'unauthenticated':
        return StateError(
          'Sesi autentikasi berakhir saat $action. Silakan masuk kembali sebagai Admin.',
        );
      case 'not-found':
        return StateError('Dokumen artikel tidak ditemukan di Firestore.');
      case 'unavailable':
      case 'deadline-exceeded':
        return StateError(
          'Layanan Firestore sedang tidak terjangkau saat $action. Periksa koneksi lalu coba lagi.',
        );
      default:
        return StateError(
          'Kesalahan Firestore (${e.code}) saat $action: ${e.message ?? 'operasi gagal.'}',
        );
    }
  }

  bool _isAllowedStatusTransition(String oldStatus, String newStatus) {
    return (oldStatus == 'draft' &&
            (newStatus == 'draft' || newStatus == 'published')) ||
        (oldStatus == 'published' &&
            (newStatus == 'published' || newStatus == 'archived')) ||
        (oldStatus == 'archived' && newStatus == 'archived');
  }

  /// Membuat artikel baru di Firestore.
  /// Wajib lolos verifikasi Custom Claims admin, validasi field, dan anti-dummy ID.
  Future<void> createArticle(AdminArticleModel article) async {
    await _assertAdminAuthorized();

    final normalizedId = article.id.trim();
    if (normalizedId.isEmpty) {
      throw ArgumentError('ID artikel tidak boleh kosong.');
    }

    // 1. Larangan migrasi artikel dummy
    if (isLegacyDummyArticleId(normalizedId)) {
      throw ArgumentError(
        'Artikel dummy ($normalizedId) dilarang dimigrasikan ke Firestore.',
      );
    }

    // 2. Validasi field wajib
    final validationErrors = AdminArticleModel.validateArticle(article);
    if (validationErrors.isNotEmpty) {
      throw ArgumentError(validationErrors.join(', '));
    }

    final normalizedStatus = article.status.trim().toLowerCase();
    if (normalizedStatus != 'draft' && normalizedStatus != 'published') {
      throw StateError(
        'Artikel baru hanya dapat dibuat dengan status "draft" atau "published".',
      );
    }

    final payload = article.toFirestore();
    final store = mockStore;

    if (store != null) {
      store[normalizedId] = payload;
      return;
    }

    final currentUid = (_effectiveUser?.uid ?? '').trim();
    if (currentUid.isEmpty) {
      throw StateError(
        'Akses ditolak: UID Admin Firebase Auth tidak tersedia untuk menulis artikel.',
      );
    }

    payload['authorUid'] = currentUid;
    if ((payload['authorName'] as String? ?? '').trim().isEmpty) {
      payload['authorName'] = 'Tim Medis HeartCare';
    }
    payload['createdAt'] = FieldValue.serverTimestamp();
    payload['updatedAt'] = FieldValue.serverTimestamp();
    payload['publishedAt'] = normalizedStatus == 'published'
        ? FieldValue.serverTimestamp()
        : null;

    try {
      await _effectiveFirestore
          .collection('articles')
          .doc(normalizedId)
          .set(payload);
    } on FirebaseException catch (e) {
      throw _mapFirebaseException('menyimpan artikel baru', e);
    }
  }

  /// Memperbarui informasi artikel yang sudah ada tanpa kehilangan metadata
  /// `createdAt`, `authorUid`, `authorName`, dan `publishedAt` yang sudah tercatat.
  Future<void> updateArticle(AdminArticleModel article) async {
    await _assertAdminAuthorized();

    final normalizedId = article.id.trim();
    if (normalizedId.isEmpty) {
      throw StateError('ID artikel tidak boleh kosong.');
    }

    final validationErrors = AdminArticleModel.validateArticle(article);
    if (validationErrors.isNotEmpty) {
      throw ArgumentError(validationErrors.join(', '));
    }

    final store = mockStore;
    final Map<String, dynamic>? existingRaw;

    if (store != null) {
      existingRaw = store[normalizedId];
    } else {
      try {
        final existingSnap = await _effectiveFirestore
            .collection('articles')
            .doc(normalizedId)
            .get();
        existingRaw = existingSnap.exists ? existingSnap.data() : null;
      } on FirebaseException catch (e) {
        throw _mapFirebaseException(
          'membaca data artikel sebelum pembaruan',
          e,
        );
      }
    }

    if (existingRaw == null) {
      throw StateError('Artikel dengan ID $normalizedId tidak ditemukan.');
    }

    final oldStatus = (existingRaw['status'] as String? ?? 'draft')
        .trim()
        .toLowerCase();
    final newStatus = article.status.trim().toLowerCase();
    if (!_isAllowedStatusTransition(oldStatus, newStatus)) {
      throw StateError(
        'Transisi status dari "$oldStatus" ke "$newStatus" tidak diizinkan.',
      );
    }

    final payload = article.toFirestore();
    payload['createdAt'] = existingRaw['createdAt'] ?? payload['createdAt'];
    final existingAuthorUid = (existingRaw['authorUid'] as String? ?? '')
        .trim();
    if (existingAuthorUid.isNotEmpty) {
      payload['authorUid'] = existingAuthorUid;
    }
    final existingAuthorName = (existingRaw['authorName'] as String? ?? '')
        .trim();
    if (existingAuthorName.isNotEmpty) {
      payload['authorName'] = existingAuthorName;
    }

    final existingPublishedAt = existingRaw['publishedAt'];
    final existingDateFormatted =
        (existingRaw['dateFormatted'] as String? ?? '').trim();

    if (existingPublishedAt != null) {
      payload['publishedAt'] = existingPublishedAt;
      if (existingDateFormatted.isNotEmpty) {
        payload['dateFormatted'] = existingDateFormatted;
      }
    } else if (newStatus == 'published') {
      payload['publishedAt'] = store != null
          ? (payload['publishedAt'] ?? Timestamp.fromDate(article.updatedAt))
          : FieldValue.serverTimestamp();
    } else {
      payload['publishedAt'] = null;
      if (existingDateFormatted.isNotEmpty) {
        payload['dateFormatted'] = existingDateFormatted;
      }
    }

    if (store != null) {
      store[normalizedId] = payload;
      return;
    }

    payload['updatedAt'] = FieldValue.serverTimestamp();

    try {
      await _effectiveFirestore
          .collection('articles')
          .doc(normalizedId)
          .update(payload);
    } on FirebaseException catch (e) {
      throw _mapFirebaseException('memperbarui artikel', e);
    }
  }

  /// Menerbitkan artikel (mengubah status ke 'published' dan mencatat publishedAt).
  /// Hanya artikel berstatus 'draft' yang dapat diterbitkan.
  Future<void> publishArticle(String id) async {
    await _assertAdminAuthorized();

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
    await _assertAdminAuthorized();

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
    await _assertAdminAuthorized();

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

    try {
      await _effectiveFirestore
          .collection('articles')
          .doc(normalizedId)
          .delete();
    } on FirebaseException catch (e) {
      throw _mapFirebaseException('menghapus artikel', e);
    }
  }

  // ===========================================================================
  // FACTORY CONSTRUCTOR UNTUK PENGUJIAN UNIT
  // ===========================================================================

  /// Membuat instance ArticleService khusus pengujian dengan store terisolasi atau FakeFirestore.
  factory ArticleService.test({
    FirebaseFirestore? firestore,
    bool isWriteEnabled = false,
    Map<String, Map<String, dynamic>>? mockStore,
    FirebaseAuth? auth,
    bool enforceAdminClaim = false,
    Future<bool> Function()? adminVerifier,
  }) {
    return ArticleService._(
      firestore: firestore,
      isWriteEnabled: isWriteEnabled,
      mockStore: mockStore,
      auth: auth,
      enforceAdminClaim: enforceAdminClaim,
      adminVerifier: adminVerifier,
    );
  }
}
