import 'package:flutter/material.dart';

import '../data/admin_mock_repository.dart';
import '../models/admin_models.dart';
import '../widgets/doctor_card_item.dart';
import '../widgets/search_and_filter_bar.dart';
import '../widgets/custom_confirmation_dialog.dart';
import 'add_doctor_page.dart';
import 'doctor_detail_page.dart';
import 'edit_doctor_page.dart';

/// Layar 2: Doctor Management (`DoctorManagementScreen`)
/// Menampilkan direktori dokter spesialis, filter status, pencarian,
/// dan aksi aktivasi/deaktivasi akun serta verifikasi SIP.
class DoctorManagementScreen extends StatefulWidget {
  const DoctorManagementScreen({super.key});

  @override
  State<DoctorManagementScreen> createState() => _DoctorManagementScreenState();
}

class _DoctorManagementScreenState extends State<DoctorManagementScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'Semua';

  static const List<String> _filters = [
    'Semua',
    'Aktif & Terverifikasi',
    'Menunggu SIP',
    'Nonaktif',
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<AdminDoctorModel> _applyFilters(List<AdminDoctorModel> allDoctors) {
    final query = _searchController.text.trim().toLowerCase();

    return allDoctors.where((doc) {
      // 1. Filter Kategori Tab
      bool matchesTab = true;
      if (_selectedFilter == 'Aktif & Terverifikasi') {
        matchesTab = doc.isActive && doc.verifiedByAdmin;
      } else if (_selectedFilter == 'Menunggu SIP') {
        matchesTab = !doc.verifiedByAdmin;
      } else if (_selectedFilter == 'Nonaktif') {
        matchesTab = !doc.isActive;
      }

      // 2. Filter Search Query
      bool matchesQuery = true;
      if (query.isNotEmpty) {
        matchesQuery =
            doc.nama.toLowerCase().contains(query) ||
            doc.spesialis.toLowerCase().contains(query) ||
            doc.sip.toLowerCase().contains(query) ||
            doc.email.toLowerCase().contains(query);
      }

      return matchesTab && matchesQuery;
    }).toList();
  }

  Future<void> _handleToggleStatus(AdminDoctorModel doctor) async {
    final willDeactivate = doctor.isActive;

    final confirm = await CustomConfirmationDialog.show(
      context,
      title: willDeactivate
          ? 'Nonaktifkan Akun Dokter'
          : 'Aktifkan Akun Dokter',
      message: willDeactivate
          ? 'Akun ${doctor.nama} akan langsung dinonaktifkan. Dokter tidak dapat login ke portal dokter dan tidak dapat melayani konsultasi hingga diaktifkan kembali oleh Admin.'
          : 'Akun ${doctor.nama} akan diaktifkan kembali. Pastikan seluruh berkas SIP telah terverifikasi.',
      confirmLabel: willDeactivate ? 'Ya, Nonaktifkan' : 'Aktifkan Akun',
      cancelLabel: 'Batal',
      isDanger: willDeactivate,
      icon: willDeactivate
          ? Icons.person_off_rounded
          : Icons.check_circle_rounded,
    );

    if (confirm != true || !mounted) {
      return;
    }

    // TODO: Integrate trusted backend in Stage 3
    AdminMockRepository.instance.toggleDoctorActive(doctor.uid);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          willDeactivate
              ? '[Mock Action] Akun ${doctor.nama} telah dinonaktifkan.'
              : '[Mock Action] Akun ${doctor.nama} berhasil diaktifkan.',
        ),
        backgroundColor: willDeactivate
            ? const Color(0xFFEF4444)
            : const Color(0xFF10B981),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = AdminMockRepository.instance;

    return ValueListenableBuilder<List<AdminDoctorModel>>(
      valueListenable: repo.doctorsNotifier,
      builder: (context, doctors, _) {
        final filteredDoctors = _applyFilters(doctors);

        final filterCounts = {
          'Semua': doctors.length,
          'Aktif & Terverifikasi': doctors
              .where((d) => d.isActive && d.verifiedByAdmin)
              .length,
          'Menunggu SIP': doctors.where((d) => !d.verifiedByAdmin).length,
          'Nonaktif': doctors.where((d) => !d.isActive).length,
        };

        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header bar & Tambah Dokter (Responsive)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Direktori Dokter Spesialis',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Total ${doctors.length} dokter terdaftar di sistem',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF94A3B8),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const AddDoctorPage(),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: const Text('Tambah Dokter'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Search & Filter Bar
                SearchAndFilterBar(
                  searchController: _searchController,
                  searchHint: 'Cari nama dokter, SIP, spesialisasi...',
                  onSearchChanged: (_) => setState(() {}),
                  onSearchClear: () => setState(() {}),
                  filters: _filters,
                  selectedFilter: _selectedFilter,
                  onFilterSelected: (filter) =>
                      setState(() => _selectedFilter = filter),
                  filterCounts: filterCounts,
                ),

                const SizedBox(height: 16),

                // Doctor Card List
                Expanded(
                  child: filteredDoctors.isEmpty
                      ? _buildEmptyState()
                      : ListView.builder(
                          padding: const EdgeInsets.only(bottom: 24),
                          itemCount: filteredDoctors.length,
                          itemBuilder: (context, index) {
                            final doc = filteredDoctors[index];
                            return DoctorCardItem(
                              doctor: doc,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        DoctorDetailPage(doctorId: doc.uid),
                                  ),
                                );
                              },
                              onEdit: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => EditDoctorPage(doctor: doc),
                                  ),
                                );
                              },
                              onToggleStatus: () => _handleToggleStatus(doc),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: const Icon(
              Icons.medical_services_outlined,
              size: 48,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Tidak Ada Dokter Ditemukan',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Sesuaikan kata kunci pencarian atau filter yang dipilih.',
            style: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _searchController.clear();
                _selectedFilter = 'Semua';
              });
            },
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Reset Filter'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF38BDF8),
            ),
          ),
        ],
      ),
    );
  }
}
