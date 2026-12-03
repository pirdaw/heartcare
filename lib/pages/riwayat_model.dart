import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum RiwayatType { skrining, konsultasi }

class ScreeningSaveResult {
  final RiwayatItem item;
  final bool savedToLocal;
  final bool savedToCloud;
  final String? cloudErrorMessage;

  const ScreeningSaveResult({
    required this.item,
    required this.savedToLocal,
    required this.savedToCloud,
    this.cloudErrorMessage,
  });
}

class RiwayatItem {
  final String id;
  final RiwayatType type;
  final String date;
  final String status;
  final Color statusColor;
  final Color statusBgColor;
  final Color cardBgColor;
  final String title;
  final String? userId;
  final DateTime? createdAt;
  final String? modelVersion;
  final bool syncedToCloud;

  // Khusus Riwayat Konsultasi Dokter
  final String? doctorName;
  final String? doctorImage;
  final String? doctorSpecialty;
  final String? hospital;
  final String? sipNumber;
  final String? consultationType;

  // Khusus Riwayat Skrining
  final ScreeningData? screeningData;
  final HeartRiskResult? riskResult;

  RiwayatItem({
    required this.id,
    required this.type,
    required this.date,
    required this.status,
    required this.statusColor,
    required this.statusBgColor,
    required this.cardBgColor,
    required this.title,
    this.userId,
    this.createdAt,
    this.modelVersion,
    this.syncedToCloud = false,
    this.doctorName,
    this.doctorImage,
    this.doctorSpecialty,
    this.hospital,
    this.sipNumber,
    this.consultationType,
    this.screeningData,
    this.riskResult,
  });

  RiwayatItem copyWith({
    String? userId,
    DateTime? createdAt,
    bool? syncedToCloud,
  }) {
    return RiwayatItem(
      id: id,
      type: type,
      date: date,
      status: status,
      statusColor: statusColor,
      statusBgColor: statusBgColor,
      cardBgColor: cardBgColor,
      title: title,
      userId: userId ?? this.userId,
      createdAt: createdAt ?? this.createdAt,
      modelVersion: modelVersion,
      syncedToCloud: syncedToCloud ?? this.syncedToCloud,
      doctorName: doctorName,
      doctorImage: doctorImage,
      doctorSpecialty: doctorSpecialty,
      hospital: hospital,
      sipNumber: sipNumber,
      consultationType: consultationType,
      screeningData: screeningData,
      riskResult: riskResult,
    );
  }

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

