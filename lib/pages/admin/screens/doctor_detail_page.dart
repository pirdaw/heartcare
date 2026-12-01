import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../services/doctor_service.dart';
import '../models/admin_models.dart';
import '../widgets/admin_page_background.dart';
import '../widgets/status_badge_chip.dart';
import '../widgets/custom_confirmation_dialog.dart';
import 'edit_doctor_page.dart';

/// Layar 4: Doctor Detail (`DoctorDetailPage`)
/// Menampilkan informasi profil lengkap, kredensial legalitas SIP,
/// serta kontrol aktivasi & verifikasi dokter secara real-time di Firestore.
class DoctorDetailPage extends StatelessWidget {
  final String doctorId;
  final FirebaseFirestore? firestore;

  const DoctorDetailPage({
    super.key,
    required this.doctorId,
    this.firestore,
  });

  Future<void> _handleToggleStatus(
    BuildContext context,
    AdminDoctorModel doctor,
  ) async {
    final willDeactivate = doctor.isActive;

    final confirm = await CustomConfirmationDialog.show(
      context,
      title: willDeactivate
          ? 'Nonaktifkan Akun Dokter'
          : 'Aktifkan Akun Dokter',
      message: willDeactivate
          ? 'Akun ${doctor.nama} akan dinonaktifkan. Dokter tidak dapat login ke portal dokter dan tidak dapat melayani telekonsultasi hingga diaktifkan kembali oleh Admin.'
          : 'Akun ${doctor.nama} akan diaktifkan kembali. Pastikan seluruh berkas SIP telah terverifikasi.',
      confirmLabel: willDeactivate ? 'Ya, Nonaktifkan' : 'Aktifkan Akun',
      cancelLabel: 'Batal',
      isDanger: willDeactivate,
      icon: willDeactivate
          ? Icons.person_off_rounded
          : Icons.check_circle_rounded,
    );

    if (confirm != true || !context.mounted) {
      return;
    }

    try {
      await DoctorService.instance.setDoctorActiveFromAdmin(
        doctor.uid,
        !doctor.isActive,
        doctorSnapshot: doctor,
        firestore: firestore,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            willDeactivate
                ? 'Akun dokter telah dinonaktifkan.'
                : 'Akun dokter berhasil diaktifkan.',
          ),
          backgroundColor: willDeactivate
              ? const Color(0xFFEF4444)
              : const Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memperbarui status dokter: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  Future<void> _handleToggleVerification(
    BuildContext context,
    AdminDoctorModel doctor,
  ) async {
    final willVerify = !doctor.verifiedByAdmin;

    final confirm = await CustomConfirmationDialog.show(
      context,
      title: willVerify ? 'Verifikasi SIP Dokter' : 'Batalkan Verifikasi SIP',
      message: willVerify
          ? 'Anda menyatakan bahwa Surat Izin Praktik (SIP) ${doctor.nama} telah tervalidasi secara resmi. Dokter akan diizinkan menerima konsultasi pasien.'
          : 'Verifikasi SIP akan dicabut. Dokter ini tidak akan dapat menerima konsultasi baru dari pasien.',
      confirmLabel: willVerify ? 'Verifikasi SIP' : 'Cabut Verifikasi',
      cancelLabel: 'Batal',
      isDanger: !willVerify,
      icon: willVerify
          ? Icons.verified_user_rounded
          : Icons.pending_actions_rounded,
    );

    if (confirm != true || !context.mounted) {
      return;
    }

    try {
      await DoctorService.instance.setDoctorVerifiedFromAdmin(
        doctor.uid,
        willVerify,
        doctorSnapshot: doctor,
        firestore: firestore,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            willVerify
                ? 'SIP ${doctor.nama} berhasil diverifikasi.'
                : 'Verifikasi SIP dicabut.',
          ),
          backgroundColor: willVerify
              ? const Color(0xFF0284C7)
              : const Color(0xFFF59E0B),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memperbarui verifikasi SIP: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AdminDoctorModel?>(
      stream: DoctorService.instance.watchAdminDoctorById(
        doctorId,
        firestore: firestore,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return Scaffold(
            backgroundColor: const Color(0xFFF8FAFC),
            appBar: AppBar(
              backgroundColor: AdminPageBackground.topBarBackgroundColor,
              foregroundColor: const Color(0xFF0F172A),
              iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
              elevation: 0,
              surfaceTintColor: Colors.transparent,
            ),
            body: const AdminPageBackground(
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }

        final doctor = snapshot.data;

        if (doctor == null) {
          return Scaffold(
            backgroundColor: const Color(0xFFF8FAFC),
            appBar: AppBar(
              backgroundColor: AdminPageBackground.topBarBackgroundColor,
              foregroundColor: const Color(0xFF0F172A),
              iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
              elevation: 0,
              surfaceTintColor: Colors.transparent,
            ),
            body: const AdminPageBackground(
              child: Center(
                child: Text(
                  'Data dokter tidak ditemukan',
                  style: TextStyle(color: Color(0xFF0F172A)),
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: const Color(0xFFF8FAFC),
          appBar: AppBar(
            backgroundColor: AdminPageBackground.topBarBackgroundColor,
            foregroundColor: const Color(0xFF0F172A),
            iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            title: const Text(
              'Detail Profil Dokter',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Edit Profil',
                icon: const Icon(Icons.edit_rounded, color: Color(0xFF0284C7)),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EditDoctorPage(
                        doctor: doctor,
                        firestore: firestore,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          body: AdminPageBackground(
            useSafeArea: true,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Hero Card Profil Dokter
                  _buildHeroCard(doctor),

                  const SizedBox(height: 16),

                  // 2. Banner Peringatan SIP Jika Belum Terverifikasi
                  if (!doctor.verifiedByAdmin) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFF59E0B)),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Color(0xFFD97706),
                            size: 22,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Perhatian Legalitas: Dokter ini belum diverifikasi SIP-nya oleh Administrator. Dokter TIDAK DIIZINKAN menerima telekonsultasi dari pasien sampai status SIP diverifikasi.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 3. Card Kredensial Medis & Izin Praktik (SIP)
                  _buildInfoCard(
                    title: 'Kredensial Medis & Izin Praktik',
                    icon: Icons.verified_user_outlined,
                    items: [
                      _InfoItem('Nomor SIP', doctor.sip),
                      _InfoItem('Masa Berlaku SIP', doctor.sipExpiry),
                      _InfoItem('Spesialisasi', doctor.spesialis),
                      _InfoItem('Fasilitas Kesehatan', doctor.lokasi),
                      _InfoItem(
                        'Status Verifikasi SIP',
                        doctor.verifiedByAdmin
                            ? 'Terverifikasi Resmi'
                            : 'Menunggu Verifikasi Admin',
                        valueColor: doctor.verifiedByAdmin
                            ? const Color(0xFF0284C7)
                            : const Color(0xFFD97706),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 4. Card Kontak & Akun
                  _buildInfoCard(
                    title: 'Informasi Kontak & Akun',
                    icon: Icons.contact_mail_outlined,
                    items: [
                      _InfoItem('Email Resmi', doctor.email),
                      _InfoItem(
                        'Nomor Kontak/WA',
                        doctor.telepon.isNotEmpty ? doctor.telepon : '-',
                      ),
                      _InfoItem('UID Akun', doctor.uid),
                      _InfoItem(
                        'Status Akun',
                        doctor.isActive
                            ? 'Aktif (Dapat Login)'
                            : 'Nonaktif (Diblokir)',
                        valueColor: doctor.isActive
                            ? const Color(0xFF10B981)
                            : const Color(0xFFEF4444),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // 5. Card Biografi Medis
                  if (doctor.tentang.isNotEmpty) ...[
                    _buildBioCard(doctor.tentang),
                    const SizedBox(height: 24),
                  ],

                  // 6. Bar Tombol Aksi Administratif
                  _buildActionBar(context, doctor),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeroCard(AdminDoctorModel doctor) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFEBF6FE), Color(0xFFD4ECFC)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFBAE6FD), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7).withValues(alpha: 0.10),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 38,
                backgroundColor: Colors.white,
                child: doctor.foto.isNotEmpty
                    ? ClipOval(
                        child: Image.network(
                          doctor.foto,
                          width: 76,
                          height: 76,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              const Icon(
                                Icons.person_rounded,
                                color: Color(0xFF0284C7),
                                size: 44,
                              ),
                        ),
                      )
                    : const Icon(
                        Icons.medical_services_rounded,
                        color: Color(0xFF0284C7),
                        size: 38,
                      ),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: doctor.isOnline
                        ? const Color(0xFF10B981)
                        : const Color(0xFF64748B),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white,
                      width: 3,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            doctor.nama,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            doctor.spesialis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFF0284C7),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              StatusBadgeChip(
                type: doctor.isActive
                    ? AdminStatusType.active
                    : AdminStatusType.inactive,
              ),
              StatusBadgeChip(
                type: doctor.verifiedByAdmin
                    ? AdminStatusType.verified
                    : AdminStatusType.unverified,
              ),
              StatusBadgeChip(
                type: doctor.isOnline
                    ? AdminStatusType.online
                    : AdminStatusType.offline,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required String title,
    required IconData icon,
    required List<_InfoItem> items,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: const Color(0xFF0284C7), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          const SizedBox(height: 10),
          ...items.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    flex: 4,
                    child: Text(
                      item.label,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  const Text(': ', style: TextStyle(color: Color(0xFF64748B))),
                  Flexible(
                    flex: 5,
                    child: Text(
                      item.value,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: item.valueColor ?? const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBioCard(String bio) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.notes_rounded, color: Color(0xFF0284C7), size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Biografi & Latar Belakang Medis',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            bio,
            style: const TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar(BuildContext context, AdminDoctorModel doctor) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _handleToggleVerification(context, doctor),
                icon: Icon(
                  doctor.verifiedByAdmin
                      ? Icons.unpublished_rounded
                      : Icons.verified_rounded,
                  size: 18,
                ),
                label: Text(
                  doctor.verifiedByAdmin
                      ? 'Cabut Verifikasi SIP'
                      : 'Verifikasi SIP Dokter',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: doctor.verifiedByAdmin
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _handleToggleStatus(context, doctor),
                icon: Icon(
                  doctor.isActive
                      ? Icons.person_off_rounded
                      : Icons.person_outline_rounded,
                  size: 18,
                ),
                label: Text(
                  doctor.isActive
                      ? 'Nonaktifkan Akun Dokter'
                      : 'Aktifkan Akun Dokter',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: doctor.isActive
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF10B981),
                  side: BorderSide(
                    color: doctor.isActive
                        ? const Color(0xFFEF4444)
                        : const Color(0xFF10B981),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _InfoItem {
  final String label;
  final String value;
  final Color? valueColor;

  const _InfoItem(this.label, this.value, {this.valueColor});
}
