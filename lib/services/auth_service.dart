import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/user_profile.dart';
import 'backend.dart';
import 'user_service.dart';

/// Firebase Authentication (Email & Password) sebagai satu-satunya
/// sistem autentikasi. UID Auth adalah identitas utama user.
class AuthService {
  AuthService._();

  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static bool get isSignedIn => Backend.useAuth && _auth.currentUser != null;

  static String? get uid => Backend.useAuth ? _auth.currentUser?.uid : null;

  static User? get currentUser => Backend.useAuth ? _auth.currentUser : null;

  /// Session persistence + auth state source of truth.
  static Stream<User?> get authStateChanges => Backend.useAuth
      ? _auth.authStateChanges()
      : const Stream<User?>.empty();

  static Future<UserCredential> signIn({
    required String email,
    required String password,
  }) {
    return _auth.signInWithEmailAndPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
  }

  /// Handler mock Google Sign-In untuk testing / offline environment.
  static Future<UserCredential?> Function()? mockGoogleSignInHandler;

  static Future<UserCredential> Function({
    required String name,
    required String email,
    required String phone,
    required String password,
    String? birthDate,
    String? gender,
    String? nik,
    String? address,
  })? mockRegisterHandler;

  /// Web Client ID (`client_type: 3`) dari `android/app/google-services.json`.
  /// Diberikan secara eksplisit ke `GoogleSignIn.instance.initialize` agar
  /// Android Credential Manager selalu memiliki `serverClientId` walaupun
  /// plugin Gradle google-services tidak terpasang.
  static const String googleWebClientId =
      '1018258328928-c5ji7q8d3siho7b240houcrl968tfhc3.apps.googleusercontent.com';

  static bool _googleSignInInitialized = false;
  static Future<void>? _googleSignInInitFuture;

  static Future<void> _ensureGoogleSignInInitialized() {
    if (_googleSignInInitialized) return Future<void>.value();
    final inFlight = _googleSignInInitFuture;
    if (inFlight != null) return inFlight;

    final future = () async {
      try {
        await GoogleSignIn.instance.initialize(
          serverClientId: googleWebClientId,
        );
        _googleSignInInitialized = true;
      } finally {
        _googleSignInInitFuture = null;
      }
    }();
    _googleSignInInitFuture = future;
    return future;
  }

