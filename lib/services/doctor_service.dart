import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/admin/models/admin_models.dart';
import 'platform_file_helper.dart';

/// Layanan terpusat untuk registrasi, sinkronisasi, dan penemuan akun dokter autentik
/// dengan sinkronisasi Firestore (users & doctors) + Cache Lokal (SharedPreferences).
class DoctorService {
  DoctorService._({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    Map<String, Map<String, dynamic>>? mockStore,
  }) : _firestoreOverride = firestore,
       _authOverride = auth,
       _mockStore = mockStore;

  @visibleForTesting
  factory DoctorService.forTesting({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    Map<String, Map<String, dynamic>>? mockStore,
  }) {
    return DoctorService._(
      firestore: firestore,
      auth: auth,
      mockStore: mockStore,
    );
  }

  static final DoctorService _defaultInstance = DoctorService._();
  static DoctorService? _mockInstance;

  static DoctorService get instance => _mockInstance ?? _defaultInstance;

  @visibleForTesting
  static set mockInstance(DoctorService? mock) => _mockInstance = mock;

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;
  final Map<String, Map<String, dynamic>>? _mockStore;
  final StreamController<void> _mockStoreChanges =
      StreamController<void>.broadcast();

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static const String _prefKeyDoctors = 'heartcare_registered_doctors_v2';
  Future<void>? _cleanupInFlight;

  /// Validasi bahwa ID dokter adalah UID / Document ID asli (bukan kosong atau dummy).
  static bool isValidDoctorId(String? doctorId) {
    final cleanId = (doctorId ?? '').trim().toLowerCase();
    if (cleanId.isEmpty) return false;
    if (cleanId.startsWith('dummy_') ||
        cleanId.startsWith('doc_mock_') ||
        cleanId.startsWith('dr_valent_') ||
        cleanId.contains('dummy') ||
        cleanId == 'uid_placeholder' ||
        cleanId == 'dr_dokter_heartcare' ||
        cleanId == 'doctor_default' ||
        cleanId == 'unknown') {
      return false;
    }
    return true;
  }

  /// Tentukan UID/document ID kanonik untuk satu entri dokter.
  static String resolveCanonicalDoctorId(
    Map<String, dynamic> data, {
    String? fallbackId,
  }) {
    final fb = (fallbackId ?? '').trim();
    if (fb.isNotEmpty) return fb;
    final uid = (data['uid'] ?? '').toString().trim();
    if (uid.isNotEmpty) return uid;
    return (data['id'] ?? '').toString().trim();
  }

  /// Gabungkan dua map mentah dokter untuk UID/dokumen yang sama tanpa menimpa field valid dengan nilai kosong.
  static Map<String, dynamic> mergeRawDoctorData(
    Map<String, dynamic> base,
    Map<String, dynamic> incoming, {
    required String canonicalId,
  }) {
    final merged = Map<String, dynamic>.from(base);

    const stringKeys = [
      'nama',
      'name',
      'spesialis',
      'foto',
      'pengalaman',
      'sip',
      'lokasi',
      'jenisKelamin',
      'tentang',
      'email',
      'telepon',
      'noWa',
      'whatsapp',
      'noTelepon',
      'phone',
      'role',
      'verificationStatus',
      'sipExpiry',
    ];

    for (final key in stringKeys) {
      final rawVal = incoming[key];
      if (rawVal is String) {
        final trimmed = rawVal.trim();
        if (trimmed.isNotEmpty &&
            !trimmed.contains('dokter_nurlitta') &&
            trimmed.toLowerCase() != 'dr. dokter heartcare') {
          merged[key] = trimmed;
        }
      }
    }

    if (incoming.containsKey('isOnline') && incoming['isOnline'] is bool) {
      merged['isOnline'] = incoming['isOnline'];
    }

    if (incoming['isActive'] is bool) {
      merged['isActive'] = incoming['isActive'];
    } else if (incoming['active'] is bool) {
      merged['isActive'] = incoming['active'];
    } else if (incoming['active'] is String) {
      merged['isActive'] =
          incoming['active'].toString().trim().toLowerCase() != 'false';
    } else if (isDoctorDeactivated(base)) {
      merged['isActive'] = false;
    }

    if (incoming['verifiedByAdmin'] is bool) {
      merged['verifiedByAdmin'] = incoming['verifiedByAdmin'];
    }

    if (incoming.containsKey('createdAt') && incoming['createdAt'] != null) {
      merged['createdAt'] = incoming['createdAt'];
    }
    if (incoming.containsKey('updatedAt') && incoming['updatedAt'] != null) {
      merged['updatedAt'] = incoming['updatedAt'];
    }

    merged['id'] = canonicalId;
    merged['uid'] = canonicalId;
    return merged;
  }

  /// Deduplikasi daftar entri dokter mentah berdasarkan UID/document ID & email,
  /// lalu saring hanya akun dokter asli yang aktif dan normalkan formatnya.
  static List<Map<String, dynamic>> deduplicateAndBuildDoctors(
    Iterable<Map<String, dynamic>> rawEntries,
  ) {
    final Map<String, Map<String, dynamic>> mergedByCanonicalId = {};
    final Map<String, String> canonicalIdByEmail = {};

    for (final raw in rawEntries) {
      final rawId = resolveCanonicalDoctorId(raw);
      final email = (raw['email'] as String? ?? '').trim().toLowerCase();

      String targetId = rawId;
      if (email.isNotEmpty && canonicalIdByEmail.containsKey(email)) {
        final existingIdForEmail = canonicalIdByEmail[email]!;
        if (targetId.isEmpty ||
            mergedByCanonicalId.containsKey(existingIdForEmail)) {
          targetId = existingIdForEmail;
        }
      }

      if (targetId.isEmpty) continue;

      final existing = mergedByCanonicalId[targetId] ?? <String, dynamic>{};
      final merged = mergeRawDoctorData(
        existing,
        raw,
        canonicalId: targetId,
      );
      mergedByCanonicalId[targetId] = merged;

      if (email.isNotEmpty) {
        canonicalIdByEmail[email] = targetId;
      }
    }

    final List<Map<String, dynamic>> result = [];
    for (final entry in mergedByCanonicalId.entries) {
      final canonicalId = entry.key;
      final mergedRaw = entry.value;
      if (isRealDoctorAccount(mergedRaw, canonicalId)) {
        result.add(normalizeDoctorData(id: canonicalId, data: mergedRaw));
      }
    }
    return result;
  }

