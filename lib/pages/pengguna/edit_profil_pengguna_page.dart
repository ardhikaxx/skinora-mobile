import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../components/dialogs/admin_action_dialogs.dart';
import '../../components/navbottom/pengguna_navbottom.dart';
import '../../models/user_profile.dart';
import '../../services/activity_service.dart';
import '../../services/auth_service.dart';
import '../../services/backend.dart';
import '../../services/satusehat_service.dart';
import '../../services/user_service.dart';

class EditProfilPenggunaPage extends StatefulWidget {
  final String initialName;
  final String initialPhone;
  final String initialAddress;
  final String initialBirthDate;
  final String initialGender;
  final String initialNik;
  final ValueChanged<int>? onNavigateTab;

  const EditProfilPenggunaPage({
    super.key,
    this.initialName = '',
    this.initialPhone = '',
    this.initialAddress = '',
    this.initialBirthDate = '',
    this.initialGender = '',
    this.initialNik = '',
    this.onNavigateTab,
  });

  @override
  State<EditProfilPenggunaPage> createState() => _EditProfilPenggunaPageState();
}

class _EditProfilPenggunaPageState extends State<EditProfilPenggunaPage> {
  static const Color primaryMaroon = Color(0xFF8B2B38);
  static const Color darkText = Color(0xFF3F141E);
  static const Color subText = Color(0xFF8E8E93);
  static const Color labelColor = Color(0xFF555555);
  static const Color avatarBg = Color(0xFF9E2A3B);
  static const Color borderColor = Color(0xFFE5E5EA);
  static const Color cardBorder = Color(0xFFEEEEEE);

  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _birthDateController;
  late final TextEditingController _nikController;
  String _selectedGender = '';
  bool _saving = false;
  UserProfile? _loadedProfile;