  static String formatIndonesianDateTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${_indonesianMonths[dt.month - 1]} ${dt.year} • $hh.$mm';
  }

  /// Mem-parsing format tanggal lokal lama seperti "12 November 2025 • 10.59".
  static DateTime? parseIndonesianDateTime(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final match = RegExp(
      r'^(\d{1,2})\s+([A-Za-z]+)\s+(\d{4})(?:\s*[•\-]\s*(\d{1,2})[:.](\d{2}))?$',
    ).firstMatch(trimmed);
    if (match == null) return null;

    final day = int.tryParse(match.group(1)!);
    final monthName = match.group(2)!.toLowerCase();
    final year = int.tryParse(match.group(3)!);
    final monthIdx = _indonesianMonths.indexWhere(
      (m) => m.toLowerCase() == monthName,
    );
    if (day == null || year == null || monthIdx == -1) return null;
    final hour = int.tryParse(match.group(4) ?? '0') ?? 0;
    final minute = int.tryParse(match.group(5) ?? '0') ?? 0;
    return DateTime(year, monthIdx + 1, day, hour, minute);
  }

  static RiwayatItem fromScreeningRecord({
    required String id,
    required ScreeningData data,
    required HeartRiskResult result,
    required DateTime createdAt,
    String? userId,
    String? formattedDate,
    bool syncedToCloud = false,
  }) {
    final isHigh = result.level == RiskLevel.high;
    final isModerate = result.level == RiskLevel.moderate;

    final statusText = isHigh ? 'TINGGI' : (isModerate ? 'SEDANG' : 'RENDAH');
    final statusColor = isHigh
        ? const Color(0xFFEF4444)
        : (isModerate ? const Color(0xFFD97706) : const Color(0xFF16A34A));
    final statusBg = isHigh
        ? const Color(0xFFFFE4E6)
        : (isModerate ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7));
    final cardBg = isHigh
        ? const Color(0xFFFFF1F2)
        : (isModerate ? const Color(0xFFFFFBEB) : const Color(0xFFF0FDF4));
    final resultTitle = isHigh
        ? 'Hasil Skrining: Risiko Tinggi'
        : (isModerate
              ? 'Hasil Skrining: Risiko Sedang'
              : 'Hasil Skrining: Risiko Rendah');

    return RiwayatItem(
      id: id,
      type: RiwayatType.skrining,
      date: formattedDate ?? formatIndonesianDateTime(createdAt),
      status: statusText,
      statusColor: statusColor,
      statusBgColor: statusBg,
      cardBgColor: cardBg,
      title: resultTitle,
      userId: userId,
      createdAt: createdAt,
      modelVersion: result.modelVersion,
      syncedToCloud: syncedToCloud,
      screeningData: data,
      riskResult: result,
    );
  }

  Map<String, dynamic> toStorageMap() {
    return {
      'id': id,
      'type': type.name,
      'userId': userId,
      'date': date,
      'screenedAt': createdAt?.toIso8601String(),
      'screenedAtMillis': createdAt?.millisecondsSinceEpoch,
      'status': status,
      'title': title,
      'modelVersion': modelVersion,
      'syncedToCloud': syncedToCloud,
      'screeningData': screeningData?.toMap(),
      'riskResult': riskResult?.toMap(),
    };
  }

  static DateTime? _parseTimestamp(
    dynamic rawTimestamp,
    dynamic rawIso,
    dynamic rawMillis,
  ) {
    // Prioritaskan waktu skrining asli (`screenedAt` / `screenedAtMillis`)
    // agar timestamp server saat retry/sinkronisasi tertunda tidak menggeser waktu asli.
    if (rawIso is Timestamp) {
      return rawIso.toDate();
    }
    if (rawIso is DateTime) {
      return rawIso;
    }
    if (rawIso is String && rawIso.isNotEmpty) {
      final parsedIso = DateTime.tryParse(rawIso);
      if (parsedIso != null) return parsedIso;
    }
    if (rawMillis is num) {
      return DateTime.fromMillisecondsSinceEpoch(rawMillis.toInt());
    }
    if (rawTimestamp is Timestamp) {
      return rawTimestamp.toDate();
    }
    if (rawTimestamp is DateTime) {
      return rawTimestamp;
    }
    if (rawTimestamp is String && rawTimestamp.isNotEmpty) {
      return DateTime.tryParse(rawTimestamp);
    }
    return null;
  }

  static RiwayatItem? fromStorageMap(
    Map<String, dynamic> map, {
    bool defaultSyncedToCloud = false,
  }) {
    final rawScreeningData = map['screeningData'] ?? map['answers'];
    if (rawScreeningData is! Map) return null;

    final data = ScreeningData.fromMap(
      Map<String, dynamic>.from(rawScreeningData),
    );

    final rawRiskResult = map['riskResult'];
    HeartRiskResult result;
    if (rawRiskResult is Map) {
      result = HeartRiskResult.fromMap(Map<String, dynamic>.from(rawRiskResult));
    } else {
      final prob = (map['riskProbability'] as num?)?.toDouble();
      final modelVersion =
          (map['modelVersion'] as String?) ?? HeartModel.defaultModelVersion;
      if (prob != null && prob.isFinite) {
        result = HeartRiskAnalyzer.resultFor(prob, modelVersion: modelVersion);
      } else {
        result = HeartRiskResult.fromMap({
          'level': map['riskLevel'] ?? map['classification'] ?? 'low',
          'modelVersion': modelVersion,
        });
      }
    }

    final formattedDate = map['date'] as String?;
    final createdAt =
        _parseTimestamp(
          map['timestamp'],
          map['screenedAt'],
          map['screenedAtMillis'],
        ) ??
        parseIndonesianDateTime(formattedDate) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    final id = (map['id'] as String?)?.trim();
    if (id == null || id.isEmpty) return null;

    final synced = map['syncedToCloud'] is bool
        ? map['syncedToCloud'] as bool
        : defaultSyncedToCloud;

    return RiwayatItem.fromScreeningRecord(
      id: id,
      data: data,
      result: result,
      createdAt: createdAt,
      userId: (map['userId'] ?? map['uid']) as String?,
      formattedDate: formattedDate,
      syncedToCloud: synced,
    );
  }
}

