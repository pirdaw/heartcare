import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/data/admin_mock_repository.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/admin_overview_screen.dart';
import 'package:heartcare/pages/admin/screens/article_management_screen.dart';
import 'package:heartcare/pages/admin/screens/article_preview_page.dart';
import 'package:heartcare/pages/admin/screens/create_article_page.dart';
import 'package:heartcare/pages/admin/screens/edit_article_page.dart';
import 'package:heartcare/pages/admin/widgets/article_card_item.dart';
import 'package:heartcare/pages/admin/widgets/custom_confirmation_dialog.dart';
import 'package:heartcare/services/article_service.dart';

import 'helpers/mock_firebase.dart';

class _DelayedArticleService implements ArticleService {
  final Completer<List<AdminArticleModel>> completer =
      Completer<List<AdminArticleModel>>();

  @override
  bool get isWriteEnabled => false;

  @override
  Future<List<AdminArticleModel>> getAllArticlesForAdmin({
    String? status,
    String? searchQuery,
  }) {
    return completer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingArticleService implements ArticleService {
  int callCount = 0;
  bool shouldFail = true;
  final List<AdminArticleModel> fallbackArticles;

  _FailingArticleService({required this.fallbackArticles});

  @override
  bool get isWriteEnabled => false;

  @override
  Future<List<AdminArticleModel>> getAllArticlesForAdmin({
    String? status,
    String? searchQuery,
  }) async {
    callCount++;
    if (shouldFail) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Koneksi ke Firestore bermasalah, silakan coba lagi.',
      );
    }
    return fallbackArticles;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TrackingArticleService implements ArticleService {
  final List<AdminArticleModel> articles;
  final List<String> calledMethods = [];

  _TrackingArticleService(this.articles);

  @override
  bool get isWriteEnabled => false;

  @override
  Future<List<AdminArticleModel>> getAllArticlesForAdmin({
    String? status,
    String? searchQuery,
  }) async {
    calledMethods.add('getAllArticlesForAdmin');
    return articles;
  }

  @override
  Future<List<AdminArticleModel>> getPublishedArticles({
    String? category,
    String? searchQuery,
    int? limit,
  }) async {
    calledMethods.add('getPublishedArticles');
    return const [];
  }

  @override
  Future<AdminArticleModel?> getArticleById(String id) async {
    calledMethods.add('getArticleById');
    for (final art in articles) {
      if (art.id == id) return art;
    }
    return null;
  }

  @override
  Future<AdminArticleModel?> getPublishedArticleById(String id) async {
    calledMethods.add('getPublishedArticleById');
    return null;
  }

  @override
  Future<void> createArticle(AdminArticleModel article) async {
    calledMethods.add('createArticle');
  }

  @override
  Future<void> updateArticle(AdminArticleModel article) async {
    calledMethods.add('updateArticle');
  }

  @override
  Future<void> publishArticle(String id) async {
    calledMethods.add('publishArticle');
  }

  @override
  Future<void> archiveArticle(String id) async {
    calledMethods.add('archiveArticle');
  }

  @override
  Future<void> deleteArchivedArticle(String id) async {
    calledMethods.add('deleteArchivedArticle');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calledMethods.add(invocation.memberName.toString());
    return super.noSuchMethod(invocation);
  }
}

AdminArticleModel _makeAdminArticle({
  required String id,
  required String title,
  required String category,
  required String status,
  String summary = 'Ringkasan artikel kesehatan kardiovaskular.',
  String content = 'Uraian lengkap artikel edukasi kardiovaskular.',
  int readDuration = 5,
  String imageUrl = '',
  String dateFormatted = '29 November 2026',
}) {
  final now = DateTime(2026, 11, 29);
  return AdminArticleModel(
    id: id,
    title: title,
    category: category,
    summary: summary,
    content: content,
    readDuration: readDuration,
    status: status,
    imageUrl: imageUrl,
    dateFormatted: dateFormatted,
    authorName: 'Tim Medis HeartCare',
    authorUid: 'admin_test_uid',
    createdAt: now,
    publishedAt: status == 'published' ? now : null,
    updatedAt: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() {
    AdminMockRepository.instance.reset();
  });

  tearDown(() {
    ArticleService.mockInstance = null;
    AdminMockRepository.instance.reset();
  });

  Widget buildTestable(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: child,
    );
  }

  group('STAGE 3C-3.1: Admin Article Catalog Read Integration', () {
    testWidgets(
      '1. Loading state menampilkan indikator putar dan teks edukasi',
      (tester) async {
        final delayedService = _DelayedArticleService();
        addTearDown(() {
          if (!delayedService.completer.isCompleted) {
            delayedService.completer.complete(const []);
          }
        });
        ArticleService.mockInstance = delayedService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('Memuat katalog artikel edukasi...'), findsOneWidget);
        expect(find.text('Memuat data artikel...'), findsOneWidget);

        delayedService.completer.complete(const []);
        await tester.pumpAndSettle();

        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Belum Ada Artikel'), findsOneWidget);
      },
    );

    testWidgets(
      '2. Daftar artikel berhasil dimuat dan menampilkan filter counts',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final articles = [
          _makeAdminArticle(
            id: 'art_pub_1',
            title: 'Pencegahan Aritmia Jantung',
            category: 'Penyakit Jantung',
            status: 'published',
          ),
          _makeAdminArticle(
            id: 'art_pub_2',
            title: 'Pola Makan Rendah Garam',
            category: 'Nutrisi Sehat',
            status: 'published',
          ),
          _makeAdminArticle(
            id: 'art_draft_1',
            title: 'Draf Panduan Tensi 2027',
            category: 'Pencegahan',
            status: 'draft',
          ),
          _makeAdminArticle(
            id: 'art_arc_1',
            title: 'Arsip Protokol Lama',
            category: 'Pola Hidup',
            status: 'archived',
          ),
        ];

        final trackingService = _TrackingArticleService(articles);
        ArticleService.mockInstance = trackingService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        expect(
          trackingService.calledMethods,
          equals(['getAllArticlesForAdmin']),
        );

        // Header info
        expect(find.text('Katalog Artikel Edukasi'), findsOneWidget);
        expect(find.text('2 artikel aktif dibaca pasien'), findsOneWidget);

        // Card items
        expect(find.byType(ArticleCardItem), findsNWidgets(4));
        expect(find.text('Pencegahan Aritmia Jantung'), findsOneWidget);
        expect(find.text('Pola Makan Rendah Garam'), findsOneWidget);
        expect(find.text('Draf Panduan Tensi 2027'), findsOneWidget);
        expect(find.text('Arsip Protokol Lama'), findsOneWidget);

        // Filter chips & counts
        expect(
          find.descendant(
            of: find.widgetWithText(FilterChip, 'Semua'),
            matching: find.text('4'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.widgetWithText(FilterChip, 'Diterbitkan'),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.widgetWithText(FilterChip, 'Draf'),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.widgetWithText(FilterChip, 'Diarsipkan'),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('3. Filter tab memfilter daftar artikel sesuai status', (
      tester,
    ) async {
      final articles = [
        _makeAdminArticle(
          id: 'art_pub_1',
          title: 'Artikel Diterbitkan 1',
          category: 'Penyakit Jantung',
          status: 'published',
        ),
        _makeAdminArticle(
          id: 'art_draft_1',
          title: 'Artikel Draf Internal',
          category: 'Pola Hidup',
          status: 'draft',
        ),
        _makeAdminArticle(
          id: 'art_arc_1',
          title: 'Artikel Telah Diarsipkan',
          category: 'Pencegahan',
          status: 'archived',
        ),
      ];

      ArticleService.mockInstance = _TrackingArticleService(articles);

      await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
      await tester.pumpAndSettle();

      // Tab Diterbitkan
      final publishedChip = find.widgetWithText(FilterChip, 'Diterbitkan');
      await tester.ensureVisible(publishedChip);
      await tester.tap(publishedChip);
      await tester.pumpAndSettle();

      expect(find.text('Artikel Diterbitkan 1'), findsOneWidget);
      expect(find.text('Artikel Draf Internal'), findsNothing);
      expect(find.text('Artikel Telah Diarsipkan'), findsNothing);

      // Tab Draf
      final draftChip = find.widgetWithText(FilterChip, 'Draf');
      await tester.ensureVisible(draftChip);
      await tester.tap(draftChip);
      await tester.pumpAndSettle();

      expect(find.text('Artikel Diterbitkan 1'), findsNothing);
      expect(find.text('Artikel Draf Internal'), findsOneWidget);
      expect(find.text('Artikel Telah Diarsipkan'), findsNothing);

      // Tab Diarsipkan
      final archivedChip = find.widgetWithText(FilterChip, 'Diarsipkan');
      await tester.ensureVisible(archivedChip);
      await tester.tap(archivedChip);
      await tester.pumpAndSettle();

      expect(find.text('Artikel Diterbitkan 1'), findsNothing);
      expect(find.text('Artikel Draf Internal'), findsNothing);
      expect(find.text('Artikel Telah Diarsipkan'), findsOneWidget);

      // Tab Semua
      final allChip = find.widgetWithText(FilterChip, 'Semua');
      await tester.ensureVisible(allChip);
      await tester.tap(allChip);
      await tester.pumpAndSettle();

      expect(find.text('Artikel Diterbitkan 1'), findsOneWidget);
      expect(find.text('Artikel Draf Internal'), findsOneWidget);
      expect(find.text('Artikel Telah Diarsipkan'), findsOneWidget);
    });

    testWidgets(
      '4. Pencarian artikel menyaring judul, kategori, dan ringkasan',
      (tester) async {
        final articles = [
          _makeAdminArticle(
            id: 'art_1',
            title: 'Hipertensi dan Gagal Ginjal',
            category: 'Penyakit Jantung',
            status: 'published',
            summary: 'Keterkaitan tekanan darah tinggi dengan fungsi ekskresi.',
          ),
          _makeAdminArticle(
            id: 'art_2',
            title: 'Manfaat Aerobik untuk Miokard',
            category: 'Olahraga',
            status: 'published',
            summary: 'Latihan denyut jantung terukur 30 menit.',
          ),
        ];

        ArticleService.mockInstance = _TrackingArticleService(articles);

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Cari berdasarkan judul: 'Hipertensi'
        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'Hipertensi');
        await tester.pumpAndSettle();

        expect(find.text('Hipertensi dan Gagal Ginjal'), findsOneWidget);
        expect(find.text('Manfaat Aerobik untuk Miokard'), findsNothing);

        // Cari berdasarkan ringkasan: 'Miokard'
        await tester.enterText(searchField, 'Miokard');
        await tester.pumpAndSettle();

        expect(find.text('Hipertensi dan Gagal Ginjal'), findsNothing);
        expect(find.text('Manfaat Aerobik untuk Miokard'), findsOneWidget);

        // Bersihkan teks pencarian
        await tester.enterText(searchField, '');
        await tester.pumpAndSettle();

        expect(find.text('Hipertensi dan Gagal Ginjal'), findsOneWidget);
        expect(find.text('Manfaat Aerobik untuk Miokard'), findsOneWidget);
      },
    );

    testWidgets('5. Empty state saat katalog kosong sama sekali', (
      tester,
    ) async {
      ArticleService.mockInstance = _TrackingArticleService(const []);

      await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Belum Ada Artikel'), findsOneWidget);
      expect(
        find.text(
          'Mulai susun dan terbitkan artikel edukasi kesehatan jantung.',
        ),
        findsOneWidget,
      );
      expect(find.text('Tulis Artikel Pertama'), findsOneWidget);

      // Pastikan data dummy AdminMockRepository tidak ditampilkan sebagai data Firestore
      expect(
        find.text(
          'Mengenal Penyakit Jantung Koroner: Gejala & Pencegahan Dini',
        ),
        findsNothing,
      );

      // Menekan tombol 'Tulis Artikel Pertama' membuka CreateArticlePage
      await tester.tap(find.text('Tulis Artikel Pertama'));
      await tester.pumpAndSettle();

      expect(find.byType(CreateArticlePage), findsOneWidget);
    });

    testWidgets('6. Empty state saat pencarian atau filter tab tidak cocok', (
      tester,
    ) async {
      final articles = [
        _makeAdminArticle(
          id: 'art_1',
          title: 'Olahraga Jantung',
          category: 'Olahraga',
          status: 'published',
        ),
      ];

      ArticleService.mockInstance = _TrackingArticleService(articles);

      await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
      await tester.pumpAndSettle();

      // Cari teks yang tidak ada
      final searchField = find.byType(TextField).first;
      await tester.enterText(
        searchField,
        'KataKunciYangPastiTidakAdaDiDatabase',
      );
      await tester.pumpAndSettle();

      expect(find.text('Tidak Ada Artikel Ditemukan'), findsOneWidget);
      expect(
        find.text('Sesuaikan kata kunci pencarian atau filter tab.'),
        findsOneWidget,
      );
      expect(find.text('Reset Filter'), findsOneWidget);

      // Tekan Reset Filter
      await tester.tap(find.text('Reset Filter'));
      await tester.pumpAndSettle();

      expect(find.text('Olahraga Jantung'), findsOneWidget);
    });

    testWidgets('7. Error state menampilkan pesan error dan tombol Coba Lagi', (
      tester,
    ) async {
      final failingService = _FailingArticleService(
        fallbackArticles: [
          _makeAdminArticle(
            id: 'art_recovery_1',
            title: 'Artikel Berhasil Pulih',
            category: 'Penyakit Jantung',
            status: 'published',
          ),
        ],
      );
      ArticleService.mockInstance = failingService;

      await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Gagal Memuat Katalog Artikel'), findsOneWidget);
      expect(
        find.textContaining('Koneksi ke Firestore bermasalah'),
        findsOneWidget,
      );
      expect(find.text('Coba Lagi'), findsOneWidget);

      // Perbaiki kondisi kegagalan dan tekan Coba Lagi
      failingService.shouldFail = false;
      await tester.tap(find.text('Coba Lagi'));
      await tester.pumpAndSettle();

      expect(find.text('Gagal Memuat Katalog Artikel'), findsNothing);
      expect(find.text('Artikel Berhasil Pulih'), findsOneWidget);
      expect(failingService.callCount, 2);
    });

    testWidgets('8. Navigasi Pratinjau dan Edit bekerja dari kartu artikel', (
      tester,
    ) async {
      final articles = [
        _makeAdminArticle(
          id: 'art_nav_1',
          title: 'Navigasi Uji Coba',
          category: 'Penyakit Jantung',
          status: 'published',
        ),
      ];

      ArticleService.mockInstance = _TrackingArticleService(articles);

      await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
      await tester.pumpAndSettle();

      // Buka Pratinjau
      await tester.tap(find.text('Pratinjau'));
      await tester.pumpAndSettle();

      expect(find.byType(ArticlePreviewPage), findsOneWidget);
      expect(find.text('Mode Pratinjau Administrator'), findsOneWidget);

      // Kembali
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(ArticlePreviewPage), findsNothing);

      // Buka Edit
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      expect(find.byType(EditArticlePage), findsOneWidget);
      expect(find.text('Edit Artikel Edukasi'), findsOneWidget);

      // Kembali
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(EditArticlePage), findsNothing);
    });

    testWidgets(
      '9. Tombol Arsipkan memicu konfirmasi, ditahan write guard OFF tanpa mengubah status atau mock repository',
      (tester) async {
        final article = _makeAdminArticle(
          id: 'art_koroner_001',
          title: 'Artikel Read-Only Katalog',
          category: 'Penyakit Jantung',
          status: 'published',
        );

        final mockStore = <String, Map<String, dynamic>>{
          article.id: article.toFirestore(),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        final initialMockArticleStatus = AdminMockRepository.instance.articles
            .firstWhere((a) => a.id == 'art_koroner_001')
            .status;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Arsipkan'), findsOneWidget);

        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Gagal mengarsipkan artikel'),
          findsOneWidget,
        );

        // Status artikel tidak berubah di UI, mockStore, maupun di AdminMockRepository
        expect(find.text('Arsipkan'), findsOneWidget);
        expect(find.text('1 artikel aktif dibaca pasien'), findsOneWidget);
        expect(mockStore['art_koroner_001']!['status'], 'published');
        expect(
          AdminMockRepository.instance.articles
              .firstWhere((a) => a.id == 'art_koroner_001')
              .status,
          initialMockArticleStatus,
        );
      },
    );

    testWidgets(
      '10. Tidak ada akses endpoint pasien atau tulis, serta write guard produksi tetap false',
      (tester) async {
        final trackingService = _TrackingArticleService([
          _makeAdminArticle(
            id: 'art_guard_1',
            title: 'Uji Isolasi Endpoint',
            category: 'Pencegahan',
            status: 'draft',
          ),
        ]);
        ArticleService.mockInstance = trackingService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        expect(
          trackingService.calledMethods,
          isNot(contains('getPublishedArticles')),
        );
        expect(
          trackingService.calledMethods,
          isNot(contains('getPublishedArticleById')),
        );
        expect(trackingService.calledMethods, isNot(contains('createArticle')));
        expect(trackingService.calledMethods, isNot(contains('updateArticle')));
        expect(
          trackingService.calledMethods,
          isNot(contains('archiveArticle')),
        );

        ArticleService.mockInstance = null;
        expect(ArticleService.instance.isWriteEnabled, isTrue);
      },
    );
  });

  group('STAGE 3C-3.1: AdminOverviewScreen Article Read & Error Handling', () {
    testWidgets(
      '11. AdminOverviewScreen menampilkan artikel dari ArticleService tanpa reload berlebih saat rebuild',
      (tester) async {
        final trackingService = _TrackingArticleService([
          _makeAdminArticle(
            id: 'ov_1',
            title: 'Artikel Overview Aktif',
            category: 'Penyakit Jantung',
            status: 'published',
            readDuration: 6,
          ),
        ]);
        ArticleService.mockInstance = trackingService;

        var tick = 0;
        late StateSetter outerSetState;

        await tester.pumpWidget(
          buildTestable(
            Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  outerSetState = setState;
                  return AdminOverviewScreen(
                    key: ValueKey('overview_$tick'),
                    onNavigateToDoctors: () {},
                    onNavigateToArticles: () {},
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Overview Aktif'), findsOneWidget);
        expect(find.text('Penyakit Jantung • 6 mnt baca'), findsOneWidget);
        expect(find.text('Dari 1 Konten'), findsOneWidget);
        expect(trackingService.calledMethods.length, 1);

        // Rebuild parent tanpa mengganti key -> didUpdateWidget tidak memicu fetch ulang
        outerSetState(() {});
        await tester.pumpAndSettle();
        expect(trackingService.calledMethods.length, 1);
      },
    );

    testWidgets(
      '12. AdminOverviewScreen membedakan state error dari kosong dan mendukung retry',
      (tester) async {
        final failingService = _FailingArticleService(
          fallbackArticles: [
            _makeAdminArticle(
              id: 'ov_rec_1',
              title: 'Artikel Overview Pulih',
              category: 'Pencegahan',
              status: 'published',
              readDuration: 4,
            ),
          ],
        );
        ArticleService.mockInstance = failingService;

        await tester.pumpWidget(
          buildTestable(
            Scaffold(
              body: AdminOverviewScreen(
                onNavigateToDoctors: () {},
                onNavigateToArticles: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // State error ditampilkan dengan jelas (bukan state kosong)
        expect(find.text('Gagal memuat daftar artikel'), findsOneWidget);
        expect(find.text('Gagal memuat data'), findsOneWidget);
        expect(
          find.text('Belum ada artikel edukasi terdaftar di katalog.'),
          findsNothing,
        );
        expect(find.text('Coba Lagi'), findsOneWidget);

        // Retry setelah error
        failingService.shouldFail = false;
        final retryButton = find.text('Coba Lagi');
        await tester.ensureVisible(retryButton);
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        expect(find.text('Gagal memuat daftar artikel'), findsNothing);
        expect(find.text('Artikel Overview Pulih'), findsOneWidget);
        expect(find.text('Dari 1 Konten'), findsOneWidget);
        expect(failingService.callCount, 2);
      },
    );

    testWidgets(
      '13. AdminOverviewScreen menampilkan empty state khusus saat katalog benar-benar kosong',
      (tester) async {
        ArticleService.mockInstance = _TrackingArticleService(const []);

        await tester.pumpWidget(
          buildTestable(
            Scaffold(
              body: AdminOverviewScreen(
                onNavigateToDoctors: () {},
                onNavigateToArticles: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Belum ada artikel edukasi terdaftar di katalog.'),
          findsOneWidget,
        );
        expect(find.text('Dari 0 Konten'), findsOneWidget);
        expect(find.text('Gagal memuat daftar artikel'), findsNothing);
      },
    );
  });
}
