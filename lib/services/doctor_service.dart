import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_file_helper.dart';

/// Layanan terpusat untuk registrasi, sinkronisasi, dan penemuan akun dokter autentik
/// dengan sinkronisasi Firestore (users & doctors) + Cache Lokal (SharedPreferences).
class DoctorService {
  DoctorService._({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestoreOverride = firestore,
      _authOverride = auth;

  @visibleForTesting
  factory DoctorService.forTesting({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  }) {
    return DoctorService._(firestore: firestore, auth: auth);
  }

  static final DoctorService instance = DoctorService._();

  final FirebaseFirestore? _firestoreOverride;
  final FirebaseAuth? _authOverride;

  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;

  static const String _prefKeyDoctors = 'heartcare_registered_doctors_v2';
  Future<void>? _cleanupInFlight;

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

    // 2. Abaikan ID dummy / testing
    final cleanId = id.trim().toLowerCase();
    if (cleanId.startsWith('dr_valent_') ||
        cleanId.startsWith('dummy_') ||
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

    // 3. Abaikan akun placeholder / default HeartCare
    if (nama.contains('heartcare') || nama == 'dr. dokter heartcare') {
      return false;
    }

    // 4. Periksa status aktif akun (deaktivasi)
    final dynamic isActiveVal = data['isActive'] ?? data['active'];
    if (isActiveVal is bool && !isActiveVal) {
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
      final List<Map<String, dynamic>> result = [];
      for (final item in list) {
        try {
          final d = jsonDecode(item) as Map<String, dynamic>;
          final id = (d['id'] ?? d['uid'] ?? '').toString();
          if (isRealDoctorAccount(d, id)) {
            result.add(d);
          }
        } catch (_) {}
      }
      return result;
    } catch (e) {
      debugPrint('[DoctorService] Gagal membaca cache dokter: $e');
      return [];
    }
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
