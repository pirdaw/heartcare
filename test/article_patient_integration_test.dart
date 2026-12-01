import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/article_detail_page.dart';
import 'package:heartcare/pages/artikel_kesehatan_page.dart';
import 'package:heartcare/pages/home_page.dart';
import 'package:heartcare/services/article_service.dart';
import 'package:heartcare/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_firebase.dart';

class _ThrowingArticleService implements ArticleService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw Exception('Simulasi kegagalan jaringan atau Firestore');
}

class _ThrowingPermissionDeniedArticleService implements ArticleService {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw FirebaseException(
    plugin: 'cloud_firestore',
    code: 'permission-denied',
    message: 'Akses ke dokumen articles ditolak oleh Firestore Rules.',
  );
}

AdminArticleModel _makeArticle({
  required String id,
  required String title,
  required String category,
  String status = 'published',
  String summary = 'Ringkasan singkat artikel kesehatan.',
  String content = 'Konten lengkap panduan medis untuk pasien jantung.',
  int readDuration = 5,
  String authorName = 'dr. Valent, Sp.JP',
  String imageUrl = '',
  String dateFormatted = '29 November 2026',
}) {
  final now = DateTime(2026, 11, 29);
  return AdminArticleModel(
    id: id,
    title: title,
    category: category,
    status: status,
    summary: summary,
    content: content,
    readDuration: readDuration,
    imageUrl: imageUrl,
    dateFormatted: dateFormatted,
    authorName: authorName,
    createdAt: now,
    updatedAt: now,
    publishedAt: status == 'published' ? now : null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ArticleService.mockInstance = null;
    await NotificationService.instance.setNotificationPreference(
      enableEducation: false,
      enableChat: false,
      enableMedicine: false,
      enableConsultation: false,
    );
  });

  tearDown(() {
    ArticleService.mockInstance = null;
  });

  group('STAGE 3C-2: ArtikelKesehatanPage Integration Tests', () {
    testWidgets(
      '1. Menampilkan seluruh artikel terpublikasi dengan data yang sesuai',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art1 = _makeArticle(
          id: 'art_pub_1',
          title: 'Gejala Aritmia dan Penanganannya',
          category: 'Penyakit Jantung',
          readDuration: 6,
        );
        final art2 = _makeArticle(
          id: 'art_pub_2',
          title: '5 Buah Kaya Kalium Pengontrol Tekanan Darah',
          category: 'Nutrisi Sehat',
          readDuration: 4,
        );
        mockStore[art1.id] = art1.toFirestore();
        mockStore[art2.id] = art2.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gejala Aritmia dan Penanganannya'), findsOneWidget);
        expect(
          find.text('5 Buah Kaya Kalium Pengontrol Tekanan Darah'),
          findsOneWidget,
        );
        expect(find.text('6 menit baca'), findsOneWidget);
        expect(find.text('4 menit baca'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Isolasi status: Artikel draft & archived tidak pernah ditampilkan pada pasien',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final pubArt = _makeArticle(
          id: 'art_pub_only',
          title: 'Artikel Terpublikasi Sah',
          category: 'Pola Hidup',
          status: 'published',
        );
        final draftArt = _makeArticle(
          id: 'art_draft_hidden',
          title: 'Artikel Draf Rahasia Admin',
          category: 'Pencegahan',
          status: 'draft',
        );
        final archArt = _makeArticle(
          id: 'art_archived_hidden',
          title: 'Artikel Arsip Lama Nonaktif',
          category: 'Olahraga',
          status: 'archived',
        );

        mockStore[pubArt.id] = pubArt.toFirestore();
        mockStore[draftArt.id] = draftArt.toFirestore();
        mockStore[archArt.id] = archArt.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Terpublikasi Sah'), findsOneWidget);
        expect(find.text('Artikel Draf Rahasia Admin'), findsNothing);
        expect(find.text('Artikel Arsip Lama Nonaktif'), findsNothing);
      },
    );

    testWidgets(
      '3. Filter chip kategori menyaring artikel dan tombol Semua mengembalikan seluruhnya',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final artHeart = _makeArticle(
          id: 'art_h_1',
          title: 'Penanganan Gagal Jantung Kongestif',
          category: 'Penyakit Jantung',
        );
        final artNutri = _makeArticle(
          id: 'art_n_1',
          title: 'Pola Makan Rendah Garam DASH',
          category: 'Nutrisi Sehat',
        );
        final artSport = _makeArticle(
          id: 'art_s_1',
          title: 'Latihan Aerobik Ringan Kardiovaskular',
          category: 'Olahraga',
        );

        mockStore[artHeart.id] = artHeart.toFirestore();
        mockStore[artNutri.id] = artNutri.toFirestore();
        mockStore[artSport.id] = artSport.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Penanganan Gagal Jantung Kongestif'), findsOneWidget);
        expect(find.text('Pola Makan Rendah Garam DASH'), findsOneWidget);
        expect(
          find.text('Latihan Aerobik Ringan Kardiovaskular'),
          findsOneWidget,
        );

        final heartChip = find.text('Penyakit Jantung').first;
        await tester.tap(heartChip);
        await tester.pumpAndSettle();

        expect(find.text('Penanganan Gagal Jantung Kongestif'), findsOneWidget);
        expect(find.text('Pola Makan Rendah Garam DASH'), findsNothing);
        expect(
          find.text('Latihan Aerobik Ringan Kardiovaskular'),
          findsNothing,
        );

        final allChip = find.text('Semua');
        await tester.tap(allChip);
        await tester.pumpAndSettle();

        expect(find.text('Penanganan Gagal Jantung Kongestif'), findsOneWidget);
        expect(find.text('Pola Makan Rendah Garam DASH'), findsOneWidget);
        expect(
          find.text('Latihan Aerobik Ringan Kardiovaskular'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '4. Kolom pencarian menyaring artikel berdasarkan judul atau konten secara dinamis',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art1 = _makeArticle(
          id: 'art_p1',
          title: 'Hipertensi dan Dampaknya pada Jantung',
          category: 'Pola Hidup',
        );
        final art2 = _makeArticle(
          id: 'art_p2',
          title: 'Manfaat Tidur Berkualitas bagi Pembuluh Darah',
          category: 'Pola Hidup',
        );

        mockStore[art1.id] = art1.toFirestore();
        mockStore[art2.id] = art2.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Hipertensi dan Dampaknya pada Jantung'),
          findsOneWidget,
        );
        expect(
          find.text('Manfaat Tidur Berkualitas bagi Pembuluh Darah'),
          findsOneWidget,
        );

        final searchField = find.byType(TextField);
        expect(searchField, findsOneWidget);
        await tester.enterText(searchField, 'Hipertensi');
        await tester.pumpAndSettle();

        expect(
          find.text('Hipertensi dan Dampaknya pada Jantung'),
          findsOneWidget,
        );
        expect(
          find.text('Manfaat Tidur Berkualitas bagi Pembuluh Darah'),
          findsNothing,
        );
      },
    );

    testWidgets(
      '5. Pencarian tanpa hasil menampilkan widget empty state yang sesuai',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art1 = _makeArticle(
          id: 'art_e1',
          title: 'Pola Makan Sehat',
          category: 'Nutrisi Sehat',
        );
        mockStore[art1.id] = art1.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        final searchField = find.byType(TextField);
        await tester.enterText(searchField, 'KataKunciTidakDitemukanXYZ');
        await tester.pumpAndSettle();

        expect(find.text('Artikel tidak ditemukan'), findsOneWidget);
        expect(find.text('Pola Makan Sehat'), findsNothing);
      },
    );

    testWidgets(
      '6. Menampilkan empty state ketika belum ada artikel yang terpublikasi',
      (tester) async {
        ArticleService.mockInstance = ArticleService.test(mockStore: {});

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Belum ada artikel edukasi'), findsOneWidget);
      },
    );

    testWidgets(
      '7. Menampilkan error state dan tombol coba lagi ketika pemanggilan service gagal',
      (tester) async {
        ArticleService.mockInstance = _ThrowingArticleService();

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gagal Memuat Artikel'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);

        final validStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'retry_1',
          title: 'Artikel Pulih Pasca Retry',
          category: 'Pencegahan',
        );
        validStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(
          mockStore: validStore,
        );

        await tester.tap(find.text('Coba Lagi'));
        await tester.pumpAndSettle();

        expect(find.text('Artikel Pulih Pasca Retry'), findsOneWidget);
        expect(find.text('Gagal Memuat Artikel'), findsNothing);
      },
    );

    testWidgets(
      '8. Mengetuk artikel pada list menavigasi ke ArticleDetailPage dengan verifikasi service',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'nav_art_1',
          title: 'Panduan Menjaga Detak Jantung Sehat',
          category: 'Pola Hidup',
          content: 'Konten detail detak jantung sehat...',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(home: ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Panduan Menjaga Detak Jantung Sehat'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticleDetailPage), findsOneWidget);
        expect(find.text('Panduan Menjaga Detak Jantung Sehat'), findsWidgets);
      },
    );
  });

  group('STAGE 3C-2.2: ArticleDetailPage Security Verification & Async States', () {
    testWidgets(
      '9. Artikel published berhasil ditampilkan setelah validasi service',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_pub_detail',
          title: 'Kiat Hidup Sehat untuk Penderita Jantung',
          category: 'Pola Hidup',
          summary: 'Ringkasan ringkas kiat hidup sehat.',
          content: 'Konten lengkap kiat hidup sehat diverifikasi resmi.',
          dateFormatted: '29 November 2026',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_pub_detail'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Kiat Hidup Sehat untuk Penderita Jantung'),
          findsOneWidget,
        );
        expect(
          find.text('Konten lengkap kiat hidup sehat diverifikasi resmi.'),
          findsOneWidget,
        );
        expect(find.text('Artikel Tidak Tersedia'), findsNothing);
      },
    );

    testWidgets('10. Artikel draft tidak dapat ditampilkan oleh pasien', (
      tester,
    ) async {
      final mockStore = <String, Map<String, dynamic>>{};
      final draftArt = _makeArticle(
        id: 'art_draft_block',
        title: 'Draf Bocoran Internal',
        category: 'Penyakit Jantung',
        status: 'draft',
        content: 'Informasi rahasia internal draft.',
      );
      mockStore[draftArt.id] = draftArt.toFirestore();
      ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

      await tester.pumpWidget(
        const MaterialApp(
          home: ArticleDetailPage(articleId: 'art_draft_block'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.text('Draf Bocoran Internal'), findsNothing);
      expect(find.text('Informasi rahasia internal draft.'), findsNothing);
    });

    testWidgets('11. Artikel archived tidak dapat ditampilkan oleh pasien', (
      tester,
    ) async {
      final mockStore = <String, Map<String, dynamic>>{};
      final archArt = _makeArticle(
        id: 'art_archived_block',
        title: 'Artikel Kedaluwarsa Lama',
        category: 'Penyakit Jantung',
        status: 'archived',
        content: 'Konten lama yang sudah ditarik dari publikasi.',
      );
      mockStore[archArt.id] = archArt.toFirestore();
      ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

      await tester.pumpWidget(
        const MaterialApp(
          home: ArticleDetailPage(articleId: 'art_archived_block'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.text('Artikel Kedaluwarsa Lama'), findsNothing);
      expect(
        find.text('Konten lama yang sudah ditarik dari publikasi.'),
        findsNothing,
      );
    });

    testWidgets(
      '12. Parameter status: published tidak dapat melewati validasi service',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final draftArt = _makeArticle(
          id: 'art_spoof_draft',
          title: 'Draft Yang Dicoba Dispoof',
          category: 'Pola Hidup',
          status: 'draft',
          content: 'Konten rahasia draft spoof.',
        );
        mockStore[draftArt.id] = draftArt.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        // Mencoba meneruskan parameter navigasi status: 'published' pada artikel draft
        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(
              articleId: 'art_spoof_draft',
              status: 'published',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Validasi service tetap menolak karena status asli di store adalah draft
        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
        expect(find.text('Draft Yang Dicoba Dispoof'), findsNothing);
      },
    );

    testWidgets(
      '13. Parameter judul dan konten palsu tidak ditampilkan ketika articleId mengarah ke artikel resmi',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final realArt = _makeArticle(
          id: 'art_real_100',
          title: 'Judul Asli Resmi Database',
          category: 'Pola Hidup',
          content: 'Konten resmi terverifikasi dari Firestore.',
        );
        mockStore[realArt.id] = realArt.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        // Mengoper judul dan konten palsu lewat constructor
        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(
              articleId: 'art_real_100',
              title: 'Judul Palsu Injeksi Navigasi',
              content: 'Konten Palsu Injeksi Navigasi',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Konten resmi yang harus ditampilkan, konten palsu diabaikan
        expect(find.text('Judul Asli Resmi Database'), findsOneWidget);
        expect(
          find.text('Konten resmi terverifikasi dari Firestore.'),
          findsOneWidget,
        );
        expect(find.text('Judul Palsu Injeksi Navigasi'), findsNothing);
        expect(find.text('Konten Palsu Injeksi Navigasi'), findsNothing);
      },
    );

    testWidgets(
      '14. articleId null atau kosong tidak dapat menampilkan konten navigasi',
      (tester) async {
        // Mengoper title & content tetapi articleId null
        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(
              articleId: null,
              title: 'Bocoran Tanpa ID',
              content: 'Konten Tanpa ID',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.text('Bocoran Tanpa ID'), findsNothing);

        // Mengoper articleId string kosong
        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(
              articleId: '   ',
              title: 'Bocoran ID Kosong',
              content: 'Konten ID Kosong',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.text('Bocoran ID Kosong'), findsNothing);
      },
    );

    testWidgets('15. Artikel tidak ditemukan menampilkan unavailable state', (
      tester,
    ) async {
      ArticleService.mockInstance = ArticleService.test(mockStore: {});

      await tester.pumpWidget(
        const MaterialApp(
          home: ArticleDetailPage(articleId: 'id_yang_tidak_pernah_ada_999'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    });

    testWidgets('16. Firestore permission-denied menampilkan error state', (
      tester,
    ) async {
      ArticleService.mockInstance = _ThrowingPermissionDeniedArticleService();

      await tester.pumpWidget(
        const MaterialApp(
          home: ArticleDetailPage(articleId: 'art_permission_denied_test'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gagal Memuat Artikel'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);
    });

    testWidgets('17. Error jaringan menampilkan error state', (tester) async {
      ArticleService.mockInstance = _ThrowingArticleService();

      await tester.pumpWidget(
        const MaterialApp(
          home: ArticleDetailPage(articleId: 'art_network_error_test'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Gagal Memuat Artikel'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Coba Lagi'), findsOneWidget);
    });

    testWidgets(
      '18. Tombol Coba Lagi memanggil ulang service dan menampilkan artikel saat pulih',
      (tester) async {
        ArticleService.mockInstance = _ThrowingArticleService();

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_retry_success_test'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gagal Memuat Artikel'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);

        // Pulihkan koneksi dengan store yang valid
        final validStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_retry_success_test',
          title: 'Artikel Berhasil Dimuat Pasca Retry',
          category: 'Pencegahan',
          content: 'Konten pulih sukses setelah tombol retry ditekan.',
        );
        validStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(
          mockStore: validStore,
        );

        await tester.tap(find.text('Coba Lagi'));
        await tester.pumpAndSettle();

        expect(
          find.text('Artikel Berhasil Dimuat Pasca Retry'),
          findsOneWidget,
        );
        expect(
          find.text('Konten pulih sukses setelah tombol retry ditekan.'),
          findsOneWidget,
        );
        expect(find.text('Gagal Memuat Artikel'), findsNothing);
      },
    );

    testWidgets(
      '19. Template edukasi khusus Penyakit Jantung Koroner tetap aktif hanya untuk ID legacy art_koroner_001',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_koroner_001',
          title: 'Mengenal Penyakit Jantung Koroner',
          category: 'Penyakit Jantung',
          content: 'Penyakit jantung koroner terjadi akibat penyempitan arteri koroner...',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_koroner_001'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mengenal Penyakit Jantung Koroner'), findsOneWidget);
        expect(
          find.text('Beban Epidemiologi PJK di Indonesia dan Global'),
          findsOneWidget,
        );
        expect(find.text('Kajian Medis • Triyono et al.'), findsOneWidget);
      },
    );

    testWidgets(
      '20. Template edukasi khusus Olahraga tetap aktif hanya untuk ID legacy art_olahraga_003',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_olahraga_003',
          title: 'Olahraga yang Baik untuk Jantung',
          category: 'Olahraga',
          content: 'Latihan olahraga aerobik teratur meningkatkan volume sekuncup...',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_olahraga_003'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Olahraga yang Baik untuk Jantung'), findsOneWidget);
        expect(
          find.text('Perubahan Gaya Hidup & Ancaman Penyakit Jantung Modern'),
          findsOneWidget,
        );
        expect(find.text('Kajian Ilmiah • Eddy Purnomo'), findsOneWidget);
      },
    );

    testWidgets(
      '20b. Artikel Firestore berjudul mengandung "koroner" merender content, authorName, dan readDuration aktual',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_2026_koroner_custom',
          title: 'Deteksi Dini Pembuluh Koroner pada Usia Muda',
          category: 'Penyakit Jantung',
          summary: 'Ringkasan skrining koroner modern dari Admin.',
          content:
              'Isi artikel koroner resmi dari Firestore.\n\nParagraf kedua panduan klinis koroner.',
          readDuration: 11,
          authorName: 'dr. Kartika Sari, Sp.JP',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_2026_koroner_custom'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Deteksi Dini Pembuluh Koroner pada Usia Muda'),
          findsOneWidget,
        );
        expect(find.text('11 menit baca'), findsOneWidget);
        expect(find.text('by dr. Kartika Sari, Sp.JP'), findsOneWidget);
        expect(
          find.text('Isi artikel koroner resmi dari Firestore.'),
          findsOneWidget,
        );
        expect(
          find.text('Paragraf kedua panduan klinis koroner.'),
          findsOneWidget,
        );
        expect(
          find.text('Beban Epidemiologi PJK di Indonesia dan Global'),
          findsNothing,
        );
        expect(find.text('Kajian Medis • Triyono et al.'), findsNothing);
      },
    );

    testWidgets(
      '20c. Artikel Firestore berjudul mengandung "olahraga" merender content, authorName, dan readDuration aktual',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_2026_olahraga_custom',
          title: 'Panduan Olahraga Ringan Pasca Pemasangan Ring',
          category: 'Olahraga',
          summary: 'Ringkasan aktivitas olahraga rehabilitasi.',
          content: 'Konten olahraga rehabilitasi resmi dari Firestore.',
          readDuration: 9,
          authorName: 'dr. Hendrawan, Sp.JP',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_2026_olahraga_custom'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Panduan Olahraga Ringan Pasca Pemasangan Ring'),
          findsOneWidget,
        );
        expect(find.text('9 menit baca'), findsOneWidget);
        expect(find.text('by dr. Hendrawan, Sp.JP'), findsOneWidget);
        expect(
          find.text('Konten olahraga rehabilitasi resmi dari Firestore.'),
          findsOneWidget,
        );
        expect(
          find.text('Perubahan Gaya Hidup & Ancaman Penyakit Jantung Modern'),
          findsNothing,
        );
        expect(find.text('Kajian Ilmiah • Eddy Purnomo'), findsNothing);
      },
    );

    testWidgets(
      '20d. Artikel Firestore berjudul mengandung "latihan" merender content, authorName, dan readDuration aktual',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'art_2026_latihan_custom',
          title: 'Program Latihan Pernapasan untuk Tekanan Darah',
          category: 'Pencegahan',
          summary: 'Ringkasan program latihan harian.',
          content: 'Konten latihan pernapasan resmi dari Firestore.',
          readDuration: 14,
          authorName: 'dr. Rina Hartono, Sp.JP',
        );
        mockStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'art_2026_latihan_custom'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Program Latihan Pernapasan untuk Tekanan Darah'),
          findsOneWidget,
        );
        expect(find.text('14 menit baca'), findsOneWidget);
        expect(find.text('by dr. Rina Hartono, Sp.JP'), findsOneWidget);
        expect(
          find.text('Konten latihan pernapasan resmi dari Firestore.'),
          findsOneWidget,
        );
        expect(
          find.text('Perubahan Gaya Hidup & Ancaman Penyakit Jantung Modern'),
          findsNothing,
        );
        expect(find.text('Kajian Ilmiah • Eddy Purnomo'), findsNothing);
      },
    );
  });

  group('STAGE 3C-2: HomePage Featured Articles Integration Tests', () {
    testWidgets(
      '21. HomePage menampilkan featured articles terpublikasi maksimal 2 artikel',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final feat1 = _makeArticle(
          id: 'feat_1',
          title: 'Featured Artikel Satu',
          category: 'Penyakit Jantung',
        );
        final feat2 = _makeArticle(
          id: 'feat_2',
          title: 'Featured Artikel Dua',
          category: 'Nutrisi Sehat',
        );
        final feat3 = _makeArticle(
          id: 'feat_3',
          title: 'Featured Artikel Tiga (Kelebihan Limit)',
          category: 'Olahraga',
        );

        mockStore[feat1.id] = feat1.toFirestore();
        mockStore[feat2.id] = feat2.toFirestore();
        mockStore[feat3.id] = feat3.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        expect(find.text('Featured Artikel Satu'), findsOneWidget);
        expect(find.text('Featured Artikel Dua'), findsOneWidget);
        expect(
          find.text('Featured Artikel Tiga (Kelebihan Limit)'),
          findsNothing,
        );
      },
    );

    testWidgets(
      '22. HomePage mengisolasi draft/archived dari daftar featured articles',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final featPub = _makeArticle(
          id: 'feat_pub_1',
          title: 'Artikel Unggulan Terpublikasi',
          category: 'Pola Hidup',
          status: 'published',
        );
        final featDraft = _makeArticle(
          id: 'feat_draft_1',
          title: 'Artikel Unggulan Draf Tersembunyi',
          category: 'Penyakit Jantung',
          status: 'draft',
        );

        mockStore[featPub.id] = featPub.toFirestore();
        mockStore[featDraft.id] = featDraft.toFirestore();

        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        expect(find.text('Artikel Unggulan Terpublikasi'), findsOneWidget);
        expect(find.text('Artikel Unggulan Draf Tersembunyi'), findsNothing);
      },
    );

    testWidgets(
      '23. HomePage menampilkan empty state ketika belum ada featured articles',
      (tester) async {
        ArticleService.mockInstance = ArticleService.test(mockStore: {});

        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        expect(find.text('Belum ada artikel pilihan'), findsOneWidget);
      },
    );

    testWidgets(
      '24. HomePage menampilkan error state & tombol Coba Lagi saat gagal memuat',
      (tester) async {
        ArticleService.mockInstance = _ThrowingArticleService();

        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        expect(find.text('Gagal memuat artikel pilihan'), findsOneWidget);

        final retryBtnFinder = find.text('Coba Lagi');
        expect(retryBtnFinder, findsOneWidget);

        final validStore = <String, Map<String, dynamic>>{};
        final art = _makeArticle(
          id: 'feat_retry_1',
          title: 'Featured Pulih Retry',
          category: 'Pencegahan',
        );
        validStore[art.id] = art.toFirestore();
        ArticleService.mockInstance = ArticleService.test(
          mockStore: validStore,
        );

        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();

        await tester.tap(retryBtnFinder);
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        expect(find.text('Featured Pulih Retry'), findsOneWidget);
        expect(find.text('Gagal memuat artikel pilihan'), findsNothing);
      },
    );

    testWidgets(
      '25. Mengetuk featured article di HomePage membuka ArticleDetailPage dengan verifikasi service',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final feat = _makeArticle(
          id: 'tap_feat_1',
          title: 'Artikel Unggulan Siap Dibaca',
          category: 'Pola Hidup',
          content: 'Konten unggulan siap dibaca.',
        );
        mockStore[feat.id] = feat.toFirestore();
        ArticleService.mockInstance = ArticleService.test(mockStore: mockStore);

        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();

        final targetFinder = find.text('Artikel Unggulan Siap Dibaca');
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();

        await tester.tap(targetFinder);
        await tester.pumpAndSettle();

        expect(find.byType(ArticleDetailPage), findsOneWidget);
        expect(find.text('Artikel Unggulan Siap Dibaca'), findsWidgets);
      },
    );

    testWidgets(
      '26. Artikel yang dihapus permanen tidak muncul di getPublishedArticles, getPublishedFeaturedArticles, getPublishedArticleById, HomePage, maupun ArtikelKesehatanPage',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final activePub = _makeArticle(
          id: 'pub_tetap_aktif',
          title: 'Artikel Aktif Pasien',
          category: 'Pola Hidup',
          status: 'published',
        );
        final toDelete = _makeArticle(
          id: 'pub_lalu_dihapus',
          title: 'Artikel Akan Dihapus Permanen',
          category: 'Penyakit Jantung',
          status: 'published',
        );
        mockStore[activePub.id] = activePub.toFirestore();
        mockStore[toDelete.id] = toDelete.toFirestore();

        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        // Arsipkan lalu hapus permanen
        await service.archiveArticle(toDelete.id);
        await service.deleteArchivedArticle(toDelete.id);

        // Verifikasi query service pasien
        final publishedList = await service.getPublishedArticles();
        final featuredList = await service.getPublishedFeaturedArticles();
        final detailFetch = await service.getPublishedArticleById(toDelete.id);

        expect(publishedList.any((a) => a.id == toDelete.id), isFalse);
        expect(featuredList.any((a) => a.id == toDelete.id), isFalse);
        expect(detailFetch, isNull);
        expect(publishedList.any((a) => a.id == activePub.id), isTrue);

        // Verifikasi UI ArtikelKesehatanPage
        await tester.pumpWidget(const MaterialApp(home: ArtikelKesehatanPage()));
        await tester.pumpAndSettle();
        expect(find.text('Artikel Aktif Pasien'), findsOneWidget);
        expect(find.text('Artikel Akan Dihapus Permanen'), findsNothing);

        // Verifikasi UI HomePage
        await tester.pumpWidget(const MaterialApp(home: HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
        expect(find.text('Artikel Aktif Pasien'), findsOneWidget);
        expect(find.text('Artikel Akan Dihapus Permanen'), findsNothing);
      },
    );

    testWidgets(
      '27. ArticleDetailPage menampilkan unavailable state untuk ID artikel yang sudah dihapus permanen',
      (tester) async {
        final mockStore = <String, Map<String, dynamic>>{};
        final archivedToDelete = _makeArticle(
          id: 'detail_deleted_001',
          title: 'Artikel Detail Terhapus',
          category: 'Pencegahan',
          status: 'archived',
        );
        mockStore[archivedToDelete.id] = archivedToDelete.toFirestore();

        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;
        await service.deleteArchivedArticle(archivedToDelete.id);

        await tester.pumpWidget(
          const MaterialApp(
            home: ArticleDetailPage(articleId: 'detail_deleted_001'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.text('Artikel Detail Terhapus'), findsNothing);
      },
    );
  });
}
