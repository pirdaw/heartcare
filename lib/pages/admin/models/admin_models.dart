import 'package:cloud_firestore/cloud_firestore.dart';

/// Model data administratif untuk dokter pada Admin Dashboard HeartCare.
/// Pada Tahap 2C, seluruh data dokter dikelola secara in-memory mock.
class AdminDoctorModel {
  final String uid;
  final String nama;
  final String email;
  final String role;
  final String sip;
  final String sipExpiry;
  final String spesialis;
  final String lokasi;
  final String telepon;
  final String foto;
  final String tentang;
  final bool isActive;
  final bool verifiedByAdmin;
  final bool isOnline;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const AdminDoctorModel({
    required this.uid,
    required this.nama,
    required this.email,
    this.role = 'doctor',
    required this.sip,
    required this.sipExpiry,
    required this.spesialis,
    required this.lokasi,
    required this.telepon,
    this.foto = '',
    this.tentang = '',
    required this.isActive,
    required this.verifiedByAdmin,
    this.isOnline = false,
    this.createdAt,
    this.updatedAt,
  });

  AdminDoctorModel copyWith({
    String? uid,
    String? nama,
    String? email,
    String? role,
    String? sip,
    String? sipExpiry,
    String? spesialis,
    String? lokasi,
    String? telepon,
    String? foto,
    String? tentang,
    bool? isActive,
    bool? verifiedByAdmin,
    bool? isOnline,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AdminDoctorModel(
      uid: uid ?? this.uid,
      nama: nama ?? this.nama,
      email: email ?? this.email,
      role: role ?? this.role,
      sip: sip ?? this.sip,
      sipExpiry: sipExpiry ?? this.sipExpiry,
      spesialis: spesialis ?? this.spesialis,
      lokasi: lokasi ?? this.lokasi,
      telepon: telepon ?? this.telepon,
      foto: foto ?? this.foto,
      tentang: tentang ?? this.tentang,
      isActive: isActive ?? this.isActive,
      verifiedByAdmin: verifiedByAdmin ?? this.verifiedByAdmin,
      isOnline: isOnline ?? this.isOnline,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'nama': nama,
      'email': email,
      'role': role,
      'sip': sip,
      'sipExpiry': sipExpiry,
      'spesialis': spesialis,
      'lokasi': lokasi,
      'telepon': telepon,
      'foto': foto,
      'tentang': tentang,
      'isActive': isActive,
      'verifiedByAdmin': verifiedByAdmin,
      'isOnline': isOnline,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }

  /// Konversi ke Map untuk penyimpanan di koleksi Firestore `doctors/{uid}`.
  Map<String, dynamic> toFirestore({bool isCreate = false}) {
    final cleanTelepon = telepon.trim();
    return {
      'uid': uid.trim(),
      'nama': nama.trim(),
      'email': email.trim(),
      'role': 'doctor',
      'sip': sip.trim(),
      'sipExpiry': sipExpiry.trim(),
      'spesialis': spesialis.trim(),
      'lokasi': lokasi.trim(),
      'telepon': cleanTelepon,
      'noWa': cleanTelepon,
      'whatsapp': cleanTelepon,
      'foto': foto.trim(),
      'tentang': tentang.trim(),
      'isActive': isActive,
      'verifiedByAdmin': verifiedByAdmin,
      'verificationStatus': verifiedByAdmin ? 'verified' : 'pending',
      'isOnline': isOnline,
      if (isCreate) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Factory untuk membuat AdminDoctorModel dari Map dokumen Firestore (`doctors` / `users`).
  factory AdminDoctorModel.fromMap(
    Map<String, dynamic> data, {
    required String uid,
  }) {
    DateTime? parseNullableDateTime(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      if (value is String && value.trim().isNotEmpty) {
        return DateTime.tryParse(value.trim());
      }
      return null;
    }

    final rawIsActive = data['isActive'] ?? data['active'];
    final bool resolvedIsActive = rawIsActive is bool
        ? rawIsActive
        : (rawIsActive is String
              ? rawIsActive.trim().toLowerCase() != 'false'
              : true);

    final verificationStatus = (data['verificationStatus'] as String? ?? '')
        .trim()
        .toLowerCase();
    final bool resolvedVerified = data['verifiedByAdmin'] is bool
        ? data['verifiedByAdmin'] as bool
        : (verificationStatus == 'verified');

    final telepon =
        ((data['telepon'] ??
                    data['noWa'] ??
                    data['whatsapp'] ??
                    data['noTelepon'] ??
                    data['phone'])
                as String? ??
            '')
            .trim();

    return AdminDoctorModel(
      uid: uid,
      nama: (data['nama'] as String? ?? data['name'] as String? ?? '').trim(),
      email: (data['email'] as String? ?? '').trim(),
      role: (data['role'] as String? ?? 'doctor').trim(),
      sip: (data['sip'] as String? ?? '').trim(),
      sipExpiry: (data['sipExpiry'] as String? ?? '').trim(),
      spesialis: (data['spesialis'] as String? ?? '').trim(),
      lokasi: (data['lokasi'] as String? ?? '').trim(),
      telepon: telepon,
      foto: (data['foto'] as String? ?? '').trim(),
      tentang: (data['tentang'] as String? ?? '').trim(),
      isActive: resolvedIsActive,
      verifiedByAdmin: resolvedVerified,
      isOnline: data['isOnline'] as bool? ?? false,
      createdAt: parseNullableDateTime(data['createdAt']),
      updatedAt: parseNullableDateTime(data['updatedAt']),
    );
  }
}

/// Model data administratif untuk artikel edukasi kardiovaskular.
/// Memiliki pemetaan langsung ke tampilan `ArtikelKesehatanPage` dan `ArticleDetailPage`.
class AdminArticleModel {
  final String id;
  final String title;
  final String category;
  final String summary;
  final String content;
  final String imageUrl;
  final int readDuration; // Durasi baca dalam integer (menit)
  final String status; // 'published' | 'draft' | 'archived'
  final String authorName;
  final String authorUid;
  final String dateFormatted;
  final DateTime createdAt;
  final DateTime? publishedAt;
  final DateTime updatedAt;

  const AdminArticleModel({
    required this.id,
    required this.title,
    required this.category,
    required this.summary,
    required this.content,
    String? imageUrl,
    required this.readDuration,
    required this.status,
    this.authorName = 'Tim Medis HeartCare',
    this.authorUid = 'admin_uid',
    required this.dateFormatted,
    required this.createdAt,
    this.publishedAt,
    required this.updatedAt,
  }) : imageUrl = imageUrl ?? '';

  /// Helper untuk memformat tanggal ke format Indonesia yang konsisten
  static String formatIndonesianDate(DateTime dt) {
    const months = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
  }

  /// Factory untuk membuat AdminArticleModel dari dokumen Firestore
  factory AdminArticleModel.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    return AdminArticleModel.fromMap(data, id: doc.id);
  }

  /// Factory untuk membuat AdminArticleModel dari Map data Firestore
  factory AdminArticleModel.fromMap(
    Map<String, dynamic> data, {
    required String id,
  }) {
    DateTime parseDateTime(dynamic value, {DateTime? fallback}) {
      if (value is Timestamp) {
        return value.toDate();
      } else if (value is DateTime) {
        return value;
      } else if (value is String) {
        return DateTime.tryParse(value) ?? fallback ?? DateTime.now();
      }
      return fallback ?? DateTime.now();
    }

    final createdAt = parseDateTime(data['createdAt']);
    final publishedAt = data['publishedAt'] != null
        ? parseDateTime(data['publishedAt'])
        : null;
    final updatedAt = parseDateTime(data['updatedAt'], fallback: createdAt);

    final dateFormatted =
        data['dateFormatted'] as String? ??
        formatIndonesianDate(publishedAt ?? createdAt);

    return AdminArticleModel(
      id: id,
      title: (data['title'] as String? ?? '').trim(),
      category: (data['category'] as String? ?? 'Penyakit Jantung').trim(),
      summary: (data['summary'] as String? ?? '').trim(),
      content: (data['content'] as String? ?? '').trim(),
      imageUrl: data['imageUrl'] as String?,
      readDuration: (data['readDuration'] is num)
          ? (data['readDuration'] as num).toInt()
          : int.tryParse(data['readDuration']?.toString() ?? '') ?? 5,
      status: (data['status'] as String? ?? 'draft').trim().toLowerCase(),
      authorName: (data['authorName'] as String? ?? 'Tim Medis HeartCare')
          .trim(),
      authorUid: (data['authorUid'] as String? ?? '').trim(),
      dateFormatted: dateFormatted,
      createdAt: createdAt,
      publishedAt: publishedAt,
      updatedAt: updatedAt,
    );
  }

  /// Mengonversi model ke Map untuk penyimpanan di Firestore
  Map<String, dynamic> toFirestore() {
    return {
      'title': title.trim(),
      'category': category.trim(),
      'summary': summary.trim(),
      'content': content.trim(),
      'imageUrl': imageUrl.trim().isEmpty ? null : imageUrl.trim(),
      'readDuration': readDuration,
      'status': status.trim().toLowerCase(),
      'authorName': authorName.trim(),
      'authorUid': authorUid.trim(),
      'dateFormatted': dateFormatted,
      'createdAt': Timestamp.fromDate(createdAt),
      'publishedAt': publishedAt != null
          ? Timestamp.fromDate(publishedAt!)
          : null,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  /// Memvalidasi integritas field artikel sesuai aturan Stage 3C
  static List<String> validateArticle(AdminArticleModel article) {
    final errors = <String>[];
    if (article.title.trim().isEmpty) {
      errors.add('Judul artikel tidak boleh kosong.');
    }
    if (article.category.trim().isEmpty) {
      errors.add('Kategori artikel tidak boleh kosong.');
    }
    if (article.summary.trim().isEmpty) {
      errors.add('Ringkasan/summary artikel tidak boleh kosong.');
    }
    if (article.content.trim().isEmpty) {
      errors.add('Konten lengkap artikel tidak boleh kosong.');
    }
    if (article.readDuration <= 0) {
      errors.add('Durasi baca harus berupa bilangan bulat positif.');
    }
    const validStatuses = {'draft', 'published', 'archived'};
    if (!validStatuses.contains(article.status.toLowerCase())) {
      errors.add(
        "Status harus berupa salah satu dari: 'draft', 'published', atau 'archived'.",
      );
    }
    return errors;
  }

  AdminArticleModel copyWith({
    String? id,
    String? title,
    String? category,
    String? summary,
    String? content,
    String? imageUrl,
    int? readDuration,
    String? status,
    String? authorName,
    String? authorUid,
    String? dateFormatted,
    DateTime? createdAt,
    DateTime? publishedAt,
    DateTime? updatedAt,
  }) {
    return AdminArticleModel(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      summary: summary ?? this.summary,
      content: content ?? this.content,
      imageUrl: imageUrl ?? this.imageUrl,
      readDuration: readDuration ?? this.readDuration,
      status: status ?? this.status,
      authorName: authorName ?? this.authorName,
      authorUid: authorUid ?? this.authorUid,
      dateFormatted: dateFormatted ?? this.dateFormatted,
      createdAt: createdAt ?? this.createdAt,
      publishedAt: publishedAt ?? this.publishedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Menghasilkan map yang kompatibel 100% dengan kebutuhan `ArtikelKesehatanPage` dan `ArticleDetailPage`.
  Map<String, dynamic> toPatientArticleMap() {
    return {
      'image': imageUrl,
      'category': category,
      'title': title,
      'description': summary,
      'date': dateFormatted,
      'duration': '$readDuration menit baca',
      'content': content,
    };
  }
}
