import 'package:flutter/material.dart';
import 'package:heartcare/pages/Skrining/screening_model.dart';
import 'package:heartcare/pages/riwayat_model.dart';
import 'package:heartcare/services/theme_service.dart';

import '../home_page.dart';
import 'custom_bottom_nav_bar.dart';
import 'screening_background.dart';
import 'screening_result_page.dart';

/// Halaman Proses Analisis AI dengan animasi detak jantung, validasi ulang input,
/// pipeline Logistic Regression, serta penanganan error dan retry yang aman.
class ScreeningAiAnalysisPage extends StatefulWidget {
  final ScreeningData data;

  const ScreeningAiAnalysisPage({
    super.key,
    required this.data,
  });

  @override
  State<ScreeningAiAnalysisPage> createState() =>
      _ScreeningAiAnalysisPageState();
}

class _ScreeningAiAnalysisPageState extends State<ScreeningAiAnalysisPage>
    with SingleTickerProviderStateMixin {
  static const Color primaryBlue = Color(0xFF0284C7);

  late AnimationController _pulseController;
  late Animation<double> _scaleAnimation;

  String _currentStepStatus = 'Memvalidasi seluruh data input pasien...';
  double _progressValue = 0.20;
  bool _isAnalyzing = true;
  String? _errorMessage;
  bool _hasCompletedNavigation = false;

  // ID unik per sesi analisis untuk mencegah duplikasi penyimpanan jika retry
  late final String _analysisRecordId;

  @override
  void initState() {
    super.initState();
    _analysisRecordId = 'scr-${DateTime.now().millisecondsSinceEpoch}';

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.92, end: 1.12).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _startAnalysisProcess();
  }

  Future<void> _startAnalysisProcess() async {
    if (_hasCompletedNavigation) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _currentStepStatus = '1. Memvalidasi ulang seluruh parameter P1–P11...';
      _progressValue = 0.20;
    });
    if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }

    try {
      // 1. Validasi ulang seluruh input & siapkan pemetaan fitur
      widget.data.validateOrThrow();
      final features = widget.data.toModelFeatures();

      await Future.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;

      setState(() {
        _currentStepStatus =
            '2. Memuat model & menjalankan preprocessing standar...';
        _progressValue = 0.50;
      });

      // 2. Muat model Logistic Regression dari JSON & validasi konsistensi fitur
      final model = await HeartModel.load();
      if (!mounted) return;

      setState(() {
        _currentStepStatus =
            '3. Menghitung probabilitas dengan Logistic Regression...';
        _progressValue = 0.78;
      });

      // 3. Jalankan Logistic Regression & hitung probabilitas
      final probability = model.predictProbability(features);

      // 4. Tentukan kategori sesuai ambang batas yang telah ditetapkan (0.30 & 0.50)
      final result = HeartRiskAnalyzer.resultFor(
        probability,
        modelVersion: model.version,
      );

      await Future.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;

      setState(() {
        _currentStepStatus = '4. Menyimpan hasil dan menyusun ringkasan...';
        _progressValue = 1.0;
      });

      // 5. Simpan hasil ke RiwayatService (per-UID lokal + Firestore tanpa duplikasi)
      final saveResult = await RiwayatService().addScreeningRecord(
        data: widget.data,
        result: result,
        recordId: _analysisRecordId,
      );
      if (!mounted) return;

      _hasCompletedNavigation = true;
      _pulseController.stop();

      // 6. Navigasi ke Halaman Hasil Skrining
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => ScreeningResultPage(
            result: result,
            data: widget.data,
            savedToCloud: saveResult.savedToCloud,
            cloudSaveWarning: saveResult.cloudErrorMessage,
          ),
        ),
      );
    } on ScreeningValidationException catch (e) {
      _handleFailure(
        'Data skrining tidak valid: ${e.message} Silakan kembali untuk memperbaiki jawaban.',
      );
    } on ScreeningModelException catch (e) {
      _handleFailure(e.message);
    } catch (e) {
      _handleFailure(
        'Terjadi kendala saat menganalisis data skrining. Silakan coba lagi.',
      );
    }
  }

  void _handleFailure(String message) {
    if (!mounted) return;
    _pulseController.stop();
    setState(() {
      _isAnalyzing = false;
      _errorMessage = message;
      _progressValue = 0.0;
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeModeNotifier,
      builder: (context, themeMode, child) {
        final isDark = themeMode == ThemeMode.dark;

        return ScreeningBackground(
          showEkg: true,
          child: Column(
            children: [
              // Top App Bar
              Padding(
                padding: const EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 12,
                  bottom: 8,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                            width: 1.2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.25 : 0.05,
                              ),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: IconButton(
                          icon: Icon(
                            Icons.chevron_left,
                            color:
                                isDark ? Colors.white : const Color(0xFF1E293B),
                            size: 26,
                          ),
                          onPressed: _isAnalyzing
                              ? null
                              : () {
                                  if (Navigator.canPop(context)) {
                                    Navigator.pop(context);
                                  } else {
                                    Navigator.pushAndRemoveUntil(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const HomePage(),
                                      ),
                                      (route) => false,
                                    );
                                  }
                                },
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        _errorMessage != null
                            ? 'Analisis Gagal'
                            : 'Sedang Menganalisis',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF111827),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Konten Tengah
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: _errorMessage != null
                      ? _buildErrorContent(isDark)
                      : _buildLoadingContent(isDark),
                ),
              ),

              // Bottom Navigation
              const HeartCareBottomNavBar(currentIndex: 1),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLoadingContent(bool isDark) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ScaleTransition(
          scale: _scaleAnimation,
          child: Container(
            width: 130,
            height: 130,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0284C7)
                      .withValues(alpha: isDark ? 0.45 : 0.25),
                  blurRadius: 28,
                  spreadRadius: 6,
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF38BDF8),
                      Color(0xFF0EA5E9),
                      Color(0xFF0284C7),
                    ],
                  ),
                ),
                child: const Icon(
                  Icons.favorite_rounded,
                  color: Colors.white,
                  size: 46,
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 38),

        Text(
          'Sedang Menganalisis Data Anda',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
        ),

        const SizedBox(height: 10),

        Text(
          _currentStepStatus,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            height: 1.4,
          ),
        ),

        const SizedBox(height: 30),

        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 6,
            child: LinearProgressIndicator(
              value: _progressValue,
              backgroundColor:
                  isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              valueColor: const AlwaysStoppedAnimation<Color>(primaryBlue),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorContent(bool isDark) {
    return Center(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark
                ? const Color(0xFF7F1D1D)
                : const Color(0xFFFECDD3),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFEF4444).withValues(alpha: 0.10),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF450A0A)
                    : const Color(0xFFFFF1F2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                color: Color(0xFFEF4444),
                size: 34,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Analisis Tidak Dapat Diselesaikan',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _errorMessage ?? 'Terjadi kesalahan pada proses analisis.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: isDark
                    ? const Color(0xFFCBD5E1)
                    : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton.icon(
                onPressed: _isAnalyzing ? null : _startAnalysisProcess,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text(
                  'Coba Analisis Lagi',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryBlue,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton(
                onPressed: _isAnalyzing
                    ? null
                    : () {
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        }
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: isDark
                      ? const Color(0xFFCBD5E1)
                      : const Color(0xFF475569),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Kembali ke Halaman Review',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
