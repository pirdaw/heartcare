import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Pengecualian ketika input parameter skrining tidak valid, tidak lengkap,
/// atau berada di luar rentang klinis yang diizinkan.
class ScreeningValidationException implements Exception {
  final List<String> errors;

  ScreeningValidationException(this.errors);

  String get message => errors.isNotEmpty
      ? errors.first
      : 'Data parameter skrining tidak valid.';

  @override
  String toString() => message;
}

/// Pengecualian ketika file model gagal dimuat atau struktur JSON tidak valid.
class ScreeningModelException implements Exception {
  final String message;

  const ScreeningModelException(this.message);

  @override
  String toString() => message;
}

/// Data Model lengkap untuk 11 Pertanyaan Skrining + Data Diri
class ScreeningData {
  static const double minAge = 1;
  static const double maxAge = 120;
  static const double minBloodPressure = 50;
  static const double maxBloodPressure = 300;
  static const double minCholesterol = 50;
  static const double maxCholesterol = 700;
  static const double minMaxHeartRate = 40;
  static const double maxMaxHeartRate = 250;
  static const double minOldpeak = 0;
  static const double maxOldpeak = 10;
  static const int minMajorVessels = 0;
  static const int maxMajorVessels = 3;
  // Data Diri
  String age;
  String? gender;

  // Pertanyaan 1, 2, 3 (Step 2)
  String? chestPainType;
  String restingBloodPressure;
  String cholesterol;

  // Pertanyaan 4, 5, 6 (Step 3)
  String? fastingBloodSugar;
  String? restingEcg;
  String maxHeartRate;

  // Pertanyaan 7, 8, 9 (Step 4)
  String? exerciseAngina; // "Tidak" | "Ya"
  String oldpeak; // Depresi segmen ST (mm), contoh "1.0"
  String? stSlope; // "Upsloping (Meningkat)" | "Flat (Datar)" | "Downsloping (Menurun)"

  // Pertanyaan 10, 11 (Step 5)
  int? majorVessels; // 0, 1, 2, 3, 4
  String? thal; // "Normal" | "Fixed defect (Kelainan Menetap)" | "Reversible defect (Kelainan dapat diperbaiki)"

  ScreeningData({
    this.age = '',
    this.gender,
    this.chestPainType,
    this.restingBloodPressure = '',
    this.cholesterol = '',
    this.fastingBloodSugar,
    this.restingEcg,
    this.maxHeartRate = '',
    this.exerciseAngina,
    this.oldpeak = '',
    this.stSlope,
    this.majorVessels,
    this.thal,
  });

  /// Mengonversi format tampilan untuk ringkasan Review
  String get displayAge => age.isNotEmpty ? '$age tahun' : '-';
  String get displayGender => gender ?? '-';
  String get displayChestPainType => chestPainType ?? '-';
  String get displayBloodPressure =>
      restingBloodPressure.isNotEmpty ? '$restingBloodPressure mmHg' : '-';
  String get displayCholesterol =>
      cholesterol.isNotEmpty ? '$cholesterol mg/dL' : '-';

  String get displayFastingBloodSugar {
    if (fastingBloodSugar == 'Ya') return 'Ya (>120)';
    if (fastingBloodSugar == 'Tidak') return 'Tidak (>120)';
    return '-';
  }

  String get displayEcg => restingEcg ?? '-';
  String get displayMaxHeartRate =>
      maxHeartRate.isNotEmpty ? '$maxHeartRate bpm' : '-';
  String get displayExerciseAngina => exerciseAngina ?? '-';

  String get displayOldpeak {
    if (oldpeak.isEmpty) return '-';
    // Format koma sesuai referensi lokal (contoh 1,0)
    return oldpeak.replaceAll('.', ',');
  }

