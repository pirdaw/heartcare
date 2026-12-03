import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'profile_service.dart';

class SatusehatIntegrationMetadata {
  static const List<String> allowedStatuses = [
    'unlinked',
    'pending',
    'synced',
    'not_found',
    'mismatch',
    'error',
  ];

  final String ihsNumber;
  final String syncStatus;
  final String environment;
  final DateTime? lastSyncedAt;
  final String lastSyncError;
  final String matchedNikLast4;

  const SatusehatIntegrationMetadata({
    this.ihsNumber = '',
    this.syncStatus = 'unlinked',
    this.environment = 'sandbox',
    this.lastSyncedAt,
    this.lastSyncError = '',
    this.matchedNikLast4 = '',
  });

  bool get isSynced => ihsNumber.trim().isNotEmpty && syncStatus == 'synced';

  String get displayStatus {
    switch (syncStatus) {
      case 'synced':
        return 'Terhubung ke SATUSEHAT';
      case 'pending':
        return 'Menunggu Sinkronisasi';
      case 'not_found':
        return 'NIK Tidak Ditemukan di SATUSEHAT';
      case 'mismatch':
        return 'Data Identitas Tidak Cocok';
      case 'error':
        return 'Gagal Sinkronisasi';
      case 'unlinked':
      default:
        return 'Belum Terhubung';
    }
  }

