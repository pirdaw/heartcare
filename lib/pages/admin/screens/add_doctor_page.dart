import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../services/doctor_service.dart';
import '../models/admin_models.dart';
import '../widgets/admin_page_background.dart';

/// Layar 3: Add Doctor (`AddDoctorPage`)
/// Formulir pendaftaran akun dokter spesialis baru oleh Administrator ke Firestore.
class AddDoctorPage extends StatefulWidget {
  final FirebaseFirestore? firestore;

  const AddDoctorPage({super.key, this.firestore});

  @override
  State<AddDoctorPage> createState() => _AddDoctorPageState();
}

class _AddDoctorPageState extends State<AddDoctorPage> {
  final _formKey = GlobalKey<FormState>();

  final _namaController = TextEditingController();
  final _emailController = TextEditingController();
  final _sipController = TextEditingController();
  final _sipExpiryController = TextEditingController(text: '31 Desember 2028');
  final _lokasiController = TextEditingController(
    text: 'RS Jantung Harapan / Klinik HeartCare',
  );
  final _teleponController = TextEditingController();
  final _tentangController = TextEditingController();

  String _selectedSpesialis = 'Spesialis Jantung & Pembuluh Darah (Sp.JP)';
  bool _verifiedByAdmin = false;
  bool _isActive = true;

  static const List<String> _spesialisList = [
    'Spesialis Jantung & Pembuluh Darah (Sp.JP)',
    'Spesialis Kardiovaskular & Aritmia',
    'Spesialis Bedah Toraks & Kardiovaskular (Sp.BTKV)',
    'Spesialis Kardiologi Intervensi',
    'Spesialis Kardiologi Anak',
    'Spesialis Jantung Klinis',
  ];

  @override
  void dispose() {
    _namaController.dispose();
    _emailController.dispose();
    _sipController.dispose();
    _sipExpiryController.dispose();
    _lokasiController.dispose();
    _teleponController.dispose();
    _tentangController.dispose();
    super.dispose();
  }

  bool _isSaving = false;

