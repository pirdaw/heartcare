// ignore_for_file: subtype_of_sealed_class
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/models/admin_models.dart';
import 'package:heartcare/services/article_service.dart';
import 'package:heartcare/services/auth_service.dart';

class _FakeIdTokenResult extends Fake implements IdTokenResult {
  _FakeIdTokenResult(this._claims);
  final Map<String, dynamic> _claims;

  @override
  Map<String, dynamic>? get claims => _claims;
}

class _FakeClaimUser extends Fake implements User {
  _FakeClaimUser({
    required this.uid,
    Map<String, dynamic> claims = const {},
    this.displayName = 'Admin Uji',
  }) : _claims = claims;

  @override
  final String uid;

  @override
  final String? displayName;

  @override
  String? get email => '$uid@heartcare.id';

  final Map<String, dynamic> _claims;

  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async {
    return _FakeIdTokenResult(_claims);
  }
}

class _FakeArticleAuth extends Fake implements FirebaseAuth {
  _FakeArticleAuth([this._user]);
  User? _user;

  @override
  User? get currentUser => _user;

  void setUser(User? user) => _user = user;
}

class _FakeArticleDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeArticleDocSnapshot(this._id, this._data);
  final String _id;
  final Map<String, dynamic>? _data;

  @override
  String get id => _id;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);
}

class _FakeArticleQueryDocSnapshot extends Fake
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeArticleQueryDocSnapshot(this._id, this._data);
  final String _id;
  final Map<String, dynamic> _data;

  @override
  String get id => _id;

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => Map<String, dynamic>.from(_data);
}

class _FakeArticleQuerySnapshot extends Fake
    implements QuerySnapshot<Map<String, dynamic>> {
  _FakeArticleQuerySnapshot(this._docs);
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _docs;

  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => _docs;
}

class _FakeArticleQuery extends Fake implements Query<Map<String, dynamic>> {
  _FakeArticleQuery(
    this._store,
    this._collectionPath, {
    List<({String field, Object? value})>? filters,
    int? limitCount,
  }) : _filters = filters ?? const [],
       _limitCount = limitCount;

  final _FakeArticleFirestore _store;
  final String _collectionPath;
  final List<({String field, Object? value})> _filters;
  final int? _limitCount;

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return _FakeArticleQuery(
      _store,
      _collectionPath,
      filters: [..._filters, (field: field.toString(), value: isEqualTo)],
      limitCount: _limitCount,
    );
  }

  @override
  Query<Map<String, dynamic>> limit(int limit) {
    return _FakeArticleQuery(
      _store,
      _collectionPath,
      filters: _filters,
      limitCount: limit,
    );
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    _store.throwIfInjected('get', _collectionPath);
    final prefix = '$_collectionPath/';
    final results = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    for (final entry in _store.docs.entries) {
      if (!entry.key.startsWith(prefix)) continue;
      final docId = entry.key.substring(prefix.length);
      if (docId.contains('/')) continue;
      var matches = true;
      for (final f in _filters) {
        if (entry.value[f.field] != f.value) {
          matches = false;
          break;
        }
      }
      if (matches) {
        results.add(_FakeArticleQueryDocSnapshot(docId, entry.value));
      }
    }
    final limited = (_limitCount != null && results.length > _limitCount)
        ? results.sublist(0, _limitCount)
        : results;
    return _FakeArticleQuerySnapshot(limited);
  }
}