  String get displayStSlope {
    if (stSlope == null) return '-';
    if (stSlope!.contains('Flat') || stSlope!.contains('Datar')) return 'Datar';
    if (stSlope!.contains('Upsloping') || stSlope!.contains('Meningkat')) {
      return 'Meningkat';
    }
    if (stSlope!.contains('Downsloping') || stSlope!.contains('Menurun')) {
      return 'Menurun';
    }
    return stSlope!;
  }

  String get displayMajorVessels =>
      majorVessels != null ? '$majorVessels' : '-';

  String get displayThal {
    if (thal == null) return '-';
    if (thal!.contains('Normal')) return 'Normal';
    if (thal!.contains('Fixed defect')) return 'Fixed defect';
    if (thal!.contains('Reversible defect')) return 'Reversible defect';
    return thal!;
  }

  static double? parseFiniteDouble(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    final parsed = double.tryParse(normalized);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }

  /// Memvalidasi seluruh Data Diri dan P1–P11 tanpa clamp diam-diam.
  /// Mengembalikan daftar pesan kesalahan; list kosong berarti seluruh input valid.
  List<String> validate() {
    final errors = <String>[];

    final parsedAge = parseFiniteDouble(age);
    if (parsedAge == null) {
      errors.add('Usia wajib diisi dengan angka yang valid.');
    } else if (parsedAge < minAge || parsedAge > maxAge) {
      errors.add('Usia harus berada pada rentang 1 - 120 tahun.');
    }

    if (gender != 'Laki-laki' && gender != 'Perempuan') {
      errors.add('Jenis kelamin wajib dipilih (Laki-laki atau Perempuan).');
    }

    if (_encodeChestPain(chestPainType) == null) {
      errors.add('Tipe nyeri dada (P1) belum valid atau belum dipilih.');
    }

    final parsedBp = parseFiniteDouble(restingBloodPressure);
    if (parsedBp == null) {
      errors.add('Tekanan darah istirahat (P2) harus berupa angka valid.');
    } else if (parsedBp < minBloodPressure || parsedBp > maxBloodPressure) {
      errors.add(
        'Tekanan darah istirahat (P2) harus berada pada rentang 50 - 300 mmHg.',
      );
    }

    final parsedChol = parseFiniteDouble(cholesterol);
    if (parsedChol == null) {
      errors.add('Kadar kolesterol total (P3) harus berupa angka valid.');
    } else if (parsedChol < minCholesterol || parsedChol > maxCholesterol) {
      errors.add(
        'Kadar kolesterol total (P3) harus berada pada rentang 50 - 700 mg/dL.',
      );
    }

    if (fastingBloodSugar != 'Ya' && fastingBloodSugar != 'Tidak') {
      errors.add('Status gula darah puasa (P4) wajib dipilih (Ya / Tidak).');
    }

    if (_encodeRestingEcg(restingEcg) == null) {
      errors.add('Hasil EKG istirahat (P5) belum valid atau belum dipilih.');
    }

    final parsedHr = parseFiniteDouble(maxHeartRate);
    if (parsedHr == null) {
      errors.add('Detak jantung maksimum (P6) harus berupa angka valid.');
    } else if (parsedHr < minMaxHeartRate || parsedHr > maxMaxHeartRate) {
      errors.add(
        'Detak jantung maksimum (P6) harus berada pada rentang 40 - 250 bpm.',
      );
    }

    if (exerciseAngina != 'Ya' && exerciseAngina != 'Tidak') {
      errors.add('Nyeri dada saat aktivitas (P7) wajib dipilih (Ya / Tidak).');
    }

    final parsedOldpeak = parseFiniteDouble(oldpeak);
    if (parsedOldpeak == null) {
      errors.add('Nilai depresi ST / oldpeak (P8) harus berupa angka valid.');
    } else if (parsedOldpeak < minOldpeak || parsedOldpeak > maxOldpeak) {
      errors.add(
        'Nilai depresi ST / oldpeak (P8) harus berada pada rentang 0 - 10 mm.',
      );
    }

    if (_encodeStSlope(stSlope) == null) {
      errors.add('Kemiringan segmen ST (P9) belum valid atau belum dipilih.');
    }

    if (majorVessels == null ||
        majorVessels! < minMajorVessels ||
        majorVessels! > maxMajorVessels) {
      errors.add(
        'Jumlah pembuluh darah utama (P10) harus dipilih antara 0 sampai 3.',
      );
    }

    if (_encodeThal(thal) == null) {
      errors.add('Hasil pemeriksaan thal (P11) belum valid atau belum dipilih.');
    }

    return errors;
  }

