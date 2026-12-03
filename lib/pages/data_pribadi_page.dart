import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/theme_service.dart';
import '../services/user_profile_service.dart';
import '../services/language_service.dart';
import '../widgets/heartcare_bottom_nav_bar.dart';

class DataPribadiPage extends StatefulWidget {
  const DataPribadiPage({super.key});

  @override
  State<DataPribadiPage> createState() => _DataPribadiPageState();
}

class _DataPribadiPageState extends State<DataPribadiPage> {
  late UserProfileData _profile;

  @override
  void initState() {
    super.initState();
    _profile = UserProfileService.instance.currentProfile;
    UserProfileService.instance.addListener(_onProfileChanged);
  }

  @override
  void dispose() {
    UserProfileService.instance.removeListener(_onProfileChanged);
    super.dispose();
  }

  void _onProfileChanged() {
    if (mounted) {
      setState(() {
        _profile = UserProfileService.instance.currentProfile;
      });
    }
  }

  void _showEditSheet() {
    final formKey = GlobalKey<FormState>();
    final namaCtrl = TextEditingController(text: _profile.nama);
    final nikCtrl = TextEditingController(text: _profile.nik);
    var selectedGender = UserProfileData.normalizeGender(_profile.jenisKelamin);
    final tempatLahirCtrl = TextEditingController(
      text: _profile.tempatLahir.isNotEmpty
          ? _profile.tempatLahir
          : UserProfileData.extractBirthPlace(_profile.ttl),
    );
    final initialBirthIso = UserProfileData.parseBirthDateIso(
      _profile.tanggalLahir.isNotEmpty ? _profile.tanggalLahir : _profile.ttl,
    );
    final tanggalLahirCtrl = TextEditingController(text: initialBirthIso);
    final alamatCtrl = TextEditingController(text: _profile.alamat);
    final kelurahanCtrl = TextEditingController(text: _profile.kelurahanDesa);
    final kecamatanCtrl = TextEditingController(text: _profile.kecamatan);
    final kotaCtrl = TextEditingController(text: _profile.kotaKabupaten);
    final provinsiCtrl = TextEditingController(text: _profile.provinsi);
    final kodePosCtrl = TextEditingController(text: _profile.kodePos);
    final telpCtrl = TextEditingController(text: _profile.telepon);
    final emailCtrl = TextEditingController(text: _profile.email);

    Future<void> pickDate() async {
      final now = DateTime.now();
      final parsedCurrent = DateTime.tryParse(tanggalLahirCtrl.text.trim());
      final initialDate = (parsedCurrent != null &&
              !parsedCurrent.isAfter(now) &&
              parsedCurrent.year >= 1900)
          ? parsedCurrent
          : DateTime(2000, 1, 1);
      final picked = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(1900),
        lastDate: now,
        helpText: tr('PILIH TANGGAL LAHIR', 'SELECT DATE OF BIRTH'),
        confirmText: tr('PILIH', 'SELECT'),
        cancelText: tr('BATAL', 'CANCEL'),
        builder: (context, child) {
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: const ColorScheme.light(
                primary: Color(0xFF0098B9),
                onPrimary: Colors.white,
                onSurface: Color(0xFF0F172A),
              ),
            ),
            child: child!,
          );
        },
      );
      if (picked != null) {
        tanggalLahirCtrl.text = UserProfileData.formatIsoDate(picked);
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final isDark = ThemeService.isDarkMode;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 22,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFFCBD5E1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF0098B9), Color(0xFF0284C7)],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0098B9)
                                      .withValues(alpha: 0.3),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.edit_note_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr("Ubah Data Pribadi", "Edit Personal Data"),
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tr(
                                    "Perbarui identitas terstandar & alamat lengkap Anda",
                                    "Update your standardized identity and full address",
                                  ),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      _inputField(
                        tr("Nama Lengkap", "Full Name"),
                        namaCtrl,
                        isDark: isDark,
                        validator: (val) => (val == null || val.trim().isEmpty)
                            ? tr("Nama lengkap wajib diisi.",
                                "Full name is required.")
                            : null,
                      ),
                      _inputField(
                        tr("NIK (16 Digit)", "NIK (16 Digits)"),
                        nikCtrl,
                        isDark: isDark,
                        hintText: "Contoh: 16 digit angka sesuai KTP",
                        keyboardType: TextInputType.number,
                        maxLength: 16,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(16),
                        ],
                        validator: (val) => UserProfileData.validateNik(val),
                      ),
                      _genderDropdownField(
                        label: tr("Jenis Kelamin", "Gender"),
                        value: selectedGender.isNotEmpty ? selectedGender : null,
                        isDark: isDark,
                        onChanged: (val) {
                          setSheetState(() {
                            selectedGender = val ?? '';
                          });
                        },
                      ),
                      _inputField(
                        tr("Tempat Lahir", "Place of Birth"),
                        tempatLahirCtrl,
                        isDark: isDark,
                        hintText: "Contoh: Jakarta",
                      ),
                      _inputField(
                        tr("Tanggal Lahir (YYYY-MM-DD)",
                            "Date of Birth (YYYY-MM-DD)"),
                        tanggalLahirCtrl,
                        isDark: isDark,
                        hintText: "YYYY-MM-DD",
                        keyboardType: TextInputType.datetime,
                        validator: (val) {
                          final trimmed = (val ?? '').trim();
                          if (trimmed.isEmpty) return null;
                          if (UserProfileData.parseBirthDateIso(trimmed)
                              .isEmpty) {
                            return tr(
                              "Gunakan format tanggal YYYY-MM-DD yang valid.",
                              "Use a valid YYYY-MM-DD date.",
                            );
                          }
                          return null;
                        },
                        suffixIcon: IconButton(
                          icon: const Icon(
                            Icons.calendar_month_rounded,
                            color: Color(0xFF0098B9),
                            size: 20,
                          ),
                          onPressed: pickDate,
                        ),
                      ),
                      _inputField(
                        tr("Alamat", "Address"),
                        alamatCtrl,
                        isDark: isDark,
                        hintText: "Jalan, nomor rumah, RT/RW",
                      ),
                      _inputField(
                        tr("Kelurahan / Desa", "Sub-district / Village"),
                        kelurahanCtrl,
                        isDark: isDark,
                      ),
                      _inputField(
                        tr("Kecamatan", "District"),
                        kecamatanCtrl,
                        isDark: isDark,
                      ),
                      _inputField(
                        tr("Kota / Kabupaten", "City / Regency"),
                        kotaCtrl,
                        isDark: isDark,
                      ),
                      _inputField(
                        tr("Provinsi", "Province"),
                        provinsiCtrl,
                        isDark: isDark,
                      ),
                      _inputField(
                        tr("Kode Pos", "Postal Code"),
                        kodePosCtrl,
                        isDark: isDark,
                        hintText: "5 digit angka",
                        keyboardType: TextInputType.number,
                        maxLength: 5,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(5),
                        ],
                        validator: (val) =>
                            UserProfileData.validatePostalCode(val),
                      ),
                      _inputField(
                        tr("No. Telepon", "Phone Number"),
                        telpCtrl,
                        isDark: isDark,
                        keyboardType: TextInputType.phone,
                      ),
                      _inputField(
                        tr("Email", "Email"),
                        emailCtrl,
                        isDark: isDark,
                        keyboardType: TextInputType.emailAddress,
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF0098B9), Color(0xFF0284C7)],
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0098B9)
                                  .withValues(alpha: 0.35),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: () async {
                            if (!(formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            final normalizedIso =
                                UserProfileData.parseBirthDateIso(
                              tanggalLahirCtrl.text,
                            );
                            await UserProfileService.instance.updateDataPribadi(
                              nama: namaCtrl.text,
                              nik: nikCtrl.text,
                              jenisKelamin: selectedGender,
                              tempatLahir: tempatLahirCtrl.text,
                              tanggalLahir: normalizedIso,
                              ttl: UserProfileData.composeTtlDisplay(
                                tempatLahir: tempatLahirCtrl.text,
                                birthDateIso: normalizedIso,
                              ),
                              alamat: alamatCtrl.text,
                              kelurahanDesa: kelurahanCtrl.text,
                              kecamatan: kecamatanCtrl.text,
                              kotaKabupaten: kotaCtrl.text,
                              provinsi: provinsiCtrl.text,
                              kodePos: kodePosCtrl.text,
                              telepon: telpCtrl.text,
                              email: emailCtrl.text,
                            );
                            if (context.mounted) {
                              Navigator.pop(context);
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text(tr(
                                    "Data pribadi berhasil diperbarui",
                                    "Personal data updated successfully",
                                  )),
                                  backgroundColor: const Color(0xFF0098B9),
                                ),
                              );
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            shadowColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            tr("Simpan Perubahan", "Save Changes"),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _genderDropdownField({
    required String label,
    required String? value,
    required bool isDark,
    required ValueChanged<String?> onChanged,
  }) {
    final safeValue =
        UserProfileData.genderOptions.contains(value) ? value : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 5),
          DropdownButtonFormField<String>(
            initialValue: safeValue,
            isExpanded: true,
            dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            style: TextStyle(
              fontSize: 13.5,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
            decoration: InputDecoration(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              filled: true,
              fillColor: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF8FAFC),
              hintText: tr("Pilih jenis kelamin", "Select gender"),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide:
                    const BorderSide(color: Color(0xFF0098B9), width: 1.5),
              ),
            ),
            items: UserProfileData.genderOptions
                .map(
                  (opt) => DropdownMenuItem<String>(
                    value: opt,
                    child: Text(opt),
                  ),
                )
                .toList(),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _inputField(
    String label,
    TextEditingController controller, {
    bool isDark = false,
    Widget? suffixIcon,
    TextInputType? keyboardType,
    String? hintText,
    int? maxLength,
    List<TextInputFormatter>? inputFormatters,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 5),
          TextFormField(
            controller: controller,
            keyboardType: keyboardType,
            maxLength: maxLength,
            inputFormatters: inputFormatters,
            validator: validator,
            style: TextStyle(
              fontSize: 13.5,
              color: isDark ? Colors.white : const Color(0xFF0F172A),
            ),
            decoration: InputDecoration(
              counterText: maxLength != null ? '' : null,
              hintText: hintText,
              hintStyle: TextStyle(
                fontSize: 12.5,
                color:
                    isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              filled: true,
              fillColor: isDark
                  ? const Color(0xFF0F172A)
                  : const Color(0xFFF8FAFC),
              suffixIcon: suffixIcon,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide:
                    const BorderSide(color: Color(0xFF0098B9), width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: LanguageService.languageNotifier,
      builder: (context, currentLang, _) {
        return ValueListenableBuilder<ThemeMode>(
          valueListenable: ThemeService.themeModeNotifier,
          builder: (context, themeMode, _) {
            final isDark = themeMode == ThemeMode.dark;

            return Scaffold(
              backgroundColor:
                  isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                leading: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: IconButton(
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        size: 28,
                      ),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                ),
                centerTitle: true,
                title: Text(
                  tr("Data Pribadi", "Personal Data"),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              body: Container(
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.0, 0.22, 0.6],
                    colors: isDark
                        ? const [
                            Color(0xFF1E293B),
                            Color(0xFF131D2E),
                            Color(0xFF0F172A),
                          ]
                        : const [
                            Color(0xFFE8F6FA),
                            Color(0xFFF4FAFC),
                            Color(0xFFF8FAFC),
                          ],
                  ),
                ),
                child: SafeArea(
                  child: SingleChildScrollView(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // KARTU HEADER RINGKASAN DENGAN GRADASI BIRU MUDA
                        Container(
                          margin: const EdgeInsets.only(bottom: 20),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: isDark
                                  ? const [
                                      Color(0xFF1E293B),
                                      Color(0xFF0E2536),
                                    ]
                                  : const [
                                      Color(0xFFE2F7FB),
                                      Color(0xFFC7EBF4),
                                    ],
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF1E3A5F)
                                  : const Color(0xFFBCE6F1),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (isDark ? Colors.black : const Color(0xFF0098B9))
                                    .withValues(alpha: isDark ? 0.25 : 0.08),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: (isDark
                                              ? Colors.black
                                              : const Color(0xFF0098B9))
                                          .withValues(alpha: 0.15),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.badge_rounded,
                                  color: Color(0xFF0098B9),
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _profile.nama.isNotEmpty
                                          ? _profile.nama
                                          : tr("Pengguna", "User"),
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      tr("Identitas Akun HeartCare Terverifikasi", "Verified HeartCare Account Identity"),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF0284C7),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        Text(
                          tr("Informasi Pribadi", "Personal Information"),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // CARD DATA PRIBADI (GRADIENT ACCENT BORDER & CLEAN ROWS)
                        Container(
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E293B) : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFBCE6F1),
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (isDark ? Colors.black : const Color(0xFF0098B9))
                                    .withValues(alpha: isDark ? 0.2 : 0.05),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              _dataRow(
                                tr("Nama Lengkap", "Full Name"),
                                _profile.nama,
                                isFirst: true,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("NIK", "National ID (NIK)"),
                                _profile.nik,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Jenis Kelamin", "Gender"),
                                _profile.jenisKelamin,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Tempat Lahir", "Place of Birth"),
                                _profile.tempatLahir,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Tanggal Lahir", "Date of Birth"),
                                _profile.tanggalLahir.isNotEmpty
                                    ? '${UserProfileData.formatIndonesianDate(_profile.tanggalLahir)} (${_profile.tanggalLahir})'
                                    : _profile.ttl,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Alamat", "Address"),
                                _profile.alamat,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Kelurahan / Desa", "Sub-district / Village"),
                                _profile.kelurahanDesa,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Kecamatan", "District"),
                                _profile.kecamatan,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Kota / Kabupaten", "City / Regency"),
                                _profile.kotaKabupaten,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Provinsi", "Province"),
                                _profile.provinsi,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Kode Pos", "Postal Code"),
                                _profile.kodePos,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("No. Telepon", "Phone Number"),
                                _profile.telepon,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                tr("Email", "Email"),
                                _profile.email,
                                isLast: true,
                                isDark: isDark,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),

                        Text(
                          tr("Integrasi SATUSEHAT", "SATUSEHAT Integration"),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFBCE6F1),
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            children: [
                              _dataRow(
                                tr("Status Sinkronisasi", "Sync Status"),
                                _profile.satusehat.displayStatus,
                                isFirst: true,
                                isDark: isDark,
                              ),
                              _divider(isDark),
                              _dataRow(
                                "SATUSEHAT IHS Number",
                                _profile.satusehat.ihsNumber,
                                isLast: true,
                                isDark: isDark,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // TOMBOL UBAH DATA (GRADIENT BUTTON)
                        Container(
                          width: double.infinity,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF0098B9), Color(0xFF0284C7)],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0098B9).withValues(alpha: 0.35),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            onPressed: _showEditSheet,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              foregroundColor: Colors.white,
                              shadowColor: Colors.transparent,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.edit_rounded, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  tr("Ubah Data Pribadi", "Edit Personal Data"),
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: const HeartCareBottomNavBar(
                currentIndex: 4,
                isSubpage: true,
              ),
            );
          },
        );
      },
    );
  }

  Widget _divider(bool isDark) {
    return Divider(
      height: 1,
      color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
    );
  }

  Widget _dataRow(
    String label,
    String value, {
    bool isFirst = false,
    bool isLast = false,
    bool isDark = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value.trim().isNotEmpty ? value : tr("Belum diisi", "Not set"),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: value.trim().isNotEmpty
                        ? (isDark ? Colors.white : const Color(0xFF0F172A))
                        : (isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8)),
                    fontStyle: value.trim().isNotEmpty
                        ? FontStyle.normal
                        : FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
