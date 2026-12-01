import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../pages/riwayat_model.dart';
import 'doctor_service.dart';

/// Peran akun pengguna di aplikasi HeartCare
enum UserRole { admin, doctor, patient, disabled, unauthenticated, error }

/// Wrapper di atas FirebaseAuth dengan penanganan peran Pasien, Dokter, dan Admin.
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  @visibleForTesting
  static User? mockCurrentUser;

  @visibleForTesting
  static Stream<User?>? mockAuthStateStream;

  @visibleForTesting
  static Future<String?> Function(String email)? mockFindAccountRoleByEmail;

  /// Set UID yang token-nya telah di-refresh pada sesi saat ini untuk mencegah
  /// pemanggilan force refresh yang tidak perlu pada setiap rebuild widget.
  static final Set<String> _refreshedSessionUids = <String>{};

  /// Menandai bahwa akun dengan [uid] memerlukan evaluasi token segar.
  static void markNeedsTokenRefresh(String? uid) {
    if (uid != null) {
      _refreshedSessionUids.remove(uid);
    }
  }

  /// Reset status refresh sesi (dipakai saat signOut atau tearDown test).
  @visibleForTesting
  static void resetSessionTokenCache() {
    _refreshedSessionUids.clear();
  }

  /// User yang sedang login, null jika belum login.
  User? get currentUser => mockCurrentUser ?? _auth.currentUser;

  /// Stream status login — dipakai AuthGate untuk pindah halaman otomatis.
  Stream<User?> get authStateChanges =>
      mockAuthStateStream ?? _auth.authStateChanges();

  /// Memeriksa apakah [email] sudah terdaftar di koleksi `doctors` atau `users`
  /// beserta peran akunnya ('doctor', 'admin', atau 'patient').
  Future<String?> _findExistingAccountRoleByEmail(
    String email, {
    bool scanCaseInsensitive = false,
  }) async {
    final trimmed = email.trim();
    final lower = trimmed.toLowerCase();
    if (lower.isEmpty) return null;

    if (mockFindAccountRoleByEmail != null) {
      return mockFindAccountRoleByEmail!(lower);
    }

    final candidates = <String>{trimmed, lower};

    try {
      for (final candidate in candidates) {
        final docSnap = await FirebaseFirestore.instance
            .collection('doctors')
            .where('email', isEqualTo: candidate)
            .limit(1)
            .get();
        if (docSnap.docs.isNotEmpty) {
          return 'doctor';
        }
      }

      for (final candidate in candidates) {
        final userSnap = await FirebaseFirestore.instance
            .collection('users')
            .where('email', isEqualTo: candidate)
            .limit(1)
            .get();
        if (userSnap.docs.isNotEmpty) {
          final data = userSnap.docs.first.data();
          if (DoctorService.isDoctorDocument(data)) {
            return 'doctor';
          }
          final roleStr = (data['role'] as String? ?? '').trim().toLowerCase();
          if (roleStr == 'admin') return 'admin';
          return 'patient';
        }
      }

      if (scanCaseInsensitive) {
        final doctorsAll = await FirebaseFirestore.instance
            .collection('doctors')
            .get();
        for (final doc in doctorsAll.docs) {
          final e = (doc.data()['email'] as String? ?? '').trim().toLowerCase();
          if (e == lower) return 'doctor';
        }

        final usersAll = await FirebaseFirestore.instance
            .collection('users')
            .get();
        for (final doc in usersAll.docs) {
          final data = doc.data();
          final e = (data['email'] as String? ?? '').trim().toLowerCase();
          if (e == lower) {
            if (DoctorService.isDoctorDocument(data)) return 'doctor';
            final roleStr = (data['role'] as String? ?? '').trim().toLowerCase();
            if (roleStr == 'admin') return 'admin';
            return 'patient';
          }
        }
      }
    } catch (e) {
      debugPrint('[AuthService] Gagal memeriksa duplikasi email lintas role: $e');
    }
    return null;
  }

  String _crossRoleRegistrationMessage({
    required String? existingRole,
    required String targetRole,
  }) {
    final targetIsDoctor = targetRole == 'doctor';
    if (existingRole == 'doctor') {
      return targetIsDoctor
          ? 'Email dokter ini sudah terdaftar. Silakan masuk melalui portal Dokter.'
          : 'Email ini sudah terdaftar sebagai akun Dokter dan tidak dapat didaftarkan sebagai Pasien.';
    }
    if (existingRole == 'patient') {
      return targetIsDoctor
          ? 'Email ini sudah terdaftar sebagai akun Pasien dan tidak dapat didaftarkan sebagai Dokter.'
          : 'Email ini sudah terdaftar sebagai akun Pasien. Silakan masuk.';
    }
    if (existingRole == 'admin') {
      return 'Email ini sudah terdaftar sebagai akun Admin dan tidak dapat digunakan untuk mendaftar lagi.';
    }
    return targetIsDoctor
        ? 'Email ini sudah terdaftar pada akun lain dan tidak dapat didaftarkan sebagai Dokter.'
        : 'Email ini sudah terdaftar pada akun lain dan tidak dapat didaftarkan sebagai Pasien.';
  }

  /// Login dengan email & password (Portal Pasien / Admin).
  /// Return null jika sukses, atau pesan error jika gagal.
  Future<String?> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty && password.isEmpty) {
      return 'Harap masukkan email dan kata sandi.';
    }
    if (trimmedEmail.isEmpty) {
      return 'Harap masukkan email atau no. HP.';
    }
    if (password.isEmpty) {
      return 'Harap masukkan kata sandi.';
    }

    try {
      await _auth.signInWithEmailAndPassword(
        email: trimmedEmail,
        password: password,
      );

      final user = _auth.currentUser;
      if (user != null) {
        markNeedsTokenRefresh(user.uid);
        final role = await getUserRoleType();
        if (role == UserRole.doctor || role == UserRole.disabled) {
          await signOut();
          return 'Email ini terdaftar sebagai akun Dokter. Silakan masuk melalui tab Masuk Dokter.';
        }
      }

      return null;
    } on FirebaseAuthException catch (e) {
      return _mapError(e);
    } catch (e) {
      final str = e.toString();
      if (str.contains('pigeon') || str.contains('FirebaseAuthHostApi')) {
        return 'Harap masukkan email dan kata sandi yang valid.';
      }
      return 'Terjadi kesalahan tak terduga. Coba lagi.';
    }
  }

  /// Login khusus dokter (menolak akun Pasien/Admin agar hak akses tidak tercampur)
  Future<String?> signInDoctor({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty && password.isEmpty) {
      return 'Harap masukkan email dan kata sandi dokter.';
    }
    if (trimmedEmail.isEmpty) {
      return 'Harap masukkan email dokter.';
    }
    if (password.isEmpty) {
      return 'Harap masukkan kata sandi.';
    }

    try {
      await _auth.signInWithEmailAndPassword(
        email: trimmedEmail,
        password: password,
      );

      final user = _auth.currentUser;
      if (user != null) {
        markNeedsTokenRefresh(user.uid);
        final role = await getUserRoleType();
        if (role == UserRole.patient) {
          await signOut();
          return 'Email ini terdaftar sebagai akun Pasien dan tidak dapat masuk melalui portal Dokter.';
        }
        if (role == UserRole.admin) {
          await signOut();
          return 'Email ini terdaftar sebagai akun Admin. Silakan masuk melalui tab Masuk Pasien.';
        }
        if (role == UserRole.disabled) {
          await signOut();
          return 'Akun dokter Anda saat ini dinonaktifkan oleh administrator.';
        }
        if (role != UserRole.doctor) {
          await signOut();
          return 'Akun ini tidak terdaftar sebagai Dokter.';
        }
      }

      return null;
    } on FirebaseAuthException catch (e) {
      return _mapError(e);
    } catch (e) {
      return 'Gagal masuk akun dokter: $e';
    }
  }

  /// Evaluasi peran pengguna terstruktur [UserRole] dengan penanganan Firebase Custom Claims
  /// - Admin HANYA dapat dikenali via Custom Claims `claims?['admin'] == true`.
  /// - Field `role: admin` di Firestore TIDAK PERNAH memberikan hak akses admin.
  /// - Jika pemeriksaan token gagal akibat error jaringan/Firebase, mengembalikan [UserRole.error],
  ///   BUKAN sembarangan memberikan akses pasien.
  /// - Mendeteksi pergantian akun atau logout selama proses async berlangsung.
  Future<UserRole> getUserRoleType({bool forceRefresh = false}) async {
    final user = currentUser;
    if (user == null) return UserRole.unauthenticated;
    final String targetUid = user.uid;

    // 1. Prioritas Utama: Periksa Custom Claims token Firebase Auth
    // Gunakan parameter forceRefresh yang diminta pemanggil (false saat build normal, true saat retry manual)
    final IdTokenResult tokenResult;
    try {
      tokenResult = await user.getIdTokenResult(forceRefresh);
    } catch (e) {
      debugPrint('[AuthService] Error saat memeriksa token custom claims: $e');
      return UserRole.error;
    }

    // Verifikasi konsistensi akun saat operasi async selesai
    if (currentUser?.uid != targetUid) {
      return UserRole.unauthenticated;
    }

    final claims = tokenResult.claims;
    if (claims != null && claims['admin'] == true) {
      return UserRole.admin;
    }

    // Jika Custom Claim admin belum ditemukan dan pemanggil tidak meminta forceRefresh,
    // periksa dengan token segar dari server (forceRefresh: true) satu kali saja per sesi
    // untuk mengantisipasi penugasan claim admin baru tanpa mengulang refresh pada rebuild widget.
    if (!forceRefresh && !_refreshedSessionUids.contains(targetUid)) {
      try {
        final refreshedResult = await user.getIdTokenResult(true);
        _refreshedSessionUids.add(targetUid);
        if (currentUser?.uid != targetUid) {
          return UserRole.unauthenticated;
        }
        final refreshedClaims = refreshedResult.claims;
        if (refreshedClaims != null && refreshedClaims['admin'] == true) {
          return UserRole.admin;
        }
      } catch (e) {
        debugPrint(
          '[AuthService] Peringatan: Gagal memuat ulang token claims: $e',
        );
      }
    }

    // 2. Prioritas Kedua: Periksa kredensial dokter di Firestore (koleksi users dan doctors)
    // Otorisasi role dokter HANYA bersumber dari data Firestore terverifikasi.
    // Cache lokal (SharedPreferences) TIDAK PERNAH digunakan untuk memberikan otorisasi role dokter.
    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(targetUid)
          .get();

      // Verifikasi konsistensi akun saat operasi async selesai
      if (currentUser?.uid != targetUid) {
        return UserRole.unauthenticated;
      }

      bool isDoctorAccount = false;
      bool isDoctorDisabled = false;

      if (userDoc.exists && userDoc.data() != null) {
        final data = userDoc.data()!;
        if (DoctorService.isDoctorDocument(data)) {
          isDoctorAccount = true;
          if (DoctorService.isDoctorDeactivated(data)) {
            isDoctorDisabled = true;
          }
        }
      }

      // 1. Jika dokumen users/{uid} mengenali akun sebagai dokter dan dinonaktifkan:
      // Dokter nonaktif TIDAK boleh masuk ke dashboard dokter dan TIDAK BOLEH dikategorikan sebagai pasien.
      if (isDoctorAccount && isDoctorDisabled) {
        return UserRole.disabled;
      }

      // 2. Jika dokumen users/{uid} mengenali akun sebagai dokter aktif, berikan akses dokter
      if (isDoctorAccount && !isDoctorDisabled) {
        return UserRole.doctor;
      }

      // 3. Jika users/{uid} bukan dokumen dokter (misalnya profil belum lengkap tanpa role),
      // periksa koleksi doctors/{uid} sebelum mengkategorikan akun sebagai pasien biasa.
      final doctorDoc = await FirebaseFirestore.instance
          .collection('doctors')
          .doc(targetUid)
          .get();

      if (currentUser?.uid != targetUid) {
        return UserRole.unauthenticated;
      }

      if (doctorDoc.exists && doctorDoc.data() != null) {
        final docData = doctorDoc.data()!;
        if (DoctorService.isDoctorDocument(docData)) {
          final bool docDisabled =
              DoctorService.isDoctorDeactivated(docData) ||
              (userDoc.exists &&
                  userDoc.data() != null &&
                  DoctorService.isDoctorDeactivated(userDoc.data()!));
          if (docDisabled) {
            return UserRole.disabled;
          }
          return UserRole.doctor;
        }
      }
    } catch (e) {
      // Jika pemeriksaan Firestore gagal akibat masalah jaringan/server,
      // jangan berikan akses dokter berdasarkan cache, dan jangan otomatis mengizinkan akses pasien.
      debugPrint(
        '[AuthService] Error saat memverifikasi kredensial dokter di Firestore: $e',
      );
      return UserRole.error;
    }

    return UserRole.patient;
  }

  /// Mendapatkan role pengguna dalam format String ('admin', 'doctor', 'patient', 'unauthenticated', 'error')
  Future<String> getUserRole({bool forceRefresh = false}) async {
    final roleType = await getUserRoleType(forceRefresh: forceRefresh);
    switch (roleType) {
      case UserRole.admin:
        return 'admin';
      case UserRole.doctor:
        return 'doctor';
      case UserRole.patient:
        return 'patient';
      case UserRole.disabled:
        return 'disabled';
      case UserRole.unauthenticated:
        return 'unauthenticated';
      case UserRole.error:
        return 'error';
    }
  }

  /// Profil dokter instan/sinkron tanpa menunggu request jaringan Firestore
  Map<String, dynamic> getFastDoctorProfile() {
    final user = _auth.currentUser;
    String name = (user?.displayName ?? '').trim();
    if (name.isEmpty && user?.email != null && user!.email!.isNotEmpty) {
      final prefix = user.email!.split('@').first;
      name = prefix.isNotEmpty
          ? '${prefix[0].toUpperCase()}${prefix.substring(1)}'
          : 'Dokter';
    }
    if (name.isEmpty) {
      name = 'Dokter';
    }
    if (!name.toLowerCase().startsWith('dr.') &&
        !name.toLowerCase().startsWith('dr ')) {
      name = 'dr. $name';
    }

    return {
      'uid': user?.uid ?? 'doctor_uid',
      'nama': name,
      'email': user?.email ?? '',
      'spesialis': 'Spesialis Jantung & Pembuluh Darah',
      'foto': '',
      'jenisKelamin': 'Perempuan',
      'sip': 'SIP/2026',
      'lokasi': 'Klinik Jantung HeartCare',
      'telepon': '',
      'noWa': '',
      'whatsapp': '',
      'pengalaman': '10 tahun',
      'tentang': 'Dokter spesialis jantung dan kardiovaskular bersertifikasi yang berdedikasi melayani konsultasi kesehatan jantung pasien secara komprehensif.',
      'isOnline': true,
    };
  }

  /// Mendapatkan profil dokter yang sedang login
  Future<Map<String, dynamic>?> getCurrentDoctorProfile() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    Map<String, dynamic> data = {};

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();
      if (doc.exists) {
        data = doc.data() ?? {};
      }
    } catch (_) {}

    // Coba juga periksa dokumen di koleksi doctors jika data telepon belum ada
    if (data['telepon'] == null && data['noWa'] == null) {
      try {
        final docDoc = await FirebaseFirestore.instance
            .collection('doctors')
            .doc(user.uid)
            .get();
        if (docDoc.exists) {
          data = {...(docDoc.data() ?? {}), ...data};
        }
      } catch (_) {}
    }

    // Ambil juga dari cache lokal jika Firestore sedang offline
    try {
      final cachedList = await DoctorService.instance.getCachedDoctors();
      for (final cd in cachedList) {
        if (cd['id'] == user.uid ||
            cd['uid'] == user.uid ||
            cd['email'] == user.email) {
          data = {...cd, ...data};
          break;
        }
      }
    } catch (_) {}

    final telepon =
        (data['telepon'] ??
                data['noWa'] ??
                data['whatsapp'] ??
                data['noTelepon'] ??
                data['phone'] ??
                '')
            .toString()
            .trim();
    final pengalaman = (data['pengalaman'] ?? '10 tahun').toString().trim();
    final jenisKelamin = (data['jenisKelamin'] ?? '').toString().trim();
    final rawFoto = (data['foto'] ?? '').toString().trim();
    final foto = rawFoto.contains('dokter_nurlitta') ? '' : rawFoto;
    final tentang =
        (data['tentang'] ??
                'Dokter spesialis jantung dan kardiovaskular bersertifikasi yang berdedikasi melayani konsultasi kesehatan jantung pasien secara komprehensif.')
            .toString()
            .trim();

    return {
      'uid': user.uid,
      'nama': data['nama'] ?? user.displayName ?? 'dr. Dokter',
      'spesialis': data['spesialis'] ?? 'Spesialis Jantung & Pembuluh Darah',
      'foto': foto,
      'jenisKelamin': jenisKelamin,
      'sip': data['sip'] ?? 'SIP/2026',
      'lokasi': data['lokasi'] ?? 'Klinik Jantung HeartCare',
      'telepon': telepon,
      'noWa': telepon,
      'whatsapp': telepon,
      'pengalaman': pengalaman,
      'tentang': tentang,
      'email': user.email ?? data['email'] ?? '',
      'isOnline': data['isOnline'] ?? true,
    };
  }

  /// Ubah status online dokter
  Future<void> updateDoctorOnlineStatus(bool isOnline) async {
    final user = _auth.currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'isOnline': isOnline,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Daftar akun khusus dokter dan simpan profil ke Firestore & Cache
  Future<String?> signUpDoctor({
    required String name,
    required String email,
    required String password,
    required String foto,
    required String jenisKelamin,
    String telepon = '',
    String spesialis = 'Spesialis Jantung & Pembuluh Darah',
    String sip = '',
    String lokasi = '',
    String pengalaman = '10 tahun',
    String tentang = '',
  }) async {
    final trimmedName = name.trim();
    final trimmedEmail = email.trim();
    final trimmedTelepon = telepon.trim();
    final trimmedSpesialis = spesialis.trim().isEmpty
        ? 'Spesialis Jantung & Pembuluh Darah'
        : spesialis.trim();
    final trimmedSip = sip.trim();
    final trimmedLokasi = lokasi.trim().isEmpty
        ? 'Klinik Jantung HeartCare'
        : lokasi.trim();
    final trimmedPengalaman = pengalaman.trim().isEmpty
        ? '10 tahun'
        : pengalaman.trim();
    final trimmedJenisKelamin = jenisKelamin.trim();

    if (trimmedName.isEmpty || trimmedEmail.isEmpty || password.isEmpty) {
      return 'Mohon lengkapi Nama Dokter, Email, dan Kata Sandi.';
    }

    if (foto.trim().isEmpty) {
      return 'Foto profil dokter wajib diunggah.';
    }

    if (trimmedJenisKelamin.isEmpty) {
      return 'Mohon pilih jenis kelamin dokter.';
    }

    String formattedName = trimmedName;
    if (!formattedName.toLowerCase().startsWith('dr.') &&
        !formattedName.toLowerCase().startsWith('dr ')) {
      formattedName = 'dr. $formattedName';
    }

    final normalizedEmail = trimmedEmail.toLowerCase();
    final existingRole = await _findExistingAccountRoleByEmail(normalizedEmail);
    if (existingRole != null) {
      return _crossRoleRegistrationMessage(
        existingRole: existingRole,
        targetRole: 'doctor',
      );
    }

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      final user = credential.user;
      if (user != null) {
        await user.updateDisplayName(formattedName);

        final docData = {
          'uid': user.uid,
          'nama': formattedName,
          'email': normalizedEmail,
          'telepon': trimmedTelepon,
          'role': 'doctor',
          'spesialis': trimmedSpesialis,
          'sip': trimmedSip.isNotEmpty
              ? trimmedSip
              : 'SIP-${DateTime.now().millisecondsSinceEpoch % 10000}/2026',
          'lokasi': trimmedLokasi,
          'pengalaman': trimmedPengalaman,
          'jenisKelamin': trimmedJenisKelamin,
          'tentang': tentang.trim().isNotEmpty ? tentang.trim() : 'Berpengalaman dalam penanganan masalah jantung dan kardiovaskular secara profesional dan komprehensif.',
          'foto': foto.trim(),
          'isOnline': true,
        };

        await DoctorService.instance.registerOrUpdateDoctorInFirestore(
          docData,
          uid: user.uid,
        );

        debugPrint(
          '[AuthService] Berhasil mendaftarkan akun dokter di Firestore users/${user.uid} dan doctors/${user.uid}',
        );
      }
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        final role = await _findExistingAccountRoleByEmail(
          normalizedEmail,
          scanCaseInsensitive: true,
        );
        return _crossRoleRegistrationMessage(
          existingRole: role,
          targetRole: 'doctor',
        );
      }
      return _mapError(e);
    } catch (e) {
      return 'Gagal mendaftar akun dokter: $e';
    }
  }

  /// Daftar akun baru dengan nama, email, password, no. telepon, & tanggal lahir.
  Future<String?> signUp({
    required String name,
    required String email,
    required String password,
    String telepon = '',
    String tanggalLahir = '',
    String role = 'patient',
  }) async {
    final trimmedName = name.trim();
    final trimmedEmail = email.trim();
    final normalizedEmail = trimmedEmail.toLowerCase();
    final trimmedTelepon = telepon.trim();
    final trimmedTanggalLahir = tanggalLahir.trim();

    if (trimmedName.isEmpty || trimmedEmail.isEmpty || password.isEmpty) {
      return 'Mohon lengkapi semua data wajib.';
    }

    final isExplicitDoctor =
        role.toLowerCase() == 'doctor' || role.toLowerCase() == 'dokter';
    final effectiveRole = isExplicitDoctor ? 'doctor' : 'patient';

    final existingRole = await _findExistingAccountRoleByEmail(normalizedEmail);
    if (existingRole != null) {
      return _crossRoleRegistrationMessage(
        existingRole: existingRole,
        targetRole: effectiveRole,
      );
    }

    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      if (trimmedName.isNotEmpty) {
        await credential.user?.updateDisplayName(trimmedName);
      }
      final user = credential.user;
      if (user != null) {
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({
                'nama': trimmedName,
                'email': normalizedEmail,
                'telepon': trimmedTelepon,
                'ttl': trimmedTanggalLahir,
                'tanggalLahir': trimmedTanggalLahir,
                'role': effectiveRole,
                'jenisKelamin': '',
                'alamat': '',
                'golonganDarah': '',
                'tinggiBadan': '',
                'beratBadan': '',
                'alergi': '',
                'penyakitDiderita': '',
                'riwayatOperasi': '',
                'createdAt': FieldValue.serverTimestamp(),
                'updatedAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true));

          if (isExplicitDoctor) {
            await DoctorService.instance.ensureUserIsDoctor(
              uid: user.uid,
              email: normalizedEmail,
              displayName: trimmedName,
            );
          }

          debugPrint(
            '[AuthService] Berhasil menyimpan user ($effectiveRole) ke Firestore users/${user.uid}',
          );
        } catch (e) {
          debugPrint('[AuthService] Gagal menyimpan user ke Firestore: $e');
        }
      }
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        final existing = await _findExistingAccountRoleByEmail(
          normalizedEmail,
          scanCaseInsensitive: true,
        );
        return _crossRoleRegistrationMessage(
          existingRole: existing,
          targetRole: effectiveRole,
        );
      }
      return _mapError(e);
    } catch (e) {
      final str = e.toString();
      if (str.contains('pigeon') || str.contains('FirebaseAuthHostApi')) {
        return 'Mohon periksa kembali data yang dimasukkan.';
      }
      return 'Terjadi kesalahan tak terduga. Coba lagi.';
    }
  }

  /// Kirim email reset password.
  Future<String?> sendPasswordResetEmail(String email) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty) {
      return 'Masukkan alamat email terlebih dahulu.';
    }

    try {
      await _auth.sendPasswordResetEmail(email: trimmedEmail);
      return null;
    } on FirebaseAuthException catch (e) {
      return _mapError(e);
    } catch (e) {
      final str = e.toString();
      if (str.contains('pigeon') || str.contains('FirebaseAuthHostApi')) {
        return 'Format email tidak valid.';
      }
      return 'Terjadi kesalahan tak terduga. Coba lagi.';
    }
  }

  /// Ubah kata sandi user yang sedang login.
  Future<String?> updatePassword(String newPassword) async {
    final user = _auth.currentUser;
    if (user == null) {
      return null;
    }

    try {
      await user.updatePassword(newPassword);
      return null;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        return 'Demi keamanan, silakan keluar dan masuk kembali sebelum mengubah kata sandi.';
      }
      return _mapError(e);
    } catch (_) {
      return 'Gagal memperbarui kata sandi. Coba lagi.';
    }
  }

  /// Mengirim email verifikasi ke akun yang sedang login.
  /// Return null jika sukses, atau pesan error jika gagal.
  Future<String?> sendEmailVerification() async {
    final user = currentUser;
    if (user == null) {
      return 'Tidak ada sesi akun aktif.';
    }

    try {
      await user.sendEmailVerification();
      return null;
    } on FirebaseAuthException catch (e) {
      return _mapError(e);
    } catch (e) {
      return 'Gagal mengirim email verifikasi: $e';
    }
  }

  /// Memuat ulang status akun dari Firebase Auth dan mengembalikan status emailVerified terkini.
  Future<bool> reloadCurrentUser() async {
    final user = currentUser;
    if (user == null) return false;

    try {
      await user.reload();
      return currentUser?.emailVerified ?? false;
    } catch (e) {
      debugPrint('[AuthService] Error saat memuat ulang user: $e');
      return currentUser?.emailVerified ?? false;
    }
  }

  /// Memeriksa apakah email akun yang sedang login telah terverifikasi.
  bool get isCurrentUserEmailVerified => currentUser?.emailVerified ?? false;

  /// Keluar dari akun (logout).
  Future<void> signOut() async {
    mockCurrentUser = null;
    _refreshedSessionUids.clear();
    RiwayatService().clearSession();
    await _auth.signOut();
  }

  String _mapError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'Format email tidak valid.';
      case 'user-disabled':
        return 'Akun ini telah dinonaktifkan.';
      case 'user-not-found':
        return 'Akun dengan email ini tidak ditemukan.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Email atau kata sandi salah.';
      case 'email-already-in-use':
        return 'Email ini sudah terdaftar. Silakan masuk.';
      case 'weak-password':
        return 'Kata sandi terlalu lemah (minimal 6 karakter).';
      case 'too-many-requests':
        return 'Terlalu banyak percobaan. Coba lagi beberapa saat lagi.';
      case 'network-request-failed':
        return 'Gagal terhubung. Periksa koneksi internet kamu.';
      case 'channel-error':
        return 'Harap masukkan email dan kata sandi dengan benar.';
      default:
        final msg = e.message;
        if (msg != null &&
            (msg.contains('pigeon') ||
                msg.contains('FirebaseAuthHostApi') ||
                msg.contains('firebase_auth_platform_interface'))) {
          return 'Harap masukkan email dan kata sandi yang valid.';
        }
        return msg ?? 'Terjadi kesalahan (${e.code}).';
    }
  }
}