  void validateOrThrow() {
    final errors = validate();
    if (errors.isNotEmpty) {
      throw ScreeningValidationException(errors);
    }
  }

  static String? _encodeChestPain(String? cp) {
    if (cp == null) return null;
    if (cp.contains('Asymptomatic')) return 'cp_0';
    if (cp.contains('Atypical')) return 'cp_1';
    if (cp.contains('Non-anginal')) return 'cp_2';
    if (cp.contains('Typical')) return 'cp_3';
    return null;
  }

  static String? _encodeRestingEcg(String? ecg) {
    if (ecg == null) return null;
    if (ecg.contains('ST-T')) return 'restecg_2';
    final lower = ecg.toLowerCase();
    if (lower.contains('hipertrofi') || lower.contains('hypertrophy')) {
      return 'restecg_0';
    }
    if (ecg.contains('Normal')) return 'restecg_1';
    return null;
  }

  static String? _encodeStSlope(String? sl) {
    if (sl == null) return null;
    if (sl.contains('Downsloping') || sl.contains('Menurun')) return 'slope_0';
    if (sl.contains('Flat') || sl.contains('Datar')) return 'slope_1';
    if (sl.contains('Upsloping') || sl.contains('Meningkat')) return 'slope_2';
    return null;
  }

  static String? _encodeThal(String? th) {
    if (th == null) return null;
    if (th.contains('Fixed')) return 'thal_1';
    if (th.contains('Normal')) return 'thal_2';
    if (th.contains('Reversible')) return 'thal_3';
    return null;
  }

  /// Mengubah isian pasien menjadi fitur numerik dengan kode PERSIS seperti
  /// dataset pelatihan (heart_baru.xlsx). Nama fitur harus sama dengan
  /// daftar "features" di assets/model/heart_model.json.
  ///
  /// Melakukan validasi ketat sebelum pemetaan agar tidak ada fallback atau
  /// clamp diam-diam terhadap input yang tidak valid.
  Map<String, double> toModelFeatures() {
    validateOrThrow();

    final cpKey = _encodeChestPain(chestPainType)!;
    final ecgKey = _encodeRestingEcg(restingEcg)!;
    final slopeKey = _encodeStSlope(stSlope)!;
    final thalKey = _encodeThal(thal)!;

    final f = <String, double>{
      'age': parseFiniteDouble(age)!,
      'trestbps': parseFiniteDouble(restingBloodPressure)!,
      'chol': parseFiniteDouble(cholesterol)!,
      'thalach': parseFiniteDouble(maxHeartRate)!,
      'oldpeak': parseFiniteDouble(oldpeak)!,
      'ca': majorVessels!.toDouble(),
      'sex': gender == 'Laki-laki' ? 1.0 : 0.0,
      'fbs': fastingBloodSugar == 'Ya' ? 1.0 : 0.0,
      'exang': exerciseAngina == 'Ya' ? 1.0 : 0.0,
      'cp_0': cpKey == 'cp_0' ? 1.0 : 0.0,
      'cp_1': cpKey == 'cp_1' ? 1.0 : 0.0,
      'cp_2': cpKey == 'cp_2' ? 1.0 : 0.0,
      'cp_3': cpKey == 'cp_3' ? 1.0 : 0.0,
      'restecg_0': ecgKey == 'restecg_0' ? 1.0 : 0.0,
      'restecg_1': ecgKey == 'restecg_1' ? 1.0 : 0.0,
      'restecg_2': ecgKey == 'restecg_2' ? 1.0 : 0.0,
      'slope_0': slopeKey == 'slope_0' ? 1.0 : 0.0,
      'slope_1': slopeKey == 'slope_1' ? 1.0 : 0.0,
      'slope_2': slopeKey == 'slope_2' ? 1.0 : 0.0,
      'thal_1': thalKey == 'thal_1' ? 1.0 : 0.0,
      'thal_2': thalKey == 'thal_2' ? 1.0 : 0.0,
      'thal_3': thalKey == 'thal_3' ? 1.0 : 0.0,
    };

    return f;
  }

