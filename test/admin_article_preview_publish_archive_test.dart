import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/article_management_screen.dart';
import 'package:heartcare/pages/admin/screens/article_preview_page.dart';
import 'package:heartcare/pages/admin/widgets/article_card_item.dart';
import 'package:heartcare/pages/admin/widgets/custom_confirmation_dialog.dart';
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

  group('STAGE 3C-3.3: Admin Article Preview', () {
    testWidgets(
      '1. Preview draft menampilkan data aktual & status Draf, tanpa mengubah status/metadata atau auto-publish',
      (tester) async {
        final created = DateTime(2026, 10, 20, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_prev_draft': _rawArticleDoc(
            title: 'Draf Pratinjau Aritmia',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Pratinjau'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticlePreviewPage), findsOneWidget);
        expect(find.text('Mode Pratinjau Administrator'), findsOneWidget);
        expect(find.text('Draf Pratinjau Aritmia'), findsOneWidget);
        expect(find.text('Draf'), findsOneWidget);
        expect(find.text('dr. Author Resmi, Sp.JP'), findsOneWidget);

        // Tutup preview tanpa menekan Terbitkan -> data tidak boleh berubah
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();

        expect(find.byType(ArticlePreviewPage), findsNothing);
        expect(mockStore['art_prev_draft']!['status'], 'draft');
        expect(mockStore['art_prev_draft']!['publishedAt'], isNull);
        expect(
          (mockStore['art_prev_draft']!['updatedAt'] as Timestamp).toDate(),
          created,
        );

        // Pasien tidak dapat membaca artikel draft
        expect(await service.getPublishedArticles(), isEmpty);
        expect(await service.getPublishedArticleById('art_prev_draft'), isNull);
      },
    );

    testWidgets(
      '2. Preview published menampilkan data aktual & status Diterbitkan tanpa tombol Terbitkan dan tanpa mutasi data',
      (tester) async {
        final created = DateTime(2026, 9, 1, 9, 0);
        final published = DateTime(2026, 9, 5, 11, 30);
        final mockStore = <String, Map<String, dynamic>>{
          'art_prev_pub': _rawArticleDoc(
            title: 'Artikel Terbit Hipertensi',
            status: 'published',
            createdAt: created,
            publishedAt: published,
            updatedAt: published,
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Pratinjau'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticlePreviewPage), findsOneWidget);
        expect(find.text('Artikel Terbit Hipertensi'), findsOneWidget);
        expect(find.text('Diterbitkan'), findsOneWidget);
        // Artikel published tidak boleh memunculkan tombol Terbitkan di preview
        expect(find.text('Terbitkan'), findsNothing);

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();

        expect(mockStore['art_prev_pub']!['status'], 'published');
        expect(
          (mockStore['art_prev_pub']!['publishedAt'] as Timestamp).toDate(),
          published,
        );
        expect(
          (mockStore['art_prev_pub']!['updatedAt'] as Timestamp).toDate(),
          published,
        );
      },
    );
  });

  group('STAGE 3C-3.3: Admin Article Publish Integration', () {
    testWidgets(
      '3. Publish draft melalui katalog berhasil via ArticleService.publishArticle dan mengisi publishedAt',
      (tester) async {
        final created = DateTime(2026, 10, 1, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_pub_flow_1': _rawArticleDoc(
            title: 'Draf Siap Terbit',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        final beforePublish = DateTime.now();

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Sebelum publish: pasien tidak bisa baca
        expect(await service.getPublishedArticles(), isEmpty);
        expect(find.text('Terbitkan'), findsOneWidget);

        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('berhasil diterbitkan'),
          findsOneWidget,
        );

        final afterPublish = mockStore['art_pub_flow_1']!;
        expect(afterPublish['status'], 'published');
        expect(afterPublish['publishedAt'], isA<Timestamp>());
        final pubAt = (afterPublish['publishedAt'] as Timestamp).toDate();
        final updAt = (afterPublish['updatedAt'] as Timestamp).toDate();
        expect(!pubAt.isBefore(beforePublish), isTrue);
        expect(updAt.isAfter(created), isTrue);
        expect(
          (afterPublish['createdAt'] as Timestamp).toDate(),
          equals(created),
        );
        expect(afterPublish['authorUid'], 'uid_author_resmi');
        expect(afterPublish['authorName'], 'dr. Author Resmi, Sp.JP');

        // Setelah publish: tombol Terbitkan hilang, dan pasien dapat membaca
        expect(find.text('Terbitkan'), findsNothing);
        expect(find.text('1 artikel aktif dibaca pasien'), findsOneWidget);
        final patientVisible = await service.getPublishedArticles();
        expect(patientVisible.length, 1);
        expect(patientVisible.first.id, 'art_pub_flow_1');
      },
    );

    testWidgets(
      '4. Publish draft melalui tombol Terbitkan di Preview berhasil pada mock',
      (tester) async {
        final created = DateTime(2026, 10, 2, 10, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_prev_pub_btn': _rawArticleDoc(
            title: 'Draf Terbit Dari Preview',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Pratinjau'));
        await tester.pumpAndSettle();
        expect(find.byType(ArticlePreviewPage), findsOneWidget);

        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticlePreviewPage), findsNothing);
        expect(find.textContaining('berhasil diterbitkan'), findsOneWidget);
        expect(mockStore['art_prev_pub_btn']!['status'], 'published');
        expect(mockStore['art_prev_pub_btn']!['publishedAt'], isA<Timestamp>());
      },
    );

    test(
      '5. Publish artikel yang sudah published atau archived ditolak oleh ArticleService.publishArticle',
      () async {
        final originalPubAt = DateTime(2026, 8, 10, 12, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_already_pub': _rawArticleDoc(
            title: 'Artikel Sudah Terbit',
            status: 'published',
            createdAt: DateTime(2026, 8, 1),
            publishedAt: originalPubAt,
            updatedAt: originalPubAt,
          ),
          'art_archived_only': _rawArticleDoc(
            title: 'Artikel Diarsipkan',
            status: 'archived',
            createdAt: DateTime(2026, 7, 1),
            publishedAt: DateTime(2026, 7, 2),
            updatedAt: DateTime(2026, 7, 10),
          ),
        };
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await expectLater(
          service.publishArticle('art_already_pub'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('sudah berstatus "published"'),
            ),
          ),
        );

        // publishedAt dan updatedAt asli tetap utuh
        expect(
          (mockStore['art_already_pub']!['publishedAt'] as Timestamp).toDate(),
          equals(originalPubAt),
        );
        expect(
          (mockStore['art_already_pub']!['updatedAt'] as Timestamp).toDate(),
          equals(originalPubAt),
        );

        await expectLater(
          service.publishArticle('art_archived_only'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Hanya artikel dengan status "draft"'),
            ),
          ),
        );
        expect(mockStore['art_archived_only']!['status'], 'archived');
      },
    );

    testWidgets(
      '6. Publish gagal saat write guard OFF: tampilkan pesan gagal jujur, tanpa snackbar sukses, data tetap konsisten',
      (tester) async {
        final created = DateTime(2026, 10, 3, 9, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_pub_guard': _rawArticleDoc(
            title: 'Draf Terkunci Guard',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        // Tidak boleh ada snackbar sukses
        expect(find.textContaining('berhasil diterbitkan'), findsNothing);
        // Harus ada snackbar kegagalan jujur
        expect(find.textContaining('Gagal menerbitkan artikel'), findsOneWidget);
        expect(
          find.textContaining(
            'Operasi tulis untuk layanan artikel dinonaktifkan pada instance pengujian ini.',
          ),
          findsOneWidget,
        );

        // Data dan UI tetap konsisten sebagai draft
        expect(mockStore['art_pub_guard']!['status'], 'draft');
        expect(mockStore['art_pub_guard']!['publishedAt'], isNull);
        expect(find.text('Terbitkan'), findsOneWidget);
        expect(find.text('0 artikel aktif dibaca pasien'), findsOneWidget);
      },
    );
  });

  group('STAGE 3C-3.3: Admin Article Archive Integration & Lifecycle', () {
    testWidgets(
      '7. Archive membutuhkan konfirmasi: menekan Batal membatalkan aksi dan data tidak berubah',
      (tester) async {
        final created = DateTime(2026, 9, 10, 8, 0);
        final published = DateTime(2026, 9, 12, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_arc_cancel': _rawArticleDoc(
            title: 'Artikel Batal Arsip',
            status: 'published',
            createdAt: created,
            publishedAt: published,
            updatedAt: published,
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsNothing);
        expect(find.textContaining('berhasil dipindahkan ke arsip'), findsNothing);
        expect(mockStore['art_arc_cancel']!['status'], 'published');
        expect(
          (mockStore['art_arc_cancel']!['updatedAt'] as Timestamp).toDate(),
          equals(published),
        );
      },
    );

    testWidgets(
      '8. Archive published berhasil pada mock, mempertahankan publishedAt & metadata asli, dan tersembunyi dari pasien',
      (tester) async {
        final created = DateTime(2026, 8, 20, 7, 30);
        final published = DateTime(2026, 8, 22, 10, 15);
        final mockStore = <String, Map<String, dynamic>>{
          'art_arc_ok': _rawArticleDoc(
            title: 'Artikel Siap Diarsipkan',
            status: 'published',
            createdAt: created,
            publishedAt: published,
            updatedAt: published,
          ),
        };
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        expect((await service.getPublishedArticles()).length, 1);

        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('berhasil dipindahkan ke arsip'),
          findsOneWidget,
        );
        expect(find.text('0 artikel aktif dibaca pasien'), findsOneWidget);
        expect(find.text('Arsipkan'), findsNothing);

        final archived = mockStore['art_arc_ok']!;
        expect(archived['status'], 'archived');
        expect(
          (archived['publishedAt'] as Timestamp).toDate(),
          equals(published),
        );
        expect((archived['createdAt'] as Timestamp).toDate(), equals(created));
        expect(
          (archived['updatedAt'] as Timestamp).toDate().isAfter(published),
          isTrue,
        );
        expect(archived['authorUid'], 'uid_author_resmi');
        expect(archived['authorName'], 'dr. Author Resmi, Sp.JP');

        // Pasien tidak dapat membaca artikel yang telah diarsipkan
        expect(await service.getPublishedArticles(), isEmpty);
        expect(await service.getPublishedArticleById('art_arc_ok'), isNull);
      },
    );

    testWidgets(
      '9. Archive gagal saat write guard OFF: tampilkan pesan kegagalan jujur dan status tetap published',
      (tester) async {
        final created = DateTime(2026, 9, 1, 8, 0);
        final published = DateTime(2026, 9, 2, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_arc_guard': _rawArticleDoc(
            title: 'Artikel Terkunci Guard Arsip',
            status: 'published',
            createdAt: created,
            publishedAt: published,
            updatedAt: published,
          ),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();

        // Tidak ada snackbar sukses
        expect(find.textContaining('berhasil dipindahkan ke arsip'), findsNothing);
        // Pesan gagal jujur ditampilkan
        expect(find.textContaining('Gagal mengarsipkan artikel'), findsOneWidget);
        expect(
          find.textContaining(
            'Operasi tulis untuk layanan artikel dinonaktifkan pada instance pengujian ini.',
          ),
          findsOneWidget,
        );

        // Status dan metadata tetap utuh
        expect(mockStore['art_arc_guard']!['status'], 'published');
        expect(
          (mockStore['art_arc_guard']!['publishedAt'] as Timestamp).toDate(),
          equals(published),
        );
        expect(
          (mockStore['art_arc_guard']!['updatedAt'] as Timestamp).toDate(),
          equals(published),
        );
        expect(find.text('Arsipkan'), findsOneWidget);
        expect(find.text('1 artikel aktif dibaca pasien'), findsOneWidget);
      },
    );

    testWidgets(
      '10. Siklus lengkap Draft -> Publish -> Archive mempertahankan publishedAt konsisten dan mengisolasi pasien',
      (tester) async {
        final created = DateTime(2026, 11, 1, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_full_cycle': _rawArticleDoc(
            title: 'Artikel Siklus Penuh',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // 1. Draft: tidak terlihat oleh pasien
        expect(await service.getPublishedArticleById('art_full_cycle'), isNull);

        // 2. Publish draft via UI
        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        final firstPublishedAt =
            (mockStore['art_full_cycle']!['publishedAt'] as Timestamp).toDate();
        expect(
          await service.getPublishedArticleById('art_full_cycle'),
          isNotNull,
        );

        // 3. Archive artikel yang kini published via UI
        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();

        expect(mockStore['art_full_cycle']!['status'], 'archived');
        expect(
          (mockStore['art_full_cycle']!['publishedAt'] as Timestamp).toDate(),
          equals(firstPublishedAt),
        );
        expect(
          (mockStore['art_full_cycle']!['createdAt'] as Timestamp).toDate(),
          equals(created),
        );
        expect(await service.getPublishedArticleById('art_full_cycle'), isNull);
        expect(await service.getPublishedArticles(), isEmpty);
      },
    );
  });

  group('STAGE 3C-3.3.2: Status Transition Hardening UI Guards', () {
    testWidgets(
      '11. Tombol Arsipkan hanya tampil pada published; tidak tampil pada draft maupun archived',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 10);
        final mockStore = <String, Map<String, dynamic>>{
          'art_vis_draft': _rawArticleDoc(
            title: 'Kartu Draft',
            status: 'draft',
            createdAt: now,
            updatedAt: now.add(const Duration(minutes: 3)),
          ),
          'art_vis_pub': _rawArticleDoc(
            title: 'Kartu Published',
            status: 'published',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 2)),
          ),
          'art_vis_arc': _rawArticleDoc(
            title: 'Kartu Archived',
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
          of: find.text('Kartu Draft'),
          matching: find.byType(ArticleCardItem),
        );
        final pubCard = find.ancestor(
          of: find.text('Kartu Published'),
          matching: find.byType(ArticleCardItem),
        );
        final arcCard = find.ancestor(
          of: find.text('Kartu Archived'),
          matching: find.byType(ArticleCardItem),
        );

        // Draft: hanya Terbitkan, TIDAK ada Arsipkan
        expect(
          find.descendant(of: draftCard, matching: find.text('Terbitkan')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: draftCard, matching: find.text('Arsipkan')),
          findsNothing,
        );

        // Published: hanya Arsipkan, TIDAK ada Terbitkan
        expect(
          find.descendant(of: pubCard, matching: find.text('Arsipkan')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: pubCard, matching: find.text('Terbitkan')),
          findsNothing,
        );

        // Archived: TIDAK ada Terbitkan maupun Arsipkan
        expect(
          find.descendant(of: arcCard, matching: find.text('Terbitkan')),
          findsNothing,
        );
        expect(
          find.descendant(of: arcCard, matching: find.text('Arsipkan')),
          findsNothing,
        );
      },
    );

    testWidgets(
      '12. Defensive guard _handleArchive menolak draft tanpa dialog konfirmasi dan tanpa mengubah katalog/store',
      (tester) async {
        final created = DateTime(2026, 11, 5, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_def_draft': _rawArticleDoc(
            title: 'Draft Defensive Guard',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
        };
        final snapshotBefore = Map<String, dynamic>.from(
          mockStore['art_def_draft']!,
        );

        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Panggil callback onArchive langsung untuk menguji defensive guard di _handleArchive
        final cardWidget = tester.widget<ArticleCardItem>(
          find.byType(ArticleCardItem),
        );
        cardWidget.onArchive();
        await tester.pumpAndSettle();

        // Tidak boleh membuka dialog konfirmasi
        expect(find.byType(CustomConfirmationDialog), findsNothing);
        // Menampilkan pesan bahwa hanya artikel diterbitkan yang dapat diarsipkan
        expect(
          find.textContaining('Hanya artikel berstatus diterbitkan yang dapat diarsipkan'),
          findsOneWidget,
        );
        // Data mockStore tidak berubah sama sekali
        expect(mockStore['art_def_draft'], equals(snapshotBefore));
      },
    );

    testWidgets(
      '13. Operasi gagal akibat write guard OFF tidak mengubah katalog maupun field apa pun di store',
      (tester) async {
        final created = DateTime(2026, 11, 6, 8, 0);
        final published = DateTime(2026, 11, 7, 10, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_fail_draft': _rawArticleDoc(
            title: 'Draft Tetap Utuh',
            status: 'draft',
            createdAt: created,
            publishedAt: null,
            updatedAt: created,
          ),
          'art_fail_pub': _rawArticleDoc(
            title: 'Published Tetap Utuh',
            status: 'published',
            createdAt: created,
            publishedAt: published,
            updatedAt: published,
          ),
        };
        final draftBefore = Map<String, dynamic>.from(
          mockStore['art_fail_draft']!,
        );
        final pubBefore = Map<String, dynamic>.from(mockStore['art_fail_pub']!);

        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const ArticleManagementScreen()));
        await tester.pumpAndSettle();

        // Coba Terbitkan draft saat guard OFF
        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Gagal menerbitkan artikel'), findsOneWidget);
        expect(mockStore['art_fail_draft'], equals(draftBefore));

        // Coba Arsipkan published saat guard OFF
        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Gagal mengarsipkan artikel'), findsOneWidget);
        expect(mockStore['art_fail_pub'], equals(pubBefore));

        // Hitungan katalog tidak berubah
        expect(find.text('1 artikel aktif dibaca pasien'), findsOneWidget);
      },
    );

    testWidgets(
      '14. ArticlePreviewPage menangani imageUrl kosong langsung ke fallback tanpa exception Image.asset',
      (tester) async {
        final now = DateTime(2026, 11, 10);
        final articleEmptyImage = AdminArticleModel.fromMap(
          _rawArticleDoc(
            title: 'Pratinjau Tanpa Gambar',
            status: 'draft',
            createdAt: now,
          ),
          id: 'art_preview_empty_img',
        );

        await tester.pumpWidget(
          buildTestable(
            ArticlePreviewPage(
              article: articleEmptyImage,
              isDraftPreview: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
        expect(find.byType(Image), findsNothing);
        expect(find.text('Pratinjau Tanpa Gambar'), findsOneWidget);
      },
    );

    testWidgets(
      '15. Dialog konfirmasi Arsipkan & aksi kartu/pratinjau konsisten dengan lifecycle Rules (tanpa reaktivasi archived)',
      (tester) async {
        tester.view.physicalSize = const Size(500, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final now = DateTime(2026, 11, 12, 8, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_sync_draft': _rawArticleDoc(
            title: 'Sinkronisasi Draft',
            status: 'draft',
            createdAt: now,
            updatedAt: now.add(const Duration(minutes: 3)),
          ),
          'art_sync_pub': _rawArticleDoc(
            title: 'Sinkronisasi Published',
            status: 'published',
            createdAt: now,
            publishedAt: now,
            updatedAt: now.add(const Duration(minutes: 2)),
          ),
          'art_sync_arc': _rawArticleDoc(
            title: 'Sinkronisasi Archived',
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
          of: find.text('Sinkronisasi Draft'),
          matching: find.byType(ArticleCardItem),
        );
        final pubCard = find.ancestor(
          of: find.text('Sinkronisasi Published'),
          matching: find.byType(ArticleCardItem),
        );
        final arcCard = find.ancestor(
          of: find.text('Sinkronisasi Archived'),
          matching: find.byType(ArticleCardItem),
        );

        // Draft: Pratinjau, Edit, Terbitkan (tanpa Arsipkan & Hapus)
        expect(find.descendant(of: draftCard, matching: find.text('Pratinjau')), findsOneWidget);
        expect(find.descendant(of: draftCard, matching: find.text('Edit')), findsOneWidget);
        expect(find.descendant(of: draftCard, matching: find.text('Terbitkan')), findsOneWidget);
        expect(find.descendant(of: draftCard, matching: find.text('Arsipkan')), findsNothing);
        expect(find.descendant(of: draftCard, matching: find.text('Hapus')), findsNothing);

        // Published: Pratinjau, Edit, Arsipkan (tanpa Terbitkan & Hapus)
        expect(find.descendant(of: pubCard, matching: find.text('Pratinjau')), findsOneWidget);
        expect(find.descendant(of: pubCard, matching: find.text('Edit')), findsOneWidget);
        expect(find.descendant(of: pubCard, matching: find.text('Arsipkan')), findsOneWidget);
        expect(find.descendant(of: pubCard, matching: find.text('Terbitkan')), findsNothing);
        expect(find.descendant(of: pubCard, matching: find.text('Hapus')), findsNothing);

        // Archived: Pratinjau, Edit, Hapus (tanpa Terbitkan & Arsipkan)
        expect(find.descendant(of: arcCard, matching: find.text('Pratinjau')), findsOneWidget);
        expect(find.descendant(of: arcCard, matching: find.text('Edit')), findsOneWidget);
        expect(find.descendant(of: arcCard, matching: find.text('Hapus')), findsOneWidget);
        expect(find.descendant(of: arcCard, matching: find.text('Terbitkan')), findsNothing);
        expect(find.descendant(of: arcCard, matching: find.text('Arsipkan')), findsNothing);

        // Dialog konfirmasi Arsipkan tidak menjanjikan reaktivasi
        await tester.tap(find.descendant(of: pubCard, matching: find.text('Arsipkan')));
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        expect(find.textContaining('mengaktifkannya kembali'), findsNothing);
        expect(
          find.textContaining('tidak dapat dikembalikan ke draf atau diterbitkan kembali'),
          findsOneWidget,
        );
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();

        // ArticlePreviewPage untuk archived tidak boleh menampilkan tombol Terbitkan
        final archivedModel = AdminArticleModel.fromMap(
          mockStore['art_sync_arc']!,
          id: 'art_sync_arc',
        );
        await tester.pumpWidget(
          buildTestable(
            ArticlePreviewPage(
              article: archivedModel,
              isDraftPreview: true,
              onPublishFromPreview: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Terbitkan'), findsNothing);
        expect(find.text('Diarsipkan'), findsOneWidget);
      },
    );
  });
}
