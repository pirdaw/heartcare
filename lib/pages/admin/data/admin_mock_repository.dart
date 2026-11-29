import 'package:flutter/foundation.dart';

import '../models/admin_models.dart';

/// Repository Mock In-Memory untuk Admin Dashboard HeartCare (Tahap 2C).
/// Mengelola state dokter dan artikel secara reaktif tanpa efek samping ke Firebase.
class AdminMockRepository {
  AdminMockRepository._();
  static final AdminMockRepository instance = AdminMockRepository._();

  final ValueNotifier<List<AdminDoctorModel>> doctorsNotifier =
      ValueNotifier<List<AdminDoctorModel>>(_initialDoctors);

  final ValueNotifier<List<AdminArticleModel>> articlesNotifier =
      ValueNotifier<List<AdminArticleModel>>(_initialArticles);

  List<AdminDoctorModel> get doctors => doctorsNotifier.value;
  List<AdminArticleModel> get articles => articlesNotifier.value;

  /// Mereset state in-memory ke seed data awal (untuk keperluan testing/isolasi).
  void reset() {
    doctorsNotifier.value = List<AdminDoctorModel>.from(_initialDoctors);
    articlesNotifier.value = List<AdminArticleModel>.from(_initialArticles);
  }

  // ===========================================================================
  // OPERASI MANAJEMEN DOKTER (MOCK DATA ONLY - TAHAP 2C)
  // ===========================================================================

  /// Menambahkan dokter baru ke list lokal
  /// TODO: Integrate trusted backend in Stage 3 (via Firebase Cloud Functions / Admin SDK)
  void addDoctor(AdminDoctorModel doctor) {
    final current = List<AdminDoctorModel>.from(doctorsNotifier.value);
    current.insert(0, doctor);
    doctorsNotifier.value = current;
  }

  /// Memperbarui informasi dokter
  /// TODO: Integrate trusted backend in Stage 3
  void updateDoctor(AdminDoctorModel updatedDoctor) {
    final current = List<AdminDoctorModel>.from(doctorsNotifier.value);
    final index = current.indexWhere((d) => d.uid == updatedDoctor.uid);
    if (index != -1) {
      current[index] = updatedDoctor;
      doctorsNotifier.value = current;
    }
  }

  /// Mengubah status aktif/nonaktif akun dokter
  /// TODO: Integrate trusted backend in Stage 3
  void toggleDoctorActive(String uid) {
    final current = List<AdminDoctorModel>.from(doctorsNotifier.value);
    final index = current.indexWhere((d) => d.uid == uid);
    if (index != -1) {
      final doc = current[index];
      current[index] = doc.copyWith(
        isActive: !doc.isActive,
        updatedAt: DateTime.now(),
      );
      doctorsNotifier.value = current;
    }
  }

  /// Mengubah status verifikasi SIP dokter oleh admin
  /// TODO: Integrate trusted backend in Stage 3
  void toggleDoctorVerified(String uid) {
    final current = List<AdminDoctorModel>.from(doctorsNotifier.value);
    final index = current.indexWhere((d) => d.uid == uid);
    if (index != -1) {
      final doc = current[index];
      current[index] = doc.copyWith(
        verifiedByAdmin: !doc.verifiedByAdmin,
        updatedAt: DateTime.now(),
      );
      doctorsNotifier.value = current;
    }
  }

  // ===========================================================================
  // OPERASI MANAJEMEN ARTIKEL (MOCK DATA ONLY - TAHAP 2C)
  // ===========================================================================

  /// Menambahkan artikel baru
  /// TODO: Integrate trusted backend in Stage 3 (via Firestore write with security rules)
  void addArticle(AdminArticleModel article) {
    final current = List<AdminArticleModel>.from(articlesNotifier.value);
    current.insert(0, article);
    articlesNotifier.value = current;
  }

  /// Memperbarui artikel
  /// TODO: Integrate trusted backend in Stage 3
  void updateArticle(AdminArticleModel updatedArticle) {
    final current = List<AdminArticleModel>.from(articlesNotifier.value);
    final index = current.indexWhere((a) => a.id == updatedArticle.id);
    if (index != -1) {
      current[index] = updatedArticle;
      articlesNotifier.value = current;
    }
  }

  /// Mengubah status publikasi artikel ('published', 'draft', 'archived')
  /// TODO: Integrate trusted backend in Stage 3
  void setArticleStatus(String id, String status) {
    final current = List<AdminArticleModel>.from(articlesNotifier.value);
    final index = current.indexWhere((a) => a.id == id);
    if (index != -1) {
      final art = current[index];
      current[index] = art.copyWith(
        status: status,
        publishedAt: status == 'published'
            ? (art.publishedAt ?? DateTime.now())
            : art.publishedAt,
        updatedAt: DateTime.now(),
      );
      articlesNotifier.value = current;
    }
  }

