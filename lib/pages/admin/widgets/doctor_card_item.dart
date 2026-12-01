import 'package:flutter/material.dart';

import '../models/admin_models.dart';
import 'status_badge_chip.dart';

/// Kartu tampilan baris dokter spesialis untuk Doctor Management.
class DoctorCardItem extends StatelessWidget {
  final AdminDoctorModel doctor;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onToggleStatus;
  final VoidCallback? onToggleVerification;

  const DoctorCardItem({
    super.key,
    required this.doctor,
    required this.onTap,
    required this.onEdit,
    required this.onToggleStatus,
    this.onToggleVerification,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: doctor.isActive
              ? const Color(0xFFE2E8F0)
              : const Color(0xFFCBD5E1),
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0284C7).withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Avatar + Info + Online Indicator
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: const Color(0xFFE0F2FE),
                          child: doctor.foto.isNotEmpty
                              ? ClipOval(
                                  child: Image.network(
                                    doctor.foto,
                                    width: 52,
                                    height: 52,
                                    fit: BoxFit.cover,
                                    errorBuilder:
                                        (context, error, stackTrace) =>
                                            const Icon(
                                              Icons.person_rounded,
                                              color: Color(0xFF0284C7),
                                              size: 30,
                                            ),
                                  ),
                                )
                              : const Icon(
                                  Icons.medical_services_rounded,
                                  color: Color(0xFF0284C7),
                                  size: 26,
                                ),
                        ),
                        // Online indicator dot
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: doctor.isOnline
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF94A3B8),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            doctor.nama,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            doctor.spesialis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFF0284C7),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'SIP: ${doctor.sip}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // Dual Status Chips Row: Status Akun & Status Verifikasi SIP
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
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

                const SizedBox(height: 14),
                const Divider(color: Color(0xFFE2E8F0), height: 1),
                const SizedBox(height: 10),

                // Action Bar dengan Expanded location agar tidak overflow horizontal
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 14,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              doctor.lokasi,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: onEdit,
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF0284C7),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: const Text(
                            'Edit',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: onToggleStatus,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: doctor.isActive
                                ? const Color(0xFFEF4444)
                                      .withValues(alpha: 0.15)
                                : const Color(0xFF10B981)
                                      .withValues(alpha: 0.15),
                            foregroundColor: doctor.isActive
                                ? const Color(0xFFEF4444)
                                : const Color(0xFF10B981),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                              side: BorderSide(
                                color: doctor.isActive
                                    ? const Color(0xFFEF4444)
                                          .withValues(alpha: 0.4)
                                    : const Color(0xFF10B981)
                                          .withValues(alpha: 0.4),
                              ),
                            ),
                          ),
                          child: Text(
                            doctor.isActive ? 'Nonaktifkan' : 'Aktifkan',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
