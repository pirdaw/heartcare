import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:heartcare/services/booking_service.dart';
import 'package:heartcare/pages/home_page.dart';
import 'package:heartcare/pages/konfirmasi_jadwal_page.dart';
import 'package:heartcare/pages/konsultasi_dokter_page.dart';
import 'package:heartcare/pages/pilih_jadwal_page.dart';
import 'helpers/mock_firebase.dart';

void main() {
  setUp(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await setupMockFirebase();
    SharedPreferences.setMockInitialValues({});
    await BookingService.instance.init();
  });

  testWidgets('PilihJadwalPage renders doctor info, duration options, status badges, and navigates to KonfirmasiJadwalPage', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PilihJadwalPage(
          doctorId: 'doc_andi_pratama_1',
          doctorName: 'dr. Andi Pratama',
          doctorSpecialty: 'Spesialis Jantung & Pembuluh Darah',
          doctorPhoto: 'assets/images/dokter_andi.jpg',
          isOnline: true,
          referenceDate: DateTime(2026, 9, 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Verifikasi Informasi Dokter (Nama, Spesialisasi, Status Aktif)
    expect(find.text('dr. Andi Pratama'), findsOneWidget);
    expect(find.text('Spesialis Jantung & Pembuluh Darah'), findsOneWidget);
    expect(find.text('Status: Aktif'), findsOneWidget);

    // 2. Verifikasi Header Tanggal Konsultasi
    expect(find.text('Pilih Jadwal'), findsOneWidget);
    expect(find.text('September 2026'), findsOneWidget);

    // Verifikasi 7 Kapsul Hari
    expect(find.text('Sen'), findsOneWidget);
    expect(find.text('Sel'), findsOneWidget);
    expect(find.text('Rab'), findsOneWidget);
    expect(find.text('Kam'), findsOneWidget);
    expect(find.text('Jum'), findsOneWidget);
    expect(find.text('Sab'), findsOneWidget);
    expect(find.text('Min'), findsOneWidget);

    // 3. Verifikasi Pilihan Durasi per Sesi (wajib tepat 30 Menit)
    expect(find.text('Pilihan Durasi per Sesi'), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('15'), findsNothing);
    expect(find.text('45'), findsNothing);
    expect(find.text('60'), findsNothing);

    // 4. Verifikasi Legenda Status Jadwal
    expect(find.text('Tersedia'), findsWidgets);
    expect(find.text('Sudah Dibooking'), findsWidgets);

    // 5. Verifikasi Bagian Waktu (Pagi, Siang, Sore)
    expect(find.text('Pagi'), findsOneWidget);
    expect(find.text('Siang'), findsOneWidget);
    expect(find.text('Sore'), findsOneWidget);

    // 6. Pilih hari Rab (2 September 2026) dan durasi default 30 menit
    await tester.tap(find.text('Rab'));
    await tester.pumpAndSettle();

    // Pilih metode Chat Online agar membuka tombol 'Konsultasi Dokter Lewat Chat'
    expect(find.text('Chat Online'), findsOneWidget);
    await tester.ensureVisible(find.text('Chat Online'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat Online'));
    await tester.pumpAndSettle();

    // Pilih slot 13.00–13.30
    expect(find.text('13.00–13.30'), findsOneWidget);
    await tester.ensureVisible(find.text('13.00–13.30'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('13.00–13.30'));
    await tester.pumpAndSettle();

    // Pastikan slot waktu benar-benar terpilih sebelum tombol konfirmasi ditekan
    expect(find.text('Pilihan: Rab, 13.00–13.30 (30 Menit)'), findsOneWidget);

    // 7. Konfirmasi Jadwal
    await tester.ensureVisible(find.text('Konfirmasi Jadwal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konfirmasi Jadwal'));
    await tester.pumpAndSettle();

    // Verifikasi navigasi ke KonfirmasiJadwalPage
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(KonfirmasiJadwalPage), findsOneWidget);
    expect(find.text('Jadwal Berhasil Dipilih!'), findsOneWidget);
    expect(find.text('dr. Andi Pratama'), findsOneWidget);
    expect(find.text('Rab, 2 September 2026'), findsOneWidget);
    expect(find.text('30 Menit'), findsOneWidget);
    expect(find.text('Pukul 13.00–13.30 WIB'), findsOneWidget);
    expect(find.text('Dokter Aktif'), findsOneWidget);

    // Verifikasi tombol aksi
    expect(find.text('Konsultasi Dokter Lewat Chat'), findsOneWidget);
    expect(find.text('Kembali ke Beranda'), findsOneWidget);

    // Aksi 1: Konsultasi Dokter Lewat Chat membuka KonsultasiDokterPage
    await tester.ensureVisible(find.text('Konsultasi Dokter Lewat Chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Konsultasi Dokter Lewat Chat'));
    await tester.pumpAndSettle();
    expect(find.byType(KonsultasiDokterPage), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Durasi konsultasi wajib 30 menit dan slot selalu mengikuti interval 30 menit', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PilihJadwalPage(
          doctorId: 'doc_andi_pratama_1',
          doctorName: 'dr. Andi Pratama',
          doctorSpecialty: 'Spesialis Jantung',
          isOnline: true,
          referenceDate: DateTime(2026, 9, 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Opsi selain 30 menit tidak tersedia di UI
    expect(find.text('30'), findsOneWidget);
    expect(find.text('15'), findsNothing);
    expect(find.text('45'), findsNothing);
    expect(find.text('60'), findsNothing);
    expect(find.text('Durasi tetap 30 menit'), findsOneWidget);

    // Slot yang ter-generate wajib berdurasi 30 menit
    expect(find.text('08.00–08.30'), findsOneWidget);
    expect(find.text('08.30–09.00'), findsOneWidget);
    expect(find.text('09.00–09.30'), findsOneWidget);
    expect(find.text('13.00–13.30'), findsOneWidget);
    expect(find.text('16.00–16.30'), findsOneWidget);
    expect(find.text('08.00–09.00'), findsNothing);
    expect(find.text('13.00–14.00'), findsNothing);

    // Service menolak pemesanan durasi selain 30 menit
    final rejected60 = await BookingService.instance.bookSlot(
      doctorId: 'doc_andi_pratama_1',
      doctorName: 'dr. Andi Pratama',
      doctorSpecialty: 'Spesialis Jantung',
      doctorPhoto: '',
      dateKey: '2026-09-02',
      dateDisplay: 'Sel, 2 September 2026',
      startMinutes: 480,
      endMinutes: 540,
      durationMinutes: 60,
      timeSlot: '08.00–09.00',
      patientId: 'pat_test_30m',
      patientName: 'Pasien Uji',
    );
    expect(rejected60, isFalse);
  });

  testWidgets('Pencegahan tabrakan jadwal (slot overlap): slot yang sudah dibooking tidak bisa dipilih', (WidgetTester tester) async {
    BookingService.instance.simulateBookingForTesting(
      DoctorBooking(
        id: 'booking_overlap_test_1',
        doctorId: 'doc_booking_test_1',
        doctorName: 'dr. Andi Pratama',
        doctorSpecialty: 'Spesialis Jantung',
        doctorPhoto: '',
        dateKey: '2026-09-02',
        dateDisplay: 'Sel, 2 September 2026',
        startMinutes: 540,
        endMinutes: 570,
        durationMinutes: 30,
        timeSlot: '09.00–09.30',
        status: 'Diterima',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PilihJadwalPage(
          doctorId: 'doc_booking_test_1',
          doctorName: 'dr. Andi Pratama',
          doctorSpecialty: 'Spesialis Jantung',
          isOnline: true,
          referenceDate: DateTime(2026, 9, 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Slot 09.00–09.30 berstatus Sudah Dibooking
    expect(find.text('09.00–09.30'), findsOneWidget);

    // Tap slot yang sudah dibooking
    await tester.ensureVisible(find.text('09.00–09.30'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('09.00–09.30'));
    await tester.pump();

    // Verifikasi snackbar pencegahan muncul
    expect(find.textContaining('sudah dibooking'), findsOneWidget);
  });

  testWidgets('KonfirmasiJadwalPage tapping Kembali ke Beranda returns to HomePage', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: KonfirmasiJadwalPage(
          doctorName: 'dr. Sinta Maharani',
          doctorSpecialty: 'Spesialis Jantung & Kardiovaskular',
          doctorPhoto: 'assets/images/dokter_sinta.jpg',
          selectedDate: 'Jum, 5 September 2026',
          selectedTime: '10.00–10.30',
          durationMinutes: 30,
        ),
      ),
    );

    expect(find.byType(KonfirmasiJadwalPage), findsOneWidget);
    expect(find.text('Kembali ke Beranda'), findsOneWidget);

    // Scroll jika perlu
    await tester.ensureVisible(find.text('Kembali ke Beranda'));
    await tester.pumpAndSettle();

    // Tap Kembali ke Beranda
    await tester.tap(find.text('Kembali ke Beranda'));
    await tester.pumpAndSettle();

    // Verifikasi kembali ke HomePage
    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(KonfirmasiJadwalPage), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });
}