class RiwayatService extends ChangeNotifier {
  static final RiwayatService _instance = RiwayatService._internal();
  factory RiwayatService() => _instance;
  RiwayatService._internal();

  final List<RiwayatItem> _items = [];
  final Set<String> _savingRecordIds = {};

  String? _activeUid;
  bool _isLoading = false;
  String? _loadError;
  String? _syncWarning;
  bool _hasLoadedOnce = false;
  Future<void>? _activeLoadFuture;
  String? _loadingUid;
  bool _isNotifyingListeners = false;

  ScreeningData? _latestScreeningData;
  HeartRiskResult? _latestRiskResult;

  // Hooks pengujian opsional agar dapat menguji isolasi user, Firestore, & SharedPreferences.
  @visibleForTesting
  String? Function()? currentUidProviderForTest;

  @visibleForTesting
  FirebaseFirestore? firestoreForTest;

  @visibleForTesting
  SharedPreferences? prefsForTest;

  @visibleForTesting
  Future<void> Function(String uid, String docId, Map<String, dynamic> data)?
      cloudWriteForTest;

  @visibleForTesting
  Future<List<Map<String, dynamic>>> Function(String uid)? cloudReadForTest;

  @visibleForTesting
  void resetForTest() {
    currentUidProviderForTest = null;
    firestoreForTest = null;
    prefsForTest = null;
    cloudWriteForTest = null;
    cloudReadForTest = null;
    clearSession();
  }

  List<RiwayatItem> get items => List.unmodifiable(_items);
  bool get isLoading => _isLoading;
  String? get loadError => _loadError;
  String? get syncWarning => _syncWarning;
  String? get activeUid => _activeUid;
  bool get hasLoadedOnce => _hasLoadedOnce;
  bool get hasPendingCloudSync => _items.any(
        (e) => e.type == RiwayatType.skrining && !e.syncedToCloud,
      );
  int get pendingCloudSyncCount => _items
      .where((e) => e.type == RiwayatType.skrining && !e.syncedToCloud)
      .length;

