import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/article_management_screen.dart';
import 'package:heartcare/pages/admin/widgets/article_card_item.dart';
import 'package:heartcare/pages/admin/widgets/custom_confirmation_dialog.dart';
import 'package:heartcare/pages/admin/widgets/search_and_filter_bar.dart';
import 'package:heartcare/services/article_service.dart';

import 'helpers/mock_firebase.dart';

Map<String, dynamic> _rawArticleDoc({
  required String title,
  String category = 'Penyakit Jantung',
  String summary = 'Ringkasan klinis artikel edukasi jantung.',
  String content = 'Konten lengkap artikel edukasi kardiovaskular.',
  int readDuration = 5,
  required String status,
  String authorName = 'dr. Author Resmi, Sp.JP',
  String authorUid = 'uid_author_resmi',
  String dateFormatted = '20 Oktober 2026',
  required DateTime createdAt,
  DateTime? publishedAt,
  DateTime? updatedAt,
}) {
  return {
    'title': title,
    'category': category,
    'summary': summary,
    'content': content,
    'imageUrl': '',
    'readDuration': readDuration,
    'status': status,
    'authorName': authorName,
    'authorUid': authorUid,
    'dateFormatted': dateFormatted,
    'createdAt': Timestamp.fromDate(createdAt),
    'publishedAt': publishedAt != null
        ? Timestamp.fromDate(publishedAt)
        : null,
    'updatedAt': Timestamp.fromDate(updatedAt ?? createdAt),
  };
}

class _SpyArticleService implements ArticleService {
  final ArticleService _delegate;
  final Completer<void>? deleteGate;
  int deleteCallCount = 0;
  final List<String> deletedIds = [];

  _SpyArticleService(this._delegate, {this.deleteGate});

  @override
  bool get isWriteEnabled => _delegate.isWriteEnabled;

  @override
  Map<String, Map<String, dynamic>>? get mockStore => _delegate.mockStore;

  @override
  FirebaseFirestore? get firestore => _delegate.firestore;

  @override
  Future<List<AdminArticleModel>> getAllArticlesForAdmin({
    String? status,
    String? searchQuery,
  }) => _delegate.getAllArticlesForAdmin(
    status: status,
    searchQuery: searchQuery,
  );

  @override
  Future<void> deleteArchivedArticle(String id) async {
    deleteCallCount++;
    deletedIds.add(id);
    if (deleteGate != null && !deleteGate!.isCompleted) {
      await deleteGate!.future;
    }
    await _delegate.deleteArchivedArticle(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  tearDown(() {
    ArticleService.mockInstance = null;
  });

  Widget buildTestable(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: child,
    );
  }

  group('STAGE 3C-3.4.1: Admin Permanent Article Deletion', () {
    testWidgets(
      '1-3. Tombol Hapus tidak tampil untuk draft/published dan hanya tampil untuk archived jika callback tersedia',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_del_draft': _rawArticleDoc(
            title: 'Artikel Draf Delete',
            status: 'draft',
            createdAt: now,
            updatedAt: now.add(const Duration(minutes: 3)),
          ),
          'art_del_pub': _rawArticleDoc(
            title: 'Artikel Published Delete',
            status: 'published',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 2)),
          ),
          'art_del_arc': _rawArticleDoc(
            title: 'Artikel Archived Delete',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 1)),
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        final draftCard = find.ancestor(
          of: find.text('Artikel Draf Delete'),
          matching: find.byType(ArticleCardItem),
        );
        final pubCard = find.ancestor(
          of: find.text('Artikel Published Delete'),
          matching: find.byType(ArticleCardItem),
        );
        final arcCard = find.ancestor(
          of: find.text('Artikel Archived Delete'),
          matching: find.byType(ArticleCardItem),
        );

        // 1. Draft tidak menampilkan Hapus
        expect(
          find.descendant(of: draftCard, matching: find.text('Hapus')),
          findsNothing,
        );
        // 2. Published tidak menampilkan Hapus
        expect(
          find.descendant(of: pubCard, matching: find.text('Hapus')),
          findsNothing,
        );
        // 3. Archived menampilkan Hapus
        expect(
          find.descendant(of: arcCard, matching: find.text('Hapus')),
          findsOneWidget,
        );