  static Future<UserCredential?> _signInWithGoogleProviderFallback() async {
    try {
      final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
      return await _auth.signInWithProvider(provider);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'web-context-canceled' ||
          e.code == 'popup-closed-by-user' ||
          e.code == 'canceled') {
        return null;
      }
      rethrow;
    }
  }

  /// Autentikasi Google untuk semua role.
  /// Mendukung browser/web, mobile Android/iOS, serta mock testing handler.
  static Future<UserCredential?> signInWithGoogle() async {
    if (mockGoogleSignInHandler != null) {
      return await mockGoogleSignInHandler!();
    }
    if (!Backend.useAuth) {
      throw const FormatException('Firebase Auth belum aktif');
    }

    try {
      if (kIsWeb) {
        final GoogleAuthProvider googleProvider = GoogleAuthProvider()
          ..setCustomParameters({'prompt': 'select_account'});
        return await _auth.signInWithPopup(googleProvider);
      } else {
        await _ensureGoogleSignInInitialized();
        final GoogleSignInAccount googleUser =
            await GoogleSignIn.instance.authenticate();
        final String? idToken = googleUser.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw FirebaseAuthException(
            code: 'invalid-credential',
            message: 'Token Google Sign-In tidak tersedia.',
          );
        }
        final OAuthCredential credential = GoogleAuthProvider.credential(
          idToken: idToken,
        );
        return await _auth.signInWithCredential(credential);
      }
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      debugPrint('[AUTH] GoogleSignInException: ${e.code} → ${e.description}');
      // Fallback ke OAuth provider Firebase bila Credential Manager bermasalah
      // (mis. belum ada akun Google di emulator / layanan Play terbatas).
      try {
        return await _signInWithGoogleProviderFallback();
      } catch (inner) {
        debugPrint('[AUTH] fallback signInWithProvider gagal: $inner');
        rethrow;
      }
    } catch (e) {
      debugPrint('[AUTH] signInWithGoogle error: $e');
      try {
        return await _signInWithGoogleProviderFallback();
      } catch (inner) {
        debugPrint('[AUTH] fallback signInWithProvider gagal: $inner');
        rethrow;
      }
    }
  }

  /// Membuat akun Auth + dokumen profile.
  /// - Register untuk pengguna, serta dokter dan admin yang di-provision admin.
  /// - Provision role `dokter` / `admin` → diwariskan saat email cocok.
  /// - Selain itu role = 'pengguna'.
  ///
  /// Catatan: cek provision dilakukan SETELAH Auth account dibuat
  /// (rules hanya mengizinkan read provision bila sudah signed in).
  static Future<UserCredential> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    String? birthDate,
    String? gender,
    String? nik,
    String? address,
  }) async {
    if (mockRegisterHandler != null) {
      await UserService.createProfileOnRegister(
        uid: 'mock_user_uid',
        email: email.trim().toLowerCase(),
        name: name,
        phone: phone,
        birthDate: birthDate,
        gender: gender,
        nik: nik,
        address: address,
      );
      return await mockRegisterHandler!(
        name: name,
        email: email,
        phone: phone,
        password: password,
        birthDate: birthDate,
        gender: gender,
        nik: nik,
        address: address,
      );
    }
    // Email selalu lowercase agar cocok dengan doc ID provision
    // `provisioned_accounts/{token.email}` di Security Rules.
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
    final uid = credential.user!.uid;
    try {
      final blockReason = await UserService.registerBlockReason(
        email.trim().toLowerCase(),
      );
      if (blockReason != null) {
        await credential.user?.delete();
        throw FirebaseAuthException(
          code: 'register-not-allowed',
          message: blockReason,
        );
      }
      await UserService.createProfileOnRegister(
        uid: uid,
        email: email.trim().toLowerCase(),
        name: name,
        phone: phone,
        birthDate: birthDate,
        gender: gender,
        nik: nik,
        address: address,
      );
    } catch (_) {
      // Bersihkan Auth account bila profile gagal dibuat (tidak orphan).
      try {
        await credential.user?.delete();
      } catch (_) {
        // ignore: best-effort cleanup
      }
      rethrow;
    }
    return credential;
  }

  /// Pendaftaran mandiri dokter Skinora.
  /// Membuat akun Firebase Auth, lalu menyimpan dokumen `users/{uid}` dengan
  /// role = 'dokter' dan status = 'menunggu'.
  static Future<UserCredential> registerDoctor({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String specialization,
    required String str,
    required String experience,
    required String address,
    String bio = '',
  }) async {
    if (!Backend.useAuth) {
      throw const FormatException('Firebase Auth belum aktif');
    }
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
    final uid = credential.user!.uid;
    try {
      final blockReason = await UserService.registerBlockReason(
        email.trim().toLowerCase(),
      );
      if (blockReason != null) {
        await credential.user?.delete();
        throw FirebaseAuthException(
          code: 'register-not-allowed',
          message: blockReason,
        );
      }
      await UserService.createDoctorProfileOnRegister(
        uid: uid,
        email: email.trim().toLowerCase(),
        name: name,
        phone: phone,
        specialization: specialization,
        str: str,
        experience: experience,
        address: address,
        bio: bio,
      );
    } catch (_) {
      try {
        await credential.user?.delete();
      } catch (_) {
        // ignore: best-effort cleanup
      }
      rethrow;
    }
    return credential;
  }

  static Future<void> signOut() async {
    if (!Backend.useAuth) return;
    await _auth.signOut();
    if (!kIsWeb && _googleSignInInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Best-effort agar pemilihan akun Google berikutnya selalu bersih.
      }
    }
  }

  static Future<void> sendPasswordReset(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (!Backend.useAuth) {
      throw const FormatException('Firebase Auth belum aktif.');
    }
    try {
      await _auth.setLanguageCode('id');
    } catch (_) {
      // Best-effort pada platform yang belum mendukung setLanguageCode
    }
    return _auth.sendPasswordResetEmail(email: cleanEmail);
  }

  /// Pesan error khusus reset kata sandi dalam Bahasa Indonesia yang ramah.
  static String describePasswordResetError(Object error) {
    debugPrint('AuthService.describePasswordResetError: ${error.runtimeType} → $error');
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'Format alamat email tidak valid.';
        case 'user-not-found':
          return 'Akun dengan email ini tidak ditemukan.';
        case 'user-disabled':
          return 'Akun Anda telah dinonaktifkan oleh administrator.';
        case 'too-many-requests':
          return 'Terlalu banyak permintaan reset kata sandi. Silakan tunggu beberapa saat.';
        case 'network-request-failed':
          return 'Koneksi gagal. Periksa jaringan internet Anda.';
        case 'missing-email':
          return 'Silakan masukkan alamat email Anda.';
        case 'operation-not-allowed':
          return 'Metode reset kata sandi belum diaktifkan di Firebase Console.';
        default:
          debugPrint('Unhandled reset password error code: ${error.code}');
          return error.message ?? 'Gagal mengirim email reset kata sandi.';
      }
    }
    if (error is FormatException) {
      return error.message;
    }
    return 'Terjadi kesalahan. Silakan coba lagi.';
  }

  static Future<UserProfile?> loadProfile() async {
    final u = uid;
    if (u == null) {
      if (!Backend.useFirebase) {
        return UserService.loadByUid('');
      }
      return null;
    }
    return UserService.loadByUid(u);
  }

  /// Pesan error Indonesia memakai slot `_errorMessage` login / snackbar
  /// register yang sudah ada di UI.
  static String describeAuthError(Object error) {
    debugPrint('AuthService.describeAuthError: ${error.runtimeType} → $error');

    // FirebaseAuthException extends FirebaseException, jadi cek spesifik dulu.
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'invalid-email':
          return 'Format email tidak valid.';
        case 'user-disabled':
          return 'Akun Anda telah dinonaktifkan.';
        case 'user-not-found':
        case 'no-user-record':
          return 'Akun tidak ditemukan. Silahkan daftar terlebih dahulu.';
        case 'wrong-password':
        case 'invalid-credential':
        case 'invalid-argument':
        case 'INVALID_LOGIN_CREDENTIALS':
          return 'Email atau password salah.';
        case 'email-already-in-use':
          return 'Email sudah terdaftar. Silahkan gunakan menu Masuk.';
        case 'weak-password':
          return 'Password minimal 6 karakter.';
        case 'too-many-requests':
          return 'Terlalu banyak percobaan. Coba lagi nanti.';
        case 'network-request-failed':
          return 'Koneksi gagal. Periksa jaringan Anda.';
        case 'operation-not-allowed':
          return 'Metode login ini belum diaktifkan di Firebase Console.';
        case 'account-exists-with-different-credential':
          return 'Email ini sudah terdaftar dengan metode masuk lain.';
        case 'web-context-canceled':
        case 'popup-closed-by-user':
        case 'canceled':
          return 'Login Google dibatalkan.';
        case 'register-not-allowed':
          return error.message ?? 'Pendaftaran tidak diizinkan untuk email ini.';
        case 'configuration-not-found':
          return 'Konfigurasi Firebase belum lengkap.';
        case 'channel-error':
          return 'Koneksi ke server gagal. Periksa jaringan Anda.';
        default:
          debugPrint('Unhandled FirebaseAuthException code: ${error.code}');
          return 'Email atau password salah.';
      }
    }

    if (error is GoogleSignInException) {
      final desc = (error.description ?? '').toLowerCase();
      switch (error.code) {
        case GoogleSignInExceptionCode.canceled:
          return 'Login Google dibatalkan.';
        case GoogleSignInExceptionCode.interrupted:
          return 'Proses login Google terputus. Silakan coba lagi.';
        case GoogleSignInExceptionCode.uiUnavailable:
          return 'Dialog akun Google tidak tersedia di perangkat ini.';
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return 'Konfigurasi Google Sign-In bermasalah. Pastikan Google Play Services aktif dan diperbarui.';
        case GoogleSignInExceptionCode.unknownError:
          if (desc.contains('no credential')) {
            return 'Belum ada akun Google aktif di perangkat. Tambahkan akun Google di pengaturan lalu coba lagi.';
          }
          return 'Gagal masuk dengan Google. Pastikan koneksi internet & layanan Google Play aktif.';
        default:
          return 'Gagal masuk dengan Google. Silakan coba lagi.';
      }
    }

    // FirebaseException (Firestore, dll) — bukan Auth error.
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'Akses ditolak. Hubungi administrator.';
        case 'unavailable':
          return 'Server sedang tidak tersedia. Coba lagi nanti.';
        case 'not-found':
          return 'Data profil tidak ditemukan.';
        case 'network-request-failed':
          return 'Koneksi gagal. Periksa jaringan Anda.';
        default:
          debugPrint('Unhandled FirebaseException code: ${error.code}');
          return 'Terjadi kesalahan koneksi. Silahkan coba lagi.';
      }
    }

    debugPrint('Non-Firebase error: ${error.runtimeType} → $error');
    return 'Terjadi kesalahan. Silahkan coba lagi.';
  }
}