  String? _resolveCurrentUid() {
    if (currentUidProviderForTest != null) {
      return currentUidProviderForTest!();
    }
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? _resolveFirestore() {
    if (firestoreForTest != null) return firestoreForTest;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  Future<SharedPreferences?> _resolvePrefs() async {
    if (prefsForTest != null) return prefsForTest;
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  static String _prefsKeyScreenings(String uid) => 'heartcare_screenings_$uid';
  static String _prefsKeyLatestData(String uid) =>
      'heartcare_latest_screening_data_$uid';
  static String _prefsKeyLatestResult(String uid) =>
      'heartcare_latest_screening_result_$uid';
  static String _prefsKeyLatestDate(String uid) =>
      'heartcare_latest_screening_date_$uid';

  // Key lama pra-isolasi UID untuk migrasi bertahap yang aman & idempotent.
  static const String _legacyLatestDataKey = 'heartcare_latest_screening_data';
  static const String _legacyLatestResultKey =
      'heartcare_latest_screening_result';
  static const String _legacyLatestDateKey = 'heartcare_latest_screening_date';
  static const String _legacyMigratedOwnerKey =
      'heartcare_legacy_latest_migrated_uid';

  void _safeNotifyListeners() {
    _isNotifyingListeners = true;
    try {
      notifyListeners();
    } finally {
      _isNotifyingListeners = false;
    }
  }

  void clearSession() {
    _items.clear();
    _savingRecordIds.clear();
    _latestScreeningData = null;
    _latestRiskResult = null;
    _activeUid = null;
    _isLoading = false;
    _loadError = null;
    _syncWarning = null;
    _hasLoadedOnce = false;
    _activeLoadFuture = null;
    _loadingUid = null;
    _safeNotifyListeners();
  }

  void _switchUidIfNeeded(String? uid) {
    if (uid == _activeUid) return;
    _items.clear();
    _savingRecordIds.clear();
    _latestScreeningData = null;
    _latestRiskResult = null;
    _activeUid = uid;
    _loadError = null;
    _syncWarning = null;
    _hasLoadedOnce = false;
    _activeLoadFuture = null;
    _loadingUid = null;
  }

  void _sortItemsDescending() {
    _items.sort((a, b) {
      final aTime = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
  }

  void _syncLatestFromItems() {
    for (final it in _items) {
      if (it.type == RiwayatType.skrining &&
          it.screeningData != null &&
          it.riskResult != null) {
        _latestScreeningData = it.screeningData;
        _latestRiskResult = it.riskResult;
        return;
      }
    }
    _latestScreeningData = null;
    _latestRiskResult = null;
  }

  static String _legacyRecordFingerprint(String input) {
    // Dua hash FNV-1a 32-bit deterministik (aman di Web JS & VM) untuk ID migrasi idempotent.
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final codeUnit in input.codeUnits) {
      h1 ^= codeUnit;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (codeUnit + 31);
      h2 = (h2 * 0x01000193) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  RiwayatItem? _loadLegacyPreUidRecord(String uid, SharedPreferences prefs) {
    final claimedOwner = prefs.getString(_legacyMigratedOwnerKey);
    if (claimedOwner != null &&
        claimedOwner.trim().isNotEmpty &&
        claimedOwner != uid) {
      return null;
    }

    final rawData = prefs.getString(_legacyLatestDataKey);
    final rawResult = prefs.getString(_legacyLatestResultKey);
    if (rawData == null ||
        rawData.isEmpty ||
        rawResult == null ||
        rawResult.isEmpty) {
      return null;
    }

    try {
      final data = ScreeningData.fromJson(rawData);
      final result = HeartRiskResult.fromJson(rawResult);
      final rawDate = prefs.getString(_legacyLatestDateKey);
      final createdAt =
          RiwayatItem.parseIndonesianDateTime(rawDate) ??
          DateTime.fromMillisecondsSinceEpoch(0);
      final legacyId =
          'legacy-${_legacyRecordFingerprint('$rawData|$rawResult|${rawDate ?? ''}')}';
      return RiwayatItem.fromScreeningRecord(
        id: legacyId,
        data: data,
        result: result,
        createdAt: createdAt,
        userId: uid,
        formattedDate: (rawDate != null && rawDate.trim().isNotEmpty)
            ? rawDate
            : null,
        syncedToCloud: false,
      );
    } catch (e) {
      debugPrint('[RiwayatService] Gagal membaca data legacy lokal: $e');
      return null;
    }
  }

  Map<String, dynamic> _buildFirestorePayload(String uid, RiwayatItem item) {
    final createdAt = item.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
    final data = item.screeningData!;
    final result = item.riskResult!;
    return <String, dynamic>{
      'id': item.id,
      'userId': uid,
      'uid': uid,
      'date': item.date,
      'screenedAt': createdAt.toIso8601String(),
      'screenedAtMillis': createdAt.millisecondsSinceEpoch,
      'timestamp': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'status': item.status,
      'classification': result.level.name,
      'riskLevel': result.level.name,
      'title': item.title,
      'riskProbability': result.probability,
      'modelVersion': item.modelVersion ?? result.modelVersion,
      'answers': data.toMap(),
      'screeningData': data.toMap(),
      'riskResult': result.toMap(),
    };
  }

  Future<String?> _writeDocToCloud(String uid, RiwayatItem item) async {
    if (item.screeningData == null || item.riskResult == null) {
      return 'Data hasil skrining tidak lengkap untuk disinkronkan ke cloud.';
    }
    final payload = _buildFirestorePayload(uid, item);

    if (cloudWriteForTest != null) {
      try {
        await cloudWriteForTest!(uid, item.id, payload);
        return null;
      } catch (e) {
        debugPrint('[RiwayatService] Error saving to cloud (test): $e');
        return 'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di perangkat ini.';
      }
    }

    final firestore = _resolveFirestore();
    if (firestore == null) {
      return 'Layanan server cloud belum tersedia; hasil tersimpan di perangkat ini.';
    }

    try {
      await firestore
          .collection('users')
          .doc(uid)
          .collection('screenings')
          .doc(item.id)
          .set(payload, SetOptions(merge: true));
      return null;
    } catch (e) {
      debugPrint('[RiwayatService] Error saving to Firestore: $e');
      return 'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di perangkat ini.';
    }
  }

  Future<({bool ok, List<RiwayatItem> items})> _readDocsFromCloud(
    String uid,
  ) async {
    if (cloudReadForTest != null) {
      try {
        final docs = await cloudReadForTest!(uid);
        final parsed = <RiwayatItem>[];
        for (final rawDoc in docs) {
          final docData = Map<String, dynamic>.from(rawDoc);
          final docUid = (docData['userId'] ?? docData['uid']) as String?;
          if (docUid != null && docUid.isNotEmpty && docUid != uid) {
            continue;
          }
          docData['userId'] ??= uid;
          final item = RiwayatItem.fromStorageMap(
            docData,
            defaultSyncedToCloud: true,
          );
          if (item != null) {
            parsed.add(item.copyWith(userId: uid, syncedToCloud: true));
          }
        }
        return (ok: true, items: parsed);
      } catch (e) {
        debugPrint('[RiwayatService] Gagal memuat riwayat cloud (test): $e');
        return (ok: false, items: const <RiwayatItem>[]);
      }
    }

    final firestore = _resolveFirestore();
    if (firestore == null) {
      return (ok: false, items: const <RiwayatItem>[]);
    }

    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await firestore
          .collection('users')
          .doc(uid)
          .collection('screenings')
          .orderBy('screenedAtMillis', descending: true)
          .get();
    } catch (e) {
      debugPrint('[RiwayatService] Query terurut Firestore fallback: $e');
      try {
        snap = await firestore
            .collection('users')
            .doc(uid)
            .collection('screenings')
            .get();
      } catch (fallbackError) {
        debugPrint(
          '[RiwayatService] Gagal memuat riwayat Firestore: $fallbackError',
        );
        return (ok: false, items: const <RiwayatItem>[]);
      }
    }

    final parsed = <RiwayatItem>[];
    for (final doc in snap.docs) {
      final docData = Map<String, dynamic>.from(doc.data());
      docData['id'] ??= doc.id;
      final docUid = (docData['userId'] ?? docData['uid']) as String?;
      if (docUid != null && docUid.isNotEmpty && docUid != uid) {
        continue;
      }
      docData['userId'] ??= uid;
      final item = RiwayatItem.fromStorageMap(
        docData,
        defaultSyncedToCloud: true,
      );
      if (item != null) {
        parsed.add(item.copyWith(userId: uid, syncedToCloud: true));
      }
    }
    return (ok: true, items: parsed);
  }

  Future<void> ensureLoadedForCurrentUser({bool forceRefresh = false}) async {
    final uid = _resolveCurrentUid();
    if (uid == null || uid.trim().isEmpty) {
      if (_activeUid != null || _items.isNotEmpty) {
        clearSession();
      }
      return;
    }

    // Hindari loop re-entrant jika dipanggil dari listener saat notifyListeners()
    if (_isNotifyingListeners && !forceRefresh) {
      return;
    }

    if (uid != _activeUid) {
      _switchUidIfNeeded(uid);
    }

    // Deduplikasi request yang sedang berjalan untuk UID yang sama
    if (_activeLoadFuture != null && _loadingUid == uid) {
      await _activeLoadFuture;
      return;
    }

    final needsRetrySync =
        _syncWarning != null || _loadError != null || hasPendingCloudSync;
    if (_hasLoadedOnce && !forceRefresh && !needsRetrySync) {
      return;
    }

    await loadUserHistory(uid);
  }

  Future<bool> retryPendingCloudSync() async {
    await ensureLoadedForCurrentUser(forceRefresh: true);
    return _activeUid != null &&
        _loadError == null &&
        _syncWarning == null &&
        !hasPendingCloudSync;
  }

  Future<void> loadUserHistory(String uid) {
    if (uid.trim().isEmpty) return Future.value();
    if (_activeLoadFuture != null && _loadingUid == uid) {
      return _activeLoadFuture!;
    }

    _switchUidIfNeeded(uid);
    final future = _performLoadUserHistory(uid);
    _loadingUid = uid;
    _activeLoadFuture = future;
    return future;
  }

  Future<void> _performLoadUserHistory(String uid) async {
    _isLoading = true;
    _loadError = null;
    _syncWarning = null;
    _safeNotifyListeners();

    try {
      final mergedById = <String, RiwayatItem>{};

      // Pertahankan item in-memory yang memang milik UID aktif
      for (final existing in _items) {
        if (existing.userId == uid) {
          mergedById[existing.id] = existing;
        }
      }

      // 1. Muat cache lokal spesifik UID (agar tetap tampil setelah aplikasi dibuka ulang / offline)
      final prefs = await _resolvePrefs();
      RiwayatItem? legacyPreUidItem;
      if (prefs != null) {
        final rawList = prefs.getString(_prefsKeyScreenings(uid));
        if (rawList != null && rawList.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawList);
            if (decoded is List) {
              for (final entry in decoded) {
                if (entry is Map) {
                  final parsed = RiwayatItem.fromStorageMap(
                    Map<String, dynamic>.from(entry),
                    defaultSyncedToCloud: false,
                  );
                  if (parsed != null &&
                      (parsed.userId == null || parsed.userId == uid)) {
                    mergedById[parsed.id] = parsed.copyWith(userId: uid);
                  }
                }
              }
            }
          } catch (e) {
            debugPrint('[RiwayatService] Gagal membaca cache lokal: $e');
          }
        }

        // 1b. Baca data lama pra-UID bila belum pernah diklaim UID lain
        legacyPreUidItem = _loadLegacyPreUidRecord(uid, prefs);
        if (legacyPreUidItem != null &&
            !mergedById.containsKey(legacyPreUidItem.id)) {
          mergedById[legacyPreUidItem.id] = legacyPreUidItem;
        }
      }

      // 2. Muat data resmi dari Firestore milik UID ini saja
      final cloudIds = <String>{};
      final cloudRes = await _readDocsFromCloud(uid);
      if (cloudRes.ok) {
        for (final cloudItem in cloudRes.items) {
          cloudIds.add(cloudItem.id);
          mergedById[cloudItem.id] = cloudItem;
        }

        // 3. Migrasi bertahap & idempotent untuk data lokal yang belum ada di Firestore
        final pendingUploads = mergedById.values
            .where(
              (item) =>
                  item.type == RiwayatType.skrining &&
                  !cloudIds.contains(item.id) &&
                  item.screeningData != null &&
                  item.riskResult != null,
            )
            .toList();

        var hasMigrationError = false;
        for (final localOnlyItem in pendingUploads) {
          final writeError = await _writeDocToCloud(uid, localOnlyItem);
          if (writeError == null) {
            mergedById[localOnlyItem.id] = localOnlyItem.copyWith(
              userId: uid,
              syncedToCloud: true,
            );
            cloudIds.add(localOnlyItem.id);
            if (prefs != null &&
                legacyPreUidItem != null &&
                localOnlyItem.id == legacyPreUidItem.id) {
              await prefs.setString(_legacyMigratedOwnerKey, uid);
            }
          } else {
            hasMigrationError = true;
            mergedById[localOnlyItem.id] = localOnlyItem.copyWith(
              userId: uid,
              syncedToCloud: false,
            );
          }
        }

        if (hasMigrationError) {
          _syncWarning =
              'Sebagian riwayat lokal belum dapat disinkronkan ke cloud. Data tetap aman di perangkat ini.';
        }
      } else {
        if (mergedById.isEmpty) {
          _loadError =
              'Tidak dapat memuat riwayat skrining dari server saat ini.';
        } else {
          _syncWarning =
              'Tidak dapat terhubung ke server cloud. Menampilkan riwayat tersimpan di perangkat ini.';
        }
      }

      // Hanya terapkan jika UID aktif tidak berubah selama async load
      if (_activeUid != uid) return;

      _items
        ..clear()
        ..addAll(mergedById.values);
      _sortItemsDescending();
      _syncLatestFromItems();
      _hasLoadedOnce = true;

      if (prefs != null && _items.isNotEmpty) {
        await _persistAllForUid(uid, prefs);
      }
    } finally {
      if (_loadingUid == uid) {
        _activeLoadFuture = null;
        _loadingUid = null;
      }
      if (_activeUid == uid) {
        _isLoading = false;
        _safeNotifyListeners();
      }
    }
  }

  Future<ScreeningSaveResult> addScreeningRecord({
    required ScreeningData data,
    required HeartRiskResult result,
    String? recordId,
    DateTime? timestamp,
  }) async {
    final uid = _resolveCurrentUid();
    if (uid != _activeUid) {
      _switchUidIfNeeded(uid);
    }

    final now = timestamp ?? DateTime.now();
    final id = recordId ?? 'scr-${now.millisecondsSinceEpoch}';

    if (_savingRecordIds.contains(id)) {
      final existingIdx = _items.indexWhere((e) => e.id == id);
      final existing = existingIdx != -1
          ? _items[existingIdx]
          : RiwayatItem.fromScreeningRecord(
              id: id,
              data: data,
              result: result,
              createdAt: now,
              userId: uid,
            );
      return ScreeningSaveResult(
        item: existing,
        savedToLocal: existingIdx != -1,
        savedToCloud: existing.syncedToCloud,
        cloudErrorMessage: existing.syncedToCloud
            ? null
            : 'Penyimpanan ke server cloud sedang diproses.',
      );
    }

    // Jika ID sudah pernah tercatat: kembalikan langsung bila sudah di cloud,
    // atau retry upload ke Firestore tanpa menggandakan entri bila sebelumnya gagal.
    final existingIdx = _items.indexWhere((e) => e.id == id);
    if (existingIdx != -1) {
      final existing = _items[existingIdx];
      if (existing.syncedToCloud) {
        return ScreeningSaveResult(
          item: existing,
          savedToLocal: true,
          savedToCloud: true,
          cloudErrorMessage: null,
        );
      }

      _savingRecordIds.add(id);
      try {
        bool savedLocal = false;
        bool savedCloud = false;
        String? cloudError;

        if (uid != null && uid.trim().isNotEmpty) {
          final prefs = await _resolvePrefs();
          if (prefs != null) {
            savedLocal = await _persistAllForUid(uid, prefs);
          }

          cloudError = await _writeDocToCloud(uid, existing);
          if (cloudError == null) {
            final syncedItem = existing.copyWith(
              userId: uid,
              syncedToCloud: true,
            );
            final refreshIdx = _items.indexWhere((e) => e.id == id);
            if (refreshIdx != -1) {
              _items[refreshIdx] = syncedItem;
            }
            savedCloud = true;
            if (prefs != null) {
              savedLocal = await _persistAllForUid(uid, prefs);
            }
            if (!hasPendingCloudSync) {
              _syncWarning = null;
            }
            _safeNotifyListeners();
            return ScreeningSaveResult(
              item: syncedItem,
              savedToLocal: savedLocal,
              savedToCloud: true,
              cloudErrorMessage: null,
            );
          } else {
            _syncWarning = cloudError;
            _safeNotifyListeners();
          }
        } else {
          cloudError =
              'Anda belum login, sehingga riwayat belum disinkronkan ke cloud.';
        }

        return ScreeningSaveResult(
          item: existing,
          savedToLocal: savedLocal,
          savedToCloud: savedCloud,
          cloudErrorMessage: cloudError,
        );
      } finally {
        _savingRecordIds.remove(id);
      }
    }

    _savingRecordIds.add(id);
    try {
      var currentItem = RiwayatItem.fromScreeningRecord(
        id: id,
        data: data,
        result: result,
        createdAt: now,
        userId: uid,
        syncedToCloud: false,
      );

      _items.insert(0, currentItem);
      _sortItemsDescending();
      _latestScreeningData = data;
      _latestRiskResult = result;
      _hasLoadedOnce = true;
      _safeNotifyListeners();

      bool savedLocal = false;
      bool savedCloud = false;
      String? cloudError;

      if (uid != null && uid.trim().isNotEmpty) {
        final prefs = await _resolvePrefs();
        if (prefs != null) {
          savedLocal = await _persistAllForUid(uid, prefs);
        }

        cloudError = await _writeDocToCloud(uid, currentItem);
        if (cloudError == null) {
          currentItem = currentItem.copyWith(userId: uid, syncedToCloud: true);
          final idx = _items.indexWhere((e) => e.id == id);
          if (idx != -1) {
            _items[idx] = currentItem;
          }
          savedCloud = true;
          if (prefs != null) {
            savedLocal = await _persistAllForUid(uid, prefs);
          }
          if (!hasPendingCloudSync) {
            _syncWarning = null;
          }
          _safeNotifyListeners();
        } else {
          _syncWarning = cloudError;
          _safeNotifyListeners();
        }
      } else {
        cloudError =
            'Anda belum login, sehingga riwayat belum disinkronkan ke cloud.';
      }

      return ScreeningSaveResult(
        item: currentItem,
        savedToLocal: savedLocal,
        savedToCloud: savedCloud,
        cloudErrorMessage: cloudError,
      );
    } finally {
      _savingRecordIds.remove(id);
    }
  }

  Future<bool> _persistAllForUid(String uid, SharedPreferences prefs) async {
    try {
      final userItems = _items
          .where(
            (e) =>
                e.type == RiwayatType.skrining &&
                (e.userId == null || e.userId == uid),
          )
          .toList();
      final encoded = jsonEncode(
        userItems.map((e) => e.toStorageMap()).toList(),
      );
      await prefs.setString(_prefsKeyScreenings(uid), encoded);

      if (userItems.isNotEmpty) {
        final latest = userItems.first;
        if (latest.screeningData != null) {
          await prefs.setString(
            _prefsKeyLatestData(uid),
            latest.screeningData!.toJson(),
          );
        }
        if (latest.riskResult != null) {
          await prefs.setString(
            _prefsKeyLatestResult(uid),
            latest.riskResult!.toJson(),
          );
        }
        await prefs.setString(_prefsKeyLatestDate(uid), latest.date);
      }
      return true;
    } catch (e) {
      debugPrint('[RiwayatService] Error saving to local: $e');
      return false;
    }
  }

  ScreeningData? get latestScreeningData {
    final currentUid = _resolveCurrentUid();
    if (currentUid != null && _activeUid != null && currentUid != _activeUid) {
      return null;
    }
    if (_latestScreeningData != null) return _latestScreeningData;
    for (final it in _items) {
      if (it.type == RiwayatType.skrining && it.screeningData != null) {
        return it.screeningData;
      }
    }
    return null;
  }

  HeartRiskResult? get latestRiskResult {
    final currentUid = _resolveCurrentUid();
    if (currentUid != null && _activeUid != null && currentUid != _activeUid) {
      return null;
    }
    if (_latestRiskResult != null) return _latestRiskResult;
    for (final it in _items) {
      if (it.type == RiwayatType.skrining && it.riskResult != null) {
        return it.riskResult;
      }
    }
    return null;
  }

  RiwayatItem? getLatestScreeningItem() {
    final currentUid = _resolveCurrentUid();
    if (currentUid != null && _activeUid != null && currentUid != _activeUid) {
      return null;
    }
    for (final it in _items) {
      if (it.type == RiwayatType.skrining && it.screeningData != null) {
        return it;
      }
    }
    return null;
  }
}