        // Verifikasi tambahan ArticleCardItem: archived dengan onDelete: null tidak menampilkan Hapus
        final archivedModel = AdminArticleModel.fromMap(
          mockStore['art_del_arc']!,
          id: 'art_del_arc',
        );
        await tester.pumpWidget(
          buildTestable(
            Scaffold(
              body: ArticleCardItem(
                article: archivedModel,
                onPreview: () {},
                onEdit: () {},
                onArchive: () {},
                onDelete: null,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Hapus'), findsNothing);
      },
    );

    testWidgets(
      '4-6. Menekan Hapus membuka dialog konfirmasi permanen, dan Batal tidak memanggil service maupun mengubah store',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_cancel_arc': _rawArticleDoc(
            title: 'Artikel Batal Hapus',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
          ),
        };
        final snapshotBefore = Map<String, dynamic>.from(
          mockStore['art_cancel_arc']!,
        );
        final spyService = _SpyArticleService(
          ArticleService.test(isWriteEnabled: true, mockStore: mockStore),
        );
        ArticleService.mockInstance = spyService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();

        // 4 & 5. Dialog konfirmasi muncul dengan peringatan penghapusan permanen
        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        expect(find.text('Hapus Permanen Artikel'), findsOneWidget);
        expect(
          find.textContaining('Artikel "Artikel Batal Hapus"'),
          findsOneWidget,
        );
        expect(find.textContaining('permanen'), findsWidgets);
        expect(find.textContaining('tidak dapat dibatalkan'), findsOneWidget);
        expect(find.text('Ya, Hapus Permanen'), findsOneWidget);
        expect(find.text('Batal'), findsOneWidget);

        // Tap barrier tidak menutup dialog (barrierDismissible: false)
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(CustomConfirmationDialog), findsOneWidget);

