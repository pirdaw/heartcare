import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/admin_dashboard_page.dart';
import 'package:heartcare/pages/admin/data/admin_mock_repository.dart';
import 'package:heartcare/pages/admin/screens/add_doctor_page.dart';
import 'package:heartcare/pages/admin/screens/article_preview_page.dart';
import 'package:heartcare/pages/admin/screens/create_article_page.dart';
import 'package:heartcare/pages/admin/screens/doctor_detail_page.dart';
import 'package:heartcare/pages/admin/screens/edit_article_page.dart';
import 'package:heartcare/pages/admin/screens/edit_doctor_page.dart';
import 'package:heartcare/pages/admin/widgets/custom_confirmation_dialog.dart';
import 'package:heartcare/pages/admin/widgets/metric_summary_card.dart';
import 'package:heartcare/services/article_service.dart';
import 'package:heartcare/services/auth_service.dart';
import 'package:heartcare/services/doctor_service.dart';

import 'helpers/mock_firebase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, Map<String, dynamic>> doctorMockStore;

  setUpAll(() async {
    await setupMockFirebase();
  });

  setUp(() {
    AdminMockRepository.instance.reset();
    AuthService.mockCurrentUser = null;
    final mockStore = <String, Map<String, dynamic>>{
      for (final art in AdminMockRepository.instance.articles)
        art.id: art.toFirestore(),
    };
    ArticleService.mockInstance = ArticleService.test(
      isWriteEnabled: false,
      mockStore: mockStore,
    );
    doctorMockStore = <String, Map<String, dynamic>>{
      for (final doc in AdminMockRepository.instance.doctors)
        doc.uid: doc.toMap(),
    };
    DoctorService.mockInstance = DoctorService.forTesting(
      mockStore: doctorMockStore,
    );
  });

  tearDown(() {
    AdminMockRepository.instance.reset();
    AuthService.mockCurrentUser = null;
    ArticleService.mockInstance = null;
    DoctorService.mockInstance = null;
  });

  Widget buildTestableWidget(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
      ),
      home: child,
    );
  }

  // ===========================================================================
  // KELOMPOK 1: AUDIT RESPONSIVITAS & BEBAS OVERFLOW (320px - 1440px)
  // ===========================================================================
  group('Tahap 2D: Audit Responsivitas Layar Admin Dashboard (7 Resolusi)', () {
    final testResolutions = [
      {'name': '320px (Narrow Mobile)', 'width': 320.0, 'height': 600.0},
      {'name': '360px (Compact Mobile)', 'width': 360.0, 'height': 640.0},
      {'name': '390px (Standard Mobile)', 'width': 390.0, 'height': 844.0},
      {'name': '430px (Large Mobile)', 'width': 430.0, 'height': 932.0},
      {'name': '768px (Tablet Portrait)', 'width': 768.0, 'height': 1024.0},
      {
        'name': '1024px (Tablet Landscape / Laptop)',
        'width': 1024.0,
        'height': 768.0,
      },
      {'name': '1440px (Desktop Widescreen)', 'width': 1440.0, 'height': 900.0},
    ];

    for (final res in testResolutions) {
      testWidgets(
        'Render AdminDashboardPage pada ${res['name']} bebas RenderFlex overflow',
        (tester) async {
          final width = res['width'] as double;
          final height = res['height'] as double;

          tester.view.physicalSize = Size(width, height);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            buildTestableWidget(const AdminDashboardPage()),
          );
          await tester.pumpAndSettle();

          // Verifikasi tidak ada exception
          expect(tester.takeException(), isNull);

          // Verifikasi Metric Cards tampil
          expect(find.byType(MetricSummaryCard), findsNWidgets(4));

          // Verifikasi adaptasi navigasi berdasarkan breakpoint
          if (width < 600) {
            // Mobile: Render NavigationBar
            expect(find.byType(NavigationBar), findsOneWidget);
          } else if (width < 1024) {
            // Tablet: Render NavigationRail / Sidebar sempit (76px)
            expect(find.byType(NavigationBar), findsNothing);
            expect(find.byIcon(Icons.dashboard_rounded), findsWidgets);
          } else {
            // Desktop: Render Sidebar penuh (250px) dengan brand text
            expect(find.byType(NavigationBar), findsNothing);
            expect(find.text('HeartCare Admin'), findsOneWidget);
            expect(find.text('Control Center'), findsOneWidget);
          }
        },
      );
    }
  });

  // ===========================================================================
  // KELOMPOK 2: LAYAR 1 - ADMIN OVERVIEW INTERAKSI & NAVIGASI
  // ===========================================================================
  group('Tahap 2D: Layar 1 - Admin Overview & Navigasi Antartab', () {
    testWidgets(
      'Menampilkan ringkasan metrik statistik dan tombol aksi cepat',
      (tester) async {
        tester.view.physicalSize = const Size(800, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildTestableWidget(const AdminDashboardPage()),
        );
        await tester.pumpAndSettle();

        // Metrik kartu
        expect(find.text('Total Dokter'), findsOneWidget);
        expect(find.text('Dokter Siap Praktik'), findsOneWidget);
        expect(find.text('Butuh Review SIP'), findsOneWidget);
        expect(find.text('Artikel Edukasi'), findsWidgets);

        // Verifikasi nilai metrik awal
        expect(find.text('4'), findsWidgets); // Total dokter
        expect(find.text('2'), findsWidgets); // Dokter siap praktik
        expect(find.text('3'), findsWidgets); // Artikel terbit

        // Tombol aksi cepat
        expect(find.text('Tambah Dokter'), findsOneWidget);
        expect(find.text('Tulis Artikel'), findsOneWidget);

        // Aksi Cepat: Tambah Dokter Baru membuka AddDoctorPage
        await tester.tap(find.text('Tambah Dokter'));
        await tester.pumpAndSettle();

        expect(find.byType(AddDoctorPage), findsOneWidget);
        expect(find.text('Tambah Dokter Baru'), findsOneWidget);

        // Kembali ke Overview
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(AddDoctorPage), findsNothing);

        // Aksi Cepat: Tulis Artikel membuka CreateArticlePage
        await tester.tap(find.text('Tulis Artikel'));
        await tester.pumpAndSettle();

        expect(find.byType(CreateArticlePage), findsOneWidget);
        expect(find.text('Tulis Artikel Baru'), findsOneWidget);

        // Kembali ke Overview
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(CreateArticlePage), findsNothing);

        // Pintasan "Lihat Semua" berpindah ke tab Dokter
        await tester.tap(find.text('Lihat Semua'));
        await tester.pumpAndSettle();
        expect(find.text('Direktori Dokter Spesialis'), findsOneWidget);
      },
    );
  });

  // ===========================================================================
  // KELOMPOK 3: LAYAR 2 - DOCTOR MANAGEMENT (SEARCH, FILTER, STATUS)
  // ===========================================================================
  group(
    'Tahap 2D: Layar 2 - Manajemen Dokter (Pencarian, Filter, & Status)',
    () {
      testWidgets('Pencarian dokter berdasarkan nama dan filter status', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(500, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildTestableWidget(const AdminDashboardPage()),
        );
        await tester.pumpAndSettle();

        // Pindah ke Tab Dokter via bottom nav
        await tester.tap(find.text('Dokter'));
        await tester.pumpAndSettle();

        expect(find.text('Direktori Dokter Spesialis'), findsOneWidget);

        // Dokter awal pada daftar
        expect(find.text('dr. Siti Rahma, Sp.JP'), findsOneWidget);
        expect(find.text('dr. Budi Santoso, Sp.JP'), findsOneWidget);

        // Uji Pencarian: cari "Siti"
        await tester.enterText(find.byType(TextField).first, 'Siti');
        await tester.pumpAndSettle();

        expect(find.text('dr. Siti Rahma, Sp.JP'), findsOneWidget);
        expect(find.text('dr. Budi Santoso, Sp.JP'), findsNothing);

        // Bersihkan pencarian
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();
        expect(find.text('dr. Budi Santoso, Sp.JP'), findsOneWidget);

        // Uji Filter Tab: "Nonaktif"
        final nonaktifChip = find.widgetWithText(FilterChip, 'Nonaktif');
        await tester.ensureVisible(nonaktifChip);
        await tester.tap(nonaktifChip);
        await tester.pumpAndSettle();

        expect(find.text('dr. Hendra Kusuma, Sp.JP'), findsOneWidget);
        expect(find.text('dr. Siti Rahma, Sp.JP'), findsNothing);

        // Uji Filter Tab: "Menunggu SIP"
        final menungguChip = find.widgetWithText(FilterChip, 'Menunggu SIP');
        await tester.ensureVisible(menungguChip);
        await tester.tap(menungguChip);
        await tester.pumpAndSettle();

        expect(find.text('dr. Maya Indah, Sp.BTKV'), findsOneWidget);

        // Kembali ke "Semua"
        final semuaChip = find.widgetWithText(FilterChip, 'Semua');
        await tester.ensureVisible(semuaChip);
        await tester.tap(semuaChip);
        await tester.pumpAndSettle();
        expect(find.text('dr. Siti Rahma, Sp.JP'), findsOneWidget);
      });

      testWidgets(
        'Toggle status aktif dokter menampilkan CustomConfirmationDialog dan mutasi lokal',
        (tester) async {
          tester.view.physicalSize = const Size(500, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            buildTestableWidget(const AdminDashboardPage()),
          );
          await tester.pumpAndSettle();

          // Pindah ke Tab Dokter
          await tester.tap(find.text('Dokter'));
          await tester.pumpAndSettle();

          // Dokter pertama: dr. Siti Rahma (Aktif)
          // Cari tombol aksi "Nonaktifkan" pada kartu dokter pertama
          final deactButton = find.text('Nonaktifkan').first;
          await tester.ensureVisible(deactButton);
          await tester.tap(deactButton);
          await tester.pumpAndSettle();

          // Dialog konfirmasi harus muncul
          expect(find.byType(CustomConfirmationDialog), findsOneWidget);
          expect(find.text('Nonaktifkan Akun Dokter'), findsOneWidget);
          expect(find.text('Ya, Nonaktifkan'), findsOneWidget);

          // Konfirmasi dialog
          await tester.tap(find.text('Ya, Nonaktifkan'));
          await tester.pumpAndSettle();

          // Verifikasi snackbar & state
          expect(find.textContaining('telah dinonaktifkan'), findsOneWidget);
          expect(doctorMockStore['doc_mock_001']?['isActive'], isFalse);
        },
      );

      testWidgets('Menekan kartu dokter membuka DoctorDetailPage', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildTestableWidget(const AdminDashboardPage()),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Dokter'));
        await tester.pumpAndSettle();

        // Tap kartu dokter
        await tester.tap(find.text('dr. Siti Rahma, Sp.JP'));
        await tester.pumpAndSettle();

        expect(find.byType(DoctorDetailPage), findsOneWidget);
        expect(find.text('Detail Profil Dokter'), findsOneWidget);
      });
    },
  );

  // ===========================================================================
  // KELOMPOK 4: LAYAR 3 - ADD DOCTOR PAGE (VALIDASI FORM & MOCK)
  // ===========================================================================
  group('Tahap 2D: Layar 3 - Tambah Dokter Baru (AddDoctorPage)', () {
    testWidgets('Validasi form gagal jika field wajib kosong', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(buildTestableWidget(const AddDoctorPage()));
      await tester.pumpAndSettle();

      // Scroll ke bawah untuk menemukan tombol simpan
      final submitButton = find.textContaining('Simpan Dokter Baru');
      await tester.ensureVisible(submitButton);
      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      // Pesan error validasi harus muncul
      expect(find.text('Nama wajib diisi'), findsOneWidget);
      expect(find.text('Email wajib diisi'), findsOneWidget);
      expect(find.text('Nomor SIP wajib diisi'), findsOneWidget);
    });

    testWidgets(
      'Berhasil menambahkan dokter baru ke AdminMockRepository secara lokal',
      (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildTestableWidget(const AddDoctorPage()));
        await tester.pumpAndSettle();

        // Isi form valid
        final textFields = find.byType(TextFormField);
        await tester.enterText(
          textFields.at(0),
          'dr. Farhan Malik, Sp.JP',
        ); // Nama
        await tester.enterText(
          textFields.at(1),
          'farhan.malik@heartcare.id',
        ); // Email
        await tester.enterText(textFields.at(2), '081299887766'); // Telepon
        await tester.enterText(
          textFields.at(3),
          'SIP.440/999/DISKES/2026',
        ); // SIP

        final submitButton = find.textContaining('Simpan Dokter Baru');
        await tester.ensureVisible(submitButton);
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        // Verifikasi dokter bertambah di store
        expect(
          doctorMockStore.values.any(
            (d) => d['email'] == 'farhan.malik@heartcare.id',
          ),
          isTrue,
        );
        expect(doctorMockStore.length, 5);
      },
    );
  });

  // ===========================================================================
  // KELOMPOK 5: LAYAR 4 & 5 - DOCTOR DETAIL & EDIT DOCTOR
  // ===========================================================================
  group('Tahap 2D: Layar 4 & 5 - Doctor Detail & Edit Doctor', () {
    testWidgets(
      'DoctorDetailPage menampilkan detail dan membuka EditDoctorPage',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildTestableWidget(const DoctorDetailPage(doctorId: 'doc_mock_001')),
        );
        await tester.pumpAndSettle();

        expect(find.text('dr. Siti Rahma, Sp.JP'), findsOneWidget);
        expect(find.text('SIP.440/123/DISKES/2026'), findsOneWidget);
        expect(find.text('siti.rahma@heartcare.id'), findsOneWidget);

        // Buka Edit Doctor via action button di AppBar
        final editButton = find.byTooltip('Edit Profil');
        await tester.tap(editButton);
        await tester.pumpAndSettle();

        expect(find.byType(EditDoctorPage), findsOneWidget);
        expect(find.text('Edit Profil Dokter'), findsOneWidget);

        // Ubah nama dokter dan simpan
        final nameField = find.byType(TextFormField).first;
        await tester.enterText(nameField, 'dr. Siti Rahma, Sp.JP (Konsultan)');

        final saveButton = find.textContaining('Simpan Perubahan');
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        // Verifikasi kembali ke detail dan data terupdate
        expect(find.byType(EditDoctorPage), findsNothing);
        expect(find.text('dr. Siti Rahma, Sp.JP (Konsultan)'), findsOneWidget);
        expect(
          doctorMockStore['doc_mock_001']?['nama'],
          'dr. Siti Rahma, Sp.JP (Konsultan)',
        );
      },
    );

    testWidgets(
      'Toggle verifikasi SIP pada DoctorDetailPage memicu dialog konfirmasi',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Gunakan dr. Linda Wijaya yang belum terverifikasi SIP
        await tester.pumpWidget(
          buildTestableWidget(const DoctorDetailPage(doctorId: 'doc_mock_003')),
        );
        await tester.pumpAndSettle();

        final verifyButton = find.text('Verifikasi SIP Dokter');
        await tester.ensureVisible(verifyButton);
        await tester.tap(verifyButton);
        await tester.pumpAndSettle();

        expect(find.byType(CustomConfirmationDialog), findsOneWidget);
        expect(find.text('Verifikasi SIP Dokter'), findsWidgets);

        await tester.tap(find.text('Verifikasi SIP'));
        await tester.pumpAndSettle();

        expect(doctorMockStore['doc_mock_003']?['verifiedByAdmin'], isTrue);
      },
    );
  });

  // ===========================================================================
  // KELOMPOK 6: LAYAR 6 - ARTICLE MANAGEMENT (SEARCH, FILTER, ARCHIVE)
  // ===========================================================================
  group(
    'Tahap 2D: Layar 6 - Manajemen Artikel (Pencarian, Filter, & Arsip)',
    () {
      testWidgets(
        'Pencarian artikel dan penyaringan status bekerja dengan benar',
        (tester) async {
          tester.view.physicalSize = const Size(500, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            buildTestableWidget(const AdminDashboardPage()),
          );
          await tester.pumpAndSettle();

          // Pindah ke Tab Artikel
          await tester.tap(find.text('Artikel'));
          await tester.pumpAndSettle();

          expect(find.text('Katalog Artikel Edukasi'), findsOneWidget);

          // Artikel awal
          expect(
            find.text(
              'Mengenal Penyakit Jantung Koroner: Gejala & Pencegahan Dini',
            ),
            findsOneWidget,
          );

          // Pencarian: "Hipertensi"
          await tester.enterText(find.byType(TextField).first, 'Hipertensi');
          await tester.pumpAndSettle();

          expect(
            find.text('Panduan Praktis Mengelola Hipertensi di Rumah'),
            findsOneWidget,
          );
          expect(
            find.text(
              'Mengenal Penyakit Jantung Koroner: Gejala & Pencegahan Dini',
            ),
            findsNothing,
          );

          // Bersihkan pencarian
          await tester.enterText(find.byType(TextField).first, '');
          await tester.pumpAndSettle();

          // Filter: "Draf"
          final drafChip = find.widgetWithText(FilterChip, 'Draf');
          await tester.ensureVisible(drafChip);
          await tester.tap(drafChip);
          await tester.pumpAndSettle();

          expect(
            find.text('Panduan Praktis Mengelola Hipertensi di Rumah'),
            findsOneWidget,
          );
          expect(
            find.text(
              'Mengenal Penyakit Jantung Koroner: Gejala & Pencegahan Dini',
            ),
            findsNothing,
          );

          // Filter: "Diarsipkan"
          final diarsipkanChip = find.widgetWithText(FilterChip, 'Diarsipkan');
          await tester.ensureVisible(diarsipkanChip);
          await tester.tap(diarsipkanChip);
          await tester.pumpAndSettle();

          expect(
            find.text('Protokol Tindakan Darurat Serangan Jantung (BHD)'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'Mengarsipkan artikel memicu dialog konfirmasi dan mengubah status ke archived via mock ArticleService',
        (tester) async {
          tester.view.physicalSize = const Size(500, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final mockStore = <String, Map<String, dynamic>>{
            for (final art in AdminMockRepository.instance.articles)
              art.id: art.toFirestore(),
          };
          ArticleService.mockInstance = ArticleService.test(
            isWriteEnabled: true,
            mockStore: mockStore,
          );

          await tester.pumpWidget(
            buildTestableWidget(const AdminDashboardPage()),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Artikel'));
          await tester.pumpAndSettle();

          // Saring ke artikel 'Koroner' (art_koroner_001) agar deterministik
          await tester.enterText(find.byType(TextField).first, 'Koroner');
          await tester.pumpAndSettle();

          // Cari tombol aksi "Arsipkan" pada artikel art_koroner_001
          final archiveButton = find.text('Arsipkan').first;
          await tester.ensureVisible(archiveButton);
          await tester.tap(archiveButton);
          await tester.pumpAndSettle();

          expect(find.byType(CustomConfirmationDialog), findsOneWidget);
          expect(find.text('Arsipkan Artikel Edukasi'), findsOneWidget);

          // Konfirmasi
          await tester.tap(find.text('Ya, Arsipkan'));
          await tester.pumpAndSettle();

          expect(
            find.textContaining('berhasil dipindahkan ke arsip'),
            findsOneWidget,
          );
          expect(mockStore['art_koroner_001']?['status'], 'archived');
        },
      );
    },
  );

  // ===========================================================================
  // KELOMPOK 7: LAYAR 7 & 8 - CREATE & EDIT ARTICLE PAGES
  // ===========================================================================
  group('Tahap 2D: Layar 7 & 8 - Buat dan Edit Artikel Edukasi', () {
    testWidgets(
      'CreateArticlePage validasi form gagal jika judul dan konten kosong',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildTestableWidget(const CreateArticlePage()));
        await tester.pumpAndSettle();

        // Tombol Terbitkan Artikel
        final publishButton = find.text('Terbitkan');
        await tester.ensureVisible(publishButton);
        await tester.tap(publishButton);
        await tester.pumpAndSettle();

        expect(find.text('Judul wajib diisi'), findsOneWidget);
        expect(find.text('Isi artikel tidak boleh kosong'), findsOneWidget);
      },
    );

    testWidgets(
      'CreateArticlePage simpan sebagai draf dan berhasil disimpan via mock ArticleService',
      (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final mockStore = <String, Map<String, dynamic>>{};
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(buildTestableWidget(const CreateArticlePage()));
        await tester.pumpAndSettle();

        // Isi form
        final textFields = find.byType(TextFormField);
        await tester.enterText(
          textFields.at(0),
          'Pola Tidur Sehat untuk Jantung',
        ); // Judul
        await tester.enterText(
          textFields.at(3),
          'Ringkasan mengenai dampak tidur cukup bagi tensi darah.',
        ); // Ringkasan
        await tester.enterText(
          textFields.at(4),
          'Tidur teratur 7-8 jam per hari menormalkan detak jantung.',
        ); // Konten

        // Simpan sebagai draf
        final draftButton = find.text('Simpan Draf');
        await tester.ensureVisible(draftButton);
        await tester.tap(draftButton);
        await tester.pumpAndSettle();

        expect(
          mockStore.values.any(
            (a) =>
                a['title'] == 'Pola Tidur Sehat untuk Jantung' &&
                a['status'] == 'draft',
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'EditArticlePage memuat artikel berdasar ID dan menyimpan pembaruan via mock ArticleService',
      (tester) async {
        tester.view.physicalSize = const Size(400, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final targetArticle = AdminMockRepository.instance.articles.first;
        final mockStore = <String, Map<String, dynamic>>{
          targetArticle.id: targetArticle.toFirestore(),
        };
        ArticleService.mockInstance = ArticleService.test(
          isWriteEnabled: true,
          mockStore: mockStore,
        );

        await tester.pumpWidget(
          buildTestableWidget(EditArticlePage(articleId: targetArticle.id)),
        );
        await tester.pumpAndSettle();

        expect(find.text('Edit Artikel Edukasi'), findsOneWidget);
        expect(find.text(targetArticle.title), findsOneWidget);

        // Ubah judul
        final titleField = find.byType(TextFormField).first;
        await tester.enterText(titleField, 'Judul Artikel Telah Diperbarui');

        final saveButton = find.textContaining('Simpan Perubahan');
        await tester.ensureVisible(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        expect(
          mockStore[targetArticle.id]?['title'],
          'Judul Artikel Telah Diperbarui',
        );
      },
    );
  });

  // ===========================================================================
  // KELOMPOK 8: LAYAR 9 - ARTICLE PREVIEW (WYSIWYG)
  // ===========================================================================
  group('Tahap 2D: Layar 9 - Article Preview (WYSIWYG Tampilan Pasien)', () {
    testWidgets(
      'ArticlePreviewPage merender banner pratinjau admin dan format pasien',
      (tester) async {
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final sampleArticle = AdminMockRepository.instance.articles.first;

        await tester.pumpWidget(
          buildTestableWidget(ArticlePreviewPage(article: sampleArticle)),
        );
        await tester.pumpAndSettle();

        // Banner Admin
        expect(find.text('Mode Pratinjau Administrator'), findsOneWidget);
        expect(
          find.text('Tampilan WYSIWYG pasien (ArticleDetailPage)'),
          findsOneWidget,
        );

        // Konten artikel yang cocok dengan ArticleDetailPage
        expect(find.text(sampleArticle.title), findsOneWidget);
        expect(find.text(sampleArticle.category), findsWidgets);
        expect(
          find.text('${sampleArticle.readDuration} menit baca'),
          findsOneWidget,
        );
        expect(find.text(sampleArticle.dateFormatted), findsOneWidget);

        // Tombol kembali pada banner
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
      },
    );
  });
}
