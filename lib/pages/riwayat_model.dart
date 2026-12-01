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
    this.doctorName,
    this.doctorImage,
    this.doctorSpecialty,
    this.hospital,
    this.sipNumber,
    this.consultationType,
    this.screeningData,
    this.riskResult,
  });

  static String formatIndonesianDateTime(DateTime dt) {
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
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year} • $hh.$mm';
  }

  static RiwayatItem fromScreeningRecord({
    required String id,
    required ScreeningData data,
    required HeartRiskResult result,
    required DateTime createdAt,
    String? userId,
    String? formattedDate,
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
      'screeningData': screeningData?.toMap(),
      'riskResult': riskResult?.toMap(),
    };
  }

  static DateTime? _parseTimestamp(dynamic rawTimestamp, dynamic rawIso, dynamic rawMillis) {
    if (rawTimestamp is Timestamp) {
      return rawTimestamp.toDate();
    }
    if (rawMillis is num) {
      return DateTime.fromMillisecondsSinceEpoch(rawMillis.toInt());
    }
    if (rawIso is String && rawIso.isNotEmpty) {
      return DateTime.tryParse(rawIso);
    }
    return null;
  }

  static RiwayatItem? fromStorageMap(Map<String, dynamic> map) {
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

    final createdAt =
        _parseTimestamp(
          map['timestamp'],
          map['screenedAt'],
          map['screenedAtMillis'],
        ) ??
        DateTime.fromMillisecondsSinceEpoch(0);

    final id = (map['id'] as String?)?.trim();
    if (id == null || id.isEmpty) return null;

    return RiwayatItem.fromScreeningRecord(
      id: id,
      data: data,
      result: result,
      createdAt: createdAt,
      userId: (map['userId'] ?? map['uid']) as String?,
      formattedDate: map['date'] as String?,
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
  bool _hasLoadedOnce = false;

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
  String? get activeUid => _activeUid;
  bool get hasLoadedOnce => _hasLoadedOnce;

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

  void clearSession() {
    _items.clear();
    _savingRecordIds.clear();
    _latestScreeningData = null;
    _latestRiskResult = null;
    _activeUid = null;
    _isLoading = false;
    _loadError = null;
    _hasLoadedOnce = false;
    notifyListeners();
  }

  void _switchUidIfNeeded(String? uid) {
    if (uid == _activeUid) return;
    _items.clear();
    _savingRecordIds.clear();
    _latestScreeningData = null;
    _latestRiskResult = null;
    _activeUid = uid;
    _loadError = null;
    _hasLoadedOnce = false;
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

  Future<void> ensureLoadedForCurrentUser({bool forceRefresh = false}) async {
    final uid = _resolveCurrentUid();
    if (uid == null || uid.trim().isEmpty) {
      if (_activeUid != null || _items.isNotEmpty) {
        clearSession();
      }
      return;
    }

    if (uid != _activeUid) {
      _switchUidIfNeeded(uid);
    } else if (_hasLoadedOnce && !forceRefresh) {
      return;
    }

    await loadUserHistory(uid);
  }

  Future<void> loadUserHistory(String uid) async {
    if (uid.trim().isEmpty) return;
    _switchUidIfNeeded(uid);
    _isLoading = true;
    _loadError = null;
    notifyListeners();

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
                  );
                  if (parsed != null &&
                      (parsed.userId == null || parsed.userId == uid)) {
                    mergedById[parsed.id] = parsed;
                  }
                }
              }
            }
          } catch (e) {
            debugPrint('[RiwayatService] Gagal membaca cache lokal: $e');
          }
        }
      }

      // 2. Muat data resmi dari Firestore milik UID ini saja
      if (cloudReadForTest != null) {
        try {
          final docs = await cloudReadForTest!(uid);
          for (final rawDoc in docs) {
            final docData = Map<String, dynamic>.from(rawDoc);
            final docUid = (docData['userId'] ?? docData['uid']) as String?;
            if (docUid != null && docUid.isNotEmpty && docUid != uid) {
              continue; // Tolak data milik pengguna lain
            }
            docData['userId'] ??= uid;
            final item = RiwayatItem.fromStorageMap(docData);
            if (item != null) {
              mergedById[item.id] = item;
            }
          }
        } catch (e) {
          debugPrint('[RiwayatService] Gagal memuat riwayat cloud (test): $e');
          if (mergedById.isEmpty) {
            _loadError =
                'Tidak dapat memuat riwayat skrining dari server saat ini.';
          }
        }
      } else {
        final firestore = _resolveFirestore();
        if (firestore != null) {
          try {
            final snap = await firestore
                .collection('users')
                .doc(uid)
                .collection('screenings')
                .orderBy('screenedAtMillis', descending: true)
                .get();

            for (final doc in snap.docs) {
              final docData = Map<String, dynamic>.from(doc.data());
              docData['id'] ??= doc.id;
              final docUid = (docData['userId'] ?? docData['uid']) as String?;
              if (docUid != null && docUid.isNotEmpty && docUid != uid) {
                continue; // Tolak data milik pengguna lain
              }
              docData['userId'] ??= uid;
              final item = RiwayatItem.fromStorageMap(docData);
              if (item != null) {
                mergedById[item.id] = item;
              }
            }
          } catch (e) {
            debugPrint('[RiwayatService] Gagal memuat Firestore: $e');
            // Fallback query tanpa orderBy jika indeks / field lama belum memiliki screenedAtMillis
            try {
              final snap = await firestore
                  .collection('users')
                  .doc(uid)
                  .collection('screenings')
                  .get();
              for (final doc in snap.docs) {
                final docData = Map<String, dynamic>.from(doc.data());
                docData['id'] ??= doc.id;
                final docUid = (docData['userId'] ?? docData['uid']) as String?;
                if (docUid != null && docUid.isNotEmpty && docUid != uid) {
                  continue;
                }
                docData['userId'] ??= uid;
                final item = RiwayatItem.fromStorageMap(docData);
                if (item != null) {
                  mergedById[item.id] = item;
                }
              }
            } catch (fallbackError) {
              debugPrint(
                '[RiwayatService] Gagal memuat riwayat Firestore: $fallbackError',
              );
              if (mergedById.isEmpty) {
                _loadError =
                    'Tidak dapat memuat riwayat skrining dari server saat ini.';
              }
            }
          }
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
      if (_activeUid == uid) {
        _isLoading = false;
        notifyListeners();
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

    // Cegah duplikasi penyimpanan jika ID sudah tersimpan atau sedang disimpan
    final existingIdx = _items.indexWhere((e) => e.id == id);
    if (existingIdx != -1 || _savingRecordIds.contains(id)) {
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
        savedToLocal: true,
        savedToCloud: false,
        cloudErrorMessage: null,
      );
    }

    _savingRecordIds.add(id);
    try {
      final newItem = RiwayatItem.fromScreeningRecord(
        id: id,
        data: data,
        result: result,
        createdAt: now,
        userId: uid,
      );

      _items.insert(0, newItem);
      _sortItemsDescending();
      _latestScreeningData = data;
      _latestRiskResult = result;
      _hasLoadedOnce = true;
      notifyListeners();

      bool savedLocal = false;
      bool savedCloud = false;
      String? cloudError;

      if (uid != null && uid.trim().isNotEmpty) {
        final prefs = await _resolvePrefs();
        if (prefs != null) {
          savedLocal = await _persistAllForUid(uid, prefs);
        }

        final payload = <String, dynamic>{
          'id': newItem.id,
          'userId': uid,
          'uid': uid,
          'date': newItem.date,
          'screenedAt': now.toIso8601String(),
          'screenedAtMillis': now.millisecondsSinceEpoch,
          'timestamp': FieldValue.serverTimestamp(),
          'status': newItem.status,
          'classification': result.level.name,
          'riskLevel': result.level.name,
          'title': newItem.title,
          'riskProbability': result.probability,
          'modelVersion': result.modelVersion,
          'answers': data.toMap(),
          'screeningData': data.toMap(),
          'riskResult': result.toMap(),
        };

        if (cloudWriteForTest != null) {
          try {
            await cloudWriteForTest!(uid, newItem.id, payload);
            savedCloud = true;
          } catch (e) {
            debugPrint('[RiwayatService] Error saving to cloud (test): $e');
            cloudError =
                'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di sesi lokal Anda.';
          }
        } else {
          final firestore = _resolveFirestore();
          if (firestore != null) {
            try {
              await firestore
                  .collection('users')
                  .doc(uid)
                  .collection('screenings')
                  .doc(newItem.id)
                  .set(payload);
              savedCloud = true;
            } catch (e) {
              debugPrint('[RiwayatService] Error saving to Firestore: $e');
              cloudError =
                  'Gagal menyimpan hasil skrining ke server cloud. Hasil tetap tersimpan di sesi lokal Anda.';
            }
          } else {
            cloudError =
                'Layanan server cloud belum tersedia; hasil tersimpan di perangkat ini.';
          }
        }
      } else {
        cloudError =
            'Anda belum login, sehingga riwayat belum disinkronkan ke cloud.';
      }

      return ScreeningSaveResult(
        item: newItem,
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