  Future<void> _saveDoctor() async {
    if (_isSaving || !_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      final newDoctor = AdminDoctorModel(
        uid: '',
        nama: _namaController.text.trim(),
        email: _emailController.text.trim(),
        sip: _sipController.text.trim(),
        sipExpiry: _sipExpiryController.text.trim(),
        spesialis: _selectedSpesialis,
        lokasi: _lokasiController.text.trim(),
        telepon: _teleponController.text.trim(),
        tentang: _tentangController.text.trim(),
        isActive: _isActive,
        verifiedByAdmin: _verifiedByAdmin,
        isOnline: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final saved = await DoctorService.instance.createDoctorFromAdmin(
        newDoctor,
        firestore: widget.firestore,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Dokter ${saved.nama} berhasil ditambahkan ke Firestore.',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menambahkan dokter: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: AdminPageBackground.topBarBackgroundColor,
        foregroundColor: const Color(0xFF0F172A),
        iconTheme: const IconThemeData(color: Color(0xFF0F172A)),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Tambah Dokter Baru',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Color(0xFF0F172A),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saveDoctor,
            child: const Text(
              'Simpan',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0284C7),
              ),
            ),
          ),
        ],
      ),
      body: AdminPageBackground(
        useSafeArea: true,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Banner Informasi Mock Data
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE0F2FE),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF7DD3FC)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: Color(0xFF0284C7),
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Mode Simulasi Tahap 2C: Pendaftaran dokter beroperasi lokal (in-memory). Data tidak ditulis ke Firebase produksi. Pembuatan akun di masa depan dilakukan lewat backend aman Firebase Admin SDK.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.45,
                            color: Color(0xFF0C4A6E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Form Section: Identitas Dokter
                _buildSectionHeader('Identitas Dokter'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _namaController,
                  label: 'Nama Lengkap & Gelar',
                  hint: 'Contoh: dr. Fajar Pratama, Sp.JP',
                  icon: Icons.person_outline_rounded,
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Nama wajib diisi';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                _buildTextField(
                  controller: _emailController,
                  label: 'Email Resmi Dokter',
                  hint: 'fajar.pratama@heartcare.id',
                  icon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Email wajib diisi';
                    }
                    if (!val.contains('@')) {
                      return 'Format email tidak valid';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                _buildTextField(
                  controller: _teleponController,
                  label: 'Nomor Kontak / WhatsApp',
                  hint: '081234567890',
                  icon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                ),

                const SizedBox(height: 24),

                // Form Section: Kredensial Medis & SIP
                _buildSectionHeader('Kredensial Medis & Izin Praktik'),
                const SizedBox(height: 12),
                _buildDropdownField(
                  label: 'Spesialisasi Medis',
                  value: _selectedSpesialis,
                  items: _spesialisList,
                  onChanged: (val) => setState(() => _selectedSpesialis = val!),
                ),
                const SizedBox(height: 14),
                _buildTextField(
                  controller: _sipController,
                  label: 'Nomor Surat Izin Praktik (SIP)',
                  hint: 'SIP.440/321/DISKES/2026',
                  icon: Icons.badge_outlined,
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return 'Nomor SIP wajib diisi';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                _buildTextField(
                  controller: _sipExpiryController,
                  label: 'Masa Berlaku SIP',
                  hint: '31 Desember 2028',
                  icon: Icons.calendar_today_outlined,
                ),
                const SizedBox(height: 14),
                _buildTextField(
                  controller: _lokasiController,
                  label: 'Lokasi Fasilitas Kesehatan / RS',
                  hint: 'RS Jantung Harapan / Klinik HeartCare',
                  icon: Icons.local_hospital_outlined,
                ),

                const SizedBox(height: 24),

                // Form Section: Biografi
                _buildSectionHeader('Biografi Medis'),
                const SizedBox(height: 12),
                _buildTextField(
                  controller: _tentangController,
                  label: 'Tentang Dokter',
                  hint: 'Riwayat keahlian, pengalaman klinis, dan fokus penanganan...',
                  icon: Icons.description_outlined,
                  maxLines: 3,
                ),

                const SizedBox(height: 24),

                // Form Section: Status Awal Otorisasi
                _buildSectionHeader('Status Otorisasi Awal'),
                const SizedBox(height: 10),
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: _verifiedByAdmin,
                          onChanged: (val) =>
                              setState(() => _verifiedByAdmin = val),
                          title: const Text(
                            'Verifikasi SIP Sekarang',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          subtitle: const Text(
                            'Jika tidak dicentang, dokter berstatus Menunggu Verifikasi SIP dan belum diizinkan menerima konsultasi pasien.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          activeThumbColor: const Color(0xFF0284C7),
                          contentPadding: EdgeInsets.zero,
                        ),
                        const Divider(color: Color(0xFFE2E8F0)),
                        SwitchListTile(
                          value: _isActive,
                          onChanged: (val) => setState(() => _isActive = val),
                          title: const Text(
                            'Status Akun Aktif',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          subtitle: const Text(
                            'Jika dimatikan, dokter langsung diblokir ke AccountDisabledPage saat login.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          activeThumbColor: const Color(0xFF10B981),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                // Tombol Simpan
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: _saveDoctor,
                    icon: const Icon(Icons.check_rounded, size: 20),
                    label: const Text(
                      'Simpan Dokter Baru (Mock Action)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: Color(0xFF0F172A),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
            validator: validator,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                fontSize: 13,
                color: Color(0xFF94A3B8),
              ),
              prefixIcon: Icon(icon, color: const Color(0xFF64748B), size: 20),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDropdownField({
    required String label,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              dropdownColor: Colors.white,
              icon: const Icon(
                Icons.arrow_drop_down_rounded,
                color: Color(0xFF64748B),
              ),
              style: const TextStyle(fontSize: 13.5, color: Color(0xFF0F172A)),
              items: items.map((item) {
                return DropdownMenuItem<String>(value: item, child: Text(item));
              }).toList(),
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}