  static DateTime? _parseDateTime(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  factory SatusehatIntegrationMetadata.fromJson(Map<String, dynamic> json) {
    final rawStatus = (json['syncStatus'] as String?)?.trim() ?? 'unlinked';
    final status = allowedStatuses.contains(rawStatus) ? rawStatus : 'unlinked';
    final rawEnv = (json['environment'] as String?)?.trim() ?? 'sandbox';
    return SatusehatIntegrationMetadata(
      ihsNumber: (json['ihsNumber'] as String?)?.trim() ?? '',
      syncStatus: status,
      environment: rawEnv.isNotEmpty ? rawEnv : 'sandbox',
      lastSyncedAt: _parseDateTime(
        json['lastSyncedAt'] ?? json['matchedAt'] ?? json['updatedAt'],
      ),
      lastSyncError: (json['lastSyncError'] as String?)?.trim() ?? '',
      matchedNikLast4: (json['matchedNikLast4'] as String?)?.trim() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'ihsNumber': ihsNumber,
        'syncStatus': syncStatus,
        'environment': environment,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
        'lastSyncError': lastSyncError,
        'matchedNikLast4': matchedNikLast4,
      };
}

class UserProfileData {
  static const List<String> genderOptions = ['Laki-laki', 'Perempuan'];
  static const String privateIdentityCollection = 'private_identity';
  static const String privateIdentityDocId = 'patient';
  static const String integrationsCollection = 'integrations';
  static const String satusehatDocId = 'satusehat';

  static const List<String> _indonesianMonths = [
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

  static const List<String> _englishMonths = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String nama;
  String email;
  String jenisKelamin;
  String ttl;
  String alamat;
  String telepon;

  // Identitas Privat & Terstandar SATUSEHAT
  String nik;
  String tempatLahir;
  String tanggalLahir; // Format ISO YYYY-MM-DD
  String kotaKabupaten;
  String provinsi;
  String kecamatan;
  String kelurahanDesa;
  String kodePos;

  // Metadata Integrasi SATUSEHAT (read-only dari sisi klien)
  SatusehatIntegrationMetadata satusehat;

  // Data Kesehatan
  String golonganDarah;
  String tinggiBadan;
  String beratBadan;
  String alergi;
  String penyakitDiderita;
  String riwayatOperasi;

  // Foto Profil (bisa berupa path file lokal atau string data Base64)
  String fotoProfil;

  UserProfileData({
    required this.nama,
    required this.email,
    this.jenisKelamin = '',
    this.ttl = '',
    this.alamat = '',
    this.telepon = '',
    this.nik = '',
    this.tempatLahir = '',
    this.tanggalLahir = '',
    this.kotaKabupaten = '',
    this.provinsi = '',
    this.kecamatan = '',
    this.kelurahanDesa = '',
    this.kodePos = '',
    this.satusehat = const SatusehatIntegrationMetadata(),
    this.golonganDarah = '',
    this.tinggiBadan = '',
    this.beratBadan = '',
    this.alergi = '',
    this.penyakitDiderita = '',
    this.riwayatOperasi = '',
    this.fotoProfil = '',
  });

  static String? validateNik(String? raw, {bool required = false}) {
    final cleaned = (raw ?? '').trim();
    if (cleaned.isEmpty) {
      return required ? 'NIK wajib diisi (16 digit angka).' : null;
    }
    if (!RegExp(r'^\d{16}$').hasMatch(cleaned)) {
      return 'NIK harus terdiri dari tepat 16 digit angka.';
    }
    return null;
  }

  static String? validatePostalCode(String? raw) {
    final cleaned = (raw ?? '').trim();
    if (cleaned.isEmpty) return null;
    if (!RegExp(r'^\d{5}$').hasMatch(cleaned)) {
      return 'Kode pos harus terdiri dari 5 digit angka.';
    }
    return null;
  }

  static String normalizeGender(String? raw) {
    final lower = (raw ?? '').trim().toLowerCase();
    if (lower.isEmpty) return '';
    if (lower == 'laki-laki' ||
        lower == 'laki laki' ||
        lower == 'pria' ||
        lower == 'male' ||
        lower == 'l' ||
        lower == 'm') {
      return 'Laki-laki';
    }
    if (lower == 'perempuan' ||
        lower == 'wanita' ||
        lower == 'female' ||
        lower == 'p' ||
        lower == 'f') {
      return 'Perempuan';
    }
    return '';
  }

  static String? toFhirGender(String? raw) {
    final normalized = normalizeGender(raw);
    if (normalized == 'Laki-laki') return 'male';
    if (normalized == 'Perempuan') return 'female';
    return null;
  }

  static bool _isValidCalendarDate(int year, int month, int day) {
    if (year < 1900 || month < 1 || month > 12 || day < 1 || day > 31) {
      return false;
    }
    final dt = DateTime(year, month, day);
    return dt.year == year && dt.month == month && dt.day == day;
  }

  static String formatIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String formatIndonesianDate(String isoDate) {
    final normalized = parseBirthDateIso(isoDate);
    if (normalized.isEmpty) return isoDate.trim();
    final dt = DateTime.tryParse(normalized);
    if (dt == null) return isoDate.trim();
    return '${dt.day} ${_indonesianMonths[dt.month - 1]} ${dt.year}';
  }

  static String composeTtlDisplay({
    required String tempatLahir,
    required String birthDateIso,
    String fallbackTtl = '',
  }) {
    final place = tempatLahir.trim();
    final iso = parseBirthDateIso(birthDateIso);
    if (iso.isNotEmpty) {
      final dateText = formatIndonesianDate(iso);
      return place.isNotEmpty ? '$place, $dateText' : dateText;
    }
    return fallbackTtl.trim();
  }

  static String extractBirthPlace(String? rawTtl) {
    final trimmed = (rawTtl ?? '').trim();
    final commaIdx = trimmed.indexOf(',');
    if (commaIdx <= 0) return '';
    final right = trimmed.substring(commaIdx + 1).trim();
    if (parseBirthDateIso(right).isEmpty) return '';
    return trimmed.substring(0, commaIdx).trim();
  }

  /// Mem-parsing berbagai format tanggal lahir lama (ISO YYYY-MM-DD, "29 Februari 2004",
  /// "Jakarta, 29 Februari 2004", "29 February 2004", atau "DD/MM/YYYY") menjadi ISO YYYY-MM-DD.
  static String parseBirthDateIso(String? raw) {
    if (raw == null) return '';
    var text = raw.trim();
    if (text.isEmpty) return '';

    final isoMatch = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(text);
    if (isoMatch != null) {
      final y = int.tryParse(isoMatch.group(1)!);
      final m = int.tryParse(isoMatch.group(2)!);
      final d = int.tryParse(isoMatch.group(3)!);
      if (y != null && m != null && d != null && _isValidCalendarDate(y, m, d)) {
        return formatIsoDate(DateTime(y, m, d));
      }
      return '';
    }

    if (text.contains(',')) {
      text = text.split(',').last.trim();
    }

    final dmyMatch =
        RegExp(r'^(\d{1,2})[\/\-](\d{1,2})[\/\-](\d{4})$').firstMatch(text);
    if (dmyMatch != null) {
      final d = int.tryParse(dmyMatch.group(1)!);
      final m = int.tryParse(dmyMatch.group(2)!);
      final y = int.tryParse(dmyMatch.group(3)!);
      if (y != null && m != null && d != null && _isValidCalendarDate(y, m, d)) {
        return formatIsoDate(DateTime(y, m, d));
      }
      return '';
    }

    final textDateMatch =
        RegExp(r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})$').firstMatch(text);
    if (textDateMatch != null) {
      final d = int.tryParse(textDateMatch.group(1)!);
      final monthStr = textDateMatch.group(2)!.toLowerCase();
      final y = int.tryParse(textDateMatch.group(3)!);
      var m = _indonesianMonths.indexWhere((e) => e.toLowerCase() == monthStr);
      if (m == -1) {
        m = _englishMonths.indexWhere((e) => e.toLowerCase() == monthStr);
      }
      if (d != null &&
          y != null &&
          m != -1 &&
          _isValidCalendarDate(y, m + 1, d)) {
        return formatIsoDate(DateTime(y, m + 1, d));
      }
    }

    return '';
  }

  /// Serialisasi cache lokal lengkap (termasuk field privat & status SATUSEHAT read-only).
  Map<String, dynamic> toJson() => {
        ...toPublicProfileJson(),
        ...toPrivateIdentityJson(),
        'satusehat': satusehat.toJson(),
      };

  /// Hanya field profil umum untuk koleksi `users/{uid}` (tanpa data identitas sensitif).
  Map<String, dynamic> toPublicProfileJson() {
    final normalizedGender = normalizeGender(jenisKelamin);
    final resolvedTtl = composeTtlDisplay(
      tempatLahir: tempatLahir,
      birthDateIso: tanggalLahir,
      fallbackTtl: ttl,
    );
    return {
      'nama': nama,
      'email': email,
      'jenisKelamin': normalizedGender,
      'ttl': resolvedTtl,
      'tanggalLahir': resolvedTtl,
      'alamat': alamat,
      'telepon': telepon,
      'golonganDarah': golonganDarah,
      'tinggiBadan': tinggiBadan,
      'beratBadan': beratBadan,
      'alergi': alergi,
      'penyakitDiderita': penyakitDiderita,
      'riwayatOperasi': riwayatOperasi,
      'fotoProfil': fotoProfil,
    };
  }

  /// Field identitas privat untuk dokumen `users/{uid}/private_identity/patient`.
  Map<String, dynamic> toPrivateIdentityJson({String? uid}) {
    final normalizedGender = normalizeGender(jenisKelamin);
    final isoDate = parseBirthDateIso(tanggalLahir);
    return {
      if (uid != null && uid.trim().isNotEmpty) 'uid': uid.trim(),
      'nik': nik.trim(),
      'tempatLahir': tempatLahir.trim(),
      'tanggalLahir': isoDate,
      'birthDate': isoDate,
      'jenisKelamin': normalizedGender,
      'alamat': alamat.trim(),
      'kotaKabupaten': kotaKabupaten.trim(),
      'provinsi': provinsi.trim(),
      'kecamatan': kecamatan.trim(),
      'kelurahanDesa': kelurahanDesa.trim(),
      'kodePos': kodePos.trim(),
    };
  }

  factory UserProfileData.fromJson(Map<String, dynamic> json) {
    final rawNama = (json['nama'] as String?)?.trim() ?? '';
    final rawName = (json['name'] as String?)?.trim() ?? '';
    final resolvedNama = rawNama.isNotEmpty ? rawNama : rawName;

    final rawTelepon = (json['telepon'] as String?)?.trim() ?? '';
    final rawPhone = (json['phone'] as String?)?.trim() ??
        (json['noHp'] as String?)?.trim() ??
        '';
    final resolvedTelepon = rawTelepon.isNotEmpty ? rawTelepon : rawPhone;

    final rawTtl = (json['ttl'] as String?)?.trim() ?? '';
    final rawBirthDate = (json['birthDate'] as String?)?.trim() ??
        (json['tanggalLahir'] as String?)?.trim() ??
        (json['tanggal_lahir'] as String?)?.trim() ??
        '';
    final resolvedIsoDate = parseBirthDateIso(
      rawBirthDate.isNotEmpty ? rawBirthDate : rawTtl,
    );
    final rawTempatLahir = (json['tempatLahir'] as String?)?.trim() ?? '';
    final resolvedTempatLahir = rawTempatLahir.isNotEmpty
        ? rawTempatLahir
        : extractBirthPlace(rawTtl.isNotEmpty ? rawTtl : rawBirthDate);
    final resolvedTtl = rawTtl.isNotEmpty
        ? rawTtl
        : composeTtlDisplay(
            tempatLahir: resolvedTempatLahir,
            birthDateIso: resolvedIsoDate,
            fallbackTtl: rawBirthDate,
          );

    final rawFoto = (json['fotoProfil'] as String?)?.trim() ??
        (json['photoUrl'] as String?)?.trim() ??
        (json['profileImage'] as String?)?.trim() ??
        '';

    final rawGender = (json['jenisKelamin'] as String?)?.trim() ??
        (json['gender'] as String?)?.trim() ??
        '';
    final resolvedGender = normalizeGender(rawGender);

    final rawSatusehat = json['satusehat'];
    final satusehatMeta = rawSatusehat is Map
        ? SatusehatIntegrationMetadata.fromJson(
            Map<String, dynamic>.from(rawSatusehat),
          )
        : const SatusehatIntegrationMetadata();

    return UserProfileData(
      nama: resolvedNama,
      email: (json['email'] as String?)?.trim() ?? '',
      jenisKelamin: resolvedGender,
      ttl: resolvedTtl,
      alamat: (json['alamat'] as String?)?.trim() ?? '',
      telepon: resolvedTelepon,
      nik: (json['nik'] as String?)?.trim() ?? '',
      tempatLahir: resolvedTempatLahir,
      tanggalLahir: resolvedIsoDate,
      kotaKabupaten: (json['kotaKabupaten'] as String?)?.trim() ?? '',
      provinsi: (json['provinsi'] as String?)?.trim() ?? '',
      kecamatan: (json['kecamatan'] as String?)?.trim() ?? '',
      kelurahanDesa: (json['kelurahanDesa'] as String?)?.trim() ?? '',
      kodePos: (json['kodePos'] as String?)?.trim() ?? '',
      satusehat: satusehatMeta,
      golonganDarah: (json['golonganDarah'] as String?)?.trim() ?? '',
      tinggiBadan: (json['tinggiBadan'] as String?)?.trim() ?? '',
      beratBadan: (json['beratBadan'] as String?)?.trim() ?? '',
      alergi: (json['alergi'] as String?)?.trim() ?? '',
      penyakitDiderita: (json['penyakitDiderita'] as String?)?.trim() ?? '',
      riwayatOperasi: (json['riwayatOperasi'] as String?)?.trim() ?? '',
      fotoProfil: rawFoto,
    );
  }

  /// Menggabungkan data dari dokumen privat `private_identity/patient` ke profil saat ini.
  void applyPrivateIdentity(Map<String, dynamic> priv) {
    final privNik = (priv['nik'] as String?)?.trim() ?? '';
    if (privNik.isNotEmpty) nik = privNik;

    final privPlace = (priv['tempatLahir'] as String?)?.trim() ?? '';
    if (privPlace.isNotEmpty) tempatLahir = privPlace;

    final privDate = parseBirthDateIso(
      (priv['birthDate'] as String?)?.trim() ??
          (priv['tanggalLahir'] as String?)?.trim(),
    );
    if (privDate.isNotEmpty) {
      tanggalLahir = privDate;
    }

    final privGender = normalizeGender(priv['jenisKelamin'] as String?);
    if (privGender.isNotEmpty) jenisKelamin = privGender;

    final privAlamat = (priv['alamat'] as String?)?.trim() ?? '';
    if (privAlamat.isNotEmpty) alamat = privAlamat;

    final privKota = (priv['kotaKabupaten'] as String?)?.trim() ?? '';
    if (privKota.isNotEmpty) kotaKabupaten = privKota;

    final privProv = (priv['provinsi'] as String?)?.trim() ?? '';
    if (privProv.isNotEmpty) provinsi = privProv;

    final privKec = (priv['kecamatan'] as String?)?.trim() ?? '';
    if (privKec.isNotEmpty) kecamatan = privKec;

    final privKel = (priv['kelurahanDesa'] as String?)?.trim() ?? '';
    if (privKel.isNotEmpty) kelurahanDesa = privKel;

    final privPos = (priv['kodePos'] as String?)?.trim() ?? '';
    if (privPos.isNotEmpty) kodePos = privPos;

    ttl = composeTtlDisplay(
      tempatLahir: tempatLahir,
      birthDateIso: tanggalLahir,
      fallbackTtl: ttl,
    );
  }

  bool get isDataPribadiComplete =>
      nama.trim().isNotEmpty &&
      jenisKelamin.trim().isNotEmpty &&
      (tanggalLahir.trim().isNotEmpty || ttl.trim().isNotEmpty) &&
      alamat.trim().isNotEmpty &&
      telepon.trim().isNotEmpty &&
      email.trim().isNotEmpty;

  bool get isSatusehatIdentityComplete =>
      validateNik(nik, required: true) == null &&
      nama.trim().isNotEmpty &&
      genderOptions.contains(normalizeGender(jenisKelamin)) &&
      parseBirthDateIso(tanggalLahir).isNotEmpty &&
      alamat.trim().isNotEmpty &&
      kotaKabupaten.trim().isNotEmpty &&
      provinsi.trim().isNotEmpty &&
      kecamatan.trim().isNotEmpty &&
      kelurahanDesa.trim().isNotEmpty &&
      validatePostalCode(kodePos) == null;

  bool get isDataKesehatanComplete =>
      golonganDarah.trim().isNotEmpty &&
      tinggiBadan.trim().isNotEmpty &&
      beratBadan.trim().isNotEmpty &&
      alergi.trim().isNotEmpty &&
      penyakitDiderita.trim().isNotEmpty &&
      riwayatOperasi.trim().isNotEmpty;

  bool get isProfileFullyComplete =>
      isDataPribadiComplete && isDataKesehatanComplete;
}

class UserProfileService extends ChangeNotifier {
  static final UserProfileService _instance = UserProfileService._internal();
  factory UserProfileService() => _instance;

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  final Map<String, UserProfileData> _cache = {};
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _firestoreSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _privateIdentitySubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
      _satusehatSubscription;
  String? _subscribedUid;

  // Hooks pengujian opsional untuk memverifikasi alur simpan, fallback, & kompatibilitas profil
  @visibleForTesting
  String? Function()? currentUidProviderForTest;

  @visibleForTesting
  ({String displayName, String email, String phoneNumber}) Function()?
      authInfoProviderForTest;

  @visibleForTesting
  SharedPreferences? prefsForTest;

  @visibleForTesting
  Future<void> Function(String uid, Map<String, dynamic> data)?
      savePublicOverrideForTest;

  @visibleForTesting
  Future<void> Function(String uid, Map<String, dynamic> data)?
      savePrivateOverrideForTest;

  @visibleForTesting
  void resetForTest() {
    currentUidProviderForTest = null;
    authInfoProviderForTest = null;
    prefsForTest = null;
    savePublicOverrideForTest = null;
    savePrivateOverrideForTest = null;
    _unsubscribeFromFirestore();
    _cache.clear();
    notifyListeners();
  }

  UserProfileService._internal() {
    try {
      final initialUser = _auth.currentUser;
      if (initialUser != null && initialUser.uid.isNotEmpty) {
        _subscribeToFirestore(initialUser.uid);
      }

      _auth.authStateChanges().listen((user) {
        if (user != null && user.uid.isNotEmpty) {
          _subscribeToFirestore(user.uid);
        } else {
          _unsubscribeFromFirestore();
        }
      });
    } catch (_) {}
  }

  static UserProfileService get instance => _instance;

  ({String? uid, String displayName, String email, String phoneNumber})
      _resolveAuthSnapshot() {
    if (currentUidProviderForTest != null || authInfoProviderForTest != null) {
      final info = authInfoProviderForTest?.call() ??
          (displayName: '', email: '', phoneNumber: '');
      return (
        uid: currentUidProviderForTest?.call(),
        displayName: info.displayName,
        email: info.email,
        phoneNumber: info.phoneNumber,
      );
    }
    try {
      final user = _auth.currentUser;
      return (
        uid: user?.uid,
        displayName: (user?.displayName ?? '').trim(),
        email: (user?.email ?? '').trim(),
        phoneNumber: (user?.phoneNumber ?? '').trim(),
      );
    } catch (_) {
      return (uid: null, displayName: '', email: '', phoneNumber: '');
    }
  }

  String _getUserKey() {
    final authSnap = _resolveAuthSnapshot();
    if (authSnap.uid != null && authSnap.uid!.trim().isNotEmpty) {
      return authSnap.uid!.trim();
    }
    if (authSnap.email.isNotEmpty) {
      return authSnap.email;
    }
    return 'guest_user';
  }

  UserProfileData _buildInitialAuthenticatedProfile(
    ({String? uid, String displayName, String email, String phoneNumber})
        authSnap,
  ) {
    var name = authSnap.displayName.trim();
    if (name.isEmpty && authSnap.email.isNotEmpty) {
      final prefix = authSnap.email.split('@').first.trim();
      if (prefix.isNotEmpty) {
        name = '${prefix[0].toUpperCase()}${prefix.substring(1)}';
      }
    }
    // Pasien login nyata TIDAK PERNAH diisi identitas dummy/palsu secara otomatis.
    return UserProfileData(
      nama: name,
      email: authSnap.email,
      telepon: authSnap.phoneNumber,
    );
  }

  UserProfileData _buildGuestPreviewProfile() {
    return UserProfileData(
      nama: 'Nadea Fieldzah Putri',
      email: 'nadea123@gmail.com',
      telepon: '+62 123 456 799',
      jenisKelamin: 'Perempuan',
      ttl: 'Jakarta, 29 Februari 2004',
      tempatLahir: 'Jakarta',
      tanggalLahir: '2004-02-29',
      alamat: 'Jl. Merdeka No. 45, Jakarta Selatan',
      golonganDarah: 'O',
      tinggiBadan: '167 cm',
      beratBadan: '51 kg',
      alergi: 'Tidak Ada',
      penyakitDiderita: 'Tidak Ada',
      riwayatOperasi: 'Tidak Ada',
      fotoProfil: '',
    );
  }

  /// Dapatkan profil pengguna yang sedang login.
  /// Untuk pengguna terautentikasi, field yang belum diisi tetap dibiarkan kosong
  /// agar tidak menulis identitas palsu ke akun baru.
  UserProfileData get currentProfile {
    final authSnap = _resolveAuthSnapshot();
    final key = _getUserKey();
    final uid = authSnap.uid?.trim();

    if (uid != null &&
        uid.isNotEmpty &&
        currentUidProviderForTest == null &&
        _subscribedUid != uid) {
      _subscribeToFirestore(uid);
    }

    if (_cache.containsKey(key)) {
      return _cache[key]!;
    }

    final UserProfileData newProfile;
    if (key != 'guest_user') {
      newProfile = _buildInitialAuthenticatedProfile(authSnap);
    } else {
      newProfile = _buildGuestPreviewProfile();
    }

    _cache[key] = newProfile;
    _loadFromPrefs(key);
    return newProfile;
  }

  void _subscribeToFirestore(String uid) {
    if (_subscribedUid == uid && _firestoreSubscription != null) return;

    _unsubscribeFromFirestore();
    _subscribedUid = uid;

    try {
      _firestoreSubscription = _firestore
          .collection('users')
          .doc(uid)
          .snapshots()
          .listen(
        (snapshot) {
          if (snapshot.exists && snapshot.data() != null) {
            final data = snapshot.data()!;
            final existing = _cache[uid];
            final loaded = UserProfileData.fromJson(data);

            // Pertahankan data privat & status SATUSEHAT yang sudah termuat dari subkoleksi
            if (existing != null) {
              if (loaded.nik.isEmpty && existing.nik.isNotEmpty) {
                loaded.nik = existing.nik;
              }
              if (loaded.tempatLahir.isEmpty && existing.tempatLahir.isNotEmpty) {
                loaded.tempatLahir = existing.tempatLahir;
              }
              if (loaded.tanggalLahir.isEmpty &&
                  existing.tanggalLahir.isNotEmpty) {
                loaded.tanggalLahir = existing.tanggalLahir;
              }
              if (loaded.kotaKabupaten.isEmpty &&
                  existing.kotaKabupaten.isNotEmpty) {
                loaded.kotaKabupaten = existing.kotaKabupaten;
              }
              if (loaded.provinsi.isEmpty && existing.provinsi.isNotEmpty) {
                loaded.provinsi = existing.provinsi;
              }
              if (loaded.kecamatan.isEmpty && existing.kecamatan.isNotEmpty) {
                loaded.kecamatan = existing.kecamatan;
              }
              if (loaded.kelurahanDesa.isEmpty &&
                  existing.kelurahanDesa.isNotEmpty) {
                loaded.kelurahanDesa = existing.kelurahanDesa;
              }
              if (loaded.kodePos.isEmpty && existing.kodePos.isNotEmpty) {
                loaded.kodePos = existing.kodePos;
              }
              if (existing.satusehat.ihsNumber.isNotEmpty ||
                  existing.satusehat.syncStatus != 'unlinked') {
                loaded.satusehat = existing.satusehat;
              }
              loaded.ttl = UserProfileData.composeTtlDisplay(
                tempatLahir: loaded.tempatLahir,
                birthDateIso: loaded.tanggalLahir,
                fallbackTtl: loaded.ttl,
              );
            }

            // Fallback nama & email dari Firebase Auth (bukan dummy)
            final authSnap = _resolveAuthSnapshot();
            if (loaded.nama.trim().isEmpty && authSnap.displayName.isNotEmpty) {
              loaded.nama = authSnap.displayName;
            }
            if (loaded.email.trim().isEmpty && authSnap.email.isNotEmpty) {
              loaded.email = authSnap.email;
            }

            _cache[uid] = loaded;
            _saveToPrefs(uid, loaded);

            if (loaded.fotoProfil.isNotEmpty) {
              ProfileService.instance.syncFromProfile(loaded.fotoProfil);
            }

            notifyListeners();
          } else {
            // Jangan pernah otomatis menulis profil dummy ke Firestore jika dokumen belum ada
            if (!_cache.containsKey(uid)) {
              _cache[uid] =
                  _buildInitialAuthenticatedProfile(_resolveAuthSnapshot());
              notifyListeners();
            }
          }
        },
        onError: (error) {
          debugPrint('[UserProfileService] Firestore stream error: $error');
        },
      );

      _privateIdentitySubscription = _firestore
          .collection('users')
          .doc(uid)
          .collection(UserProfileData.privateIdentityCollection)
          .doc(UserProfileData.privateIdentityDocId)
          .snapshots()
          .listen(
        (snapshot) {
          if (!snapshot.exists || snapshot.data() == null) return;
          final target = _cache[uid] ??
              _buildInitialAuthenticatedProfile(_resolveAuthSnapshot());
          target.applyPrivateIdentity(snapshot.data()!);
          _cache[uid] = target;
          _saveToPrefs(uid, target);
          notifyListeners();
        },
        onError: (error) {
          debugPrint(
            '[UserProfileService] Private identity stream error: $error',
          );
        },
      );

      _satusehatSubscription = _firestore
          .collection('users')
          .doc(uid)
          .collection(UserProfileData.integrationsCollection)
          .doc(UserProfileData.satusehatDocId)
          .snapshots()
          .listen(
        (snapshot) {
          final target = _cache[uid] ??
              _buildInitialAuthenticatedProfile(_resolveAuthSnapshot());
          if (snapshot.exists && snapshot.data() != null) {
            target.satusehat =
                SatusehatIntegrationMetadata.fromJson(snapshot.data()!);
          } else {
            target.satusehat = const SatusehatIntegrationMetadata();
          }
          _cache[uid] = target;
          _saveToPrefs(uid, target);
          notifyListeners();
        },
        onError: (error) {
          debugPrint(
            '[UserProfileService] SATUSEHAT metadata stream error: $error',
          );
        },
      );
    } catch (e) {
      debugPrint('[UserProfileService] Failed to listen to Firestore: $e');
    }
  }

  void _unsubscribeFromFirestore() {
    _firestoreSubscription?.cancel();
    _firestoreSubscription = null;
    _privateIdentitySubscription?.cancel();
    _privateIdentitySubscription = null;
    _satusehatSubscription?.cancel();
    _satusehatSubscription = null;
    _subscribedUid = null;
  }

  Future<SharedPreferences?> _resolvePrefs() async {
    if (prefsForTest != null) return prefsForTest;
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadFromPrefs(String key) async {
    try {
      final prefs = await _resolvePrefs();
      if (prefs == null) return;
      final jsonStr = prefs.getString('user_profile_$key');
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final Map<String, dynamic> data = jsonDecode(jsonStr);
        final loaded = UserProfileData.fromJson(data);
        final authSnap = _resolveAuthSnapshot();
        if (loaded.nama.trim().isEmpty && authSnap.displayName.isNotEmpty) {
          loaded.nama = authSnap.displayName;
        }
        if (loaded.email.trim().isEmpty && authSnap.email.isNotEmpty) {
          loaded.email = authSnap.email;
        }
        _cache[key] = loaded;

        if (loaded.fotoProfil.isNotEmpty) {
          ProfileService.instance.syncFromProfile(loaded.fotoProfil);
        }

        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _saveToPrefs(String key, UserProfileData profile) async {
    try {
      final prefs = await _resolvePrefs();
      if (prefs == null) return;
      await prefs.setString('user_profile_$key', jsonEncode(profile.toJson()));
    } catch (_) {}
  }

  Future<void> _saveToFirestore(String uid, UserProfileData profile) async {
    final publicPayload = profile.toPublicProfileJson();
    final privatePayload = profile.toPrivateIdentityJson(uid: uid);

    if (savePublicOverrideForTest != null || savePrivateOverrideForTest != null) {
      if (savePublicOverrideForTest != null) {
        await savePublicOverrideForTest!(uid, publicPayload);
      }
      if (savePrivateOverrideForTest != null) {
        await savePrivateOverrideForTest!(uid, privatePayload);
      }
      return;
    }

    try {
      final userRef = _firestore.collection('users').doc(uid);
      await userRef.set(
        {
          ...publicPayload,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      await userRef
          .collection(UserProfileData.privateIdentityCollection)
          .doc(UserProfileData.privateIdentityDocId)
          .set(
            {
              ...privatePayload,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
    } catch (e) {
      debugPrint('[UserProfileService] Gagal menyimpan ke Firestore: $e');
    }
  }

  Future<void> saveProfile(UserProfileData profile) async {
    final authSnap = _resolveAuthSnapshot();
    final key = _getUserKey();
    _cache[key] = profile;

    if (currentUidProviderForTest == null) {
      try {
        final user = _auth.currentUser;
        if (user != null &&
            profile.nama.trim().isNotEmpty &&
            user.displayName != profile.nama.trim()) {
          await user.updateDisplayName(profile.nama.trim());
        }
      } catch (_) {}
    }

    notifyListeners();

    await _saveToPrefs(key, profile);

    final uid = authSnap.uid?.trim();
    if (uid != null && uid.isNotEmpty) {
      await _saveToFirestore(uid, profile);
    }
  }

  Future<void> updateFotoProfil(String fotoProfil) async {
    final profile = currentProfile;
    profile.fotoProfil = fotoProfil;
    await saveProfile(profile);
  }

  Future<void> updateDataPribadi({
    required String nama,
    required String jenisKelamin,
    String ttl = '',
    required String alamat,
    required String telepon,
    required String email,
    String? nik,
    String? tempatLahir,
    String? tanggalLahir,
    String? kotaKabupaten,
    String? provinsi,
    String? kecamatan,
    String? kelurahanDesa,
    String? kodePos,
  }) async {
    final nikValue = (nik ?? currentProfile.nik).trim();
    final nikError = UserProfileData.validateNik(nikValue);
    if (nikError != null) {
      throw ArgumentError(nikError);
    }

    final postalValue = (kodePos ?? currentProfile.kodePos).trim();
    final postalError = UserProfileData.validatePostalCode(postalValue);
    if (postalError != null) {
      throw ArgumentError(postalError);
    }

    final profile = currentProfile;
    final resolvedPlace = (tempatLahir ??
            (profile.tempatLahir.isNotEmpty
                ? profile.tempatLahir
                : UserProfileData.extractBirthPlace(ttl)))
        .trim();
    final rawDateInput = (tanggalLahir ?? '').trim().isNotEmpty
        ? tanggalLahir!.trim()
        : (ttl.trim().isNotEmpty ? ttl.trim() : profile.tanggalLahir);
    final resolvedIsoDate = UserProfileData.parseBirthDateIso(rawDateInput);

    profile.nama = nama.trim();
    profile.nik = nikValue;
    profile.jenisKelamin = UserProfileData.normalizeGender(jenisKelamin);
    profile.tempatLahir = resolvedPlace;
    profile.tanggalLahir = resolvedIsoDate;
    profile.ttl = UserProfileData.composeTtlDisplay(
      tempatLahir: resolvedPlace,
      birthDateIso: resolvedIsoDate,
      fallbackTtl: ttl.trim(),
    );
    profile.alamat = alamat.trim();
    if (kotaKabupaten != null) profile.kotaKabupaten = kotaKabupaten.trim();
    if (provinsi != null) profile.provinsi = provinsi.trim();
    if (kecamatan != null) profile.kecamatan = kecamatan.trim();
    if (kelurahanDesa != null) profile.kelurahanDesa = kelurahanDesa.trim();
    profile.kodePos = postalValue;
    profile.telepon = telepon.trim();
    profile.email = email.trim();
    await saveProfile(profile);
  }

  Future<void> updateDataKesehatan({
    required String golonganDarah,
    required String tinggiBadan,
    required String beratBadan,
    required String alergi,
    required String penyakitDiderita,
    required String riwayatOperasi,
  }) async {
    final profile = currentProfile;
    profile.golonganDarah = golonganDarah.trim();
    profile.tinggiBadan = tinggiBadan.trim();
    profile.beratBadan = beratBadan.trim();
    profile.alergi = alergi.trim();
    profile.penyakitDiderita = penyakitDiderita.trim();
    profile.riwayatOperasi = riwayatOperasi.trim();
    await saveProfile(profile);
  }
}