        // 6. Menekan Batal tidak memanggil service & store tetap utuh
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsNothing);
        expect(spyService.deleteCallCount, 0);
        expect(mockStore.containsKey('art_cancel_arc'), isTrue);
        expect(mockStore['art_cancel_arc'], equals(snapshotBefore));
        expect(find.text('Artikel Batal Hapus'), findsOneWidget);
      },
    );

    testWidgets(
      '7-9. Konfirmasi menghapus artikel archived dengan ID tepat, menghilangkannya dari katalog Admin, dan memperbarui hitungan filter',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_keep_pub': _rawArticleDoc(
            title: 'Artikel Published Tetap Ada',
            status: 'published',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 2)),
          ),
          'art_target_arc': _rawArticleDoc(
            title: 'Artikel Archived Akan Dihapus',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 1)),
          ),
        };
        final spyService = _SpyArticleService(
          ArticleService.test(isWriteEnabled: true, mockStore: mockStore),
        );
        ArticleService.mockInstance = spyService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Hitungan filter awal: Semua=2, Diterbitkan=1, Draf=0, Diarsipkan=1
        var filterBar = tester.widget<SearchAndFilterBar>(
          find.byType(SearchAndFilterBar),
        );
        expect(filterBar.filterCounts, {
          'Semua': 2,
          'Diterbitkan': 1,
          'Draf': 0,
          'Diarsipkan': 1,
        });

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ya, Hapus Permanen'));
        await tester.pumpAndSettle();

        // 7. Service dipanggil tepat dengan ID target dan terhapus dari mockStore
        expect(spyService.deleteCallCount, 1);
        expect(spyService.deletedIds, ['art_target_arc']);
        expect(mockStore.containsKey('art_target_arc'), isFalse);
        expect(mockStore.containsKey('art_keep_pub'), isTrue);

        // 8. Artikel hilang dari katalog Admin dan snackbar sukses tampil
        expect(find.text('Artikel Archived Akan Dihapus'), findsNothing);
        expect(find.text('Artikel Published Tetap Ada'), findsOneWidget);
        expect(find.textContaining('telah dihapus permanen'), findsOneWidget);

        // 9. Hitungan filter katalog diperbarui: Semua=1, Diarsipkan=0
        filterBar = tester.widget<SearchAndFilterBar>(
          find.byType(SearchAndFilterBar),
        );
        expect(filterBar.filterCounts, {
          'Semua': 1,
          'Diterbitkan': 1,
          'Draf': 0,
          'Diarsipkan': 0,
        });
      },
    );

    testWidgets(
      '10-11. Write guard OFF menyebabkan operasi gagal tanpa mengubah store dan tanpa notifikasi sukses',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_guard_arc': _rawArticleDoc(
            title: 'Artikel Terkunci Guard',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
          ),
        };
        final snapshotBefore = Map<String, dynamic>.from(
          mockStore['art_guard_arc']!,
        );
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ya, Hapus Permanen'));
        await tester.pumpAndSettle();

        // 10. Store dan katalog tetap utuh
        expect(mockStore.containsKey('art_guard_arc'), isTrue);
        expect(mockStore['art_guard_arc'], equals(snapshotBefore));
        expect(find.text('Artikel Terkunci Guard'), findsOneWidget);

        // 11. Menampilkan notifikasi error jujur, bukan notifikasi sukses
        expect(find.textContaining('Gagal menghapus artikel'), findsOneWidget);
        expect(find.textContaining('telah dihapus permanen'), findsNothing);
      },
    );

    testWidgets(
      '12. Defensive guard _handleDelete menolak pemanggilan Delete untuk artikel non-archived tanpa dialog maupun perubahan store',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_def_draft': _rawArticleDoc(
            title: 'Draft Guard Delete',
            status: 'draft',
            createdAt: now,
          ),
          'art_def_pub': _rawArticleDoc(
            title: 'Published Guard Delete',
            status: 'published',
            createdAt: now,
            publishedAt: now,
          ),
        };
        final draftBefore = Map<String, dynamic>.from(
          mockStore['art_def_draft']!,
        );
        final pubBefore = Map<String, dynamic>.from(mockStore['art_def_pub']!);

        final spyService = _SpyArticleService(
          ArticleService.test(isWriteEnabled: true, mockStore: mockStore),
        );
        ArticleService.mockInstance = spyService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Trigger callback onDelete pada kartu draft & published secara langsung
        final draftCard = find.ancestor(
          of: find.text('Draft Guard Delete'),
          matching: find.byType(ArticleCardItem),
        );
        final pubCard = find.ancestor(
          of: find.text('Published Guard Delete'),
          matching: find.byType(ArticleCardItem),
        );

        tester.widget<ArticleCardItem>(draftCard).onDelete!.call();
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsNothing);
        expect(
          find.textContaining('Hanya artikel berstatus diarsipkan'),
          findsOneWidget,
        );

        tester.widget<ArticleCardItem>(pubCard).onDelete!.call();
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsNothing);
        expect(spyService.deleteCallCount, 0);
        expect(mockStore['art_def_draft'], equals(draftBefore));
        expect(mockStore['art_def_pub'], equals(pubBefore));
      },
    );

    testWidgets(
      '13. Double-tap dan pemanggilan berulang selama proses hapus berlangsung tidak menjalankan penghapusan dua kali',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_double_arc': _rawArticleDoc(
            title: 'Artikel Double Tap',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
          ),
        };
        final gate = Completer<void>();
        final spyService = _SpyArticleService(
          ArticleService.test(isWriteEnabled: true, mockStore: mockStore),
          deleteGate: gate,
        );
        ArticleService.mockInstance = spyService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        final cardWidget = tester.widget<ArticleCardItem>(
          find.byType(ArticleCardItem),
        );

        // Simulasikan dua trigger cepat sebelum dialog sempat selesai
        cardWidget.onDelete!.call();
        cardWidget.onDelete!.call();
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Hapus Permanen'));
        await tester.pump();

        // Trigger ulang ketika Future deleteArchivedArticle masih pending
        cardWidget.onDelete!.call();
        await tester.pump();

        expect(spyService.deleteCallCount, 1);

        gate.complete();
        await tester.pumpAndSettle();

        expect(spyService.deleteCallCount, 1);
        expect(mockStore.containsKey('art_double_arc'), isFalse);
      },
    );

    testWidgets(
      '14. Widget yang sudah dispose saat operasi penghapusan asynchronous tidak memicu error setState after dispose',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_dispose_arc': _rawArticleDoc(
            title: 'Artikel Dispose Safe',
            status: 'archived',
            createdAt: now,
            publishedAt: now,
          ),
        };
        final gate = Completer<void>();
        final spyService = _SpyArticleService(
          ArticleService.test(isWriteEnabled: true, mockStore: mockStore),
          deleteGate: gate,
        );
        ArticleService.mockInstance = spyService;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ya, Hapus Permanen'));
        await tester.pump();

        // Dispose halaman sebelum operasi async selesai
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        gate.complete();
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(mockStore.containsKey('art_dispose_arc'), isFalse);
      },
    );
  });
}
