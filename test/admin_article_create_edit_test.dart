import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/data/admin_mock_repository.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/pages/admin/screens/article_preview_page.dart';
import 'package:heartcare/pages/admin/screens/create_article_page.dart';
import 'package:heartcare/pages/admin/screens/edit_article_page.dart';
import 'package:heartcare/services/article_service.dart';
import 'package:heartcare/services/auth_service.dart';

import 'helpers/mock_firebase.dart';

class _FakeAdminUser extends Fake implements User {
  @override
  final String uid;

  @override
  String? get email => 'admin@heartcare.id';

  @override
  final String? displayName;

  _FakeAdminUser({required this.uid, this.displayName});
}

class _ErrorArticleService implements ArticleService {
  bool shouldFailGet = false;
  bool shouldFailWrite = false;
  @override
  final Map<String, Map<String, dynamic>> mockStore;

  _ErrorArticleService({required this.mockStore});

  @override
  bool get isWriteEnabled => true;

  @override
  Future<AdminArticleModel?> getArticleById(String id) async {
    if (shouldFailGet) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Layanan Firestore sedang tidak dapat dijangkau.',
      );
    }
    final data = mockStore[id];
    if (data == null) return null;
    return AdminArticleModel.fromMap(data, id: id);
  }

  @override
  Future<void> createArticle(AdminArticleModel article) async {
    if (shouldFailWrite) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Izin penulisan ditolak server.',
      );
    }
    mockStore[article.id] = article.toFirestore();
  }

  @override
  Future<void> updateArticle(AdminArticleModel article) async {
    if (shouldFailWrite) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'Izin pembaruan ditolak server.',
      );
    }
    mockStore[article.id] = article.toFirestore();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() {
    AdminMockRepository.instance.reset();
    AuthService.mockCurrentUser = null;
    ArticleService.mockInstance = null;
  });

  tearDown(() {
    ArticleService.mockInstance = null;
    AuthService.mockCurrentUser = null;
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

  group('STAGE 3C-3.2: CreateArticlePage Integration (Mock/In-Memory)', () {
    testWidgets(
      '1. Validasi form menolak field wajib kosong atau durasi tidak valid tanpa memanggil write',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{};
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestable(const CreateArticlePage()));
        await tester.pumpAndSettle();

        // Pastikan tidak ada input manual untuk authorUid atau authorName
        expect(find.textContaining('Author UID'), findsNothing);
        expect(find.textContaining('Nama Penulis'), findsNothing);
        expect(find.byType(TextFormField), findsNWidgets(5));

        // Masukkan durasi baca 0
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(1), '0');

        final publishBtn = find.text('Terbitkan');
        await tester.ensureVisible(publishBtn);
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        expect(find.text('Judul wajib diisi'), findsOneWidget);
        expect(find.text('Format salah'), findsOneWidget);
        expect(find.text('Ringkasan wajib diisi'), findsOneWidget);
        expect(find.text('Isi artikel tidak boleh kosong'), findsOneWidget);
        expect(mockStore, isEmpty);
      },
    );

    testWidgets(
      '2. Create artikel draft mengisi ID otomatis, UID & displayName dari AuthService, dan tidak bocor ke pasien',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{};
        final mockService = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = mockService;
        AuthService.mockCurrentUser = _FakeAdminUser(
          uid: 'uid_admin_dr_valent',
          displayName: 'dr. Valent, Sp.JP',
        );

        final initialMockCount = AdminMockRepository.instance.articles.length;

        await tester.pumpWidget(buildTestable(const CreateArticlePage()));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Panduan Draf Aritmia');
        await tester.enterText(fields.at(1), '7');
        await tester.enterText(
          fields.at(3),
          'Ringkasan skrining awal irama jantung.',
        );
        await tester.enterText(
          fields.at(4),
          'Isi lengkap panduan medis mengenai aritmia.',
        );

        final draftBtn = find.text('Simpan Draf');
        await tester.ensureVisible(draftBtn);
        await tester.tap(draftBtn);
        await tester.pumpAndSettle();

        expect(mockStore.length, 1);
        final savedId = mockStore.keys.single;
        final savedData = mockStore.values.single;

        expect(savedId, startsWith('art_'));
        expect(ArticleService.isLegacyDummyArticleId(savedId), isFalse);
        expect(savedData['title'], 'Panduan Draf Aritmia');
        expect(savedData['status'], 'draft');
        expect(savedData['readDuration'], 7);
        expect(savedData['authorUid'], 'uid_admin_dr_valent');
        expect(savedData['authorName'], 'dr. Valent, Sp.JP');
        expect(savedData['publishedAt'], isNull);
        expect(savedData['createdAt'], isA<Timestamp>());
        expect(savedData['updatedAt'], isA<Timestamp>());

        // AdminMockRepository tidak termutasi
        expect(AdminMockRepository.instance.articles.length, initialMockCount);

        // Artikel draft TIDAK terlihat oleh endpoint pasien, tetapi terlihat di katalog Admin
        final patientList = await mockService.getPublishedArticles();
        final patientDetail = await mockService.getPublishedArticleById(
          savedId,
        );
        final adminList = await mockService.getAllArticlesForAdmin();

        expect(patientList, isEmpty);
        expect(patientDetail, isNull);
        expect(adminList.any((a) => a.id == savedId), isTrue);
      },
    );

    testWidgets(
      '3. Jika displayName Auth kosong, authorName default ke Tim Medis HeartCare dan publish lewat preview bekerja',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{};
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        AuthService.mockCurrentUser = _FakeAdminUser(
          uid: 'uid_admin_no_name',
          displayName: '',
        );

        await tester.pumpWidget(buildTestable(const CreateArticlePage()));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Nutrisi Ramah Jantung');
        await tester.enterText(
          fields.at(3),
          'Panduan harian pembatasan lemak jenuh dan natrium.',
        );
        await tester.enterText(
          fields.at(4),
          'Konsumsi sayur, buah, dan ikan kaya omega-3 secara seimbang.',
        );

        // Buka Pratinjau lalu tekan Terbitkan dari Preview
        await tester.tap(find.text('Pratinjau'));
        await tester.pumpAndSettle();
        expect(find.byType(ArticlePreviewPage), findsOneWidget);

        await tester.tap(find.text('Terbitkan'));
        await tester.pumpAndSettle();

        expect(mockStore.length, 1);
        final saved = mockStore.values.single;
        expect(saved['status'], 'published');
        expect(saved['authorUid'], 'uid_admin_no_name');
        expect(saved['authorName'], 'Tim Medis HeartCare');
        expect(saved['publishedAt'], isA<Timestamp>());
      },
    );

    testWidgets(
      '4. Penjaga tulis uji (isWriteEnabled = false) dan akses non-admin ditolak dengan feedback aman',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Production instance write-enabled, dilindungi verifikasi Custom Claims admin
        ArticleService.mockInstance = null;
        expect(ArticleService.instance.isWriteEnabled, isTrue);

        // Gunakan instance uji dengan isWriteEnabled = false untuk verifikasi error snackbar UI
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: <String, Map<String, dynamic>>{},
        );

        AuthService.mockCurrentUser = _FakeAdminUser(
          uid: 'uid_admin_prod_guard',
          displayName: 'Admin Guard',
        );

        await tester.pumpWidget(buildTestable(const CreateArticlePage()));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Uji Write Guard Create');
        await tester.enterText(fields.at(3), 'Ringkasan uji.');
        await tester.enterText(fields.at(4), 'Konten uji write guard.');

        final draftBtn = find.text('Simpan Draf');
        await tester.ensureVisible(draftBtn);
        await tester.tap(draftBtn);
        await tester.pumpAndSettle();

        // Halaman tetap terbuka (tidak pop) dan pesan guard ditampilkan
        expect(find.byType(CreateArticlePage), findsOneWidget);
        expect(
          find.textContaining('dinonaktifkan pada instance pengujian'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '5. Error dari service saat Create ditampilkan aman via SnackBar',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final errorService = _ErrorArticleService(mockStore: {})
          ..shouldFailWrite = true;
        ArticleService.mockInstance = errorService;

        await tester.pumpWidget(buildTestable(const CreateArticlePage()));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Artikel Gagal Simpan');
        await tester.enterText(fields.at(3), 'Ringkasan error.');
        await tester.enterText(fields.at(4), 'Konten error.');

        final publishBtn = find.text('Terbitkan');
        await tester.ensureVisible(publishBtn);
        await tester.tap(publishBtn);
        await tester.pumpAndSettle();

        expect(find.byType(CreateArticlePage), findsOneWidget);
        expect(find.textContaining('Gagal menyimpan artikel'), findsOneWidget);
        expect(errorService.mockStore, isEmpty);
      },
    );
  });

  group('STAGE 3C-3.2: EditArticlePage Integration (Mock/In-Memory)', () {
    testWidgets(
      '6. EditArticlePage memuat artikel berdasar ID, mempertahankan metadata asli, dan memperbarui konten',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final originalCreatedAt = DateTime(2026, 8, 15, 9, 30);
        final originalUpdatedAt = DateTime(2026, 8, 16, 10, 0);
        final mockStore = <String, Map<String, dynamic>>{
          'art_edit_001': {
            'title': 'Judul Lama Hipertensi',
            'category': 'Pencegahan',
            'summary': 'Ringkasan lama hipertensi.',
            'content': 'Konten lama hipertensi.',
            'imageUrl': 'assets/images/jantung_koroner_edukasi.jpg',
            'readDuration': 5,
            'status': 'draft',
            'authorName': 'dr. Penulis Asli, Sp.JP',
            'authorUid': 'uid_penulis_asli',
            'dateFormatted': '15 Agustus 2026',
            'createdAt': Timestamp.fromDate(originalCreatedAt),
            'publishedAt': null,
            'updatedAt': Timestamp.fromDate(originalUpdatedAt),
          },
        };

        final mockService = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );
        ArticleService.mockInstance = mockService;

        // Login sebagai admin berbeda untuk memastikan author asli tetap terjaga
        AuthService.mockCurrentUser = _FakeAdminUser(
          uid: 'uid_editor_lain',
          displayName: 'Admin Editor Lain',
        );

        await tester.pumpWidget(
          buildTestable(const EditArticlePage(articleId: 'art_edit_001')),
        );
        await tester.pumpAndSettle();

        // Tidak ada field manual authorUid/authorName
        expect(find.textContaining('Author UID'), findsNothing);
        expect(find.textContaining('Nama Penulis'), findsNothing);

        // Form terisi data awal
        expect(find.text('Judul Lama Hipertensi'), findsOneWidget);
        expect(find.text('Ringkasan lama hipertensi.'), findsOneWidget);
        expect(find.text('Konten lama hipertensi.'), findsOneWidget);

        // Ubah judul dan status menjadi published
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Judul Baru Hipertensi Terkini');
        await tester.enterText(fields.at(1), '8');

        // Ubah status dari Draft -> Published
        final statusDropdown = find.byType(DropdownButton<String>).last;
        await tester.ensureVisible(statusDropdown);
        await tester.tap(statusDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Diterbitkan (Published)').last);
        await tester.pumpAndSettle();

        final saveBtn = find.text('Simpan Perubahan');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final updated = mockStore['art_edit_001']!;
        expect(updated['title'], 'Judul Baru Hipertensi Terkini');
        expect(updated['readDuration'], 8);
        expect(updated['status'], 'published');
        expect(updated['publishedAt'], isA<Timestamp>());

        // Metadata asli WAJIB tetap dipertahankan
        expect(updated['authorUid'], 'uid_penulis_asli');
        expect(updated['authorName'], 'dr. Penulis Asli, Sp.JP');
        expect((updated['createdAt'] as Timestamp).toDate(), originalCreatedAt);
        expect(
          (updated['updatedAt'] as Timestamp).toDate().isAfter(
            originalUpdatedAt,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      '7. EditArticlePage menampilkan error state & retry saat gagal load serta pesan tidak ditemukan',
      (tester) async {
        final errorService = _ErrorArticleService(
          mockStore: {
            'art_retry_ok': {
              'title': 'Artikel Berhasil Dimuat',
              'category': 'Olahraga',
              'summary': 'Ringkasan olahraga.',
              'content': 'Konten olahraga.',
              'readDuration': 4,
              'status': 'draft',
              'authorName': 'Tim Medis HeartCare',
              'authorUid': 'uid_1',
              'dateFormatted': '29 November 2026',
              'createdAt': Timestamp.fromDate(DateTime(2026, 11, 29)),
              'updatedAt': Timestamp.fromDate(DateTime(2026, 11, 29)),
            },
          },
        )..shouldFailGet = true;

        ArticleService.mockInstance = errorService;

        await tester.pumpWidget(
          buildTestable(const EditArticlePage(articleId: 'art_retry_ok')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gagal Memuat Artikel'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);

        errorService.shouldFailGet = false;
        await tester.tap(find.text('Coba Lagi'));
        await tester.pumpAndSettle();

        expect(find.text('Artikel Berhasil Dimuat'), findsOneWidget);

        // Uji artikel tidak ditemukan
        await tester.pumpWidget(
          buildTestable(const EditArticlePage(articleId: 'art_tidak_ada')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Artikel Tidak Ditemukan'), findsOneWidget);
      },
    );

    testWidgets(
      '8. Write guard pada EditArticlePage memblokir update ke production dan menampilkan feedback aman',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final article = AdminArticleModel(
          id: 'art_guard_edit_001',
          title: 'Artikel Awal Terlindungi',
          category: 'Pencegahan',
          summary: 'Ringkasan awal.',
          content: 'Konten awal.',
          readDuration: 5,
          status: 'draft',
          authorName: 'Tim Medis HeartCare',
          authorUid: 'admin_1',
          dateFormatted: '29 November 2026',
          createdAt: DateTime(2026, 11, 29),
          updatedAt: DateTime(2026, 11, 29),
        );

        // Simulasikan instance read-only dengan isWriteEnabled = false
        final mockStore = <String, Map<String, dynamic>>{
          article.id: article.toFirestore(),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: false,
          mockStore: mockStore,
        );

        await tester.pumpWidget(
          buildTestable(EditArticlePage(articleId: article.id)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'Judul Diubah Saat Guard Aktif',
        );

        final saveBtn = find.text('Simpan Perubahan');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(EditArticlePage), findsOneWidget);
        expect(
          find.textContaining(
            'Operasi tulis untuk layanan artikel dinonaktifkan pada instance pengujian ini.',
          ),
          findsOneWidget,
        );
        // Data pada store tidak berubah
        expect(mockStore[article.id]!['title'], 'Artikel Awal Terlindungi');
      },
    );

    testWidgets(
      '9. EditArticlePage menampilkan error SnackBar jika updateArticle gagal dan tidak pop',
      (tester) async {
        tester.view.physicalSize = const Size(450, 950);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{
          'art_err_upd': {
            'title': 'Judul Stabil',
            'category': 'Pola Hidup',
            'summary': 'Ringkasan stabil.',
            'content': 'Konten stabil.',
            'readDuration': 5,
            'status': 'draft',
            'authorName': 'Tim Medis HeartCare',
            'authorUid': 'uid_1',
            'dateFormatted': '29 November 2026',
            'createdAt': Timestamp.fromDate(DateTime(2026, 11, 29)),
            'updatedAt': Timestamp.fromDate(DateTime(2026, 11, 29)),
          },
        };
        final errorService = _ErrorArticleService(mockStore: mockStore)
          ..shouldFailWrite = true;
        ArticleService.mockInstance = errorService;

        await tester.pumpWidget(
          buildTestable(const EditArticlePage(articleId: 'art_err_upd')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextFormField).first,
          'Judul Gagal Simpan',
        );

        final saveBtn = find.text('Simpan Perubahan');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.byType(EditArticlePage), findsOneWidget);
        expect(
          find.textContaining('Gagal memperbarui artikel'),
          findsOneWidget,
        );
        expect(mockStore['art_err_upd']!['title'], 'Judul Stabil');
      },
    );
  });

  group(
    'STAGE 3C-3.2.1: PublishedAt & Metadata Integrity Regression Tests',
    () {
      testWidgets(
        '10. Artikel baru yang langsung diterbitkan melalui tombol Terbitkan memperoleh publishedAt pertama',
        (tester) async {
          tester.view.physicalSize = const Size(450, 950);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final beforeSave = DateTime.now();
          final mockStore = <String, Map<String, dynamic>>{};
          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );
          AuthService.mockCurrentUser = _FakeAdminUser(
            uid: 'uid_direct_pub',
            displayName: 'dr. Direct, Sp.JP',
          );

          await tester.pumpWidget(buildTestable(const CreateArticlePage()));
          await tester.pumpAndSettle();

          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), 'Edukasi Terbit Langsung');
          await tester.enterText(fields.at(3), 'Ringkasan terbit langsung.');
          await tester.enterText(
            fields.at(4),
            'Konten lengkap terbit langsung.',
          );

          final publishBtn = find.text('Terbitkan');
          await tester.ensureVisible(publishBtn);
          await tester.tap(publishBtn);
          await tester.pumpAndSettle();

          final afterSave = DateTime.now();
          expect(mockStore.length, 1);

          final saved = mockStore.values.single;
          expect(saved['status'], 'published');
          final createdAt = (saved['createdAt'] as Timestamp).toDate();
          final publishedAt = (saved['publishedAt'] as Timestamp).toDate();
          final updatedAt = (saved['updatedAt'] as Timestamp).toDate();

          expect(
            !publishedAt.isBefore(beforeSave) &&
                !publishedAt.isAfter(afterSave),
            isTrue,
          );
          expect(publishedAt, equals(createdAt));
          expect(updatedAt, equals(createdAt));
        },
      );

      testWidgets(
        '11. Artikel yang sudah published dan hanya diedit mempertahankan publishedAt asli & memperbarui updatedAt',
        (tester) async {
          tester.view.physicalSize = const Size(450, 950);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final originalCreatedAt = DateTime(2026, 5, 10, 8, 0);
          final originalPublishedAt = DateTime(2026, 5, 12, 10, 30);
          final originalUpdatedAt = DateTime(2026, 5, 12, 10, 30);

          final mockStore = <String, Map<String, dynamic>>{
            'art_pub_keep_001': {
              'title': 'Judul Terbit Awal',
              'category': 'Penyakit Jantung',
              'summary': 'Ringkasan awal terbit.',
              'content': 'Konten awal terbit.',
              'imageUrl': 'assets/images/jantung_koroner_edukasi.jpg',
              'readDuration': 6,
              'status': 'published',
              'authorName': 'dr. Author Asli, Sp.JP',
              'authorUid': 'uid_author_asli',
              'dateFormatted': '12 Mei 2026',
              'createdAt': Timestamp.fromDate(originalCreatedAt),
              'publishedAt': Timestamp.fromDate(originalPublishedAt),
              'updatedAt': Timestamp.fromDate(originalUpdatedAt),
            },
          };

          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          await tester.pumpWidget(
            buildTestable(const EditArticlePage(articleId: 'art_pub_keep_001')),
          );
          await tester.pumpAndSettle();

          // Edit judul tanpa mengubah status (tetap published)
          await tester.enterText(
            find.byType(TextFormField).first,
            'Judul Terbit Revisi Minor',
          );

          final saveBtn = find.text('Simpan Perubahan');
          await tester.ensureVisible(saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(mockStore.keys.single, 'art_pub_keep_001');
          final updated = mockStore['art_pub_keep_001']!;
          expect(updated['title'], 'Judul Terbit Revisi Minor');
          expect(updated['status'], 'published');
          expect(
            (updated['publishedAt'] as Timestamp).toDate(),
            equals(originalPublishedAt),
          );
          expect(
            (updated['createdAt'] as Timestamp).toDate(),
            equals(originalCreatedAt),
          );
          expect(
            (updated['updatedAt'] as Timestamp).toDate().isAfter(
              originalUpdatedAt,
            ),
            isTrue,
          );
          expect(updated['authorUid'], 'uid_author_asli');
          expect(updated['authorName'], 'dr. Author Asli, Sp.JP');
        },
      );

      testWidgets(
        '12. Artikel published yang diarsipkan via ArticleService mempertahankan riwayat publishedAt dan tidak bisa diarsipkan lewat dropdown Edit',
        (tester) async {
          tester.view.physicalSize = const Size(450, 950);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final originalCreatedAt = DateTime(2026, 3, 1, 9, 0);
          final originalPublishedAt = DateTime(2026, 3, 5, 14, 15);
          final originalUpdatedAt = DateTime(2026, 3, 5, 14, 15);

          final mockStore = <String, Map<String, dynamic>>{
            'art_archive_history': {
              'title': 'Artikel Untuk Arsip',
              'category': 'Pencegahan',
              'summary': 'Ringkasan arsip.',
              'content': 'Konten arsip.',
              'imageUrl': '',
              'readDuration': 5,
              'status': 'published',
              'authorName': 'dr. Arsip Author, Sp.JP',
              'authorUid': 'uid_arsip_author',
              'dateFormatted': '05 Maret 2026',
              'createdAt': Timestamp.fromDate(originalCreatedAt),
              'publishedAt': Timestamp.fromDate(originalPublishedAt),
              'updatedAt': Timestamp.fromDate(originalUpdatedAt),
            },
          };

          final service = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );
          ArticleService.mockInstance = service;

          await tester.pumpWidget(
            buildTestable(
              const EditArticlePage(articleId: 'art_archive_history'),
            ),
          );
          await tester.pumpAndSettle();

          // Dropdown Edit untuk published TIDAK boleh menyediakan opsi Diarsipkan (Archived)
          final statusDropdown = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(statusDropdown);
          await tester.tap(statusDropdown);
          await tester.pumpAndSettle();
          expect(find.text('Diarsipkan (Archived)'), findsNothing);

          // Tutup menu dropdown lalu arsipkan lewat ArticleService.archiveArticle()
          await tester.tap(find.text('Diterbitkan (Published)').last);
          await tester.pumpAndSettle();

          await service.archiveArticle('art_archive_history');

          final updated = mockStore['art_archive_history']!;
          expect(updated['status'], 'archived');
          expect(updated['publishedAt'], isA<Timestamp>());
          expect(
            (updated['publishedAt'] as Timestamp).toDate(),
            equals(originalPublishedAt),
          );
          expect(
            (updated['createdAt'] as Timestamp).toDate(),
            equals(originalCreatedAt),
          );
          expect(
            (updated['updatedAt'] as Timestamp).toDate().isAfter(
              originalUpdatedAt,
            ),
            isTrue,
          );
          expect(updated['authorUid'], 'uid_arsip_author');
          expect(updated['authorName'], 'dr. Arsip Author, Sp.JP');
        },
      );

      testWidgets(
        '13. Draft -> Published menetapkan publishedAt pertama, dan edit lanjutan mempertahankan publishedAt tersebut',
        (tester) async {
          tester.view.physicalSize = const Size(450, 950);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final originalCreatedAt = DateTime(2026, 6, 1, 7, 0);
          final mockStore = <String, Map<String, dynamic>>{
            'art_lifecycle_001': {
              'title': 'Draf Siklus Hidup',
              'category': 'Pola Hidup',
              'summary': 'Ringkasan draf.',
              'content': 'Konten draf.',
              'imageUrl': '',
              'readDuration': 4,
              'status': 'draft',
              'authorName': 'dr. Lifecycle, Sp.JP',
              'authorUid': 'uid_lifecycle',
              'dateFormatted': '01 Juni 2026',
              'createdAt': Timestamp.fromDate(originalCreatedAt),
              'publishedAt': null,
              'updatedAt': Timestamp.fromDate(originalCreatedAt),
            },
          };

          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          Widget buildWithNavigatorRoute(String buttonLabel, Key pageKey) {
            return MaterialApp(
              theme: ThemeData.dark().copyWith(
                scaffoldBackgroundColor: const Color(0xFF0F172A),
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => EditArticlePage(
                              key: pageKey,
                              articleId: 'art_lifecycle_001',
                            ),
                          ),
                        );
                      },
                      child: Text(buttonLabel),
                    ),
                  ),
                ),
              ),
            );
          }

          // Tahap 1: Draft -> Published
          final publishWindowStart = DateTime.now();
          await tester.pumpWidget(
            buildWithNavigatorRoute(
              'Buka Edit 1',
              const ValueKey('first_edit'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Buka Edit 1'));
          await tester.pumpAndSettle();

          final statusDropdown = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(statusDropdown);
          await tester.tap(statusDropdown);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Diterbitkan (Published)').last);
          await tester.pumpAndSettle();

          final saveBtn = find.text('Simpan Perubahan');
          await tester.ensureVisible(saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          final firstPublished = mockStore['art_lifecycle_001']!;
          final firstPublishedAt = (firstPublished['publishedAt'] as Timestamp)
              .toDate();
          expect(firstPublished['status'], 'published');
          expect(!firstPublishedAt.isBefore(publishWindowStart), isTrue);
          expect(firstPublishedAt.isAfter(originalCreatedAt), isTrue);

          // Tahap 2: Edit lanjutan pada artikel yang kini sudah published
          await tester.tap(find.text('Buka Edit 1'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextFormField).first,
            'Draf Siklus Hidup (Revisi 2)',
          );
          final saveBtn2 = find.text('Simpan Perubahan');
          await tester.ensureVisible(saveBtn2);
          await tester.tap(saveBtn2);
          await tester.pumpAndSettle();

          final afterSecondEdit = mockStore['art_lifecycle_001']!;
          expect(afterSecondEdit['title'], 'Draf Siklus Hidup (Revisi 2)');
          expect(
            (afterSecondEdit['publishedAt'] as Timestamp).toDate(),
            equals(firstPublishedAt),
          );
          expect(
            (afterSecondEdit['createdAt'] as Timestamp).toDate(),
            equals(originalCreatedAt),
          );
          expect(afterSecondEdit['authorUid'], 'uid_lifecycle');
          expect(afterSecondEdit['authorName'], 'dr. Lifecycle, Sp.JP');
        },
      );

      testWidgets(
        '14. Dropdown status EditArticlePage membatasi transisi tidak valid untuk draft, published, dan archived',
        (tester) async {
          tester.view.physicalSize = const Size(450, 950);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final now = DateTime(2026, 11, 20, 9, 0);
          final mockStore = <String, Map<String, dynamic>>{
            'art_dd_draft': {
              'title': 'DD Draft',
              'category': 'Pencegahan',
              'summary': 'Ringkasan draft.',
              'content': 'Konten draft.',
              'readDuration': 5,
              'status': 'draft',
              'authorName': 'Tim Medis HeartCare',
              'authorUid': 'uid_1',
              'dateFormatted': '20 November 2026',
              'createdAt': Timestamp.fromDate(now),
              'updatedAt': Timestamp.fromDate(now),
            },
            'art_dd_pub': {
              'title': 'DD Published',
              'category': 'Pencegahan',
              'summary': 'Ringkasan published.',
              'content': 'Konten published.',
              'readDuration': 5,
              'status': 'published',
              'authorName': 'Tim Medis HeartCare',
              'authorUid': 'uid_1',
              'dateFormatted': '20 November 2026',
              'createdAt': Timestamp.fromDate(now),
              'publishedAt': Timestamp.fromDate(now),
              'updatedAt': Timestamp.fromDate(now),
            },
            'art_dd_arc': {
              'title': 'DD Archived',
              'category': 'Pencegahan',
              'summary': 'Ringkasan archived.',
              'content': 'Konten archived.',
              'readDuration': 5,
              'status': 'archived',
              'authorName': 'Tim Medis HeartCare',
              'authorUid': 'uid_1',
              'dateFormatted': '20 November 2026',
              'createdAt': Timestamp.fromDate(now),
              'publishedAt': Timestamp.fromDate(now),
              'updatedAt': Timestamp.fromDate(now),
            },
          };
          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          // 1. Draft: tidak boleh memiliki Diarsipkan (Archived)
          await tester.pumpWidget(
            buildTestable(
              const EditArticlePage(
                key: ValueKey('dd_draft'),
                articleId: 'art_dd_draft',
              ),
            ),
          );
          await tester.pumpAndSettle();

          final dd1 = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(dd1);
          await tester.tap(dd1);
          await tester.pumpAndSettle();
          expect(find.text('Draf (Draft)'), findsWidgets);
          expect(find.text('Diterbitkan (Published)'), findsWidgets);
          expect(find.text('Diarsipkan (Archived)'), findsNothing);

          // Tutup menu
          await tester.tap(find.text('Draf (Draft)').last);
          await tester.pumpAndSettle();

          // 2. Published: hanya boleh tetap Diterbitkan (Published) di dropdown;
          // tidak boleh kembali ke Draf (Draft) maupun langsung ke Diarsipkan (Archived)
          await tester.pumpWidget(
            buildTestable(
              const EditArticlePage(
                key: ValueKey('dd_pub'),
                articleId: 'art_dd_pub',
              ),
            ),
          );
          await tester.pumpAndSettle();

          final dd2 = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(dd2);
          await tester.tap(dd2);
          await tester.pumpAndSettle();
          expect(find.text('Diterbitkan (Published)'), findsWidgets);
          expect(find.text('Draf (Draft)'), findsNothing);
          expect(find.text('Diarsipkan (Archived)'), findsNothing);

          await tester.tap(find.text('Diterbitkan (Published)').last);
          await tester.pumpAndSettle();

          // 3. Archived: hanya boleh tetap Diarsipkan (Archived);
          // tidak boleh kembali ke Draf (Draft) atau Diterbitkan (Published)
          await tester.pumpWidget(
            buildTestable(
              const EditArticlePage(
                key: ValueKey('dd_arc'),
                articleId: 'art_dd_arc',
              ),
            ),
          );
          await tester.pumpAndSettle();

          final dd3 = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(dd3);
          await tester.tap(dd3);
          await tester.pumpAndSettle();
          expect(find.text('Diarsipkan (Archived)'), findsWidgets);
          expect(find.text('Draf (Draft)'), findsNothing);
          expect(find.text('Diterbitkan (Published)'), findsNothing);
        },
      );

      testWidgets(
        '15. EditArticlePage memperbarui dateFormatted sesuai publishedAt saat draft pertama kali diterbitkan, lalu mempertahankannya saat edit lanjutan',
        (tester) async {
          tester.view.physicalSize = const Size(600, 1200);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final oldCreated = DateTime(2026, 10, 1, 8, 0);
          final mockStore = <String, Map<String, dynamic>>{
            'art_date_edit_001': {
              'title': 'Draf Tanggal Lama',
              'category': 'Penyakit Jantung',
              'summary': 'Ringkasan draf lama.',
              'content': 'Konten draf lama.',
              'imageUrl': 'assets/images/jantung_koroner_edukasi.jpg',
              'readDuration': 5,
              'status': 'draft',
              'authorName': 'dr. Author, Sp.JP',
              'authorUid': 'uid_author',
              'dateFormatted': AdminArticleModel.formatIndonesianDate(
                oldCreated,
              ),
              'createdAt': Timestamp.fromDate(oldCreated),
              'publishedAt': null,
              'updatedAt': Timestamp.fromDate(oldCreated),
            },
          };

          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          // 1. Terbitkan draft untuk pertama kalinya lewat EditArticlePage (dipush di atas route root)
          await tester.pumpWidget(
            buildTestable(
              Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        ctx,
                        MaterialPageRoute(
                          builder: (_) => const EditArticlePage(
                            articleId: 'art_date_edit_001',
                          ),
                        ),
                      );
                    },
                    child: const Text('Buka Edit Date'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Buka Edit Date'));
          await tester.pumpAndSettle();

          final statusDropdown = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(statusDropdown);
          await tester.tap(statusDropdown);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Diterbitkan (Published)').last);
          await tester.pumpAndSettle();

          await tester.ensureVisible(find.text('Simpan Perubahan'));
          await tester.tap(find.text('Simpan Perubahan'));
          await tester.pumpAndSettle();

          final afterFirstPublish = mockStore['art_date_edit_001']!;
          final firstPubAt = (afterFirstPublish['publishedAt'] as Timestamp)
              .toDate();
          final expectedDateFormatted = AdminArticleModel.formatIndonesianDate(
            firstPubAt,
          );

          expect(afterFirstPublish['status'], 'published');
          expect(afterFirstPublish['dateFormatted'], expectedDateFormatted);
          expect(
            (afterFirstPublish['createdAt'] as Timestamp).toDate(),
            oldCreated,
          );

          // 2. Edit lanjutan ketika sudah published -> pertahankan dateFormatted & publishedAt
          await tester.tap(find.text('Buka Edit Date'));
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byType(TextFormField).at(0),
            'Artikel Terbit Setelah Revisi',
          );
          await tester.ensureVisible(find.text('Simpan Perubahan'));
          await tester.tap(find.text('Simpan Perubahan'));
          await tester.pumpAndSettle();

          final afterRevision = mockStore['art_date_edit_001']!;
          expect(afterRevision['title'], 'Artikel Terbit Setelah Revisi');
          expect(afterRevision['dateFormatted'], expectedDateFormatted);
          expect(
            (afterRevision['publishedAt'] as Timestamp).toDate(),
            firstPubAt,
          );
          expect(
            (afterRevision['createdAt'] as Timestamp).toDate(),
            oldCreated,
          );
        },
      );

      testWidgets(
        '16. EditArticlePage mempertahankan kemampuan edit konten artikel archived selama tetap archived dan menjaga metadata asli',
        (tester) async {
          tester.view.physicalSize = const Size(500, 1000);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final originalCreated = DateTime(2026, 4, 1, 8, 0);
          final originalPublished = DateTime(2026, 4, 3, 10, 30);
          final originalUpdated = DateTime(2026, 4, 5, 12, 0);
          final mockStore = <String, Map<String, dynamic>>{
            'art_edit_arc_keep': {
              'title': 'Artikel Arsip Lama',
              'category': 'Penyakit Jantung',
              'summary': 'Ringkasan arsip lama.',
              'content': 'Konten arsip lama.',
              'imageUrl': 'assets/images/jantung_koroner_edukasi.jpg',
              'readDuration': 5,
              'status': 'archived',
              'authorName': 'dr. Arsip Asli, Sp.JP',
              'authorUid': 'uid_arsip_asli',
              'dateFormatted': '03 April 2026',
              'createdAt': Timestamp.fromDate(originalCreated),
              'publishedAt': Timestamp.fromDate(originalPublished),
              'updatedAt': Timestamp.fromDate(originalUpdated),
            },
          };

          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          await tester.pumpWidget(
            buildTestable(
              Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        ctx,
                        MaterialPageRoute(
                          builder: (_) => const EditArticlePage(
                            articleId: 'art_edit_arc_keep',
                          ),
                        ),
                      );
                    },
                    child: const Text('Buka Edit Arsip'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Buka Edit Arsip'));
          await tester.pumpAndSettle();

          // Dropdown hanya menawarkan Diarsipkan (Archived)
          final statusDropdown = find.byType(DropdownButton<String>).last;
          await tester.ensureVisible(statusDropdown);
          await tester.tap(statusDropdown);
          await tester.pumpAndSettle();
          expect(find.text('Diarsipkan (Archived)'), findsWidgets);
          expect(find.text('Draf (Draft)'), findsNothing);
          expect(find.text('Diterbitkan (Published)'), findsNothing);
          await tester.tap(find.text('Diarsipkan (Archived)').last);
          await tester.pumpAndSettle();

          // Edit konten artikel archived
          await tester.enterText(
            find.byType(TextFormField).at(0),
            'Artikel Arsip Direvisi',
          );
          await tester.enterText(
            find.byType(TextFormField).at(3),
            'Ringkasan arsip hasil penyuntingan.',
          );
          await tester.enterText(
            find.byType(TextFormField).at(4),
            'Konten arsip diperbarui tanpa mengubah status.',
          );

          final saveBtn = find.text('Simpan Perubahan');
          await tester.ensureVisible(saveBtn);
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();

          expect(find.text('Buka Edit Arsip'), findsOneWidget);
          final saved = mockStore['art_edit_arc_keep']!;
          expect(saved['title'], 'Artikel Arsip Direvisi');
          expect(saved['summary'], 'Ringkasan arsip hasil penyuntingan.');
          expect(
            saved['content'],
            'Konten arsip diperbarui tanpa mengubah status.',
          );
          expect(saved['status'], 'archived');
          expect(saved['authorUid'], 'uid_arsip_asli');
          expect(saved['authorName'], 'dr. Arsip Asli, Sp.JP');
          expect(saved['dateFormatted'], '03 April 2026');
          expect(
            (saved['createdAt'] as Timestamp).toDate(),
            equals(originalCreated),
          );
          expect(
            (saved['publishedAt'] as Timestamp).toDate(),
            equals(originalPublished),
          );
          expect(
            (saved['updatedAt'] as Timestamp).toDate().isAfter(originalUpdated),
            isTrue,
          );
        },
      );
    },
  );
}