  /// Cek apakah suatu dokumen adalah akun dokter.
  /// Pengidentifikasian akun dokter bersifat aman dan strictly role-based:
  /// - Dokumen dengan role 'patient' dipastikan BUKAN dokter.
  /// - Tidak pernah mengidentifikasi akun sebagai dokter HANYA berdasarkan nama ("dr.") atau email ("...dokter...").
  static bool isDoctorDocument(Map<String, dynamic> data) {
    final role = (data['role'] as String? ?? '').trim().toLowerCase();

    // 1. Jika eksplisit pasien, BUKAN dokumen dokter
    if (role == 'patient') return false;

    // 2. Jika eksplisit dokter, adalah dokumen dokter
    if (role == 'doctor' || role == 'dokter') return true;

    // 3. Khusus legacy dokter utama: dr. Kavalera Valent, S.T.
    // Wajib memiliki awalan gelar dokter ("dr.") serta gelar "S.T."
    final rawName = (data['nama'] as String? ?? data['name'] as String? ?? '')
        .toLowerCase();
    final bool hasDrPrefix =
        rawName.startsWith('dr.') || rawName.startsWith('dr ');
    final bool hasValentOrKavalera =
        rawName.contains('valent') || rawName.contains('kavalera');
    final bool hasDegreeST =
        rawName.contains('s.t') ||
        rawName.contains('s.t.') ||
        rawName.contains(', st');

    if (hasDrPrefix && hasValentOrKavalera && hasDegreeST) {
      return true;
    }

    // 4. Jika role belum/tidak diisi (dokumen tanpa field role):
    // Hanya dianggap dokter jika memiliki SIP dan spesialisasi medis valid,
    // dan BUKAN hanya karena nama berawalan "dr." atau email mengandung kata "dokter".
    if (role.isEmpty) {
      final sip = (data['sip'] as String? ?? '').trim();
      final spesialis = (data['spesialis'] as String? ?? '').trim();
      if (sip.isNotEmpty && spesialis.isNotEmpty) {
        return true;
      }
    }

    return false;
  }

  /// Cek apakah suatu dokumen adalah akun dokter aktif yang dipertahankan
  /// dan valid untuk ditampilkan kepada pasien.
  /// - Tidak boleh berupa dokumen dummy / placeholder (ID dummy_, dr_valent_, dll).
  /// - Menghormati status aktif: jika `isActive == false`, dokter tidak aktif (tidak ditampilkan).
  /// - Akun dokter dengan SIP pending / kosong tetap valid sebagai dokter aktif jika role == 'doctor' dan isActive != false.
  /// - Tetap mempertahankan kompatibilitas dokter utama lama (dr. Kavalera Valent, S.T.).

  static bool isTargetActiveDoctor(Map<String, dynamic> data, String id) {
    // 1. Dokumen harus berupa dokumen dokter
    if (!isDoctorDocument(data)) return false;

    // 2. Abaikan ID dummy / mock / testing
    final cleanId = id.trim().toLowerCase();
    if (cleanId.startsWith('dr_valent_') ||
        cleanId.startsWith('dummy_') ||
        cleanId.startsWith('doc_mock_') ||
        cleanId.contains('dummy')) {
      return false;
    }

    final email = (data['email'] as String? ?? '').trim().toLowerCase();
    if (email == 'dr.valent@heartcare.id' && cleanId.startsWith('dr_valent_')) {
      return false;
    }

    final rawName = (data['nama'] as String? ?? data['name'] as String? ?? '')
        .trim();
    final nama = rawName.toLowerCase();

    // 3. Abaikan akun placeholder / default HeartCare / dummy lama
    if (nama.contains('heartcare') ||
        nama == 'dr. dokter heartcare' ||
        nama == 'dr. nurlitta' ||
        nama == 'dr. nurlitta dwi' ||
        nama == 'dr. nurlitta dwi, sp.jp' ||
        nama == 'dr. rina amelia') {
      return false;
    }

    // 4. Periksa status aktif akun (deaktivasi) & verifikasi admin eksplisit
    final dynamic isActiveVal = data['isActive'] ?? data['active'];
    if (isActiveVal is bool && !isActiveVal) {
      return false;
    }
    if (data['verifiedByAdmin'] == false) {
      return false;
    }

    // 5. Akun dokter aktif yang dipertahankan:
    // Jika dokter lama Valent / Kavalera, wajib memiliki gelar S.T.

    final bool hasValentOrKavalera =
        nama.contains('valent') || nama.contains('kavalera');
    final bool hasDegreeST =
        nama.contains('s.t') || nama.contains('s.t.') || nama.contains(', st');

    if (hasValentOrKavalera) {
      return hasDegreeST;
    }

    // 6. Akun dokter yang mendaftar resmi dengan role doctor / dokter
    final role = (data['role'] as String? ?? '').trim().toLowerCase();
    if (role == 'doctor' || role == 'dokter') {
      return true;
    }

    // 7. Akun legacy tanpa role namun memiliki SIP & spesialis valid
    final sip = (data['sip'] as String? ?? '').trim();
    final spesialis = (data['spesialis'] as String? ?? '').trim();
    if (sip.isNotEmpty && spesialis.isNotEmpty) {
      return true;
    }

    return false;
  }

  /// Cek apakah akun dokter berstatus nonaktif (isActive: false atau active: false).
  static bool isDoctorDeactivated(Map<String, dynamic> data) {
    final dynamic isActiveVal = data['isActive'] ?? data['active'];
    if (isActiveVal is bool && !isActiveVal) {
      return true;
    }
    if (isActiveVal is String && isActiveVal.trim().toLowerCase() == 'false') {
      return true;
    }
    return false;
  }

  /// Cek apakah akun dokter adalah akun asli dan aktif untuk ditampilkan ke pasien
  static bool isRealDoctorAccount(Map<String, dynamic> data, String id) {
    if (!isDoctorDocument(data)) return false;
    return isTargetActiveDoctor(data, id);
  }

  /// Cek apakah dokumen /doctors/{doctorId} memenuhi kontrak Rules Stage 1B-1.2B
  /// (role == 'doctor', isActive == true, dan terverifikasi Admin).
  static bool isVerifiedActiveDoctorDoc(Map<String, dynamic> data, String id) {
    if (!isRealDoctorAccount(data, id)) return false;
    final verifiedByAdmin = data['verifiedByAdmin'] == true;
    final verificationStatus = (data['verificationStatus'] as String? ?? '')
        .trim()
        .toLowerCase();
    return verifiedByAdmin || verificationStatus == 'verified';
  }

  /// Query direktori dokter terautentikasi yang kompatibel dengan Rules `/doctors` Stage 1B-1.2B.
  static Query<Map<String, dynamic>> verifiedActiveDoctorsQuery(
    FirebaseFirestore firestore,
  ) {
    return firestore
        .collection('doctors')
        .where('role', isEqualTo: 'doctor')
        .where('isActive', isEqualTo: true)
        .where('verifiedByAdmin', isEqualTo: true);
  }

