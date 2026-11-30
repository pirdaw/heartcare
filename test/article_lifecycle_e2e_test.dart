import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/article_management_screen.dart';
import 'package:heartcare/pages/admin/screens/article_preview_page.dart';
import 'package:heartcare/pages/admin/screens/create_article_page.dart';
import 'package:heartcare/pages/admin/screens/edit_article_page.dart';
import 'package:heartcare/pages/admin/widgets/article_card_item.dart';
import 'package:heartcare/pages/admin/widgets/custom_confirmation_dialog.dart';
import 'package:heartcare/pages/article_detail_page.dart';
import 'package:heartcare/pages/artikel_kesehatan_page.dart';
import 'package:heartcare/pages/home_page.dart';
import 'package:heartcare/services/article_service.dart';
import 'package:heartcare/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_firebase.dart';

class _FakeE2EAdminUser extends Fake implements User {
  @override
  String get uid => 'uid_admin_e2e';

  @override
  String? get email => 'admin.e2e@heartcare.id';

  @override
  String? get displayName => 'dr. Valent E2E, Sp.JP';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.mockCurrentUser = _FakeE2EAdminUser();
    ArticleService.mockInstance = null;
  });

  tearDown(() {
    AuthService.mockCurrentUser = null;
    ArticleService.mockInstance = null;
  });

  Widget buildAdminApp(String keyName) {
    return MaterialApp(
      key: ValueKey(keyName),
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: const ArticleManagementScreen(),
    );
  }

  Widget buildPatientApp(String keyName, Widget child) {
    return MaterialApp(
      key: ValueKey(keyName),
      home: child,
    );
  }

  group('STAGE 3C-3.5.1: Full End-to-End Admin-to-Patient Article Lifecycle', () {
    testWidgets(
      'Satu artikel konsisten melewati Create Draft -> Edit -> Preview -> Publish -> Pasien Katalog/Detail -> Archive -> Pasien Terblokir -> Delete Permanen -> Tidak Tersedia',
      (tester) async {
        tester.view.physicalSize = const Size(600, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{};
        final service = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = service;

        // 1. Admin membuka katalog lalu menekan Tulis Artikel untuk membuat draft
        await tester.pumpWidget(buildAdminApp('admin_step_1'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tulis Artikel'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateArticlePage), findsOneWidget);

        final createFields = find.byType(TextFormField);
        await tester.enterText(
          createFields.at(0),
          'Panduan Hipertensi Draf E2E',
        );
        await tester.enterText(createFields.at(1), '6');
        await tester.enterText(
          createFields.at(3),
          'Ringkasan draf awal pengendalian tekanan darah.',
        );
        await tester.enterText(
          createFields.at(4),
          'Konten draf awal seputar pemantauan tekanan darah harian.',
        );

        await tester.ensureVisible(find.text('Simpan Draf'));
        await tester.tap(find.text('Simpan Draf'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticleManagementScreen), findsOneWidget);
        expect(mockStore.length, 1);
        final articleId = mockStore.keys.single;
        final draftDoc = mockStore[articleId]!;
        final initialCreatedAt = (draftDoc['createdAt'] as Timestamp).toDate();
        final initialDateFormatted = draftDoc['dateFormatted'] as String;

        expect(draftDoc['status'], 'draft');
        expect(draftDoc['publishedAt'], isNull);
        expect(
          initialDateFormatted,
          AdminArticleModel.formatIndonesianDate(initialCreatedAt),
        );
        expect(draftDoc['authorUid'], 'uid_admin_e2e');
        expect(draftDoc['authorName'], 'dr. Valent E2E, Sp.JP');

        // 2. Pastikan artikel draft TIDAK muncul di HomePage dan ArtikelKesehatanPage pasien
        await tester.pumpWidget(buildPatientApp('patient_draft_home', const HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Draf E2E'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          buildPatientApp('patient_draft_list', const ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Draf E2E'), findsNothing);

        // 3. Admin membuka katalog, mengetuk Edit pada artikel draft, dan memperbarui konten
        await tester.pumpWidget(buildAdminApp('admin_step_3'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.byType(EditArticlePage), findsOneWidget);

        final editFields = find.byType(TextFormField);
        await tester.enterText(
          editFields.at(0),
          'Panduan Hipertensi Terkini E2E',
        );
        await tester.enterText(
          editFields.at(3),
          'Ringkasan terbarui mengenai kontrol hipertensi harian.',
        );
        await tester.enterText(
          editFields.at(4),
          'Konten medis resmi hasil revisi untuk pasien hipertensi.',
        );

        await tester.ensureVisible(find.text('Simpan Perubahan'));
        await tester.tap(find.text('Simpan Perubahan'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticleManagementScreen), findsOneWidget);
        final afterEditDoc = mockStore[articleId]!;
        expect(afterEditDoc['title'], 'Panduan Hipertensi Terkini E2E');
        expect(afterEditDoc['status'], 'draft');
        expect(afterEditDoc['publishedAt'], isNull);
        expect(
          (afterEditDoc['createdAt'] as Timestamp).toDate(),
          initialCreatedAt,
        );

        // 4. Admin membuka ArticlePreviewPage dari katalog
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsOneWidget);
        await tester.tap(find.text('Pratinjau'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticlePreviewPage), findsOneWidget);
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsOneWidget);
        expect(
          find.text('Konten medis resmi hasil revisi untuk pasien hipertensi.'),
          findsOneWidget,
        );
        expect(find.text('Draf'), findsOneWidget);

        // 5. Admin menerbitkan artikel dari Preview
        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticleManagementScreen), findsOneWidget);
        final afterPublishDoc = mockStore[articleId]!;
        expect(afterPublishDoc['status'], 'published');
        expect(afterPublishDoc['publishedAt'], isNotNull);
        final firstPublishedAt =
            (afterPublishDoc['publishedAt'] as Timestamp).toDate();
        final expectedPublishDateFormatted =
            AdminArticleModel.formatIndonesianDate(firstPublishedAt);
        expect(
          afterPublishDoc['dateFormatted'],
          expectedPublishDateFormatted,
        );
        expect(
          (afterPublishDoc['createdAt'] as Timestamp).toDate(),
          initialCreatedAt,
        );

        // 6. Pastikan artikel muncul di HomePage dan ArtikelKesehatanPage pasien
        await tester.pumpWidget(buildPatientApp('patient_pub_home', const HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          buildPatientApp('patient_pub_list', const ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsOneWidget);

        // 7. Pasien mengetuk artikel untuk membuka ArticleDetailPage dan melihat konten resmi
        await tester.tap(find.text('Panduan Hipertensi Terkini E2E'));
        await tester.pumpAndSettle();

        expect(find.byType(ArticleDetailPage), findsOneWidget);
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsOneWidget);
        expect(
          find.text('Konten medis resmi hasil revisi untuk pasien hipertensi.'),
          findsOneWidget,
        );

        // 8. Admin mengarsipkan artikel melalui ArticleManagementScreen + konfirmasi
        await tester.pumpWidget(buildAdminApp('admin_step_8'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Arsipkan'));
        await tester.pumpAndSettle();
        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Arsipkan'));
        await tester.pumpAndSettle();

        final afterArchiveDoc = mockStore[articleId]!;
        expect(afterArchiveDoc['status'], 'archived');
        expect(
          (afterArchiveDoc['publishedAt'] as Timestamp).toDate(),
          firstPublishedAt,
        );
        expect(
          afterArchiveDoc['dateFormatted'],
          expectedPublishDateFormatted,
        );
        expect(
          (afterArchiveDoc['createdAt'] as Timestamp).toDate(),
          initialCreatedAt,
        );

        // 9. Pastikan artikel archived tidak muncul di katalog pasien dan detailnya diblokir
        await tester.pumpWidget(buildPatientApp('patient_arc_home', const HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          buildPatientApp('patient_arc_list', const ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);

        await tester.pumpWidget(
          buildPatientApp(
            'patient_arc_detail',
            ArticleDetailPage(articleId: articleId),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);

        // 10. Admin menghapus permanen artikel archived melalui ArticleManagementScreen + konfirmasi
        await tester.pumpWidget(buildAdminApp('admin_step_10'));
        await tester.pumpAndSettle();

        final archivedCard = find.ancestor(
          of: find.text('Panduan Hipertensi Terkini E2E'),
          matching: find.byType(ArticleCardItem),
        );
        expect(
          find.descendant(of: archivedCard, matching: find.text('Hapus')),
          findsOneWidget,
        );

        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();
        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        await tester.tap(find.text('Ya, Hapus Permanen'));
        await tester.pumpAndSettle();

        // 11. Artikel tidak ditemukan lagi di katalog Admin maupun pasien
        expect(mockStore.containsKey(articleId), isFalse);
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);
        expect(await service.getAllArticlesForAdmin(), isEmpty);
        expect(await service.getPublishedArticles(), isEmpty);
        expect(await service.getPublishedFeaturedArticles(), isEmpty);
        expect(await service.getPublishedArticleById(articleId), isNull);

        await tester.pumpWidget(
          buildPatientApp('patient_del_list', const ArtikelKesehatanPage()),
        );
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);

        await tester.pumpWidget(buildPatientApp('patient_del_home', const HomePage()));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pumpAndSettle();
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        // 12. Akses detail artikel yang sudah dihapus menampilkan state tidak tersedia
        await tester.pumpWidget(
          buildPatientApp(
            'patient_del_detail',
            ArticleDetailPage(articleId: articleId),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Artikel Tidak Tersedia'), findsOneWidget);
        expect(find.text('Panduan Hipertensi Terkini E2E'), findsNothing);
      },
    );
  });
}
