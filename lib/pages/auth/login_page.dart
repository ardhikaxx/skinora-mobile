import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../components/buttons/google_auth_button.dart';
import '../../components/dialogs/lengkapi_data_diri_dialog.dart';
import '../../models/user_profile.dart';
import '../../services/activity_service.dart';
import '../../services/auth_service.dart';
import '../../services/backend.dart';
import '../../services/login_preference_service.dart';
import '../../services/satusehat_service.dart';
import '../../services/user_service.dart';
import '../admin/admin_main_page.dart';
import '../dokter/dokter_main_page.dart';
import '../pengguna/pengguna_main_page.dart';
import 'forgot_password_page.dart';
import 'register_page.dart';
import 'register_dokter_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const Color primaryColor = Color(0xFFB23A48);
  static const Color darkTextColor = Color(0xFF321417);
  static const Color labelTextColor = Color(0xFF555555);
  static const Color borderColor = Color(0xFFE8E8E8);

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberMe = true;
  String? _errorMessage;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _restoreRememberedEmail();
    _restoreSessionIfNeeded();
  }

  /// Isi kolom email dari preferensi "Ingat saya" (fitur ini hanya menyimpan
  /// email — password tidak pernah disimpan).
  Future<void> _restoreRememberedEmail() async {
    try {
      final enabled = await LoginPreferenceService.isRememberEnabled();
      final remembered = await LoginPreferenceService.rememberedEmail();
      if (!mounted) return;
      setState(() {
        _rememberMe = enabled;
        if (remembered.isNotEmpty && _emailController.text.trim().isEmpty) {
          _emailController.text = remembered;
          _emailController.selection =
              TextSelection.collapsed(offset: remembered.length);
        }
      });
    } catch (e) {
      debugPrint('[LOGIN] gagal memuat "Ingat saya": $e');
    }
  }

  /// Simpan / lupakan email akun sesuai pilihan "Ingat saya".
  Future<void> _persistRememberChoice(String email) async {
    try {
      if (_rememberMe) {
        await LoginPreferenceService.remember(email);
      } else {
        await LoginPreferenceService.forget();
      }
    } catch (e) {
      debugPrint('[LOGIN] gagal menyimpan "Ingat saya": $e');
    }
  }

  /// Session persistence: bila pengguna sudah login, langsung diarahkan
  /// ke shell sesuai role tanpa mengubah tampilan halaman login.
  Future<void> _restoreSessionIfNeeded() async {
    if (!Backend.useFirebase) return;
    final user = AuthService.currentUser;
    if (user == null) return;
    try {
      final profile = await AuthService.loadProfile();
      if (!mounted) return;
      if (profile == null || !profile.canLogin) {
        await AuthService.signOut();
        return;
      }
      _routeToHome(profile.role);
    } catch (e) {
      debugPrint('[LOGIN] restoreSession gagal: $e');
      // Gagal baca profil — biarkan user di halaman login.
      try { await AuthService.signOut(); } catch (_) {}
    }
  }

  void _routeToHome(String role) {
    Widget home;
    switch (role) {
      case 'admin':
        home = const AdminMainPage();
      case 'dokter':
        home = const DokterMainPage();
      default:
        home = const PenggunaMainPage();
    }
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => home),
    );
  }

  /// Login Email & Password via Firebase Authentication.
  /// Role diambil dari `users/{uid}.role` — bukan dari tebakan string input.
  Future<void> _handleLogin() async {
    final input = _emailController.text.trim();
    final email = input.toLowerCase();
    final password = _passwordController.text;

    setState(() {
      _errorMessage = null;
    });

    if (input.isEmpty) {
      setState(() {
        _errorMessage = 'Silahkan masukkan email Anda';
      });
      return;
    }
    if (password.isEmpty) {
      setState(() {
        _errorMessage = 'Silahkan masukkan password Anda';
      });
      return;
    }

    if (!Backend.useFirebase) {
      setState(() {
        _errorMessage = 'Backend Firebase belum terkonfigurasi.';
      });
      return;
    }

    setState(() => _busy = true);

    // ── Tahap 1: Firebase Authentication ──
    try {
      await AuthService.signIn(email: email, password: password);
    } catch (e) {
      debugPrint('[LOGIN] signIn gagal: ${e.runtimeType} → $e');
      setState(() {
        _errorMessage = AuthService.describeAuthError(e);
        _busy = false;
      });
      return;
    }

    // ── Tahap 2: Baca profil dari Firestore ──
    UserProfile? profile;
    try {
      profile = await AuthService.loadProfile();
    } catch (e) {
      debugPrint('[LOGIN] loadProfile gagal: ${e.runtimeType} → $e');
      // Auth sudah berhasil tapi Firestore gagal — sign out agar konsisten.
      await AuthService.signOut();
      setState(() {
        _errorMessage = AuthService.describeAuthError(e);
        _busy = false;
      });
      return;
    }

    if (profile == null) {
      await AuthService.signOut();
      setState(() {
        _errorMessage = 'Akun tidak terdaftar. Silahkan daftar terlebih dahulu.';
        _busy = false;
      });
      return;
    }
    if (!profile.canLogin) {
      await AuthService.signOut();
      final statusLower = profile.status.trim().toLowerCase();
      setState(() {
        if (profile!.role == 'dokter') {
          if (statusLower == 'menunggu') {
            _errorMessage =
                'Akun dokter Anda sedang menunggu verifikasi oleh Admin Skinora. Silakan tunggu hingga akun diverifikasi sebelum masuk.';
          } else if (statusLower == 'ditolak') {
            _errorMessage =
                'Pendaftaran dokter Anda ditolak oleh admin. Silahkan hubungi administrator.';
          } else {
            _errorMessage =
                'Akun dokter Anda ditangguhkan. Hubungi administrator.';
          }
        } else {
          _errorMessage = 'Akun Anda ditangguhkan. Hubungi administrator.';
        }
        _busy = false;
      });

      if (profile.role == 'dokter' && statusLower == 'menunggu' && mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(LucideIcons.clock, color: Colors.orange, size: 24),
                SizedBox(width: 10),
                Text(
                  'Menunggu Verifikasi',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            content: const Text(
              'Akun dokter Anda saat ini masih dalam proses verifikasi oleh Admin Skinora.\n\nAnda belum dapat masuk ke aplikasi hingga akun Anda diverifikasi oleh administrator.',
              style: TextStyle(fontSize: 13.5, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Mengerti',
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return;
    }

    // ── Tahap 3: Log aktivitas (non-blocking — gagal tidak menghalangi login) ──
    try {
      await ActivityService.log(
        title: 'Login berhasil',
        tag: 'Login',
        actor: profile.name,
        actorUid: profile.uid,
      );
    } catch (e) {
      debugPrint('[LOGIN] ActivityService.log gagal (diabaikan): $e');
    }

    // ── Tahap 4: Simpan preferensi "Ingat saya" ──
    // Non-blocking: kegagalan menyimpan preferensi tidak menghalangi login.
    await _persistRememberChoice(email);

    // ── Tahap 4b: Sinkron otomatis SATUSEHAT bila pasien sudah punya NIK tapi belum ber-IHS ──
    if (profile.role == 'pengguna' &&
        profile.isPatientProfileComplete &&
        !profile.isSatuSehatSynced) {
      unawaited(SatuSehatService.tryAutoSyncProfile(profile));
    }

    // ── Tahap 5: Navigasi ke halaman sesuai role ──
    if (!mounted) return;
    _routeToHome(profile.role);
  }

  /// Login dengan Google untuk semua role (admin, dokter, pengguna).
  /// Membedakan role secara otomatis dari data Firestore / provisioning:
  /// - Admin: langsung ke AdminMainPage
  /// - Dokter: verifikasi status login (terverifikasi / menunggu / ditolak)
  /// - Pengguna: verifikasi kelengkapan profil; jika belum lengkap tampilkan modal template.
  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _errorMessage = null;
      _busy = true;
    });

    try {
      final credential = await AuthService.signInWithGoogle();
      if (credential == null || credential.user == null) {
        // Pengguna membatalkan dialog pemilihan akun Google
        if (mounted) setState(() => _busy = false);
        return;
      }

      final profile = await UserService.handleGoogleSignIn();

      // ── Tahap: Cek Hak Akses & Status Login ──
      if (!profile.canLogin) {
        await AuthService.signOut();
        final statusLower = profile.status.trim().toLowerCase();
        if (!mounted) return;
        setState(() {
          if (profile.role == 'dokter') {
            if (statusLower == 'menunggu') {
              _errorMessage =
                  'Akun dokter Anda sedang menunggu verifikasi oleh Admin Skinora. Silakan tunggu hingga akun diverifikasi sebelum masuk.';
            } else if (statusLower == 'ditolak') {
              _errorMessage =
                  'Pendaftaran dokter Anda ditolak oleh admin. Silahkan hubungi administrator.';
            } else {
              _errorMessage =
                  'Akun dokter Anda ditangguhkan. Hubungi administrator.';
            }
          } else {
            _errorMessage = 'Akun Anda ditangguhkan. Hubungi administrator.';
          }
          _busy = false;
        });

        if (profile.role == 'dokter' && statusLower == 'menunggu' && mounted) {
          await showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Row(
                children: [
                  Icon(LucideIcons.clock, color: Colors.orange, size: 24),
                  SizedBox(width: 10),
                  Text(
                    'Menunggu Verifikasi',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: const Text(
                'Akun dokter Anda saat ini masih dalam proses verifikasi oleh Admin Skinora.\n\nAnda belum dapat masuk ke aplikasi hingga akun Anda diverifikasi oleh administrator.',
                style: TextStyle(fontSize: 13.5, height: 1.4),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Mengerti',
                    style: TextStyle(
                      color: primaryColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          );
        }
        return;
      }

      // ── Tahap: Khusus Role Pengguna -> Cek Kelengkapan Data Diri ──
      UserProfile currentProfile = profile;
      if (profile.role == 'pengguna' && !profile.isPatientProfileComplete) {
        if (!mounted) return;
        setState(() => _busy = false);
        final updated = await LengkapiDataDiriDialog.show(
          context,
          profile: profile,
        );
        if (updated == null) {
          // Batal melengkapi data diri (sudah sign out di dalam dialog)
          return;
        }
        currentProfile = updated;
      }

      if (currentProfile.role == 'pengguna' &&
          currentProfile.isPatientProfileComplete &&
          !currentProfile.isSatuSehatSynced) {
        final syncOutcome = await SatuSehatService.tryAutoSyncProfile(
          currentProfile,
        );
        currentProfile = syncOutcome.profile;
      }

      // ── Tahap: Log Aktivitas ──
      try {
        await ActivityService.log(
          title: 'Login Google berhasil (${currentProfile.role})',
          tag: 'Login',
          actor: currentProfile.name,
          actorUid: currentProfile.uid,
        );
      } catch (e) {
        debugPrint('[LOGIN] ActivityService.log gagal (diabaikan): $e');
      }

      if (!mounted) return;
      _routeToHome(currentProfile.role);
    } catch (e) {
      debugPrint('[LOGIN] signInWithGoogle gagal: ${e.runtimeType} → $e');
      if (mounted) {
        setState(() {
          _errorMessage = AuthService.describeAuthError(e);
          _busy = false;
        });
      }
    }
  }

  void _handleForgotPassword() {
    setState(() {
      _errorMessage = null;
    });

    final currentEmail = _emailController.text.trim();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ForgotPasswordPage(
          initialEmail: currentEmail,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFCFCFD),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Logo Icon Box
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      color: primaryColor,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: primaryColor.withValues(alpha: 0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Center(
                      child: Icon(
                        LucideIcons.droplets,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Brand Title
                  const Text(
                    'Skinora',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      fontFamily: 'serif',
                      color: darkTextColor,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Subtitle
                  const Text(
                    'Kesehatan Kulit Digital',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF706D6E),
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Form Container Card
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 24,
                          spreadRadius: 2,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // EMAIL Label
                        const Text(
                          'EMAIL',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: labelTextColor,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // EMAIL / ROLE TextField
                        TextField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(
                            hintText: 'contoh@email.com',
                            hintStyle: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 14,
                            ),
                            prefixIcon: Center(
                              widthFactor: 2.0,
                              child: Icon(
                                LucideIcons.mail,
                                color: Colors.grey.shade500,
                                size: 16,
                              ),
                            ),
                            errorText: _errorMessage,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: borderColor, width: 1.2),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: primaryColor, width: 1.5),
                            ),
                            errorBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: Colors.redAccent, width: 1.2),
                            ),
                            focusedErrorBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // PASSWORD Label
                        const Text(
                          'PASSWORD',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: labelTextColor,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // PASSWORD TextField
                        TextField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            hintText: 'Masukkan password',
                            hintStyle: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 14,
                            ),
                            prefixIcon: Center(
                              widthFactor: 2.0,
                              child: Icon(
                                LucideIcons.lock,
                                color: Colors.grey.shade500,
                                size: 16,
                              ),
                            ),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                                color: Colors.grey.shade500,
                                size: 16,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: borderColor, width: 1.2),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: const BorderSide(color: primaryColor, width: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Ingat saya & Lupa password
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: Checkbox(
                                    value: _rememberMe,
                                    activeColor: primaryColor,
                                    side: BorderSide(
                                      color: Colors.grey.shade400,
                                      width: 1.5,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    onChanged: (val) {
                                      final enabled = val ?? false;
                                      setState(() {
                                        _rememberMe = enabled;
                                      });
                                      if (enabled) {
                                        // Langsung ingat email yang sedang
                                        // diketik (bila ada).
                                        final typed =
                                            _emailController.text.trim();
                                        if (typed.isNotEmpty) {
                                          LoginPreferenceService.remember(typed);
                                        } else {
                                          LoginPreferenceService
                                              .setRememberEnabled(true);
                                        }
                                      } else {
                                        LoginPreferenceService.forget();
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Ingat saya',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ],
                            ),
                            GestureDetector(
                              onTap: _handleForgotPassword,
                              child: const Text(
                                'Lupa password?',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: primaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),

                        // Tombol Masuk ->
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton(
                            onPressed: _busy ? null : _handleLogin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primaryColor,
                              foregroundColor: Colors.white,
                              elevation: 2,
                              shadowColor: primaryColor.withValues(alpha: 0.4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Masuk',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Icon(LucideIcons.arrowRight, size: 15),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Divider "atau masuk dengan"
                        Row(
                          children: [
                            const Expanded(
                              child: Divider(color: borderColor, thickness: 1),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                'atau masuk dengan',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ),
                            const Expanded(
                              child: Divider(color: borderColor, thickness: 1),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),

                        // Tombol Masuk dengan Google
                        GoogleAuthButton(
                          text: 'Masuk dengan Google',
                          busy: _busy,
                          onPressed: _busy ? null : _handleGoogleSignIn,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Belum punya akun? Daftar sekarang
                  GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const RegisterPage()),
                      );
                    },
                    child: Text.rich(
                      TextSpan(
                        text: 'Belum punya akun? ',
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                        ),
                        children: const [
                          TextSpan(
                            text: 'Daftar sekarang',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: primaryColor,
                            ),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Opsi 2: Card / Banner "Bergabung Sebagai Dokter Skinora"
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const RegisterDokterPage(),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDF2F4),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: primaryColor.withValues(alpha: 0.25),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: primaryColor.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons.stethoscope,
                                color: primaryColor,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Bergabung Sebagai Dokter Skinora',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.bold,
                                      color: darkTextColor,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Buka konsultasi online & bantu pasien kulit',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              LucideIcons.chevronRight,
                              color: primaryColor,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
