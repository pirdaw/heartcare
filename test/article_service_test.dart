import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/services/article_service.dart';

void main() {
  group('STAGE 3C-1: AdminArticleModel & Serialisasi Firestore', () {
    test(
      '1. fromMap & toFirestore serialisasi round-trip berhasil dengan benar',
      () {
        final now = DateTime(2026, 11, 29, 14, 30);
        final model = AdminArticleModel(
          id: 'art_test_101',
          title: 'Gejala Awal Aritmia Jantung',
          category: 'Penyakit Jantung',
          summary: 'Mengenali detak jantung yang tidak beraturan sejak dini.',
          content: 'Aritmia adalah gangguan irama detak jantung...\n\nPenanganan dini krusial.',
          imageUrl: 'https://images.unsplash.com/photo-example?w=800',
          readDuration: 5,
          status: 'published',
          authorName: 'dr. Valent, Sp.JP',
          authorUid: 'admin_test_uid',
          dateFormatted: '29 November 2026',
          createdAt: now,
          publishedAt: now,
          updatedAt: now,
        );

        final firestoreMap = model.toFirestore();

        expect(firestoreMap['title'], 'Gejala Awal Aritmia Jantung');
        expect(firestoreMap['category'], 'Penyakit Jantung');
        expect(
          firestoreMap['summary'],
          'Mengenali detak jantung yang tidak beraturan sejak dini.',
        );
        expect(firestoreMap['status'], 'published');
        expect(
          firestoreMap['imageUrl'],
          'https://images.unsplash.com/photo-example?w=800',
        );
        expect(firestoreMap['readDuration'], 5);
        expect(firestoreMap['createdAt'], isA<Timestamp>());
        expect(firestoreMap['publishedAt'], isA<Timestamp>());
        expect(firestoreMap['updatedAt'], isA<Timestamp>());

        // Deserialisasi kembali dari map
        final restored = AdminArticleModel.fromMap(
          firestoreMap,
          id: 'art_test_101',
        );

        expect(restored.id, 'art_test_101');
        expect(restored.title, model.title);
        expect(restored.category, model.category);
        expect(restored.summary, model.summary);
        expect(restored.content, model.content);
        expect(restored.imageUrl, model.imageUrl);
        expect(restored.readDuration, model.readDuration);
        expect(restored.status, 'published');
        expect(restored.authorName, 'dr. Valent, Sp.JP');
        expect(restored.authorUid, 'admin_test_uid');
        expect(restored.createdAt, now);
        expect(restored.publishedAt, now);
      },
    );

    test('2. Penanganan berbagai tipe Timestamp dan fallback tanggal', () {
      final date = DateTime(2026, 10, 15, 10, 0);

      // A. Input dengan Firebase Timestamp
      final mapTimestamp = {
        'title': 'Tips Olahraga Aman',
        'category': 'Olahraga',
        'summary': 'Panduan aktivitas fisik',
        'content': 'Konten lengkap...',
        'readDuration': 6,
        'status': 'published',
        'createdAt': Timestamp.fromDate(date),
        'publishedAt': Timestamp.fromDate(date),
        'updatedAt': Timestamp.fromDate(date),
      };
      final modelFromTimestamp = AdminArticleModel.fromMap(
        mapTimestamp,
        id: 'art_ts_1',
      );
      expect(modelFromTimestamp.createdAt, date);
      expect(modelFromTimestamp.publishedAt, date);

      // B. Input dengan DateTime langsung
      final mapDateTime = {
        'title': 'Tips Nutrisi',
        'category': 'Nutrisi Sehat',
        'summary': 'Gizi seimbang',
        'content': 'Konten lengkap...',
        'readDuration': 4,
        'status': 'draft',
        'createdAt': date,
        'publishedAt': null,
        'updatedAt': date,
      };
      final modelFromDateTime = AdminArticleModel.fromMap(
        mapDateTime,
        id: 'art_ts_2',
      );
      expect(modelFromDateTime.createdAt, date);
      expect(modelFromDateTime.publishedAt, isNull);

      // C. Input dengan String ISO 8601
      final mapIsoString = {
        'title': 'Tips Hidup Sehat',
        'category': 'Pola Hidup',
        'summary': 'Pola istirahat teratur',
        'content': 'Konten lengkap...',
        'readDuration': 3,
        'status': 'archived',
        'createdAt': date.toIso8601String(),
        'publishedAt': date.toIso8601String(),
        'updatedAt': date.toIso8601String(),
      };
      final modelFromIso = AdminArticleModel.fromMap(
        mapIsoString,
        id: 'art_ts_3',
      );
      expect(modelFromIso.createdAt, date);
      expect(modelFromIso.publishedAt, date);
    });

    test('3. ImageUrl nullable disimpan null saat kosong dan aman dari NullPointerException', () {
      final modelEmptyImage = AdminArticleModel(
        id: 'art_no_img',
        title: 'Artikel Tanpa Gambar',
        category: 'Pencegahan',
        summary: 'Ringkasan singkat.',
        content: 'Isi lengkap artikel.',
        imageUrl: '',
        readDuration: 4,
        status: 'draft',
        dateFormatted: '29 November 2026',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final payload = modelEmptyImage.toFirestore();
      expect(payload['imageUrl'], isNull);

      final restored = AdminArticleModel.fromMap(payload, id: 'art_no_img');
      expect(restored.imageUrl, isEmpty);
      expect(restored.imageUrl.startsWith('http'), isFalse);
    });

    test('4. toPatientArticleMap memetakan tepat ke format UI pasien', () {
      final model = AdminArticleModel(
        id: 'art_ui_map',
        title: 'Mencegah Stroke Kardiovaskular',
        category: 'Pencegahan',
        summary: 'Langkah preventif kesehatan pembuluh darah.',
        content: 'Isi edukasi komprehensif...',
        imageUrl: 'https://images.unsplash.com/photo-cardio',
        readDuration: 7,
        status: 'published',
        dateFormatted: '29 November 2026',
        createdAt: DateTime.now(),
        publishedAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final patientMap = model.toPatientArticleMap();

      expect(patientMap['image'], 'https://images.unsplash.com/photo-cardio');
      expect(patientMap['category'], 'Pencegahan');
      expect(patientMap['title'], 'Mencegah Stroke Kardiovaskular');
      expect(
        patientMap['description'],
        'Langkah preventif kesehatan pembuluh darah.',
      );
      expect(patientMap['duration'], '7 menit baca');
      expect(patientMap['date'], '29 November 2026');
      expect(patientMap['content'], 'Isi edukasi komprehensif...');
    });

    test('5. Validasi field wajib dan status pada AdminArticleModel.validateArticle', () {
      final validArticle = AdminArticleModel(
        id: 'art_valid',
        title: 'Judul Valid',
        category: 'Pola Hidup',
        summary: 'Ringkasan valid.',
        content: 'Konten valid.',
        readDuration: 5,
        status: 'published',
        dateFormatted: '29 November 2026',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      expect(AdminArticleModel.validateArticle(validArticle), isEmpty);

      final invalidArticle = AdminArticleModel(
        id: 'art_invalid',
        title: '   ', // Kosong
        category: '', // Kosong
        summary: '  ', // Kosong
        content: '', // Kosong
        readDuration: 0, // <= 0 tidak valid
        status: 'unknown_status', // status tidak valid
        dateFormatted: '29 November 2026',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final errors = AdminArticleModel.validateArticle(invalidArticle);
      expect(errors.length, 6);
      expect(errors.any((e) => e.contains('Judul')), isTrue);
      expect(errors.any((e) => e.contains('Kategori')), isTrue);
      expect(errors.any((e) => e.contains('Ringkasan')), isTrue);
      expect(errors.any((e) => e.contains('Konten')), isTrue);
      expect(errors.any((e) => e.contains('Durasi')), isTrue);
      expect(errors.any((e) => e.contains('Status')), isTrue);
    });
  });

  group('STAGE 3C-1: Pencegahan Write Firebase Production & Keamanan', () {
    test('6. ArticleService.instance memiliki isWriteEnabled = false secara default', () {
      expect(ArticleService.instance.isWriteEnabled, isFalse);
    });

    test('7. Seluruh operasi tulis pada ArticleService.instance melempar StateError', () async {
      final service = ArticleService.instance;
      final dummyModel = AdminArticleModel(
        id: 'art_test_prod',
        title: 'Artikel Uji',
        category: 'Pola Hidup',
        summary: 'Ringkasan',
        content: 'Konten',
        readDuration: 5,
        status: 'published',
        dateFormatted: '29 November 2026',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      // A. Create
      expect(
        () => service.createArticle(dummyModel),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dinonaktifkan pada Stage 3C-1'),
          ),
        ),
      );

      // B. Update
      expect(
        () => service.updateArticle(dummyModel),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dinonaktifkan pada Stage 3C-1'),
          ),
        ),
      );

      // C. Publish
      expect(
        () => service.publishArticle('art_test_prod'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dinonaktifkan pada Stage 3C-1'),
          ),
        ),
      );

      // D. Archive
      expect(
        () => service.archiveArticle('art_test_prod'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dinonaktifkan pada Stage 3C-1'),
          ),
        ),
      );

      // E. Delete
      expect(
        () => service.deleteArchivedArticle('art_test_prod'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('dinonaktifkan pada Stage 3C-1'),
          ),
        ),
      );
    });

    test(
      '8. Pencegahan migrasi artikel dummy legacy dengan ID bawaan',
      () async {
        // Instance test dengan write diaktifkan
        final testStore = <String, Map<String, dynamic>>{};
        final testService = ArticleService.test(
          isWriteEnabled: true,
          mockStore: testStore,
        );

        // Periksa daftar ID dummy legacy
        expect(
          ArticleService.isLegacyDummyArticleId('art_koroner_001'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('art_nutrisi_002'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('art_olahraga_003'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('art_hipertensi_004'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('art_darurat_005'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('dummy_custom_id'),
          isTrue,
        );
        expect(
          ArticleService.isLegacyDummyArticleId('art_2026_valid_new_id'),
          isFalse,
        );

        // Percobaan membuat artikel dengan ID dummy wajib ditolak
        final dummyArticle = AdminArticleModel(
          id: 'art_koroner_001',
          title: 'Penyakit Jantung Koroner Dummy',
          category: 'Penyakit Jantung',
          summary: 'Dummy summary',
          content: 'Dummy content',
          readDuration: 6,
          status: 'published',
          dateFormatted: '22 September 2026',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        expect(
          () => testService.createArticle(dummyArticle),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('dilarang dimigrasikan ke Firestore'),
            ),
          ),
        );

        // Store tetap kosong, tidak ada artikel dummy yang tersimpan
        expect(testStore, isEmpty);
      },
    );

    test('9. Generator ID menghasilkan ID baru yang unik dan tidak bentrok dengan ID dummy', () {
      final id1 = ArticleService.generateArticleId();
      final id2 = ArticleService.generateArticleId();

      expect(id1, startsWith('art_'));
      expect(id2, startsWith('art_'));
      expect(id1, isNot(equals(id2)));
      expect(ArticleService.isLegacyDummyArticleId(id1), isFalse);
      expect(ArticleService.isLegacyDummyArticleId(id2), isFalse);
    });
  });

  group('STAGE 3C-1: Query Firestore Terisolasi (Pasien vs Admin)', () {
    late Map<String, Map<String, dynamic>> mockDatabase;
    late ArticleService testService;

    setUp(() {
      final now = DateTime(2026, 11, 29, 12, 0);
      mockDatabase = {
        'art_prod_001': {
          'title': 'Menjaga Kesehatan Pembuluh Darah',
          'category': 'Pola Hidup',
          'summary': 'Pola makan seimbang untuk elastisitas arteri.',
          'content': 'Konten lengkap artikel pembuluh darah...',
          'imageUrl': 'https://images.unsplash.com/photo-arteri',
          'readDuration': 5,
          'status': 'published',
          'authorName': 'dr. Amanda, Sp.JP',
          'authorUid': 'admin_amanda',
          'dateFormatted': '29 November 2026',
          'createdAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 2)),
          ),
          'publishedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 2)),
          ),
          'updatedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 2)),
          ),
        },
        'art_prod_002': {
          'title': 'Mengenal Gagal Jantung Kongestif',
          'category': 'Penyakit Jantung',
          'summary':
              'Gejala pembengkakan tungkai dan sesak napas saat berbaring.',
          'content':
              'Gagal jantung kongestif terjadi ketika pompa jantung melemah...',
          'imageUrl': 'https://images.unsplash.com/photo-gagal-jantung',
          'readDuration': 7,
          'status': 'published',
          'authorName': 'dr. Valent, Sp.JP',
          'authorUid': 'admin_valent',
          'dateFormatted': '28 November 2026',
          'createdAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 1)),
          ),
          'publishedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 1)),
          ),
          'updatedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 1)),
          ),
        },
        'art_draft_003': {
          'title': 'Draf Pedoman Terapi Hipertensi Baru',
          'category': 'Pencegahan',
          'summary': 'Draf internal panduan tensi 2027.',
          'content': 'Draf belum siap dipublikasikan ke pasien...',
          'imageUrl': '',
          'readDuration': 4,
          'status': 'draft',
          'authorName': 'dr. Valent, Sp.JP',
          'authorUid': 'admin_valent',
          'dateFormatted': '29 November 2026',
          'createdAt': Timestamp.fromDate(now),
          'publishedAt': null,
          'updatedAt': Timestamp.fromDate(now),
        },
        'art_archived_004': {
          'title': 'Artikel Panduan Lama Covid-19 dan Jantung',
          'category': 'Pencegahan',
          'summary': 'Panduan kardiovaskular era pandemi (sudah kedaluwarsa).',
          'content': 'Informasi ini telah digantikan oleh panduan terkini...',
          'imageUrl': '',
          'readDuration': 6,
          'status': 'archived',
          'authorName': 'Tim Medis HeartCare',
          'authorUid': 'admin_team',
          'dateFormatted': '10 Januari 2024',
          'createdAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 300)),
          ),
          'publishedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 300)),
          ),
          'updatedAt': Timestamp.fromDate(
            now.subtract(const Duration(days: 100)),
          ),
        },
      };

      testService = ArticleService.test(
        isWriteEnabled: true,
        mockStore: mockDatabase,
      );
    });

    test('10. Query getPublishedArticles HANYA mengembalikan status published (isolasi pasien)', () async {
      final patientArticles = await testService.getPublishedArticles();

      // Hanya 2 artikel yang published
      expect(patientArticles.length, 2);
      expect(patientArticles.every((a) => a.status == 'published'), isTrue);

      // Artikel draft dan archived tidak pernah bocor ke pasien
      final ids = patientArticles.map((a) => a.id).toList();
      expect(ids, contains('art_prod_001'));
      expect(ids, contains('art_prod_002'));
      expect(ids, isNot(contains('art_draft_003')));
      expect(ids, isNot(contains('art_archived_004')));
    });

    test('11. Query getPublishedArticles mendukung filter kategori dan pencarian kata kunci', () async {
      // Filter kategori 'Penyakit Jantung'
      final heartOnly = await testService.getPublishedArticles(
        category: 'Penyakit Jantung',
      );
      expect(heartOnly.length, 1);
      expect(heartOnly.first.id, 'art_prod_002');

      // Filter pencarian teks
      final searchResult = await testService.getPublishedArticles(
        searchQuery: 'elastisitas',
      );
      expect(searchResult.length, 1);
      expect(searchResult.first.id, 'art_prod_001');

      // Pencarian kata kunci yang tidak ada
      final emptyResult = await testService.getPublishedArticles(
        searchQuery: 'kata_kunci_mustahil',
      );
      expect(emptyResult, isEmpty);
    });

    test('12. getPublishedFeaturedArticles mengembalikan artikel published sesuai limit', () async {
      final featuredOne = await testService.getPublishedFeaturedArticles(
        limit: 1,
      );
      expect(featuredOne.length, 1);
      expect(featuredOne.first.status, 'published');

      final featuredTwo = await testService.getPublishedFeaturedArticles(
        limit: 2,
      );
      expect(featuredTwo.length, 2);
      expect(featuredTwo.every((a) => a.status == 'published'), isTrue);
    });

    test('13. getArticleById mengembalikan model jika ditemukan dan null jika tidak ada', () async {
      final article = await testService.getArticleById('art_prod_002');
      expect(article, isNotNull);
      expect(article!.title, 'Mengenal Gagal Jantung Kongestif');

      final notFound = await testService.getArticleById('art_non_existent');
      expect(notFound, isNull);

      final emptyId = await testService.getArticleById('   ');
      expect(emptyId, isNull);
    });

    test('14. getAllArticlesForAdmin mengembalikan seluruh artikel (draft, published, archived)', () async {
      final allAdminArticles = await testService.getAllArticlesForAdmin();
      expect(allAdminArticles.length, 4);

      // Filter tab Admin
      final drafts = await testService.getAllArticlesForAdmin(status: 'draft');
      expect(drafts.length, 1);
      expect(drafts.first.id, 'art_draft_003');

      final published = await testService.getAllArticlesForAdmin(
        status: 'published',
      );
      expect(published.length, 2);

      final archived = await testService.getAllArticlesForAdmin(
        status: 'archived',
      );
      expect(archived.length, 1);
      expect(archived.first.id, 'art_archived_004');
    });

    test('15. Siklus Hidup Artikel: publishArticle, archiveArticle, dan deleteArchivedArticle', () async {
      // A. Terbitkan draft
      await testService.publishArticle('art_draft_003');
      final publishedDraft = await testService.getArticleById('art_draft_003');
      expect(publishedDraft!.status, 'published');
      expect(publishedDraft.publishedAt, isNotNull);

      // B. Arsipkan artikel yang sebelumnya published
      await testService.archiveArticle('art_prod_001');
      final archivedArt = await testService.getArticleById('art_prod_001');
      expect(archivedArt!.status, 'archived');

      // Pasien sekarang tidak lagi bisa melihat art_prod_001
      final patientArticlesAfterArchive = await testService
          .getPublishedArticles();
      expect(
        patientArticlesAfterArchive.any((a) => a.id == 'art_prod_001'),
        isFalse,
      );

      // C. Hapus permanen artikel archived
      await testService.deleteArchivedArticle('art_prod_001');
      final deleted = await testService.getArticleById('art_prod_001');
      expect(deleted, isNull);

      // D. Coba hapus artikel yang belum archived -> harus melempar StateError
      expect(
        () => testService.deleteArchivedArticle(
          'art_prod_002',
        ), // status published
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains(
              'Hanya artikel dengan status "archived" yang boleh dihapus permanen',
            ),
          ),
        ),
      );
    });

    test(
      '16. Archive draft & archived ditolak oleh archiveArticle tanpa mengubah status, updatedAt, maupun publishedAt',
      () async {
        final draftSnapshotBefore = Map<String, dynamic>.from(
          mockDatabase['art_draft_003']!,
        );
        final archivedSnapshotBefore = Map<String, dynamic>.from(
          mockDatabase['art_archived_004']!,
        );

        // A. Archive draft ditolak
        await expectLater(
          testService.archiveArticle('art_draft_003'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Hanya artikel dengan status "published"'),
            ),
          ),
        );
        expect(mockDatabase['art_draft_003'], equals(draftSnapshotBefore));

        // B. Archive archived ditolak
        await expectLater(
          testService.archiveArticle('art_archived_004'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('sudah berstatus "archived"'),
            ),
          ),
        );
        expect(
          mockDatabase['art_archived_004'],
          equals(archivedSnapshotBefore),
        );
      },
    );

    test(
      '17. Delete draft dan published ditolak oleh deleteArchivedArticle tanpa menghapus atau mengubah dokumen',
      () async {
        final draftBefore = Map<String, dynamic>.from(
          mockDatabase['art_draft_003']!,
        );
        final publishedBefore = Map<String, dynamic>.from(
          mockDatabase['art_prod_001']!,
        );

        // A. Delete draft ditolak
        await expectLater(
          testService.deleteArchivedArticle('art_draft_003'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains(
                'Hanya artikel dengan status "archived" yang boleh dihapus permanen',
              ),
            ),
          ),
        );
        expect(mockDatabase.containsKey('art_draft_003'), isTrue);
        expect(mockDatabase['art_draft_003'], equals(draftBefore));

        // B. Delete published ditolak
        await expectLater(
          testService.deleteArchivedArticle('art_prod_001'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains(
                'Hanya artikel dengan status "archived" yang boleh dihapus permanen',
              ),
            ),
          ),
        );
        expect(mockDatabase.containsKey('art_prod_001'), isTrue);
        expect(mockDatabase['art_prod_001'], equals(publishedBefore));

        // C. Delete archived berhasil
        await testService.deleteArchivedArticle('art_archived_004');
        expect(mockDatabase.containsKey('art_archived_004'), isFalse);
      },
    );

    test(
      '18. Metadata id, createdAt, authorUid, authorName, dan publishedAt dipertahankan sepanjang lifecycle publish & archive',
      () async {
        final draftBefore = await testService.getArticleById('art_draft_003');
        expect(draftBefore!.publishedAt, isNull);

        await testService.publishArticle('art_draft_003');
        final afterPublish = await testService.getArticleById('art_draft_003');

        expect(afterPublish!.id, draftBefore.id);
        expect(afterPublish.createdAt, draftBefore.createdAt);
        expect(afterPublish.authorUid, draftBefore.authorUid);
        expect(afterPublish.authorName, draftBefore.authorName);
        expect(afterPublish.publishedAt, isNotNull);

        final firstPublishedAt = afterPublish.publishedAt!;

        await testService.archiveArticle('art_draft_003');
        final afterArchive = await testService.getArticleById('art_draft_003');

        expect(afterArchive!.status, 'archived');
        expect(afterArchive.id, draftBefore.id);
        expect(afterArchive.createdAt, draftBefore.createdAt);
        expect(afterArchive.authorUid, draftBefore.authorUid);
        expect(afterArchive.authorName, draftBefore.authorName);
        expect(afterArchive.publishedAt, equals(firstPublishedAt));
        expect(
          !afterArchive.updatedAt.isBefore(afterPublish.updatedAt),
          isTrue,
        );
      },
    );

    test(
      '19. deleteArchivedArticle menolak ID tidak ditemukan, ID kosong, dan ID whitespace tanpa mengubah dokumen lain',
      () async {
        final snapshotBefore = {
          for (final entry in mockDatabase.entries)
            entry.key: Map<String, dynamic>.from(entry.value),
        };

        // A. ID tidak ditemukan
        await expectLater(
          testService.deleteArchivedArticle('art_tidak_ada_999'),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('tidak ditemukan'),
            ),
          ),
        );

        // B. ID kosong
        await expectLater(
          testService.deleteArchivedArticle(''),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('tidak boleh kosong'),
            ),
          ),
        );

        // C. ID whitespace
        await expectLater(
          testService.deleteArchivedArticle('   \t '),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('tidak boleh kosong'),
            ),
          ),
        );

        // Seluruh dokumen lain & metadatanya tetap utuh
        expect(mockDatabase.keys, equals(snapshotBefore.keys));
        for (final key in snapshotBefore.keys) {
          expect(mockDatabase[key], equals(snapshotBefore[key]));
        }
      },
    );

    test(
      '20. deleteArchivedArticle menormalisasi spasi ID dan menjaga dokumen lain tetap utuh',
      () async {
        final prodBefore = Map<String, dynamic>.from(
          mockDatabase['art_prod_001']!,
        );
        final draftBefore = Map<String, dynamic>.from(
          mockDatabase['art_draft_003']!,
        );

        await testService.deleteArchivedArticle('  art_archived_004  ');

        expect(mockDatabase.containsKey('art_archived_004'), isFalse);
        expect(await testService.getArticleById('art_archived_004'), isNull);
        expect(mockDatabase['art_prod_001'], equals(prodBefore));
        expect(mockDatabase['art_draft_003'], equals(draftBefore));
      },
    );

    test(
      '21. updateArticle menolak ID tidak ditemukan tanpa upsert dan menolak ID kosong',
      () async {
        final snapshotBefore = {
          for (final entry in mockDatabase.entries)
            entry.key: Map<String, dynamic>.from(entry.value),
        };
        final now = DateTime(2026, 11, 20);

        final missingArticle = AdminArticleModel(
          id: 'art_missing_update_001',
          title: 'Artikel Tidak Ada',
          category: 'Pola Hidup',
          summary: 'Ringkasan valid.',
          content: 'Konten valid.',
          readDuration: 5,
          status: 'draft',
          dateFormatted: '20 November 2026',
          createdAt: now,
          updatedAt: now,
        );

        await expectLater(
          testService.updateArticle(missingArticle),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('tidak ditemukan'),
            ),
          ),
        );
        expect(mockDatabase.containsKey('art_missing_update_001'), isFalse);

        final emptyIdArticle = missingArticle.copyWith(id: '   ');
        await expectLater(
          testService.updateArticle(emptyIdArticle),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('tidak boleh kosong'),
            ),
          ),
        );

        expect(mockDatabase.keys, equals(snapshotBefore.keys));
        for (final key in snapshotBefore.keys) {
          expect(mockDatabase[key], equals(snapshotBefore[key]));
        }
      },
    );

    test(
      '22. publishArticle dan archiveArticle menormalisasi spasi ID serta menolak ID kosong/whitespace',
      () async {
        // ID kosong & whitespace ditolak pada publishArticle & archiveArticle
        for (final invalidId in ['', '   \t ']) {
          await expectLater(
            testService.publishArticle(invalidId),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                contains('tidak boleh kosong'),
              ),
            ),
          );
          await expectLater(
            testService.archiveArticle(invalidId),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                contains('tidak boleh kosong'),
              ),
            ),
          );
        }

        // Pesan not-found memakai ID yang sudah dinormalisasi (tanpa spasi tepi)
        await expectLater(
          testService.publishArticle('  art_not_found_trim  '),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              equals('Artikel dengan ID art_not_found_trim tidak ditemukan.'),
            ),
          ),
        );
        await expectLater(
          testService.archiveArticle('  art_not_found_trim  '),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              equals('Artikel dengan ID art_not_found_trim tidak ditemukan.'),
            ),
          ),
        );

        // Normalisasi ID dengan spasi tetap berhasil saat dokumen valid
        await testService.publishArticle('  art_draft_003  ');
        expect(
          (await testService.getArticleById('art_draft_003'))!.status,
          'published',
        );

        await testService.archiveArticle('  art_prod_001  ');
        expect(
          (await testService.getArticleById('art_prod_001'))!.status,
          'archived',
        );
      },
    );

    test(
      '23. Standarisasi dateFormatted: mengikuti createdAt saat draft, diperbarui saat publish pertama, dan dipertahankan saat edit/archive bersama createdAt',
      () async {
        final createdAtOld = DateTime(2026, 10, 5, 8, 30);
        final draftDateStr = AdminArticleModel.formatIndonesianDate(
          createdAtOld,
        );
        final oldDraft = AdminArticleModel(
          id: 'art_date_std_001',
          title: 'Artikel Tanggal Draft Lama',
          category: 'Pencegahan',
          summary: 'Ringkasan awal.',
          content: 'Konten awal.',
          readDuration: 4,
          status: 'draft',
          authorName: 'dr. Valent, Sp.JP',
          authorUid: 'uid_valent',
          dateFormatted: draftDateStr,
          createdAt: createdAtOld,
          publishedAt: null,
          updatedAt: createdAtOld,
        );

        await testService.createArticle(oldDraft);
        final created = await testService.getArticleById('art_date_std_001');
        expect(created!.dateFormatted, draftDateStr);
        expect(created.publishedAt, isNull);
        expect(created.createdAt, createdAtOld);

        // Publish pertama -> dateFormatted diperbarui sesuai publishedAt, createdAt tetap
        await testService.publishArticle('art_date_std_001');
        final published = await testService.getArticleById('art_date_std_001');
        expect(published!.publishedAt, isNotNull);
        final expectedPublishDate = AdminArticleModel.formatIndonesianDate(
          published.publishedAt!,
        );
        expect(published.dateFormatted, expectedPublishDate);
        expect(published.createdAt, createdAtOld);

        // Edit artikel published -> dateFormatted, publishedAt, dan createdAt tetap
        final editedModel = published.copyWith(
          title: 'Artikel Tanggal Draft Lama (Revisi)',
          updatedAt: DateTime(2026, 12, 1, 9, 0),
        );
        await testService.updateArticle(editedModel);
        final afterEdit = await testService.getArticleById('art_date_std_001');
        expect(afterEdit!.dateFormatted, expectedPublishDate);
        expect(afterEdit.publishedAt, published.publishedAt);
        expect(afterEdit.createdAt, createdAtOld);

        // Archive -> dateFormatted, publishedAt, dan createdAt tetap
        await testService.archiveArticle('art_date_std_001');
        final afterArchive = await testService.getArticleById(
          'art_date_std_001',
        );
        expect(afterArchive!.status, 'archived');
        expect(afterArchive.dateFormatted, expectedPublishDate);
        expect(afterArchive.publishedAt, published.publishedAt);
        expect(afterArchive.createdAt, createdAtOld);
      },
    );
  });
}