class _FakeArticleDocRef extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _FakeArticleDocRef(this._store, this._path);
  final _FakeArticleFirestore _store;
  final String _path;

  @override
  String get id => _path.split('/').last;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    _store.throwIfInjected('get', _path);
    return _FakeArticleDocSnapshot(id, _store.docs[_path]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _store.throwIfInjected('set', _path);
    _store.rawWrites.add((
      op: 'set',
      path: _path,
      raw: Map<String, dynamic>.from(data),
    ));
    _store.docs[_path] = _store.resolveServerTimestamps(data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    _store.throwIfInjected('update', _path);
    final mapped = data.map((k, v) => MapEntry(k.toString(), v));
    _store.rawWrites.add((
      op: 'update',
      path: _path,
      raw: Map<String, dynamic>.from(mapped),
    ));
    final existing = Map<String, dynamic>.from(_store.docs[_path] ?? {});
    existing.addAll(_store.resolveServerTimestamps(mapped));
    _store.docs[_path] = existing;
  }

  @override
  Future<void> delete() async {
    _store.throwIfInjected('delete', _path);
    _store.rawWrites.add((op: 'delete', path: _path, raw: const {}));
    _store.docs.remove(_path);
  }
}

class _FakeArticleCollectionRef extends _FakeArticleQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeArticleCollectionRef(super.store, super.collectionPath);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    return _FakeArticleDocRef(_store, '$_collectionPath/${path ?? 'auto'}');
  }
}

class _FakeArticleFirestore extends Fake implements FirebaseFirestore {
  DateTime serverNow = DateTime(2026, 12, 1, 14, 0);
  final Map<String, Map<String, dynamic>> docs = {};
  final List<({String op, String path, Map<String, dynamic> raw})> rawWrites =
      [];
  FirebaseException? injectedError;
  String? injectedOp;

  void throwIfInjected(String op, String path) {
    if (injectedError != null && (injectedOp == null || injectedOp == op)) {
      throw injectedError!;
    }
  }