  /// Bersihkan data dokter dummy dan akun dokter lama dari Cache Lokal (SharedPreferences).
  /// AMAN: Metode ini TIDAK PERNAH memanggil delete() pada Firestore secara otomatis
  /// untuk mencegah risiko kehilangan data pasien, konsultasi, chat, maupun akun dokter nonaktif.
  Future<void> cleanupDummyDoctors() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> list = prefs.getStringList(_prefKeyDoctors) ?? [];
      final List<Map<String, dynamic>> cleanList = [];
      final Set<String> seenKeys = {};

      for (final item in list) {
        try {
          final decoded = jsonDecode(item) as Map<String, dynamic>;
          final id = (decoded['id'] ?? decoded['uid'] ?? '').toString();
          if (isRealDoctorAccount(decoded, id)) {
            final key =
                (decoded['id'] ??
                        decoded['uid'] ??
                        decoded['email'] ??
                        decoded['nama'])
                    .toString();
            if (!seenKeys.contains(key)) {
              seenKeys.add(key);
              cleanList.add(decoded);
            }
          }
        } catch (_) {}
      }

      final encoded = cleanList.map((e) => jsonEncode(e)).toList();
      await prefs.setStringList(_prefKeyDoctors, encoded);
    } catch (e) {
      debugPrint('[DoctorService] Gagal membersihkan dummy doctors: $e');
    }
  }

  /// Normalisasi data dokter ke format standar `Map<String, dynamic>`
  static Map<String, dynamic> normalizeDoctorData({
    required String id,
    required Map<String, dynamic> data,
  }) {
    String nama = (data['nama'] as String? ?? '').trim();
    if (nama.isEmpty) {
      nama = (data['name'] as String? ?? 'dr. Dokter').trim();
    }
    if (!nama.toLowerCase().startsWith('dr.') &&
        !nama.toLowerCase().startsWith('dr ')) {
      nama = 'dr. $nama';
    }

    String spesialis = (data['spesialis'] as String? ?? '').trim();
    if (spesialis.isEmpty) {
      spesialis = 'Spesialis Jantung & Pembuluh Darah';
    }

    String foto = (data['foto'] as String? ?? '').trim();
    // Tidak ada foto profil bawaan (default foto nurlitta dihilangkan)
    if (foto.contains('dokter_nurlitta')) {
      foto = '';
    }

    String pengalaman = (data['pengalaman'] as String? ?? '').trim();
    if (pengalaman.isEmpty) {
      pengalaman = '10 tahun';
    }

    String sip = (data['sip'] as String? ?? '').trim();
    if (sip.isEmpty) {
      sip =
          'SIP-${id.length > 4 ? id.substring(0, 4).toUpperCase() : "2026"}/2026';
    }

    String lokasi = (data['lokasi'] as String? ?? '').trim();
    if (lokasi.isEmpty) {
      lokasi = 'Klinik Jantung HeartCare';
    }

    String jenisKelamin = (data['jenisKelamin'] as String? ?? '').trim();

    String tentang = (data['tentang'] as String? ?? '').trim();
    if (tentang.isEmpty) {
      tentang = 'Dokter spesialis jantung dan kardiovaskular bersertifikasi yang berdedikasi melayani konsultasi kesehatan jantung pasien secara komprehensif.';
    }

    final bool isOnline = data['isOnline'] as bool? ?? true;
    final bool isActive = data['isActive'] as bool? ?? true;
    final String email = (data['email'] as String? ?? '').trim();
    final String telepon =
        ((data['telepon'] ??
                        data['noWa'] ??
                        data['whatsapp'] ??
                        data['noTelepon'] ??
                        data['phone'])
                    as String? ??
                '')
            .trim();

    return {
      'id': id,
      'uid': id,
      'nama': nama,
      'spesialis': spesialis,
      'foto': foto,
      'pengalaman': pengalaman,
      'sip': sip,
      'lokasi': lokasi,
      'jenisKelamin': jenisKelamin,
      'tentang': tentang,
      'isOnline': isOnline,
      'isActive': isActive,
      'email': email,
      'telepon': telepon,
      'noWa': telepon,
      'whatsapp': telepon,
      'role': 'doctor',
    };
  }

  /// Simpan dokter ke SharedPreferences agar selalu ada fallback instan offline
  Future<void> cacheDoctor(Map<String, dynamic> doctor) async {
    try {
      final docId = (doctor['id'] ?? doctor['uid'] ?? '').toString();
      // Jangan pernah simpan dokter dummy ke cache
      if (!isRealDoctorAccount(doctor, docId)) return;

      final prefs = await SharedPreferences.getInstance();
      final List<String> list = prefs.getStringList(_prefKeyDoctors) ?? [];
      final List<Map<String, dynamic>> decoded = [];

      for (final item in list) {
        try {
          final d = jsonDecode(item) as Map<String, dynamic>;
          final id = (d['id'] ?? d['uid'] ?? '').toString();
          if (isRealDoctorAccount(d, id)) {
            decoded.add(d);
          }
        } catch (_) {}
      }

      final docEmail = doctor['email'];

      decoded.removeWhere((d) {
        if (docId.isNotEmpty && (d['id'] == docId || d['uid'] == docId)) {
          return true;
        }
        if (docEmail != null && docEmail.isNotEmpty && d['email'] == docEmail) {
          return true;
        }
        return false;
      });

      decoded.add(doctor);

      final encoded = decoded.map((e) => jsonEncode(e)).toList();
      await prefs.setStringList(_prefKeyDoctors, encoded);
    } catch (e) {
      debugPrint('[DoctorService] Gagal menyimpan cache dokter: $e');
    }
  }

  /// Ambil daftar dokter dari SharedPreferences (hanya akun asli)
  Future<List<Map<String, dynamic>>> getCachedDoctors() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> list = prefs.getStringList(_prefKeyDoctors) ?? [];
      final List<Map<String, dynamic>> raw = [];
      for (final item in list) {
        try {
          final d = jsonDecode(item) as Map<String, dynamic>;
          raw.add(d);
        } catch (_) {}
      }
      return deduplicateAndBuildDoctors(raw);
    } catch (e) {
      debugPrint('[DoctorService] Gagal membaca cache dokter: $e');
      return [];
    }
  }

  /// Ganti cache lokal dokter dengan daftar terverifikasi terbaru dari Firestore
  /// agar akun yang dihapus/dinonaktifkan tidak tertinggal di cache.
  Future<void> replaceCachedDoctors(List<Map<String, dynamic>> doctors) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final clean = deduplicateAndBuildDoctors(doctors);
      final encoded = clean.map((e) => jsonEncode(e)).toList();
      await prefs.setStringList(_prefKeyDoctors, encoded);
    } catch (e) {
      debugPrint('[DoctorService] Gagal memperbarui cache dokter: $e');
    }
  }

  /// Pantau daftar dokter aktif secara real-time dari koleksi Firestore `doctors` dan `users`
  /// tanpa duplikasi antar koleksi.
  Stream<List<Map<String, dynamic>>> watchActiveDoctors({
    FirebaseFirestore? firestore,
  }) {
    final db = firestore ?? _firestore;
    late StreamController<List<Map<String, dynamic>>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? doctorsSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? usersSub;

    final List<Map<String, dynamic>> doctorsColEntries = [];
    final List<Map<String, dynamic>> usersColEntries = [];
    bool doctorsInitialized = false;
    bool usersInitialized = false;
    bool doctorsFromCacheOnly = true;
    bool usersFromCacheOnly = true;

    void emitMerged() {
      if (controller.isClosed) return;
      if (!doctorsInitialized && !usersInitialized) return;

      // Gabungkan users dahulu lalu doctors agar field profil dari koleksi doctors
      // maupun users tetap ter-merge bersih tanpa duplikasi berdasarkan UID/email.
      final combined = <Map<String, dynamic>>[
        ...usersColEntries,
        ...doctorsColEntries,
      ];
      final deduplicated = deduplicateAndBuildDoctors(combined);
      controller.add(deduplicated);

      // Sinkronkan ke cache lokal ketika menerima snapshot dari server atau ada data valid
      final hasServerData =
          (doctorsInitialized && !doctorsFromCacheOnly) ||
          (usersInitialized && !usersFromCacheOnly);
      if (hasServerData || deduplicated.isNotEmpty) {
        unawaited(replaceCachedDoctors(deduplicated));
      }
    }

    controller = StreamController<List<Map<String, dynamic>>>.broadcast(
      onListen: () {
        try {
          Query<Map<String, dynamic>> doctorsQuery;
          try {
            doctorsQuery = verifiedActiveDoctorsQuery(db);
          } catch (_) {
            doctorsQuery = db.collection('doctors');
          }
          doctorsSub = doctorsQuery.snapshots().listen(
            (snap) {
              doctorsInitialized = true;
              doctorsFromCacheOnly = snap.metadata.isFromCache;
              doctorsColEntries
                ..clear()
                ..addAll(
                  snap.docs.map((doc) {
                    final raw = Map<String, dynamic>.from(doc.data());
                    raw['id'] = doc.id;
                    raw['uid'] = doc.id;
                    return raw;
                  }),
                );
              emitMerged();
            },
            onError: (e) {
              debugPrint('[DoctorService] Stream doctors error: $e');
              doctorsInitialized = true;
              emitMerged();
            },
          );
        } catch (e) {
          debugPrint('[DoctorService] Gagal subscribe doctors: $e');
          doctorsInitialized = true;
        }

        try {
          usersSub = db.collection('users').snapshots().listen(
            (snap) {
              usersInitialized = true;
              usersFromCacheOnly = snap.metadata.isFromCache;
              usersColEntries
                ..clear()
                ..addAll(
                  snap.docs.map((doc) {
                    final raw = Map<String, dynamic>.from(doc.data());
                    raw['id'] = doc.id;
                    raw['uid'] = doc.id;
                    return raw;
                  }),
                );
              emitMerged();
            },
            onError: (e) {
              debugPrint('[DoctorService] Stream users error: $e');
              usersInitialized = true;
              emitMerged();
            },
          );
        } catch (e) {
          debugPrint('[DoctorService] Gagal subscribe users: $e');
          usersInitialized = true;
        }
      },
      onCancel: () async {
        await doctorsSub?.cancel();
        await usersSub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Pantau satu dokter secara real-time dari Firestore (`doctors/{id}` & `users/{id}`)
  /// menggunakan document ID / UID asli.
  Stream<Map<String, dynamic>?> watchDoctorById(
    String? doctorId, {
    FirebaseFirestore? firestore,
    Map<String, dynamic>? fallbackData,
  }) {
    final cleanId = (doctorId ?? '').trim();
    if (!isValidDoctorId(cleanId)) {
      return Stream<Map<String, dynamic>?>.value(null);
    }

    final db = firestore ?? _firestore;
    late StreamController<Map<String, dynamic>?> controller;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? doctorSub;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? userSub;

    Map<String, dynamic>? doctorDocData;
    Map<String, dynamic>? userDocData;
    bool doctorSnapReceived = false;
    bool userSnapReceived = false;

    void emitResolved() {
      if (controller.isClosed) return;
      if (!doctorSnapReceived && !userSnapReceived) return;

      final List<Map<String, dynamic>> parts = [];
      if (fallbackData != null && fallbackData.isNotEmpty) {
        final fb = Map<String, dynamic>.from(fallbackData);
        fb['id'] = cleanId;
        fb['uid'] = cleanId;
        parts.add(fb);
      }
      if (userDocData != null) {
        parts.add(userDocData!);
      }
      if (doctorDocData != null) {
        parts.add(doctorDocData!);
      }

      if (parts.isEmpty) {
        controller.add(null);
        return;
      }

      Map<String, dynamic> merged = {};
      for (final part in parts) {
        merged = mergeRawDoctorData(merged, part, canonicalId: cleanId);
      }

      // Jika dokumen Firestore ada dan bukan dokter aktif, kembalikan null
      final bool hasFirestoreDoc = doctorDocData != null || userDocData != null;
      if (hasFirestoreDoc && !isRealDoctorAccount(merged, cleanId)) {
        controller.add(null);
        return;
      }

      controller.add(normalizeDoctorData(id: cleanId, data: merged));
    }

    controller = StreamController<Map<String, dynamic>?>.broadcast(
      onListen: () {
        if (fallbackData != null && fallbackData.isNotEmpty) {
          final fb = Map<String, dynamic>.from(fallbackData);
          fb['id'] = cleanId;
          fb['uid'] = cleanId;
          controller.add(normalizeDoctorData(id: cleanId, data: fb));
        }

        try {
          doctorSub = db.collection('doctors').doc(cleanId).snapshots().listen(
            (snap) {
              doctorSnapReceived = true;
              if (snap.exists && snap.data() != null) {
                doctorDocData = Map<String, dynamic>.from(snap.data()!)
                  ..['id'] = cleanId
                  ..['uid'] = cleanId;
              } else {
                doctorDocData = null;
              }
              emitResolved();
            },
            onError: (e) {
              debugPrint('[DoctorService] watchDoctorById(doctors) error: $e');
              doctorSnapReceived = true;
              emitResolved();
            },
          );
        } catch (e) {
          doctorSnapReceived = true;
        }

        try {
          userSub = db.collection('users').doc(cleanId).snapshots().listen(
            (snap) {
              userSnapReceived = true;
              if (snap.exists && snap.data() != null) {
                userDocData = Map<String, dynamic>.from(snap.data()!)
                  ..['id'] = cleanId
                  ..['uid'] = cleanId;
              } else {
                userDocData = null;
              }
              emitResolved();
            },
            onError: (e) {
              debugPrint('[DoctorService] watchDoctorById(users) error: $e');
              userSnapReceived = true;
              emitResolved();
            },
          );
        } catch (e) {
          userSnapReceived = true;
        }
      },
      onCancel: () async {
        await doctorSub?.cancel();
        await userSub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Ambil data dokter tunggal dari Firestore berdasarkan UID / document ID asli.
  Future<Map<String, dynamic>?> fetchDoctorById(
    String? doctorId, {
    FirebaseFirestore? firestore,
  }) async {
    final cleanId = (doctorId ?? '').trim();
    if (!isValidDoctorId(cleanId)) return null;

    final db = firestore ?? _firestore;
    Map<String, dynamic> merged = {};
    bool foundAny = false;

    try {
      final userSnap = await db.collection('users').doc(cleanId).get();
      if (userSnap.exists && userSnap.data() != null) {
        foundAny = true;
        merged = mergeRawDoctorData(
          merged,
          userSnap.data()!,
          canonicalId: cleanId,
        );
      }
    } catch (_) {}

    try {
      final docSnap = await db.collection('doctors').doc(cleanId).get();
      if (docSnap.exists && docSnap.data() != null) {
        foundAny = true;
        merged = mergeRawDoctorData(
          merged,
          docSnap.data()!,
          canonicalId: cleanId,
        );
      }
    } catch (_) {}

    if (!foundAny || !isRealDoctorAccount(merged, cleanId)) return null;
    return normalizeDoctorData(id: cleanId, data: merged);
  }

  // ===========================================================================
  // REAL-TIME FIRESTORE UNTUK ADMIN DASHBOARD (TERHUBUNG KE HAK PASIEN)
  // ===========================================================================

  static bool _isDummyEntryForAdmin(Map<String, dynamic> data, String id) {
    final cleanId = id.trim().toLowerCase();
    if (cleanId.isEmpty ||
        cleanId.startsWith('dummy_') ||
        cleanId.startsWith('doc_mock_') ||
        cleanId.startsWith('dr_valent_') ||
        cleanId.contains('dummy') ||
        cleanId == 'uid_placeholder') {
      return true;
    }
    final nama = (data['nama'] as String? ?? data['name'] as String? ?? '')
        .trim()
        .toLowerCase();
    if (nama == 'dr. dokter heartcare') return true;
    return false;
  }

  static List<AdminDoctorModel> _buildAdminDoctorsList(
    Iterable<Map<String, dynamic>> rawEntries, {
    bool allowMockIds = false,
  }) {
    final Map<String, Map<String, dynamic>> mergedByCanonicalId = {};
    final Map<String, String> canonicalIdByEmail = {};

    for (final raw in rawEntries) {
      final rawId = resolveCanonicalDoctorId(raw);
      final email = (raw['email'] as String? ?? '').trim().toLowerCase();

      String targetId = rawId;
      if (email.isNotEmpty && canonicalIdByEmail.containsKey(email)) {
        final existingIdForEmail = canonicalIdByEmail[email]!;
        if (targetId.isEmpty ||
            mergedByCanonicalId.containsKey(existingIdForEmail)) {
          targetId = existingIdForEmail;
        }
      }
      if (targetId.isEmpty) continue;

      final existing = mergedByCanonicalId[targetId] ?? <String, dynamic>{};
      mergedByCanonicalId[targetId] = mergeRawDoctorData(
        existing,
        raw,
        canonicalId: targetId,
      );
      if (email.isNotEmpty) {
        canonicalIdByEmail[email] = targetId;
      }
    }

    final List<AdminDoctorModel> list = [];
    for (final entry in mergedByCanonicalId.entries) {
      final uid = entry.key;
      final data = entry.value;
      if (!isDoctorDocument(data)) continue;
      if (!allowMockIds && _isDummyEntryForAdmin(data, uid)) continue;
      list.add(AdminDoctorModel.fromMap(data, uid: uid));
    }

    list.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      if (a.verifiedByAdmin != b.verifiedByAdmin) {
        return a.verifiedByAdmin ? -1 : 1;
      }
      final bTime = b.updatedAt ?? b.createdAt ?? DateTime(2000);
      final aTime = a.updatedAt ?? a.createdAt ?? DateTime(2000);
      return bTime.compareTo(aTime);
    });
    return list;
  }

  /// Pantau seluruh dokter (aktif, menunggu verifikasi SIP, maupun nonaktif)
  /// secara real-time dari Firestore (`doctors` & `users`) untuk hak akses Admin.
  Stream<List<AdminDoctorModel>> watchAllDoctorsForAdmin({
    FirebaseFirestore? firestore,
  }) {
    if (_mockStore != null) {
      late StreamController<List<AdminDoctorModel>> ctrl;
      StreamSubscription<void>? sub;
      void emitMock() {
        if (ctrl.isClosed) return;
        final rawEntries = _mockStore.entries.map((e) {
          final copy = Map<String, dynamic>.from(e.value);
          copy['id'] = e.key;
          copy['uid'] = e.key;
          return copy;
        });
        ctrl.add(_buildAdminDoctorsList(rawEntries, allowMockIds: true));
      }

      ctrl = StreamController<List<AdminDoctorModel>>.broadcast(
        onListen: () {
          emitMock();
          sub = _mockStoreChanges.stream.listen((_) => emitMock());
        },
        onCancel: () => sub?.cancel(),
      );
      return ctrl.stream;
    }

    final db = firestore ?? _firestore;
    late StreamController<List<AdminDoctorModel>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? doctorsSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? usersSub;

    final List<Map<String, dynamic>> doctorsColEntries = [];
    final List<Map<String, dynamic>> usersColEntries = [];
    bool doctorsReady = false;
    bool usersReady = false;

    void emitMerged() {
      if (controller.isClosed) return;
      if (!doctorsReady && !usersReady) return;
      controller.add(
        _buildAdminDoctorsList([...usersColEntries, ...doctorsColEntries]),
      );
    }

    controller = StreamController<List<AdminDoctorModel>>.broadcast(
      onListen: () {
        try {
          doctorsSub = db.collection('doctors').snapshots().listen(
            (snap) {
              doctorsReady = true;
              doctorsColEntries
                ..clear()
                ..addAll(
                  snap.docs.map(
                    (doc) => Map<String, dynamic>.from(doc.data())
                      ..['id'] = doc.id
                      ..['uid'] = doc.id,
                  ),
                );
              emitMerged();
            },
            onError: (e) {
              debugPrint('[DoctorService] Admin stream doctors error: $e');
              doctorsReady = true;
              emitMerged();
            },
          );
        } catch (e) {
          doctorsReady = true;
        }

        try {
          usersSub = db.collection('users').snapshots().listen(
            (snap) {
              usersReady = true;
              usersColEntries
                ..clear()
                ..addAll(
                  snap.docs.map(
                    (doc) => Map<String, dynamic>.from(doc.data())
                      ..['id'] = doc.id
                      ..['uid'] = doc.id,
                  ),
                );
              emitMerged();
            },
            onError: (e) {
              debugPrint('[DoctorService] Admin stream users error: $e');
              usersReady = true;
              emitMerged();
            },
          );
        } catch (e) {
          usersReady = true;
        }
      },
      onCancel: () async {
        await doctorsSub?.cancel();
        await usersSub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Pantau detail satu dokter secara real-time untuk halaman Admin Detail Dokter.
  Stream<AdminDoctorModel?> watchAdminDoctorById(
    String doctorId, {
    FirebaseFirestore? firestore,
  }) {
    final cleanId = doctorId.trim();
    if (cleanId.isEmpty) {
      return Stream<AdminDoctorModel?>.value(null);
    }

    if (_mockStore != null) {
      return watchAllDoctorsForAdmin(firestore: firestore).map((list) {
        for (final d in list) {
          if (d.uid == cleanId) return d;
        }
        return null;
      });
    }

    final db = firestore ?? _firestore;
    late StreamController<AdminDoctorModel?> controller;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? doctorSub;
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? userSub;
    Map<String, dynamic>? doctorData;
    Map<String, dynamic>? userData;
    bool docReady = false;
    bool userReady = false;

    void emitOne() {
      if (controller.isClosed) return;
      if (!docReady && !userReady) return;
      final parts = <Map<String, dynamic>>[
        if (userData != null) userData!,
        if (doctorData != null) doctorData!,
      ];
      if (parts.isEmpty) {
        controller.add(null);
        return;
      }
      var merged = <String, dynamic>{};
      for (final p in parts) {
        merged = mergeRawDoctorData(merged, p, canonicalId: cleanId);
      }
      if (!isDoctorDocument(merged)) {
        controller.add(null);
        return;
      }
      controller.add(AdminDoctorModel.fromMap(merged, uid: cleanId));
    }

    controller = StreamController<AdminDoctorModel?>.broadcast(
      onListen: () {
        try {
          doctorSub = db.collection('doctors').doc(cleanId).snapshots().listen(
            (snap) {
              docReady = true;
              doctorData = snap.exists && snap.data() != null
                  ? (Map<String, dynamic>.from(snap.data()!)
                      ..['id'] = cleanId
                      ..['uid'] = cleanId)
                  : null;
              emitOne();
            },
            onError: (_) {
              docReady = true;
              emitOne();
            },
          );
        } catch (_) {
          docReady = true;
        }

        try {
          userSub = db.collection('users').doc(cleanId).snapshots().listen(
            (snap) {
              userReady = true;
              userData = snap.exists && snap.data() != null
                  ? (Map<String, dynamic>.from(snap.data()!)
                      ..['id'] = cleanId
                      ..['uid'] = cleanId)
                  : null;
              emitOne();
            },
            onError: (_) {
              userReady = true;
              emitOne();
            },
          );
        } catch (_) {
          userReady = true;
        }
      },
      onCancel: () async {
        await doctorSub?.cancel();
        await userSub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Tambahkan dokter baru dari Admin ke Firestore (`doctors/{uid}`).
  /// Dokter akan langsung tersinkronisasi real-time ke Admin & Pasien (jika aktif & terverifikasi).
  Future<AdminDoctorModel> createDoctorFromAdmin(
    AdminDoctorModel doctor, {
    FirebaseFirestore? firestore,
  }) async {
    final trimmedUid = doctor.uid.trim();
    final needsNewId =
        trimmedUid.isEmpty ||
        trimmedUid.startsWith('doc_mock_') ||
        trimmedUid.startsWith('dummy_');
    final generatedId = needsNewId
        ? 'doc_${DateTime.now().millisecondsSinceEpoch}_${1000 + Random().nextInt(9000)}'
        : trimmedUid;

    final resolvedDoctor = doctor.copyWith(
      uid: generatedId,
      role: 'doctor',
      createdAt: doctor.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    if (_mockStore != null) {
      _mockStore[generatedId] = {
        ...resolvedDoctor.toMap(),
        'id': generatedId,
        'uid': generatedId,
      };
      _mockStoreChanges.add(null);
      return resolvedDoctor;
    }

    final db = firestore ?? _firestore;
    await db
        .collection('doctors')
        .doc(generatedId)
        .set(resolvedDoctor.toFirestore(isCreate: true), SetOptions(merge: true));

    if (resolvedDoctor.isActive && resolvedDoctor.verifiedByAdmin) {
      await cacheDoctor(
        normalizeDoctorData(
          id: generatedId,
          data: {
            ...resolvedDoctor.toMap(),
            'id': generatedId,
            'uid': generatedId,
          },
        ),
      );
    }

    return resolvedDoctor;
  }

  /// Perbarui profil dokter dari Admin di Firestore (`doctors/{uid}`).
  Future<void> updateDoctorFromAdmin(
    AdminDoctorModel doctor, {
    FirebaseFirestore? firestore,
  }) async {
    final cleanId = doctor.uid.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError('UID dokter tidak boleh kosong.');
    }

    final updated = doctor.copyWith(role: 'doctor', updatedAt: DateTime.now());

    if (_mockStore != null) {
      _mockStore[cleanId] = {
        ...updated.toMap(),
        'id': cleanId,
        'uid': cleanId,
      };
      _mockStoreChanges.add(null);
      return;
    }

    final db = firestore ?? _firestore;
    await db
        .collection('doctors')
        .doc(cleanId)
        .set(updated.toFirestore(), SetOptions(merge: true));

    if (!updated.isActive || !updated.verifiedByAdmin) {
      await cleanupDummyDoctors();
    } else {
      await cacheDoctor(
        normalizeDoctorData(
          id: cleanId,
          data: {...updated.toMap(), 'id': cleanId, 'uid': cleanId},
        ),
      );
    }
  }

  /// Aktifkan atau nonaktifkan akun dokter secara real-time di Firestore (`doctors/{uid}`).
  Future<void> setDoctorActiveFromAdmin(
    String uid,
    bool isActive, {
    AdminDoctorModel? doctorSnapshot,
    FirebaseFirestore? firestore,
  }) async {
    final cleanId = uid.trim();
    if (cleanId.isEmpty) return;

    if (_mockStore != null) {
      final existing = _mockStore[cleanId];
      if (existing != null) {
        existing['isActive'] = isActive;
        existing['updatedAt'] = DateTime.now().toIso8601String();
        _mockStoreChanges.add(null);
      } else if (doctorSnapshot != null) {
        _mockStore[cleanId] = {
          ...doctorSnapshot
              .copyWith(isActive: isActive, updatedAt: DateTime.now())
              .toMap(),
          'id': cleanId,
          'uid': cleanId,
        };
        _mockStoreChanges.add(null);
      }
      return;
    }

    final db = firestore ?? _firestore;
    final payload = <String, dynamic>{
      if (doctorSnapshot != null) ...doctorSnapshot.toFirestore(),
      'uid': cleanId,
      'role': 'doctor',
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await db
        .collection('doctors')
        .doc(cleanId)
        .set(payload, SetOptions(merge: true));
  }

  /// Verifikasi atau cabut verifikasi SIP dokter secara real-time di Firestore (`doctors/{uid}`).
  Future<void> setDoctorVerifiedFromAdmin(
    String uid,
    bool verifiedByAdmin, {
    AdminDoctorModel? doctorSnapshot,
    FirebaseFirestore? firestore,
  }) async {
    final cleanId = uid.trim();
    if (cleanId.isEmpty) return;

    if (_mockStore != null) {
      final existing = _mockStore[cleanId];
      if (existing != null) {
        existing['verifiedByAdmin'] = verifiedByAdmin;
        existing['verificationStatus'] =
            verifiedByAdmin ? 'verified' : 'pending';
        existing['updatedAt'] = DateTime.now().toIso8601String();
        _mockStoreChanges.add(null);
      } else if (doctorSnapshot != null) {
        _mockStore[cleanId] = {
          ...doctorSnapshot
              .copyWith(
                verifiedByAdmin: verifiedByAdmin,
                updatedAt: DateTime.now(),
              )
              .toMap(),
          'id': cleanId,
          'uid': cleanId,
        };
        _mockStoreChanges.add(null);
      }
      return;
    }

    final db = firestore ?? _firestore;
    final payload = <String, dynamic>{
      if (doctorSnapshot != null) ...doctorSnapshot.toFirestore(),
      'uid': cleanId,
      'role': 'doctor',
      'verifiedByAdmin': verifiedByAdmin,
      'verificationStatus': verifiedByAdmin ? 'verified' : 'pending',
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await db
        .collection('doctors')
        .doc(cleanId)
        .set(payload, SetOptions(merge: true));
  }

  /// Simpan dokter ke Firestore (koleksi users dan doctors) sekaligus cache lokal
  Future<void> registerOrUpdateDoctorInFirestore(
    Map<String, dynamic> doctorData, {
    String? uid,
  }) async {
    final doctorId = uid ?? doctorData['uid'] ?? doctorData['id'];
    if (doctorId == null || doctorId.toString().isEmpty) return;

    final normalized = normalizeDoctorData(
      id: doctorId.toString(),
      data: doctorData,
    );

    // Simpan ke cache lokal langsung
    await cacheDoctor(normalized);

    // Simpan hanya ke dokumen dokter yang sudah ada di Firestore (tanpa client create/role escalation)
    try {
      final cleanId = doctorId.toString().trim();
      final userRef = _firestore.collection('users').doc(cleanId);
      final doctorRef = _firestore.collection('doctors').doc(cleanId);

      final userSnap = await userRef.get();
      if (userSnap.exists &&
          userSnap.data() != null &&
          isDoctorDocument(userSnap.data()!)) {
        final userUpdatePayload = <String, dynamic>{
          'nama': normalized['nama'],
          'email': normalized['email'],
          'telepon': normalized['telepon'],
          'noWa': normalized['telepon'],
          'whatsapp': normalized['telepon'],
          'spesialis': normalized['spesialis'],
          'sip': normalized['sip'],
          'lokasi': normalized['lokasi'],
          'pengalaman': normalized['pengalaman'],
          'tentang': normalized['tentang'],
          'foto': normalized['foto'],
          'jenisKelamin': normalized['jenisKelamin'],
          'isOnline': normalized['isOnline'],
          'updatedAt': FieldValue.serverTimestamp(),
        };
        await userRef.update(userUpdatePayload);
      }

      final docSnap = await doctorRef.get();
      if (docSnap.exists &&
          docSnap.data() != null &&
          isDoctorDocument(docSnap.data()!)) {
        final doctorUpdatePayload = <String, dynamic>{
          'nama': normalized['nama'],
          'telepon': normalized['telepon'],
          'noWa': normalized['telepon'],
          'whatsapp': normalized['telepon'],
          'spesialis': normalized['spesialis'],
          'sip': normalized['sip'],
          'lokasi': normalized['lokasi'],
          'pengalaman': normalized['pengalaman'],
          'tentang': normalized['tentang'],
          'foto': normalized['foto'],
          'jenisKelamin': normalized['jenisKelamin'],
          'isOnline': normalized['isOnline'],
          'updatedAt': FieldValue.serverTimestamp(),
        };
        await doctorRef.update(doctorUpdatePayload);
      }

      debugPrint(
        '[DoctorService] Sinkronisasi self-update profil dokter selesai: $doctorId (${normalized['nama']})',
      );
    } catch (e) {
      debugPrint('[DoctorService] Peringatan: Firestore write error: $e');
    }
  }

  /// Perbarui profil dokter (Nama, SIP, Spesialisasi, Lokasi, Bio, Telepon, Jenis Kelamin)
  Future<bool> updateDoctorProfile({
    required String uid,
    required String nama,
    required String sip,
    required String spesialis,
    required String lokasi,
    required String pengalaman,
    required String telepon,
    required String tentang,
    String? jenisKelamin,
    String? foto,
  }) async {
    try {
      String formattedName = nama.trim();
      if (!formattedName.toLowerCase().startsWith('dr.') &&
          !formattedName.toLowerCase().startsWith('dr ')) {
        formattedName = 'dr. $formattedName';
      }

      final payload = <String, dynamic>{
        'nama': formattedName,
        'sip': sip.trim(),
        'spesialis': spesialis.trim(),
        'lokasi': lokasi.trim(),
        'pengalaman': pengalaman.trim(),
        'telepon': telepon.trim(),
        'noWa': telepon.trim(),
        'whatsapp': telepon.trim(),
        'tentang': tentang.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (jenisKelamin != null && jenisKelamin.trim().isNotEmpty) {
        payload['jenisKelamin'] = jenisKelamin.trim();
      }

      if (foto != null && foto.isNotEmpty) {
        payload['foto'] = foto;
      }

      // Perbarui dokumen existing pada users & doctors tanpa menyentuh field `role` terproteksi
      final userRef = _firestore.collection('users').doc(uid);
      final userSnap = await userRef.get();
      if (userSnap.exists &&
          userSnap.data() != null &&
          isDoctorDocument(userSnap.data()!)) {
        await userRef.update(payload);
      }

      final doctorRef = _firestore.collection('doctors').doc(uid);
      final docSnap = await doctorRef.get();
      if (docSnap.exists &&
          docSnap.data() != null &&
          isDoctorDocument(docSnap.data()!)) {
        await doctorRef.update(payload);
      }

      // Update Firebase Auth display name jika user sedang login
      final currentUser = _auth.currentUser;
      if (currentUser != null && currentUser.uid == uid) {
        await currentUser.updateDisplayName(formattedName);
      }

      // Update cache
      final cachedDoc = normalizeDoctorData(
        id: uid,
        data: {
          ...payload,
          'role': 'doctor',
          'uid': uid,
          'email': currentUser?.email ?? '',
        },
      );
      await cacheDoctor(cachedDoc);

      return true;
    } catch (e) {
      debugPrint('[DoctorService] Gagal update profil dokter: $e');
      return false;
    }
  }

  /// Perbarui status Online/Offline dokter di Firestore & Cache
  Future<void> updateDoctorOnlineStatus({
    required String uid,
    required bool isOnline,
  }) async {
    try {
      final payload = {
        'isOnline': isOnline,
        'lastActiveAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      try {
        final userRef = _firestore.collection('users').doc(uid);
        final userSnap = await userRef.get();
        if (userSnap.exists &&
            userSnap.data() != null &&
            isDoctorDocument(userSnap.data()!)) {
          await userRef.update(payload);
        }
      } catch (_) {}

      try {
        final docRef = _firestore.collection('doctors').doc(uid);
        final docSnap = await docRef.get();
        if (docSnap.exists &&
            docSnap.data() != null &&
            isDoctorDocument(docSnap.data()!)) {
          await docRef.update(payload);
        }
      } catch (_) {}

      // Update cache
      final cached = await getCachedDoctors();
      for (final doc in cached) {
        if (doc['id'] == uid || doc['uid'] == uid) {
          doc['isOnline'] = isOnline;
          await cacheDoctor(doc);
          break;
        }
      }
    } catch (e) {
      debugPrint('[DoctorService] Error updateDoctorOnlineStatus: $e');
    }
  }

  /// Perbarui foto profil dokter (Base64 atau URL)
  Future<bool> updateDoctorPhoto({
    required String uid,
    required String photoData,
  }) async {
    try {
      final payload = {
        'foto': photoData,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final userRef = _firestore.collection('users').doc(uid);
      final userSnap = await userRef.get();
      if (userSnap.exists &&
          userSnap.data() != null &&
          isDoctorDocument(userSnap.data()!)) {
        await userRef.update(payload);
      }

      final docRef = _firestore.collection('doctors').doc(uid);
      final docSnap = await docRef.get();
      if (docSnap.exists &&
          docSnap.data() != null &&
          isDoctorDocument(docSnap.data()!)) {
        await docRef.update(payload);
      }

      // Update cache
      final cached = await getCachedDoctors();
      for (final doc in cached) {
        if (doc['id'] == uid || doc['uid'] == uid) {
          doc['foto'] = photoData;
          await cacheDoctor(doc);
          break;
        }
      }

      return true;
    } catch (e) {
      debugPrint('[DoctorService] Error updateDoctorPhoto: $e');
      return false;
    }
  }

  /// Memverifikasi secara read-only apakah akun sudah berstatus dokter aktif di Firestore.
  /// Client DILARANG mempromosikan akun atau menulis `role: 'doctor'` secara sepihak.
  Future<bool> ensureUserIsDoctor({
    required String uid,
    required String email,
    String? displayName,
  }) async {
    try {
      final userDoc = await _firestore.collection('users').doc(uid).get();
      if (userDoc.exists && userDoc.data() != null) {
        final data = userDoc.data()!;
        if (isDoctorDocument(data)) {
          return !isDoctorDeactivated(data);
        }
      }

      final doctorDoc = await _firestore.collection('doctors').doc(uid).get();
      if (doctorDoc.exists && doctorDoc.data() != null) {
        final docData = doctorDoc.data()!;
        if (isDoctorDocument(docData)) {
          return !isDoctorDeactivated(docData);
        }
      }
      return false;
    } catch (e) {
      debugPrint(
        '[DoctorService] ensureUserIsDoctor read-only check error: $e',
      );
      return false;
    }
  }

  /// Dinonaktifkan demi keamanan (client-side role escalation dilarang oleh Firestore Rules).
  Future<bool> promoteCurrentUserToDoctor() async {
    debugPrint(
      '[DoctorService] Ditolak: Promosi role ke dokter dari sisi klien dilarang; wajib melalui Admin/backend.',
    );
    return false;
  }

  /// Helper serbaguna untuk menampilkan foto dokter (Base64, Network, Asset, atau File)
  static Widget buildDoctorImage(
    String? photo, {
    double? width,
    double? height,
    BoxFit fit = BoxFit.cover,
    bool isDark = false,
  }) {
    Widget buildPlaceholder() {
      return Container(
        width: width,
        height: height,
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE0F2FE),
        child: Center(
          child: Icon(
            Icons.person_rounded,
            size: width != null ? width * 0.58 : 34,
            color: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
          ),
        ),
      );
    }

    if (photo == null ||
        photo.trim().isEmpty ||
        photo.contains('dokter_nurlitta')) {
      return buildPlaceholder();
    }

    final trimmed = photo.trim();

    // 1. URL Internet (http/https)
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return Image.network(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => buildPlaceholder(),
      );
    }

    // 2. Base64 Image
    if (trimmed.startsWith('data:image') || trimmed.length > 200) {
      try {
        String cleanBase64 = trimmed;
        if (cleanBase64.contains(',')) {
          cleanBase64 = cleanBase64.split(',').last;
        }
        final bytes = base64Decode(cleanBase64);
        return Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (context, error, stackTrace) => buildPlaceholder(),
        );
      } catch (_) {}
    }

    // 3. Asset Image (bukan foto bawaan)
    if (trimmed.startsWith('assets/') && !trimmed.contains('dokter_nurlitta')) {
      return Image.asset(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (context, error, stackTrace) => buildPlaceholder(),
      );
    }

    // 4. File lokal di perangkat (jika bukan Web)
    final fileWidget = buildPlatformFileImageWidget(
      trimmed,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => buildPlaceholder(),
    );
    if (fileWidget != null) return fileWidget;

    return buildPlaceholder();
  }
}