  /// Inisial avatar, selalu diturunkan dari nama akun (bukan hardcode).
  String _currentInitials = '-';

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _phoneController = TextEditingController(text: widget.initialPhone);
    _addressController = TextEditingController(text: widget.initialAddress);
    _birthDateController =
        TextEditingController(text: widget.initialBirthDate);
    _nikController = TextEditingController(text: widget.initialNik);
    _selectedGender = widget.initialGender.isNotEmpty
        ? widget.initialGender
        : 'Perempuan';
    _currentInitials = _initialsOf(_nameController.text);
    _nameController.addListener(_updateInitials);
    _loadProfileIfNeeded();
  }

  Future<void> _loadProfileIfNeeded() async {
    final uid = AuthService.uid ?? '';
    if (!Backend.useFirebase && uid.isEmpty) {
      try {
        final mock = await UserService.loadByUid('');
        if (!mounted || mock == null) return;
        _loadedProfile = mock;
        if (mock.nik.isNotEmpty && _nikController.text.isEmpty) {
          _nikController.text = mock.nik;
        }
      } catch (_) {}
      return;
    }
    if (uid.isEmpty) return;
    try {
      final profile = await UserService.loadByUid(uid);
      if (!mounted || profile == null) return;
      _loadedProfile = profile;
      if (profile.nik.isNotEmpty && _nikController.text.isEmpty) {
        _nikController.text = profile.nik;
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.removeListener(_updateInitials);
    _nameController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _birthDateController.dispose();
    _nikController.dispose();
    super.dispose();
  }

  /// Dua huruf pertama dari dua kata pertama nama (sama dengan halaman profil).
  String _initialsOf(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '-';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  void _updateInitials() {
    final next = _initialsOf(_nameController.text);
    if (next != _currentInitials) {
      setState(() => _currentInitials = next);
    }
  }

  Future<void> _pickBirthDate() async {
    DateTime initial = DateTime.now();
    final iso = _birthDateController.text.trim();
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(iso)) {
      final p = DateTime.tryParse(iso);
      if (p != null) initial = p;
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: primaryMaroon,
            onPrimary: Colors.white,
            onSurface: darkText,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      final isoStr =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
      setState(() => _birthDateController.text = isoStr);
    }
  }

  Future<void> _saveProfile() async {
    if (_saving) return;
    final updatedName = _nameController.text.trim();
    final updatedPhone = _phoneController.text.trim();
    final updatedAddress = _addressController.text.trim();
    final updatedBirth = _birthDateController.text.trim();
    final updatedNik = _nikController.text.trim();

    if (updatedName.isEmpty ||
        updatedPhone.isEmpty ||
        updatedAddress.isEmpty ||
        updatedBirth.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nama, telepon, alamat, dan tanggal lahir wajib dilengkapi.',
          ),
        ),
      );
      return;
    }

    if (!RegExp(r'^\d{16}$').hasMatch(updatedNik)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('NIK wajib diisi tepat 16 digit angka untuk integrasi SATUSEHAT.'),
        ),
      );
      return;
    }

    setState(() => _saving = true);

    final uid = AuthService.uid ?? _loadedProfile?.uid ?? '';
    final previousNik = (_loadedProfile?.nik ?? widget.initialNik).trim();
    final nikChanged = previousNik != updatedNik;

    try {
      await UserService.updateOwnProfile(
        uid,
        fields: {
          'name': updatedName,
          'phone': updatedPhone,
          'address': updatedAddress,
          'birthDate': updatedBirth,
          'gender': _selectedGender,
          'nik': updatedNik,
        },
      );
      if (Backend.useFirebase && AuthService.uid != null) {
        await ActivityService.log(
          title: 'Mengedit profil',
          tag: 'Profil',
          actor: updatedName,
          actorUid: AuthService.uid!,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal menyimpan profil: $e')),
      );
      return;
    }

    final baseProfile = _loadedProfile ??
        UserProfile(
          uid: uid,
          docId: uid,
          name: updatedName,
          email: AuthService.currentUser?.email ?? '',
          phone: updatedPhone,
          address: updatedAddress,
          birthDate: updatedBirth,
          gender: _selectedGender,
          nik: updatedNik,
          role: 'pengguna',
        );

    final updatedProfile = baseProfile.copyWith(
      name: updatedName,
      phone: updatedPhone,
      address: updatedAddress,
      birthDate: updatedBirth,
      gender: _selectedGender,
      nik: updatedNik,
    );

    final syncOutcome = await SatuSehatService.tryAutoSyncProfile(
      updatedProfile,
      forceSync: nikChanged || !updatedProfile.isSatuSehatSynced,
    );
    final syncedProfile = syncOutcome.profile;

    if (!mounted) return;
    setState(() => _saving = false);

    final dialogMessage = syncedProfile.isSatuSehatSynced
        ? 'Perubahan profil berhasil disimpan dan terintegrasi ke SATUSEHAT (No. IHS: ${syncedProfile.ihsNumber}).'
        : 'Perubahan profil berhasil disimpan';

    AdminSuccessDialog.show(
      context,
      message: dialogMessage,
      onOk: () {
        Navigator.pop(context, {
          'name': updatedName,
          'phone': updatedPhone,
          'address': updatedAddress,
          'birthDate': updatedBirth,
          'gender': _selectedGender,
          'nik': updatedNik,
          'ihsNumber': syncedProfile.ihsNumber,
          'satuSehatStatus': syncedProfile.satuSehatStatus,
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFD),
      body: SafeArea(
        child: Column(
          children: [
            // 1. Top Header: Back button + Title "Edit Profil"
            Padding(
              padding: const EdgeInsets.only(
                left: 12.0,
                right: 20.0,
                top: 14.0,
                bottom: 10.0,
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(
                      LucideIcons.chevronLeft,
                      color: primaryMaroon,
                      size: 22,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Edit Profil',
                    style: TextStyle(
                      fontFamily: 'serif',
                      fontSize: 20.0,
                      fontWeight: FontWeight.bold,
                      color: darkText,
                      letterSpacing: -0.2,
                    ),
                  ),
                ],
              ),
            ),

            // Subtle divider line
            Container(
              height: 1,
              color: const Color(0xFFF0F0F0),
              margin: const EdgeInsets.only(bottom: 16.0),
            ),

            // Main scrollable content
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                children: [
                  // 2. White Card Container matching image copy 2.png
                  Container(
                    padding: const EdgeInsets.all(20.0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: cardBorder,
                        width: 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.02),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Avatar & "Foto profil" label
                        Center(
                          child: Column(
                            children: [
                              Container(
                                width: 74,
                                height: 74,
                                decoration: BoxDecoration(
                                  color: avatarBg,
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: Center(
                                  child: Text(
                                    _currentInitials,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 26,
                                      fontWeight: FontWeight.bold,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Foto profil',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: subText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 22),

                        // Field 1: NAMA
                        const Text(
                          'NAMA',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: borderColor,
                              width: 1.0,
                            ),
                          ),
                          child: TextField(
                            controller: _nameController,
                            style: const TextStyle(
                              fontSize: 14.0,
                              fontWeight: FontWeight.w500,
                              color: darkText,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Nama lengkap Anda',
                              hintStyle: TextStyle(
                                fontSize: 13.5,
                                color: subText,
                              ),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.0,
                                vertical: 12.0,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Field 2: TELEPON
                        const Text(
                          'TELEPON',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: borderColor,
                              width: 1.0,
                            ),
                          ),
                          child: TextField(
                            controller: _phoneController,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(
                              fontSize: 14.0,
                              fontWeight: FontWeight.w500,
                              color: darkText,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Nomor telepon Anda',
                              hintStyle: TextStyle(
                                fontSize: 13.5,
                                color: subText,
                              ),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.0,
                                vertical: 12.0,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Field 3: ALAMAT (Multiline tall box matching mockup)
                        const Text(
                          'ALAMAT',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 90,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: borderColor,
                              width: 1.0,
                            ),
                          ),
                          child: TextField(
                            controller: _addressController,
                            maxLines: null,
                            expands: true,
                            textAlignVertical: TextAlignVertical.top,
                            style: const TextStyle(
                              fontSize: 14.0,
                              fontWeight: FontWeight.w500,
                              color: darkText,
                              height: 1.4,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'Alamat domisili Anda',
                              hintStyle: TextStyle(
                                fontSize: 13.5,
                                color: subText,
                              ),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.0,
                                vertical: 12.0,
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Field 4: TANGGAL LAHIR (date picker di dalam kolom)
                        const Text(
                          'TANGGAL LAHIR',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: _pickBirthDate,
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: borderColor, width: 1.0),
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16.0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: AbsorbPointer(
                                    child: TextField(
                                      controller: _birthDateController,
                                      readOnly: true,
                                      style: const TextStyle(
                                          fontSize: 14.0,
                                          fontWeight: FontWeight.w500,
                                          color: darkText),
                                      decoration: const InputDecoration(
                                        hintText: '1995-06-15',
                                        hintStyle: TextStyle(
                                            fontSize: 13.5, color: subText),
                                        border: InputBorder.none,
                                      ),
                                    ),
                                  ),
                                ),
                                const Icon(LucideIcons.calendar,
                                    size: 18, color: subText),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Field 5: JENIS KELAMIN
                        const Text(
                          'JENIS KELAMIN',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding:
                              const EdgeInsets.symmetric(horizontal: 16.0),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: borderColor, width: 1.0),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: ['Perempuan', 'Laki-laki']
                                      .contains(_selectedGender)
                                  ? _selectedGender
                                  : 'Perempuan',
                              isExpanded: true,
                              icon: const Icon(LucideIcons.chevronDown,
                                  size: 18, color: subText),
                              style: const TextStyle(
                                  fontSize: 14.0,
                                  color: darkText,
                                  fontWeight: FontWeight.w500),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedGender = v);
                                }
                              },
                              items: const ['Perempuan', 'Laki-laki']
                                  .map((g) => DropdownMenuItem(
                                      value: g, child: Text(g)))
                                  .toList(),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Field 6: NIK (WAJIB - SATUSEHAT)
                        const Text(
                          'NIK (16 DIGIT - SATUSEHAT)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: borderColor,
                              width: 1.0,
                            ),
                          ),
                          child: TextField(
                            controller: _nikController,
                            keyboardType: TextInputType.number,
                            maxLength: 16,
                            style: const TextStyle(
                              fontSize: 14.0,
                              fontWeight: FontWeight.w500,
                              color: darkText,
                            ),
                            decoration: const InputDecoration(
                              hintText: '16 digit NIK KTP',
                              counterText: '',
                              hintStyle: TextStyle(
                                fontSize: 13.5,
                                color: subText,
                              ),
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 16.0,
                                vertical: 12.0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 3. Button "Simpan Perubahan" matching image copy 2.png
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _saveProfile,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              LucideIcons.save,
                              size: 18,
                              color: Colors.white,
                            ),
                      label: Text(
                        _saving ? 'Menyimpan...' : 'Simpan Perubahan',
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          letterSpacing: 0.2,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryMaroon,
                        foregroundColor: Colors.white,
                        elevation: 2,
                        shadowColor: primaryMaroon.withValues(alpha: 0.3),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: PenggunaNavBottom(
        currentIndex: 4,
        onTap: (index) {
          Navigator.popUntil(context, (route) => route.isFirst);
          if (index != 4) {
            widget.onNavigateTab?.call(index);
          }
        },
      ),
    );
  }
}