  Map<String, dynamic> resolveServerTimestamps(Map<String, dynamic> input) {
    return input.map(
      (k, v) =>
          MapEntry(k, v is FieldValue ? Timestamp.fromDate(serverNow) : v),
    );
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeArticleCollectionRef(this, collectionPath);
  }
}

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

  group(
    'STAGE 3C-1 / STAGE 2: Write Enablement & Custom Claims Auth Guard',
    () {
      tearDown(() {
        AuthService.mockCurrentUser = null;
        ArticleService.mockInstance = null;
      });

      test('6. ArticleService.instance aktif menulis (isWriteEnabled = true) & penjaga pengujian tetap tersedia', () {
        expect(ArticleService.instance.isWriteEnabled, isTrue);
        final lockedTestService = ArticleService.test(isWriteEnabled: false);
        expect(lockedTestService.isWriteEnabled, isFalse);
      });

      test('7. Seluruh operasi tulis pada ArticleService.instance menolak pengguna tanpa Custom Claims admin', () async {
        final service = ArticleService.instance;
        AuthService.mockCurrentUser = _FakeClaimUser(
          uid: 'user_non_admin_01',
          claims: const {'role': 'admin'}, // Bukan Custom Claim admin == true
        );
        final dummyModel = AdminArticleModel(
          id: 'art_test_prod',
          title: 'Artikel Uji',
          category: 'Pola Hidup',
          summary: 'Ringkasan',
          content: 'Konten',
          readDuration: 5,
          status: 'draft',
          dateFormatted: '29 November 2026',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        for (final op in <Future<void> Function()>[
          () => service.createArticle(dummyModel),
          () => service.updateArticle(dummyModel),
          () => service.publishArticle('art_test_prod'),
          () => service.archiveArticle('art_test_prod'),
          () => service.deleteArchivedArticle('art_test_prod'),
        ]) {
          await expectLater(
            op(),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                contains('Custom Claims admin == true'),
              ),
            ),
          );
        }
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
    },
  );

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

    test('16. Archive draft & archived ditolak oleh archiveArticle tanpa mengubah status, updatedAt, maupun publishedAt', () async {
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
      expect(mockDatabase['art_archived_004'], equals(archivedSnapshotBefore));
    });

    test('17. Delete draft dan published ditolak oleh deleteArchivedArticle tanpa menghapus atau mengubah dokumen', () async {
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
    });

    test('18. Metadata id, createdAt, authorUid, authorName, dan publishedAt dipertahankan sepanjang lifecycle publish & archive', () async {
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
      expect(!afterArchive.updatedAt.isBefore(afterPublish.updatedAt), isTrue);
    });

    test('19. deleteArchivedArticle menolak ID tidak ditemukan, ID kosong, dan ID whitespace tanpa mengubah dokumen lain', () async {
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
    });

    test('20. deleteArchivedArticle menormalisasi spasi ID dan menjaga dokumen lain tetap utuh', () async {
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
    });

    test('21. updateArticle menolak ID tidak ditemukan tanpa upsert dan menolak ID kosong', () async {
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
    });

    test('22. publishArticle dan archiveArticle menormalisasi spasi ID serta menolak ID kosong/whitespace', () async {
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
    });

    test('23. Standarisasi dateFormatted: mengikuti createdAt saat draft, diperbarui saat publish pertama, dan dipertahankan saat edit/archive bersama createdAt', () async {
      final createdAtOld = DateTime(2026, 10, 5, 8, 30);
      final draftDateStr = AdminArticleModel.formatIndonesianDate(createdAtOld);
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
      final afterArchive = await testService.getArticleById('art_date_std_001');
      expect(afterArchive!.status, 'archived');
      expect(afterArchive.dateFormatted, expectedPublishDate);
      expect(afterArchive.publishedAt, published.publishedAt);
      expect(afterArchive.createdAt, createdAtOld);
    });
  });

  group(
    'STAGE 2: Admin Article Firestore CRUD, Custom Claims & Server Timestamps',
    () {
      late _FakeArticleFirestore fakeFirestore;
      late _FakeArticleAuth fakeAuth;
      late ArticleService firestoreService;

      AdminArticleModel makeSampleArticle({
        String id = 'art_stage2_001',
        String status = 'draft',
        DateTime? createdAt,
        DateTime? publishedAt,
        DateTime? updatedAt,
        String authorUid = 'admin_uid',
        String authorName = 'dr. Admin, Sp.JP',
      }) {
        final base = createdAt ?? DateTime(2026, 12, 1, 9, 0);
        return AdminArticleModel(
          id: id,
          title: 'Panduan Hipertensi Stage 2',
          category: 'Pencegahan',
          summary: 'Ringkasan panduan tekanan darah.',
          content: 'Konten lengkap panduan medis tekanan darah.',
          imageUrl: 'https://images.unsplash.com/photo-htn',
          readDuration: 6,
          status: status,
          authorName: authorName,
          authorUid: authorUid,
          dateFormatted: AdminArticleModel.formatIndonesianDate(
            publishedAt ?? base,
          ),
          createdAt: base,
          publishedAt: publishedAt,
          updatedAt: updatedAt ?? base,
        );
      }

      setUp(() {
        fakeFirestore = _FakeArticleFirestore();
        fakeAuth = _FakeArticleAuth(
          _FakeClaimUser(
            uid: 'admin_claims_uid',
            claims: const {'admin': true},
            displayName: 'dr. Admin, Sp.JP',
          ),
        );
        firestoreService = ArticleService.test(
          firestore: fakeFirestore,
          auth: fakeAuth,
          isWriteEnabled: true,
        );
      });

      test('24. Menolak operasi tulis jika unauthenticated atau hanya mengandalkan Firestore role admin tanpa Custom Claims', () async {
        // Skenario 1: Unauthenticated
        fakeAuth.setUser(null);
        expect(await firestoreService.verifyAdminAccess(), isFalse);
        await expectLater(
          firestoreService.createArticle(makeSampleArticle()),
          throwsA(isA<StateError>()),
        );
        expect(fakeFirestore.rawWrites, isEmpty);

        // Skenario 2: Firestore users/{uid} memiliki role: 'admin', namun Custom Claims kosong
        const spoofUid = 'spoof_firestore_admin_uid';
        fakeFirestore.docs['users/$spoofUid'] = {
          'uid': spoofUid,
          'role': 'admin',
        };
        fakeAuth.setUser(
          _FakeClaimUser(uid: spoofUid, claims: const {'role': 'admin'}),
        );

        expect(await firestoreService.verifyAdminAccess(), isFalse);
        for (final op in <Future<void> Function()>[
          () => firestoreService.createArticle(makeSampleArticle()),
          () => firestoreService.updateArticle(makeSampleArticle()),
          () => firestoreService.publishArticle('art_stage2_001'),
          () => firestoreService.archiveArticle('art_stage2_001'),
          () => firestoreService.deleteArchivedArticle('art_stage2_001'),
        ]) {
          await expectLater(op(), throwsA(isA<StateError>()));
        }
        expect(fakeFirestore.rawWrites, isEmpty);
      });

      test('25. Create draft dengan serverTimestamp, authorUid auth, dan penolakan create status archived', () async {
        final serverCreateTime = DateTime(2026, 12, 1, 10, 30);
        fakeFirestore.serverNow = serverCreateTime;

        final draft = makeSampleArticle(id: 'art_s2_create', status: 'draft');
        await firestoreService.createArticle(draft);

        expect(fakeFirestore.rawWrites.length, 1);
        final raw = fakeFirestore.rawWrites.single.raw;
        expect(raw['createdAt'], isA<FieldValue>());
        expect(raw['updatedAt'], isA<FieldValue>());
        expect(raw['publishedAt'], isNull);
        expect(raw['authorUid'], 'admin_claims_uid');
        expect(raw['status'], 'draft');

        // Tolak membuat artikel langsung berstatus archived
        await expectLater(
          firestoreService.createArticle(
            makeSampleArticle(id: 'art_s2_bad_arch', status: 'archived'),
          ),
          throwsA(isA<StateError>()),
        );
      });

      test('26. Siklus penuh Firestore: create -> publish -> update preserves metadata -> archive -> delete & isolasi pasien', () async {
        // 1. Create draft
        final tCreate = DateTime(2026, 12, 1, 10, 0);
        fakeFirestore.serverNow = tCreate;
        await firestoreService.createArticle(
          makeSampleArticle(id: 'art_s2_flow', status: 'draft'),
        );

        // Pasien tidak bisa membaca draft; Admin bisa membaca semua status
        expect(await firestoreService.getPublishedArticles(), isEmpty);
        expect(
          await firestoreService.getPublishedArticleById('art_s2_flow'),
          isNull,
        );
        expect((await firestoreService.getAllArticlesForAdmin()).length, 1);

        // Archive draft ditolak
        await expectLater(
          firestoreService.archiveArticle('art_s2_flow'),
          throwsA(isA<StateError>()),
        );

        // Delete draft ditolak
        await expectLater(
          firestoreService.deleteArchivedArticle('art_s2_flow'),
          throwsA(isA<StateError>()),
        );

        // 2. Publish draft
        final tPublish = DateTime(2026, 12, 1, 11, 0);
        fakeFirestore.serverNow = tPublish;
        await firestoreService.publishArticle('art_s2_flow');

        final afterPub = await firestoreService.getArticleById('art_s2_flow');
        expect(afterPub!.status, 'published');
        expect(afterPub.createdAt, tCreate);
        expect(afterPub.publishedAt, tPublish);
        expect(afterPub.authorUid, 'admin_claims_uid');

        // Pasien sekarang bisa membaca published
        final patientList = await firestoreService.getPublishedArticles();
        expect(patientList.length, 1);
        expect(patientList.single.id, 'art_s2_flow');
        final patientDetail = await firestoreService.getPublishedArticleById(
          'art_s2_flow',
        );
        expect(patientDetail, isNotNull);

        // Tolak publish ulang yang sudah published
        await expectLater(
          firestoreService.publishArticle('art_s2_flow'),
          throwsA(isA<StateError>()),
        );

        // 3. Update artikel terbit dengan attempt mengubah metadata -> metadata immutable tetap terjaga
        final tUpdate = DateTime(2026, 12, 1, 12, 0);
        fakeFirestore.serverNow = tUpdate;
        final editedWithTamperedMeta = makeSampleArticle(
          id: 'art_s2_flow',
          status: 'published',
          createdAt: DateTime(2020, 1, 1),
          publishedAt: DateTime(2020, 1, 2),
          authorUid: 'other_uid',
          authorName: 'Penulis Palsu',
        ).copyWith(title: 'Judul Terbarui Stage 2');
        await firestoreService.updateArticle(editedWithTamperedMeta);

        final afterEdit = await firestoreService.getArticleById('art_s2_flow');
        expect(afterEdit!.title, 'Judul Terbarui Stage 2');
        expect(afterEdit.createdAt, tCreate);
        expect(afterEdit.publishedAt, tPublish);
        expect(afterEdit.authorUid, 'admin_claims_uid');
        expect(afterEdit.authorName, 'dr. Admin, Sp.JP');
        expect(afterEdit.updatedAt, tUpdate);

        // 4. Archive published -> hilang dari pasien, tetap terbaca admin
        final tArchive = DateTime(2026, 12, 1, 13, 0);
        fakeFirestore.serverNow = tArchive;
        await firestoreService.archiveArticle('art_s2_flow');
        expect(await firestoreService.getPublishedArticles(), isEmpty);
        expect(
          await firestoreService.getPublishedArticleById('art_s2_flow'),
          isNull,
        );
        expect(
          (await firestoreService.getAllArticlesForAdmin(status: 'archived'))
              .length,
          1,
        );

        // Transisi ilegal archived -> published via updateArticle ditolak
        await expectLater(
          firestoreService.updateArticle(
            afterEdit.copyWith(status: 'published'),
          ),
          throwsA(isA<StateError>()),
        );

        // 5. Delete archived berhasil
        await firestoreService.deleteArchivedArticle('art_s2_flow');
        expect(await firestoreService.getArticleById('art_s2_flow'), isNull);
      });

      test('27. Penanganan FirebaseException informatif & isolasi permission-denied pada getPublishedArticleById', () async {
        fakeFirestore.injectedError = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        );
        fakeFirestore.injectedOp = 'get';

        // Pasien yang terkena permission-denied tidak melihat draft/archived
        expect(
          await firestoreService.getPublishedArticleById('art_secret_draft'),
          isNull,
        );

        // Operasi tulis admin memetakan FirebaseException ke StateError informatif
        fakeFirestore.injectedOp = 'set';
        await expectLater(
          firestoreService.createArticle(
            makeSampleArticle(id: 'art_s2_err', status: 'draft'),
          ),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('Izin Firestore ditolak'),
            ),
          ),
        );
      });

      test('28. Konsistensi lifecycle: tolak published->draft, archived->draft, archived->published, draft->archived sebelum tulis Firestore dan tetap izinkan transisi legal', () async {
        // Siapkan artikel draft, published, dan archived melalui alur resmi
        final tCreate = DateTime(2026, 12, 1, 9, 0);
        fakeFirestore.serverNow = tCreate;
        await firestoreService.createArticle(
          makeSampleArticle(id: 'art_lc_draft', status: 'draft'),
        );
        await firestoreService.createArticle(
          makeSampleArticle(id: 'art_lc_pub', status: 'draft'),
        );
        await firestoreService.createArticle(
          makeSampleArticle(id: 'art_lc_arc', status: 'draft'),
        );

        final tPub = DateTime(2026, 12, 1, 10, 0);
        fakeFirestore.serverNow = tPub;
        await firestoreService.publishArticle('art_lc_pub');
        await firestoreService.publishArticle('art_lc_arc');

        final tArc = DateTime(2026, 12, 1, 11, 0);
        fakeFirestore.serverNow = tArc;
        await firestoreService.archiveArticle('art_lc_arc');

        final draftDoc = await firestoreService.getArticleById('art_lc_draft');
        final pubDoc = await firestoreService.getArticleById('art_lc_pub');
        final arcDoc = await firestoreService.getArticleById('art_lc_arc');

        // Reset pencatatan tulis Firestore sebelum menguji transisi ilegal
        fakeFirestore.rawWrites.clear();

        // 1. Tolak semua transisi ilegal sebelum menulis ke Firestore
        final illegalCases = <AdminArticleModel>[
          pubDoc!.copyWith(status: 'draft'), // published -> draft
          arcDoc!.copyWith(status: 'draft'), // archived -> draft
          arcDoc.copyWith(status: 'published'), // archived -> published
          draftDoc!.copyWith(status: 'archived'), // draft -> archived
        ];

        for (final invalidUpdate in illegalCases) {
          await expectLater(
            firestoreService.updateArticle(invalidUpdate),
            throwsA(
              isA<StateError>().having(
                (e) => e.message,
                'message',
                contains('tidak diizinkan'),
              ),
            ),
          );
        }
        expect(fakeFirestore.rawWrites, isEmpty);

        // Pastikan status dokumen tidak berubah akibat penolakan
        expect((await firestoreService.getArticleById('art_lc_draft'))!.status, 'draft');
        expect((await firestoreService.getArticleById('art_lc_pub'))!.status, 'published');
        expect((await firestoreService.getArticleById('art_lc_arc'))!.status, 'archived');

        // 2. Pastikan seluruh transisi legal tetap bekerja & menjaga metadata
        // draft -> draft
        fakeFirestore.serverNow = DateTime(2026, 12, 1, 12, 0);
        await firestoreService.updateArticle(
          draftDoc.copyWith(title: 'Draft Direvisi Legal'),
        );
        final draftEdited = await firestoreService.getArticleById('art_lc_draft');
        expect(draftEdited!.status, 'draft');
        expect(draftEdited.title, 'Draft Direvisi Legal');
        expect(draftEdited.publishedAt, isNull);

        // draft -> published
        final tDraftPub = DateTime(2026, 12, 1, 13, 0);
        fakeFirestore.serverNow = tDraftPub;
        await firestoreService.publishArticle('art_lc_draft');
        final draftPublished = await firestoreService.getArticleById('art_lc_draft');
        expect(draftPublished!.status, 'published');
        expect(draftPublished.publishedAt, tDraftPub);

        // published -> published
        fakeFirestore.serverNow = DateTime(2026, 12, 1, 14, 0);
        await firestoreService.updateArticle(
          pubDoc.copyWith(title: 'Published Direvisi Legal'),
        );
        final pubEdited = await firestoreService.getArticleById('art_lc_pub');
        expect(pubEdited!.status, 'published');
        expect(pubEdited.title, 'Published Direvisi Legal');
        expect(pubEdited.publishedAt, tPub);

        // published -> archived
        fakeFirestore.serverNow = DateTime(2026, 12, 1, 15, 0);
        await firestoreService.archiveArticle('art_lc_pub');
        final pubArchived = await firestoreService.getArticleById('art_lc_pub');
        expect(pubArchived!.status, 'archived');
        expect(pubArchived.publishedAt, tPub);

        // archived -> archived (edit konten sambil mempertahankan metadata)
        final tArcEdit = DateTime(2026, 12, 1, 16, 0);
        fakeFirestore.serverNow = tArcEdit;
        await firestoreService.updateArticle(
          arcDoc.copyWith(
            title: 'Archived Direvisi Legal',
            summary: 'Ringkasan arsip legal.',
            content: 'Konten arsip tetap tersunting sambil berstatus archived.',
          ),
        );
        final arcEdited = await firestoreService.getArticleById('art_lc_arc');
        expect(arcEdited!.status, 'archived');
        expect(arcEdited.title, 'Archived Direvisi Legal');
        expect(arcEdited.createdAt, tCreate);
        expect(arcEdited.publishedAt, tPub);
        expect(arcEdited.authorUid, 'admin_claims_uid');
        expect(arcEdited.authorName, 'dr. Admin, Sp.JP');
        expect(arcEdited.updatedAt, tArcEdit);

        // delete hanya untuk archived
        await firestoreService.deleteArchivedArticle('art_lc_arc');
        expect(await firestoreService.getArticleById('art_lc_arc'), isNull);
      });
    },
  );
}