  Map<String, dynamic> toMap() {
    return {
      'age': age,
      'gender': gender,
      'chestPainType': chestPainType,
      'restingBloodPressure': restingBloodPressure,
      'cholesterol': cholesterol,
      'fastingBloodSugar': fastingBloodSugar,
      'restingEcg': restingEcg,
      'maxHeartRate': maxHeartRate,
      'exerciseAngina': exerciseAngina,
      'oldpeak': oldpeak,
      'stSlope': stSlope,
      'majorVessels': majorVessels,
      'thal': thal,
    };
  }

  factory ScreeningData.fromMap(Map<String, dynamic> map) {
    return ScreeningData(
      age: (map['age'] ?? '').toString(),
      gender: map['gender'] as String?,
      chestPainType: map['chestPainType'] as String?,
      restingBloodPressure: (map['restingBloodPressure'] ?? '').toString(),
      cholesterol: (map['cholesterol'] ?? '').toString(),
      fastingBloodSugar: map['fastingBloodSugar'] as String?,
      restingEcg: map['restingEcg'] as String?,
      maxHeartRate: (map['maxHeartRate'] ?? '').toString(),
      exerciseAngina: map['exerciseAngina'] as String?,
      oldpeak: (map['oldpeak'] ?? '').toString(),
      stSlope: map['stSlope'] as String?,
      majorVessels: map['majorVessels'] is num
          ? (map['majorVessels'] as num).toInt()
          : int.tryParse(map['majorVessels']?.toString() ?? ''),
      thal: map['thal'] as String?,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory ScreeningData.fromJson(String source) =>
      ScreeningData.fromMap(jsonDecode(source) as Map<String, dynamic>);

  String toDoctorReport({
    String? patientName,
    HeartRiskResult? result,
  }) {
    final buffer = StringBuffer();
    buffer.writeln("📋 LAPORAN HASIL SKRINING JANTUNG (AI HeartCare)");
    if (patientName != null && patientName.isNotEmpty) {
      buffer.writeln("Nama Pasien: $patientName");
    }
    if (result != null) {
      final pct = result.probability != null
          ? ' (${(result.probability! * 100).toStringAsFixed(1)}%)'
          : '';
      buffer.writeln("Tingkat Risiko: ${result.title}$pct");
      buffer.writeln("Indikasi: ${result.subtitle}");
    }
    buffer.writeln("-----------------------------------------");
    buffer.writeln("PARAMETER KLINIS:");
    buffer.writeln("• Usia: $displayAge | Jenis Kelamin: $displayGender");
    buffer.writeln("• Tipe Nyeri Dada: $displayChestPainType");
    buffer.writeln("• Tekanan Darah Istirahat: $displayBloodPressure");
    buffer.writeln("• Kolesterol Total: $displayCholesterol");
    buffer.writeln("• Gula Darah Puasa (>120 mg/dL): $displayFastingBloodSugar");
    buffer.writeln("• EKG Istirahat: $displayEcg");
    buffer.writeln("• Detak Jantung Maksimum: $displayMaxHeartRate");
    buffer.writeln("• Angina Akibat Aktivitas: $displayExerciseAngina");
    buffer.writeln("• Depresi ST (Oldpeak): $displayOldpeak mm");
    buffer.writeln("• Kemiringan ST: $displayStSlope");
    buffer.writeln("• Pembuluh Darah Utama: $displayMajorVessels");
    buffer.writeln("• Pemeriksaan Thalassemia: $displayThal");
    if (result != null && result.advice.isNotEmpty) {
      buffer.writeln("-----------------------------------------");
      buffer.writeln("Saran AI: ${result.advice}");
    }
    return buffer.toString().trim();
  }
}

/// Hasil evaluasi risiko penyakit jantung
enum RiskLevel { high, moderate, low }

class HeartRiskResult {
  final RiskLevel level;
  final String title;
  final String subtitle;
  final String description;
  final String advice;
  final Color statusColor;
  final Color backgroundColor;

  /// Probabilitas berisiko dari model (0.0 - 1.0)
  final double? probability;

  /// Versi model yang menghasilkan klasifikasi
  final String modelVersion;

  HeartRiskResult({
    required this.level,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.advice,
    required this.statusColor,
    required this.backgroundColor,
    this.probability,
    this.modelVersion = HeartModel.defaultModelVersion,
  });

  Map<String, dynamic> toMap() {
    return {
      'level': level.name,
      'title': title,
      'subtitle': subtitle,
      'description': description,
      'advice': advice,
      'probability': probability,
      'modelVersion': modelVersion,
    };
  }

  factory HeartRiskResult.fromMap(Map<String, dynamic> map) {
    final prob = (map['probability'] as num?)?.toDouble();
    final version =
        (map['modelVersion'] as String?)?.trim().isNotEmpty == true
        ? (map['modelVersion'] as String).trim()
        : HeartModel.defaultModelVersion;
    if (prob != null && prob.isFinite) {
      return HeartRiskAnalyzer.resultFor(prob, modelVersion: version);
    }
    final lvlStr = (map['level'] as String? ?? 'low').toLowerCase();
    final lvl = RiskLevel.values.firstWhere(
      (e) => e.name.toLowerCase() == lvlStr,
      orElse: () => RiskLevel.low,
    );
    return HeartRiskResult(
      level: lvl,
      title: map['title'] as String? ?? 'RISIKO RENDAH',
      subtitle: map['subtitle'] as String? ?? '',
      description: map['description'] as String? ?? '',
      advice: map['advice'] as String? ?? '',
      statusColor: lvl == RiskLevel.high
          ? const Color(0xFFDC2626)
          : (lvl == RiskLevel.moderate
              ? const Color(0xFFD97706)
              : const Color(0xFF0D9488)),
      backgroundColor: lvl == RiskLevel.high
          ? const Color(0xFFFFD5D5)
          : (lvl == RiskLevel.moderate
              ? const Color(0xFFFEF3C7)
              : const Color(0xFFCCFBF1)),
      probability: prob != null && prob.isFinite ? prob : null,
      modelVersion: version,
    );
  }

  String toJson() => jsonEncode(toMap());

  factory HeartRiskResult.fromJson(String source) =>
      HeartRiskResult.fromMap(jsonDecode(source) as Map<String, dynamic>);
}

/// Model Logistic Regression hasil pelatihan (lihat ml/train_heart.py).
/// Dimuat dari assets/model/heart_model.json.
class HeartModel {
  static const String assetPath = 'assets/model/heart_model.json';
  static const String defaultModelVersion = 'heart-logreg-v1';

  /// Urutan fitur wajib sesuai hasil pelatihan pada `ml/train_heart.py`.
  static const List<String> expectedFeatures = [
    'age',
    'trestbps',
    'chol',
    'thalach',
    'oldpeak',
    'ca',
    'sex',
    'fbs',
    'exang',
    'cp_0',
    'cp_1',
    'cp_2',
    'cp_3',
    'restecg_0',
    'restecg_1',
    'restecg_2',
    'slope_0',
    'slope_1',
    'slope_2',
    'thal_1',
    'thal_2',
    'thal_3',
  ];

  final List<String> features;
  final List<double> mean;
  final List<double> scale;
  final List<double> coef;
  final double intercept;
  final String version;

  const HeartModel({
    required this.features,
    required this.mean,
    required this.scale,
    required this.coef,
    required this.intercept,
    this.version = defaultModelVersion,
  });

  factory HeartModel.fromJson(Map<String, dynamic> j) {
    List<String> parseFeatures(dynamic raw) {
      if (raw is! List || raw.isEmpty) {
        throw const ScreeningModelException(
          'Struktur model tidak valid: daftar fitur tidak ditemukan.',
        );
      }
      return raw.map((e) {
        if (e is! String || e.trim().isEmpty) {
          throw const ScreeningModelException(
            'Struktur model tidak valid: nama fitur tidak sah.',
          );
        }
        return e;
      }).toList();
    }

    List<double> parseNumbers(String key) {
      final raw = j[key];
      if (raw is! List || raw.isEmpty) {
        throw ScreeningModelException(
          'Struktur model tidak valid: parameter "$key" hilang atau kosong.',
        );
      }
      return raw.map((e) {
        if (e is! num) {
          throw ScreeningModelException(
            'Struktur model tidak valid: nilai "$key" harus berupa angka.',
          );
        }
        final val = e.toDouble();
        if (!val.isFinite) {
          throw ScreeningModelException(
            'Struktur model tidak valid: nilai "$key" mengandung NaN/Infinity.',
          );
        }
        return val;
      }).toList();
    }

    final features = parseFeatures(j['features']);
    final mean = parseNumbers('mean');
    final scale = parseNumbers('scale');
    final coef = parseNumbers('coef');

    final rawIntercept = j['intercept'];
    if (rawIntercept is! num || !rawIntercept.toDouble().isFinite) {
      throw const ScreeningModelException(
        'Struktur model tidak valid: intercept tidak sah.',
      );
    }
    final intercept = rawIntercept.toDouble();

    if (features.length != expectedFeatures.length ||
        mean.length != features.length ||
        scale.length != features.length ||
        coef.length != features.length) {
      throw ScreeningModelException(
        'Jumlah fitur dan koefisien model tidak cocok '
        '(ditemukan ${features.length} fitur, ${coef.length} koefisien; '
        'seharusnya ${expectedFeatures.length}).',
      );
    }

    for (var i = 0; i < expectedFeatures.length; i++) {
      if (features[i] != expectedFeatures[i]) {
        throw ScreeningModelException(
          'Urutan fitur model tidak sesuai pelatihan pada indeks $i: '
          'ditemukan "${features[i]}", seharusnya "${expectedFeatures[i]}".',
        );
      }
      if (scale[i] <= 0) {
        throw ScreeningModelException(
          'Parameter scale model tidak valid (<= 0) pada fitur "${features[i]}".',
        );
      }
    }

    final rawVersion = j['version'];
    final version = rawVersion is String && rawVersion.trim().isNotEmpty
        ? rawVersion.trim()
        : defaultModelVersion;

    return HeartModel(
      features: features,
      mean: mean,
      scale: scale,
      coef: coef,
      intercept: intercept,
      version: version,
    );
  }

  static HeartModel? _cache;

  @visibleForTesting
  static Future<String> Function(String path)? assetLoaderForTest;

  @visibleForTesting
  static void clearCacheForTest() {
    _cache = null;
  }

  static Future<HeartModel> load() async {
    final cached = _cache;
    if (cached != null) return cached;

    try {
      final raw = assetLoaderForTest != null
          ? await assetLoaderForTest!(assetPath)
          : await rootBundle.loadString(assetPath);
      if (raw.trim().isEmpty) {
        throw const ScreeningModelException(
          'File model skrining kosong dan tidak dapat digunakan.',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const ScreeningModelException(
          'Format JSON model skrining tidak valid.',
        );
      }
      final model = HeartModel.fromJson(decoded);
      _cache = model;
      return model;
    } on ScreeningModelException {
      rethrow;
    } catch (e) {
      throw ScreeningModelException(
        'Gagal memuat file model skrining ($assetPath): $e',
      );
    }
  }

  /// Probabilitas berisiko penyakit jantung (0.0 - 1.0).
  /// Memastikan semua fitur input ada/terdefinisi dan bernilai finite.
  double predictProbability(Map<String, double> input) {
    for (final feature in features) {
      if (!input.containsKey(feature)) {
        throw ScreeningValidationException([
          'Fitur model "$feature" tidak tersedia dalam input.',
        ]);
      }
      final value = input[feature]!;
      if (!value.isFinite) {
        throw ScreeningValidationException([
          'Nilai fitur "$feature" tidak valid (NaN atau Infinity).',
        ]);
      }
    }

    var z = intercept;
    for (var i = 0; i < features.length; i++) {
      final x = input[features[i]]!;
      final normalized = (x - mean[i]) / scale[i];
      z += coef[i] * normalized;
    }

    if (!z.isFinite) {
      throw const ScreeningModelException(
        'Perhitungan logit model menghasilkan nilai tidak valid.',
      );
    }

    final probability = 1.0 / (1.0 + math.exp(-z));
    if (!probability.isFinite) {
      throw const ScreeningModelException(
        'Perhitungan probabilitas model gagal menghasilkan angka yang valid.',
      );
    }
    return probability;
  }
}

/// Modul Evaluasi Risiko Jantung berbasis model machine learning
/// (Logistic Regression, dilatih dari dataset Cleveland / heart_baru.xlsx).
class HeartRiskAnalyzer {
  /// Ambang batas dari validasi silang (out-of-fold):
  /// < 0.30  -> rendah  (hanya ~12% pasien sakit yang jatuh di sini)
  /// 0.30-0.50 -> sedang
  /// >= 0.50 -> tinggi  (presisi ~0.88)
  static const double moderateThreshold = 0.30;
  static const double highThreshold = 0.50;

  static Future<HeartRiskResult> analyze(ScreeningData data) async {
    data.validateOrThrow();
    final model = await HeartModel.load();
    return analyzeWith(model, data);
  }

  /// Versi sinkron, dipakai juga oleh unit test tanpa rootBundle.
  static HeartRiskResult analyzeWith(HeartModel model, ScreeningData data) {
    final features = data.toModelFeatures();
    final p = model.predictProbability(features);
    return resultFor(p, modelVersion: model.version);
  }

  /// Mengembalikan daftar faktor/catatan relevan berdasarkan parameter yang
  /// benar-benar diisi pengguna, dengan bahasa deskriptif non-kausal.
  static List<String> buildRelevantFactors(ScreeningData data) {
    final factors = <String>[];

    final bp = ScreeningData.parseFiniteDouble(data.restingBloodPressure);
    if (bp != null) {
      if (bp >= 140) {
        factors.add(
          'Tekanan darah istirahat tercatat ${data.restingBloodPressure.trim()} mmHg (lebih tinggi dari rentang normal umum <120 mmHg).',
        );
      } else if (bp >= 120) {
        factors.add(
          'Tekanan darah istirahat tercatat ${data.restingBloodPressure.trim()} mmHg (sedikit meningkat dibanding batas ideal <120 mmHg).',
        );
      } else {
        factors.add(
          'Tekanan darah istirahat tercatat ${data.restingBloodPressure.trim()} mmHg (berada dalam rentang normal).',
        );
      }
    }

    final chol = ScreeningData.parseFiniteDouble(data.cholesterol);
    if (chol != null) {
      if (chol >= 240) {
        factors.add(
          'Kadar kolesterol total tercatat ${data.cholesterol.trim()} mg/dL (berada di atas ambang rujukan umum <200 mg/dL).',
        );
      } else if (chol >= 200) {
        factors.add(
          'Kadar kolesterol total tercatat ${data.cholesterol.trim()} mg/dL (berada pada batas ambang tinggi rujukan umum).',
        );
      } else {
        factors.add(
          'Kadar kolesterol total tercatat ${data.cholesterol.trim()} mg/dL (berada dalam batas rujukan <200 mg/dL).',
        );
      }
    }

    if (data.chestPainType != null && data.chestPainType!.isNotEmpty) {
      factors.add(
        'Keluhan nyeri dada tercatat sebagai ${data.displayChestPainType}.',
      );
    }

    if (data.fastingBloodSugar == 'Ya') {
      factors.add(
        'Gula darah puasa tercatat >120 mg/dL, yang perlu ikut dipantau saat pemeriksaan medis.',
      );
    }

    final hr = ScreeningData.parseFiniteDouble(data.maxHeartRate);
    if (hr != null) {
      factors.add(
        'Detak jantung maksimum saat pemeriksaan tercatat ${data.maxHeartRate.trim()} bpm.',
      );
    }

    if (data.exerciseAngina == 'Ya') {
      factors.add(
        'Dilaporkan adanya keluhan nyeri dada saat melakukan aktivitas atau olahraga.',
      );
    }

    final oldpeak = ScreeningData.parseFiniteDouble(data.oldpeak);
    if (oldpeak != null && oldpeak > 0) {
      factors.add(
        'Tercatat nilai perubahan segmen ST (oldpeak) sebesar ${data.displayOldpeak} mm.',
      );
    }

    if (data.majorVessels != null) {
      factors.add(
        'Jumlah pembuluh darah utama yang terdeteksi pada pemeriksaan tercatat ${data.majorVessels}.',
      );
    }

    if (data.thal != null && data.thal!.isNotEmpty) {
      factors.add('Hasil pemeriksaan thal tercatat sebagai ${data.displayThal}.');
    }

    return factors;
  }

  static HeartRiskResult resultFor(
    double p, {
    String modelVersion = HeartModel.defaultModelVersion,
  }) {
    if (!p.isFinite || p < 0.0 || p > 1.0) {
      throw const ScreeningModelException(
        'Nilai probabilitas model di luar rentang yang sah (0.0 - 1.0).',
      );
    }
    if (p >= highThreshold) {
      return HeartRiskResult(
        level: RiskLevel.high,
        title: 'RISIKO TINGGI',
        subtitle: 'Terindikasi risiko penyakit jantung',
        description:
            'Berdasarkan data yang anda telah masukkan, terdapat kemungkinan terindikasi penyakit jantung.',
        advice:
            'Disarankan untuk berkonsultasi dengan dokter untuk pemeriksaan lebih lanjut.',
        statusColor: const Color(0xFFDC2626), // Merah tegas
        backgroundColor: const Color(0xFFFFD5D5), // Pink salmon lembut Figma
        probability: p,
        modelVersion: modelVersion,
      );
    } else if (p >= moderateThreshold) {
      return HeartRiskResult(
        level: RiskLevel.moderate,
        title: 'RISIKO SEDANG',
        subtitle: 'Perlu perhatian pada beberapa indikator kesehatan',
        description:
            'Berdasarkan data yang anda masukkan, terdapat beberapa indikator yang perlu diperhatikan dan dipantau.',
        advice:
            'Disarankan menjaga pola hidup sehat dan menjadwalkan pemeriksaan berkala ke dokter spesialis jantung.',
        statusColor: const Color(0xFFD97706), // Amber
        backgroundColor: const Color(0xFFFEF3C7), // Light amber
        probability: p,
        modelVersion: modelVersion,
      );
    } else {
      return HeartRiskResult(
        level: RiskLevel.low,
        title: 'RISIKO RENDAH',
        subtitle: 'Kondisi jantung dalam batas normal',
        description:
            'Berdasarkan data yang anda masukkan, parameter kesehatan jantung Anda saat ini tergolong normal.',
        advice:
            'Tetap pertahankan gaya hidup sehat, rutin berolahraga, dan konsumsi makanan bergizi seimbang.',
        statusColor: const Color(0xFF0D9488), // Teal
        backgroundColor: const Color(0xFFCCFBF1), // Light teal
        probability: p,
        modelVersion: modelVersion,
      );
    }
  }
}
