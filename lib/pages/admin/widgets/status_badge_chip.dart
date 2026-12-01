import 'package:flutter/material.dart';

/// Jenis badge status semantik yang didukung di Admin Dashboard.
enum AdminStatusType {
  active,
  inactive,
  verified,
  unverified,
  online,
  offline,
  published,
  draft,
  archived,
}

/// Chip indikator status semantik reusable dengan warna terstandar DESIGN.md.
class StatusBadgeChip extends StatelessWidget {
  final AdminStatusType type;
  final String? customLabel;
  final double fontSize;

  const StatusBadgeChip({
    super.key,
    required this.type,
    this.customLabel,
    this.fontSize = 11.0,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color border;
    Color textColor;
    IconData icon;
    String label;

    switch (type) {
      case AdminStatusType.active:
        bg = const Color(0xFF10B981).withValues(alpha: 0.15);
        border = const Color(0xFF10B981).withValues(alpha: 0.5);
        textColor = const Color(0xFF34D399);
        icon = Icons.check_circle_rounded;
        label = 'Akun Aktif';
        break;
      case AdminStatusType.inactive:
        bg = const Color(0xFF64748B).withValues(alpha: 0.15);
        border = const Color(0xFF64748B).withValues(alpha: 0.5);
        textColor = const Color(0xFF94A3B8);
        icon = Icons.pause_circle_filled_rounded;
        label = 'Nonaktif';
        break;
      case AdminStatusType.verified:
        bg = const Color(0xFF0284C7).withValues(alpha: 0.18);
        border = const Color(0xFF38BDF8).withValues(alpha: 0.5);
        textColor = const Color(0xFF38BDF8);
        icon = Icons.verified_rounded;
        label = 'SIP Terverifikasi';
        break;
      case AdminStatusType.unverified:
        bg = const Color(0xFFF59E0B).withValues(alpha: 0.18);
        border = const Color(0xFFF59E0B).withValues(alpha: 0.5);
        textColor = const Color(0xFFFBBF24);
        icon = Icons.pending_actions_rounded;
        label = 'Menunggu SIP';
        break;
      case AdminStatusType.online:
        bg = const Color(0xFF10B981).withValues(alpha: 0.2);
        border = const Color(0xFF10B981);
        textColor = const Color(0xFF34D399);
        icon = Icons.fiber_manual_record_rounded;
        label = 'Online';
        break;
      case AdminStatusType.offline:
        bg = const Color(0xFF334155).withValues(alpha: 0.4);
        border = const Color(0xFF475569);
        textColor = const Color(0xFF94A3B8);
        icon = Icons.fiber_manual_record_outlined;
        label = 'Offline';
        break;
      case AdminStatusType.published:
        bg = const Color(0xFF10B981).withValues(alpha: 0.15);
        border = const Color(0xFF10B981).withValues(alpha: 0.5);
        textColor = const Color(0xFF34D399);
        icon = Icons.public_rounded;
        label = 'Diterbitkan';
        break;
      case AdminStatusType.draft:
        bg = const Color(0xFFF59E0B).withValues(alpha: 0.18);
        border = const Color(0xFFF59E0B).withValues(alpha: 0.5);
        textColor = const Color(0xFFFBBF24);
        icon = Icons.edit_note_rounded;
        label = 'Draf';
        break;
      case AdminStatusType.archived:
        bg = const Color(0xFF475569).withValues(alpha: 0.2);
        border = const Color(0xFF64748B).withValues(alpha: 0.5);
        textColor = const Color(0xFF94A3B8);
        icon = Icons.archive_rounded;
        label = 'Diarsipkan';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: fontSize + 2, color: textColor),
          const SizedBox(width: 4),
          Text(
            customLabel ?? label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}
