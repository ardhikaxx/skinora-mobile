import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../components/dialogs/admin_action_dialogs.dart';
import '../../components/navbottom/admin_navbottom.dart';
import '../../models/admin_user_model.dart';
import '../../services/activity_service.dart';
import '../../services/auth_service.dart';
import '../../services/backend.dart';
import '../../services/notification_payload.dart';
import '../../services/notification_service.dart';
import '../../services/user_service.dart';

class DetailPenggunaPage extends StatefulWidget {
  final AdminUserModel user;
  final ValueChanged<int>? onNavigateTab;

  const DetailPenggunaPage({
    super.key,
    required this.user,
    this.onNavigateTab,
  });

  @override
  State<DetailPenggunaPage> createState() => _DetailPenggunaPageState();
}

class _DetailPenggunaPageState extends State<DetailPenggunaPage> {
  static const Color primaryMaroon = Color(0xFFA83244);
  static const Color darkText = Color(0xFF1E293B);
  static const Color subText = Color(0xFF6B7280);

  late AdminUserModel _user;
  StreamSubscription<dynamic>? _profileSub;

  @override
  void initState() {
    super.initState();
    _user = widget.user;
    final uid = _user.fsDocId ?? _user.id;
    if (Backend.useFirebase && uid.isNotEmpty) {
      _profileSub = UserService.streamByUid(uid).listen((profile) {
        if (!mounted || profile == null) return;
        setState(() {
          _user = _user.copyWith(
            name: profile.name.isNotEmpty ? profile.name : _user.name,
            phone: profile.phone.isNotEmpty ? profile.phone : _user.phone,
            address: profile.address.isNotEmpty
                ? profile.address
                : _user.address,
            birthDate: profile.birthDate.isNotEmpty
                ? profile.birthDate
                : _user.birthDate,
            gender: profile.gender.isNotEmpty
                ? profile.gender
                : _user.gender,
            status: profile.status.toLowerCase() == 'ditangguhkan'
                ? UserStatus.ditangguhkan
                : UserStatus.aktif,
            nik: profile.nik.isNotEmpty ? profile.nik : _user.nik,
            ihsNumber: profile.ihsNumber.isNotEmpty
                ? profile.ihsNumber
                : _user.ihsNumber,
            satuSehatStatus: profile.satuSehatStatus.isNotEmpty
                ? profile.satuSehatStatus
                : _user.satuSehatStatus,
            satuSehatSyncedAt: profile.satuSehatSyncedAt.isNotEmpty
                ? profile.satuSehatSyncedAt
                : _user.satuSehatSyncedAt,
            provinceCode: profile.provinceCode.isNotEmpty
                ? profile.provinceCode
                : _user.provinceCode,
            provinceName: profile.provinceName.isNotEmpty
                ? profile.provinceName
                : _user.provinceName,
            cityCode: profile.cityCode.isNotEmpty
                ? profile.cityCode
                : _user.cityCode,
            cityName: profile.cityName.isNotEmpty
                ? profile.cityName
                : _user.cityName,
            districtCode: profile.districtCode.isNotEmpty
                ? profile.districtCode
                : _user.districtCode,
            districtName: profile.districtName.isNotEmpty
                ? profile.districtName
                : _user.districtName,
            villageCode: profile.villageCode.isNotEmpty
                ? profile.villageCode
                : _user.villageCode,
            villageName: profile.villageName.isNotEmpty
                ? profile.villageName
                : _user.villageName,
            postalCode: profile.postalCode.isNotEmpty
                ? profile.postalCode
                : _user.postalCode,
          );
        });
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _profileSub?.cancel();
    super.dispose();
  }

  Future<void> _persistStatus(AdminUserModel updated) async {
    if (!Backend.useFirebase) return;
    await UserService.updatePenggunaStatus(updated);
    await ActivityService.log(
      title: updated.status == UserStatus.ditangguhkan
          ? 'Menangguhkan pengguna ${updated.name}'
          : 'Mengaktifkan kembali pengguna ${updated.name}',
      tag: 'Verifikasi',
      actor: 'Admin',
      actorUid: AuthService.uid ?? 'admin',
    );
    await _notifyUser(updated);
  }

  /// Beritahu pengguna tentang penangguhan / aktivasi kembali akunnya.
  /// Pengguna yang belum mendaftar tidak punya akun Auth → dilewati.
  Future<void> _notifyUser(AdminUserModel u) async {
    if (!Backend.useFirebase || !u.registered) return;
    final uid = u.fsDocId ?? u.id;
    if (uid.isEmpty) return;

    final suspended = u.status == UserStatus.ditangguhkan;
    await NotificationService.notifyUser(
      uid: uid,
      title: suspended ? 'Akun Ditangguhkan' : 'Akun Diaktifkan Kembali',
      description: suspended
          ? 'Akun Anda ditangguhkan oleh admin. Bebatasan fitur akan berlaku '
              'sampai akun diaktifkan kembali.'
          : 'Akun Anda telah diaktifkan kembali. Anda dapat menggunakan '
              'kembali seluruh fitur Skinora.',
      iconKey: suspended ? 'shield' : 'check',
      type: suspended
          ? NotificationType.patientSuspended
          : NotificationType.patientReactivated,
      route: NotificationPageRoute.penggunaShell,
      targetTab: NotificationTab.penggunaProfil,
      audienceRole: NotificationRole.pengguna,
      createdBy: AuthService.uid ?? '',
    ).catchError((_) {});
  }

  void _onTangguhkan() {
    AdminConfirmDialog.show(
      context,
      title: 'Tangguhkan Pengguna',
      message: 'Apakah Anda yakin ingin menangguhkan pengguna ini?',
      confirmLabel: 'Tangguhkan',
      confirmColor: const Color(0xFFEF4444),
      onConfirm: () async {
        final updatedUser = _user.copyWith(status: UserStatus.ditangguhkan);
        try {
          await _persistStatus(updatedUser);
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal memperbarui status: $e')),
          );
          return;
        }
        if (!mounted) return;
        Navigator.pop(context, updatedUser);
      },
    );
  }

  Future<void> _onAktifkanKembali() async {
    final updatedUser = _user.copyWith(status: UserStatus.aktif);
    try {
      await _persistStatus(updatedUser);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memperbarui status: $e')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.pop(context, updatedUser);
  }

  @override
  Widget build(BuildContext context) {
    final initialLetter = _user.name.isNotEmpty ? _user.name[0].toUpperCase() : 'U';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.pop(context, _user);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFCFCFD),
        body: SafeArea(
          child: Column(
            children: [
              // Header: Back Chevron + Title
              Padding(
                padding: const EdgeInsets.only(
                  left: 16.0,
                  right: 20.0,
                  top: 16.0,
                  bottom: 12.0,
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        LucideIcons.chevronLeft,
                        size: 22,
                        color: darkText,
                      ),
                      onPressed: () => Navigator.pop(context, _user),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Detail Pengguna',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: darkText,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
              ),

              // Main content
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20.0,
                    vertical: 8.0,
                  ),
                  children: [
                    // User Details Card
                    Container(
                      padding: const EdgeInsets.all(20.0),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xFFEEEEEE),
                          width: 1.0,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.02),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Top: Avatar + Name & Badge
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: const BoxDecoration(
                                  color: primaryMaroon,
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    initialLetter,
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _user.name,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.bold,
                                        color: darkText,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10.0,
                                            vertical: 3.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: _user.status ==
                                                    UserStatus.aktif
                                                ? const Color(0xFFFFD5C8)
                                                : const Color(0xFFFFEBD8),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            _user.status.label,
                                            style: TextStyle(
                                              fontSize: 11.0,
                                              fontWeight: FontWeight.bold,
                                              color: _user.status ==
                                                      UserStatus.aktif
                                                  ? const Color(0xFF9E2A3B)
                                                  : const Color(0xFFC2410C),
                                            ),
                                          ),
                                        ),
                                        if (_user.ihsNumber.trim().isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9.0,
                                              vertical: 3.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFDCFCE7),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  LucideIcons.circleCheck,
                                                  size: 12,
                                                  color: Color(0xFF15803D),
                                                ),
                                                SizedBox(width: 4),
                                                Text(
                                                  'Terdaftar SATUSEHAT',
                                                  style: TextStyle(
                                                    fontSize: 11.0,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF166534),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 20),
                          const Divider(color: Color(0xFFF1F2F4), height: 1),
                          const SizedBox(height: 16),

                          // Key-value rows
                          _buildInfoRow('Email', _user.email),
                          _buildInfoRow('Telepon', _user.phone),
                          _buildInfoRow('Alamat', _user.address, multiline: true),
                          _buildInfoRow('Tanggal Lahir', _user.birthDate),
                          _buildInfoRow('Jenis Kelamin', _user.gender),
                          _buildInfoRow(
                            'NIK',
                            _user.nik.isNotEmpty ? _user.nik : '-',
                          ),
                          _buildInfoRow(
                            'Nomor IHS SATUSEHAT',
                            _user.ihsNumber.trim().isNotEmpty
                                ? _user.ihsNumber.trim()
                                : 'Belum memiliki nomor IHS',
                          ),
                          _buildInfoRow(
                            'Status SATUSEHAT',
                            _user.ihsNumber.trim().isNotEmpty
                                ? 'Terintegrasi Penuh (Terdaftar SATUSEHAT)'
                                : (_user.satuSehatStatus == 'gagal'
                                    ? 'Sinkronisasi Tertunda'
                                    : 'Belum Terdaftar'),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Action Button
                    if (_user.status == UserStatus.aktif)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _onTangguhkan,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryMaroon,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Tangguhkan',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      )
                    else
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: _onAktifkanKembali,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryMaroon,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text(
                            'Aktifkan Kembali',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: AdminNavBottom(
          currentIndex: 2,
          onTap: (index) {
            Navigator.popUntil(context, (route) => route.isFirst);
            if (index != 2) {
              widget.onNavigateTab?.call(index);
            }
          },
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, {bool multiline = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7.0),
      child: Row(
        crossAxisAlignment:
            multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 13.5,
              color: subText,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: darkText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