  /// Menghapus artikel permanen (hanya diizinkan jika sudah diarsipkan)
  /// TODO: Integrate trusted backend in Stage 3
  void deleteArticle(String id) {
    final current = List<AdminArticleModel>.from(articlesNotifier.value);
    current.removeWhere((a) => a.id == id);
    articlesNotifier.value = current;
  }

  // ===========================================================================
  // DATA AWAL (SEED DUMMY DATA TAHAP 2C)
  // ===========================================================================

  static final List<AdminDoctorModel> _initialDoctors = [
    AdminDoctorModel(
      uid: 'doc_mock_001',
      nama: 'dr. Siti Rahma, Sp.JP',
      email: 'siti.rahma@heartcare.id',
      sip: 'SIP.440/123/DISKES/2026',
      sipExpiry: '31 Desember 2028',
      spesialis: 'Spesialis Jantung & Pembuluh Darah (Sp.JP)',
      lokasi: 'RS Jantung Harapan / Klinik HeartCare',
      telepon: '081234567890',
      foto: '',
      tentang: 'Dokter spesialis kardiovaskular dengan pengalaman lebih dari 10 tahun di bidang kardiologi intervensi dan pencegahan penyakit jantung koroner.',
      isActive: true,
      verifiedByAdmin: true,
      isOnline: true, // Mock indicator
      createdAt: DateTime(2026, 1, 10),
      updatedAt: DateTime(2026, 11, 20),
    ),
    AdminDoctorModel(
      uid: 'doc_mock_002',
      nama: 'dr. Budi Santoso, Sp.JP',
      email: 'budi.santoso@heartcare.id',
      sip: 'SIP.440/456/DISKES/2025',
      sipExpiry: '20 Agustus 2027',
      spesialis: 'Spesialis Kardiovaskular & Aritmia',
      lokasi: 'RS Jantung Harapan',
      telepon: '081298765432',
      foto: '',
      tentang: 'Fokus penanganan aritmia, pemasangan pacu jantung, dan tatalaksana komprehensif gagal jantung kongestif.',
      isActive: true,
      verifiedByAdmin: true,
      isOnline: false, // Mock indicator
      createdAt: DateTime(2026, 2, 14),
      updatedAt: DateTime(2026, 11, 15),
    ),
    AdminDoctorModel(
      uid: 'doc_mock_003',
      nama: 'dr. Maya Indah, Sp.BTKV',
      email: 'maya.indah@heartcare.id',
      sip: 'SIP.440/789/DISKES/2026',
      sipExpiry: '15 Desember 2026',
      spesialis: 'Spesialis Bedah Toraks & Kardiovaskular',
      lokasi: 'Pusat Jantung Terpadu',
      telepon: '081345678901',
      foto: '',
      tentang: 'Dokter baru bergabung. Berkas SIP sedang dalam verifikasi administratif oleh manajemen medis HeartCare.',
      isActive: true,
      verifiedByAdmin: false, // Menunggu Verifikasi SIP
      isOnline: false,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 22),
    ),
    AdminDoctorModel(
      uid: 'doc_mock_004',
      nama: 'dr. Hendra Kusuma, Sp.JP',
      email: 'hendra.kusuma@heartcare.id',
      sip: 'SIP.440/101/DISKES/2024',
      sipExpiry: '10 Mei 2025',
      spesialis: 'Spesialis Jantung Klinis',
      lokasi: 'Klinik Mandiri Kardia',
      telepon: '081123456789',
      foto: '',
      tentang: 'Akun dinonaktifkan sementara oleh administrator karena cuti studi fellowship di luar negeri.',
      isActive: false, // Nonaktif
      verifiedByAdmin: true,
      isOnline: false,
      createdAt: DateTime(2025, 6, 20),
      updatedAt: DateTime(2026, 10, 5),
    ),
  ];

  static final List<AdminArticleModel> _initialArticles = [
    AdminArticleModel(
      id: 'art_koroner_001',
      title: 'Mengenal Penyakit Jantung Koroner: Gejala & Pencegahan Dini',
      category: 'Penyakit Jantung',
      summary: 'Kajian komprehensif mengenai mekanisme aterosklerosis, gejala klinis angina pectoris, faktor risiko utama, dan protokol pencegahan dini berdasarkan bukti ilmiah.',
      content: 'Penyakit jantung koroner (PJK) adalah kondisi ketika pembuluh darah arteri koroner yang menyuplai darah dan oksigen ke otot jantung mengalami penyempitan atau penyumbatan akibat aterosklerosis.\n\nKondisi ini membatasi aliran darah ke miokardium dan berisiko memicu serangan jantung mendadak. Memahami gejala awal seperti angina pectoris serta melakukan pencegahan dini adalah langkah krusial menurunkan risiko komplikasi fatal.',
      imageUrl: 'assets/images/jantung_koroner_edukasi.jpg',
      readDuration: 6,
      status: 'published',
      dateFormatted: '22 September 2026',
      createdAt: DateTime(2026, 9, 20),
      publishedAt: DateTime(2026, 9, 22),
      updatedAt: DateTime(2026, 11, 20),
    ),
    AdminArticleModel(
      id: 'art_nutrisi_002',
      title: 'Makanan Sehat untuk Jantung',
      category: 'Pola Hidup',
      summary: 'Menjaga kesehatan jantung dapat dimulai dari pilihan makanan sehari-hari yang bergizi seimbang dan ramah kardiovaskular.',
      content: 'Pola makan yang sehat merupakan salah satu bagian penting dalam menjaga kesehatan jantung. Pemilihan makanan yang tepat dapat membantu mendukung kesehatan tubuh secara keseluruhan.\n\nBeberapa pilihan makanan yang dianjurkan antara lain sayuran berdaun hijau, buah-buahan tinggi antioksidan, biji-bijian utuh, dan ikan kaya asam lemak omega-3.',
      imageUrl:
          'https://images.unsplash.com/photo-1490645935967-10de6ba17061?w=800',
      readDuration: 4,
      status: 'published',
      dateFormatted: '08 September 2026',
      createdAt: DateTime(2026, 9, 5),
      publishedAt: DateTime(2026, 9, 8),
      updatedAt: DateTime(2026, 11, 10),
    ),
    AdminArticleModel(
      id: 'art_olahraga_003',
      title: 'Olahraga yang Baik untuk Kesehatan Jantung',
      category: 'Pola Hidup',
      summary: 'Kajian ilmiah mengenai kapasitas kerja pompa jantung, takaran latihan terukur (zona sasaran denyut nadi 70–85% DJM), uji kesiapan mandiri 5 menit, dan program latihan aerobik.',
      content: 'Latihan olahraga yang teratur, terarah, dan terprogram merupakan sarana utama dalam meningkatkan kebugaran jasmani serta menghindarkan diri dari penyakit degeneratif kardiovaskular.\n\nOlahraga aerobik seperti jalan cepat, joging, dan bersepeda merangsang efisiensi pompa jantung dan elastisitas pembuluh darah.',
      imageUrl:
          'https://images.unsplash.com/photo-1552674605-db6ffd4facb5?w=800',
      readDuration: 7,
      status: 'published',
      dateFormatted: '22 September 2026',
      createdAt: DateTime(2026, 9, 18),
      publishedAt: DateTime(2026, 9, 22),
      updatedAt: DateTime(2026, 11, 20),
    ),
    AdminArticleModel(
      id: 'art_hipertensi_004',
      title: 'Panduan Praktis Mengelola Hipertensi di Rumah',
      category: 'Pencegahan',
      summary: 'Langkah terukur memantau tekanan darah harian, membatasi asupan natrium, dan mengenali gejala darurat lonjakan tensi.',
      content: 'Hipertensi sering kali tidak menimbulkan gejala awal yang nyata namun memberi beban berlebih pada pembuluh darah arteri. Pemantauan mandiri secara berkala di rumah menggunakan tensimeter digital yang terkalibrasi membantu mengevaluasi efektivitas terapi.',
      imageUrl:
          'https://images.unsplash.com/photo-1576091160399-112ba8d25d1d?w=800',
      readDuration: 5,
      status: 'draft',
      dateFormatted: '24 November 2026',
      createdAt: DateTime(2026, 11, 20),
      publishedAt: null,
      updatedAt: DateTime(2026, 11, 24),
    ),
    AdminArticleModel(
      id: 'art_darurat_005',
      title: 'Protokol Tindakan Darurat Serangan Jantung (BHD)',
      category: 'Pencegahan',
      summary: 'Tata cara bantuan hidup dasar (BHD), mengenali hilangnya kesadaran, serta aktivasi cepat ambulans darurat 119.',
      content: 'Saat seseorang mengalami serangan jantung mendadak, waktu respons adalah penentu keselamatan miokardium. Segera hubungi nomor darurat dan berikan kompresi dada ritmis jika korban tidak sadar dan tidak bernapas normal.',
      imageUrl: 'assets/images/jantung_koroner_edukasi.jpg',
      readDuration: 5,
      status: 'archived',
      dateFormatted: '15 Juli 2026',
      createdAt: DateTime(2026, 7, 10),
      publishedAt: DateTime(2026, 7, 15),
      updatedAt: DateTime(2026, 11, 10),
    ),
  ];
}
