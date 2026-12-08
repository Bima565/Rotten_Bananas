import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../core/password_hasher.dart';
import '../local/database_helper.dart';
import '../local/session_manager.dart';
import '../models/user_model.dart';

class GoogleLoginResult {
  final UserModel user;
  final bool needsPasswordSetup;

  GoogleLoginResult({
    required this.user,
    required this.needsPasswordSetup,
  });
}

class AuthService {
  FirebaseAuth? get _firebaseAuth {
    try {
      return FirebaseAuth.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFirestore? get _firestore {
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    serverClientId: '703192737059-nu1lrh1id87me0r1gckosuqp7edj4r2o.apps.googleusercontent.com',
    scopes: ['email', 'profile'],
  );

  // --- REGISTER (100% Firebase Authentication + Cloud Firestore) ---
  Future<UserModel> register({
    required String fullName,
    required String username,
    required String email,
    required String password,
    required List<int> favoriteGenreIds,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanUsername = username.trim().toLowerCase();

    // 1. Cek apakah username sudah ada di Cloud Firestore (koleksi users)
    if (_firestore != null) {
      final usernameCheck = await _firestore!
          .collection('users')
          .where('username', isEqualTo: cleanUsername)
          .limit(1)
          .get();

      if (usernameCheck.docs.isNotEmpty) {
        throw Exception('Username "$cleanUsername" sudah digunakan.');
      }
    }

    // 2. Buat akun di Firebase Authentication
    if (_firebaseAuth == null) {
      throw Exception('Firebase Auth belum terhubung.');
    }

    UserCredential credential;
    try {
      credential = await _firebaseAuth!.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        throw Exception('Email sudah terdaftar. Silakan gunakan email lain atau langsung masuk.');
      } else if (e.code == 'weak-password') {
        throw Exception('Password terlalu lemah. Minimal 6 karakter.');
      } else if (e.code == 'invalid-email') {
        throw Exception('Format email tidak valid.');
      } else {
        throw Exception(e.message ?? 'Registrasi gagal.');
      }
    }

    final uid = credential.user!.uid;
    await credential.user?.updateDisplayName(fullName);

    final now = DateTime.now().toIso8601String();
    final newUser = UserModel(
      uid: uid,
      fullName: fullName.trim(),
      username: cleanUsername,
      email: cleanEmail,
      passwordHash: password,
      favoriteGenres: favoriteGenreIds.join(','),
      createdAt: now,
      updatedAt: now,
    );

    // 3. Simpan data profil pengguna ke Cloud Firestore
    if (_firestore != null) {
      await _firestore!.collection('users').doc(uid).set(newUser.toFirestore());
    }

    // Setelah mendaftar, sign out agar pengguna masuk ke halaman login untuk masuk
    await _firebaseAuth!.signOut();

    return newUser;
  }

  // --- LOGIN (100% Firebase Authentication + Cloud Firestore) ---
  Future<UserModel> login({
    required String identifier,
    required String password,
  }) async {
    final cleanId = identifier.trim().toLowerCase();
    String targetEmail = cleanId;

    if (_firestore == null || _firebaseAuth == null) {
      throw Exception('Firebase belum siap.');
    }

    // Jika identifier adalah username (tidak ada '@'), cari emailnya di Cloud Firestore
    if (!cleanId.contains('@')) {
      final query = await _firestore!
          .collection('users')
          .where('username', isEqualTo: cleanId)
          .limit(1)
          .get();

      if (query.docs.isNotEmpty) {
        targetEmail = query.docs.first.data()['email'] as String? ?? cleanId;
      } else {
        throw Exception('Akun belum terdaftar. Silakan daftar terlebih dahulu.');
      }
    }

    // Login ke Firebase Auth dengan Email & Password
    UserCredential? credential;
    try {
      credential = await _firebaseAuth!.signInWithEmailAndPassword(
        email: targetEmail,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      // Jika Firebase Auth gagal, periksa apakah ada password baru di Cloud Firestore (dari Reset Password)
      final userQuery = await _firestore!
          .collection('users')
          .where('email', isEqualTo: targetEmail)
          .limit(1)
          .get();

      if (userQuery.docs.isNotEmpty) {
        final userData = userQuery.docs.first.data();
        final storedPassword = userData['password_hash'] as String?;
        if (storedPassword != null && storedPassword == password) {
          final uid = userQuery.docs.first.id;
          final user = UserModel.fromFirestore(userData, uid);
          await SessionManager.saveSession(
            userId: 1,
            username: user.username,
            email: user.email,
          );
          return user;
        } else {
          throw Exception('Password salah. Silakan periksa kembali kata sandi Anda.');
        }
      }

      if (e.code == 'user-not-found') {
        throw Exception('Akun belum terdaftar. Silakan daftar terlebih dahulu.');
      } else if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        throw Exception('Password salah. Silakan periksa kembali kata sandi Anda.');
      } else {
        throw Exception(e.message ?? 'Login gagal.');
      }
    }

    final uid = credential.user!.uid;

    // Ambil data profil dari Cloud Firestore
    UserModel? user;
    final doc = await _firestore!.collection('users').doc(uid).get();
    if (doc.exists && doc.data() != null) {
      user = UserModel.fromFirestore(doc.data()!, uid);
    }

    user ??= UserModel(
      uid: uid,
      fullName: credential.user!.displayName ?? cleanId,
      username: cleanId.contains('@') ? cleanId.split('@').first : cleanId,
      email: credential.user!.email ?? targetEmail,
      createdAt: DateTime.now().toIso8601String(),
      updatedAt: DateTime.now().toIso8601String(),
    );

    // Simpan status session aktif
    await SessionManager.saveSession(
      userId: 1,
      username: user.username,
      email: user.email,
    );

    return user;
  }

  // --- GOOGLE SIGN IN (100% Firebase Authentication + Cloud Firestore) ---
  Future<GoogleLoginResult?> signInWithGoogle() async {
    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      return null;
    }

    final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    if (_firebaseAuth == null) {
      throw Exception('Firebase Auth belum terhubung.');
    }

    final userCredential = await _firebaseAuth!.signInWithCredential(credential);
    final User? firebaseUser = userCredential.user;
    if (firebaseUser == null) return null;

    final uid = firebaseUser.uid;
    final email = firebaseUser.email ?? googleUser.email;
    final fullName = firebaseUser.displayName ?? googleUser.displayName ?? 'Google User';
    final username = email.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');

    // Cek apakah akun ini sudah punya password sah di Cloud Firestore
    bool needsPasswordSetup = true;
    UserModel? user;

    if (_firestore != null) {
      try {
        final doc = await _firestore!.collection('users').doc(uid).get();
        if (doc.exists && doc.data() != null) {
          final data = doc.data()!;
          final hasPass = data['has_password'] == true &&
              data['password_hash'] != null &&
              (data['password_hash'] as String).isNotEmpty;
          if (hasPass) {
            needsPasswordSetup = false;
            user = UserModel.fromFirestore(data, uid);
            await SessionManager.saveSession(
              userId: 1,
              username: user.username,
              email: user.email,
            );
          }
        }
      } catch (_) {}
    }

    // PENTING: User baru jangan disimpan ke Firestore/Session dulu!
    user ??= UserModel(
      uid: uid,
      fullName: fullName,
      username: username,
      email: email,
      bio: 'Pengguna Rotten Bananas via Google.',
      avatarPath: firebaseUser.photoURL ?? googleUser.photoUrl,
      favoriteGenres: '',
      createdAt: DateTime.now().toIso8601String(),
      updatedAt: DateTime.now().toIso8601String(),
    );

    return GoogleLoginResult(
      user: user,
      needsPasswordSetup: needsPasswordSetup,
    );
  }

  // --- AMBIL USER AKTIF DARI FIREBASE / LOCAL SESSION ---
  Future<UserModel?> getCurrentUser() async {
    final currentFirebaseUser = _firebaseAuth?.currentUser;
    if (currentFirebaseUser != null) {
      if (_firestore != null) {
        try {
          final doc = await _firestore!.collection('users').doc(currentFirebaseUser.uid).get();
          if (doc.exists && doc.data() != null) {
            return UserModel.fromFirestore(doc.data()!, currentFirebaseUser.uid);
          }
        } catch (_) {}
      }

      return UserModel(
        uid: currentFirebaseUser.uid,
        fullName: currentFirebaseUser.displayName ?? 'User',
        username: (currentFirebaseUser.email ?? 'user').split('@').first,
        email: currentFirebaseUser.email ?? '',
        avatarPath: currentFirebaseUser.photoURL,
        createdAt: DateTime.now().toIso8601String(),
        updatedAt: DateTime.now().toIso8601String(),
      );
    }

    // Jika Firebase currentUser null, periksa sesi aktif di SessionManager
    final isLoggedIn = await SessionManager.isLoggedIn();
    if (isLoggedIn && _firestore != null) {
      try {
        final email = await SessionManager.getActiveEmail();
        final username = await SessionManager.getActiveUsername();
        if (email != null && email.isNotEmpty) {
          final query = await _firestore!
              .collection('users')
              .where('email', isEqualTo: email)
              .limit(1)
              .get();
          if (query.docs.isNotEmpty) {
            return UserModel.fromFirestore(
                query.docs.first.data(), query.docs.first.id);
          }
        } else if (username != null && username.isNotEmpty) {
          final query = await _firestore!
              .collection('users')
              .where('username', isEqualTo: username)
              .limit(1)
              .get();
          if (query.docs.isNotEmpty) {
            return UserModel.fromFirestore(
                query.docs.first.data(), query.docs.first.id);
          }
        }
      } catch (_) {}
    }

    return null;
  }

  Future<void> logout() async {
    try {
      await _firebaseAuth?.signOut();
      await _googleSignIn.signOut();
    } catch (_) {}
    await SessionManager.clearSession();
  }

  /// Cek apakah akun saat ini sudah memiliki password
  Future<bool> userHasPassword() async {
    final user = _firebaseAuth?.currentUser;
    if (user == null) return false;

    final hasPasswordProvider =
        user.providerData.any((p) => p.providerId == 'password');
    if (hasPasswordProvider) return true;

    if (_firestore != null) {
      try {
        final doc =
            await _firestore!.collection('users').doc(user.uid).get();
        if (doc.exists && doc.data() != null) {
          if (doc.data()!['has_password'] == true) return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Pasang / perbarui password (link Google ke Native Email & Password)
  Future<void> setAccountPassword(
    String newPassword, {
    String? currentPassword,
    List<int>? favoriteGenreIds,
  }) async {
    final user = _firebaseAuth?.currentUser;
    if (user == null || user.email == null) {
      throw Exception('Pengguna tidak sedang login.');
    }

    if (currentPassword != null && currentPassword.isNotEmpty) {
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      );
      await user.reauthenticateWithCredential(credential);
    }

    final hasPasswordProvider =
        user.providerData.any((p) => p.providerId == 'password');

    if (hasPasswordProvider) {
      await user.updatePassword(newPassword);
    } else {
      final credential = EmailAuthProvider.credential(
        email: user.email!,
        password: newPassword,
      );
      try {
        await user.linkWithCredential(credential);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'provider-already-linked' ||
            e.code == 'credential-already-in-use') {
          await user.updatePassword(newPassword);
        } else {
          rethrow;
        }
      }
    }

    try {
      await user.reload();
    } catch (_) {}

    if (_firestore != null) {
      try {
        final docRef = _firestore!.collection('users').doc(user.uid);
        final doc = await docRef.get();
        if (!doc.exists) {
          final email = user.email ?? '';
          final username = email.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
          final now = DateTime.now().toIso8601String();
          final newUser = UserModel(
            uid: user.uid,
            fullName: user.displayName ?? 'Google User',
            username: username,
            email: email,
            passwordHash: newPassword,
            bio: 'Pengguna Rotten Bananas via Google.',
            avatarPath: user.photoURL,
            favoriteGenres: favoriteGenreIds?.join(',') ?? '',
            createdAt: now,
            updatedAt: now,
          );
          await docRef.set(newUser.toFirestore());
        } else {
          final updateData = <String, dynamic>{
            'has_password': true,
            'password_hash': newPassword,
            'updated_at': FieldValue.serverTimestamp(),
          };
          if (favoriteGenreIds != null && favoriteGenreIds.isNotEmpty) {
            updateData['favorite_genres'] = favoriteGenreIds.join(',');
          }
          await docRef.set(
            updateData,
            SetOptions(merge: true),
          );
        }
      } catch (_) {}
    }

    // Simpan session aktif pengguna
    final email = user.email ?? '';
    final username = email.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_');
    await SessionManager.saveSession(
      userId: 1,
      username: username,
      email: email,
    );
  }

  /// Batalkan proses registrasi akun Google jika dibatalkan pada modal buat password
  Future<void> cancelGoogleRegistration([String? uid]) async {
    final user = _firebaseAuth?.currentUser;
    final targetUid = uid ?? user?.uid;

    if (targetUid != null && _firestore != null) {
      try {
        final doc = await _firestore!.collection('users').doc(targetUid).get();
        if (doc.exists) {
          final data = doc.data();
          if (data == null ||
              data['has_password'] != true ||
              data['password_hash'] == null ||
              (data['password_hash'] as String).isEmpty) {
            await _firestore!.collection('users').doc(targetUid).delete();
          }
        }
      } catch (_) {}
    }

    if (user != null) {
      try {
        await user.delete();
      } catch (_) {
        await _firebaseAuth?.signOut();
      }
    } else {
      await _firebaseAuth?.signOut();
    }

    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    await SessionManager.clearSession();
  }

  /// Kirim link reset password resmi Firebase ke email
  Future<void> sendPasswordResetEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    await _firebaseAuth?.sendPasswordResetEmail(email: cleanEmail);
  }

  /// Update data profil pengguna di Firebase Auth, Firestore, dan Session
  Future<void> updateUserProfile({
    required String fullName,
    required String username,
    required String bio,
    required String favoriteGenres,
    String? avatarPath,
  }) async {
    final user = _firebaseAuth?.currentUser;
    final cleanUsername = username.trim().toLowerCase();

    if (user != null) {
      try {
        await user.updateDisplayName(fullName.trim());
      } catch (_) {}

      if (_firestore != null) {
        try {
          final data = <String, dynamic>{
            'full_name': fullName.trim(),
            'username': cleanUsername,
            'bio': bio.trim(),
            'favorite_genres': favoriteGenres,
            'updated_at': DateTime.now().toIso8601String(),
          };
          if (avatarPath != null) {
            data['avatar_path'] = avatarPath;
          }
          await _firestore!.collection('users').doc(user.uid).set(
            data,
            SetOptions(merge: true),
          );
        } catch (_) {}
      }
    }

    final currentEmail = await SessionManager.getActiveEmail() ?? user?.email ?? '';
    await SessionManager.saveSession(
      userId: 1,
      username: cleanUsername,
      email: currentEmail,
    );
  }

  /// Verifikasi kata sandi lama sebelum mengubah ke kata sandi baru
  Future<void> changeAccountPassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final user = _firebaseAuth?.currentUser;
    bool verified = false;
    bool canUpdateFirebaseAuth = false;
    bool hasAnyStoredPassword = false;
    String? firestoreDocId;

    // 1. Cek via Firebase Auth jika user memiliki provider email/password
    if (user != null && user.email != null) {
      final hasPasswordProvider =
          user.providerData.any((p) => p.providerId == 'password');
      if (hasPasswordProvider) {
        hasAnyStoredPassword = true;
        try {
          final credential = EmailAuthProvider.credential(
            email: user.email!,
            password: currentPassword,
          );
          await user.reauthenticateWithCredential(credential);
          verified = true;
          canUpdateFirebaseAuth = true;
        } on FirebaseAuthException catch (_) {
          // Lanjut cek Firestore / SQLite (misal pasca reset OTP atau offline)
        }
      }
    }

    // 2. Cek Cloud Firestore jika belum terverifikasi
    if (_firestore != null && cleanEmail.isNotEmpty) {
      try {
        Map<String, dynamic>? data;
        if (user != null) {
          final doc = await _firestore!.collection('users').doc(user.uid).get();
          if (doc.exists && doc.data() != null) {
            firestoreDocId = doc.id;
            data = doc.data();
          }
        }
        if (data == null) {
          final query = await _firestore!
              .collection('users')
              .where('email', isEqualTo: cleanEmail)
              .limit(1)
              .get();
          if (query.docs.isNotEmpty) {
            firestoreDocId = query.docs.first.id;
            data = query.docs.first.data();
          }
        }

        if (!verified && data != null) {
          final stored = data['password_hash'] as String? ?? '';
          if (stored.isNotEmpty) {
            hasAnyStoredPassword = true;
            if (stored == currentPassword ||
                PasswordHasher.verify(currentPassword, stored)) {
              verified = true;
            }
          }
        }
      } catch (_) {}
    }

    // 3. Cek SQLite lokal jika belum terverifikasi
    if (!verified && cleanEmail.isNotEmpty) {
      final localUser = await DatabaseHelper.instance.getUserByEmail(cleanEmail);
      if (localUser != null && localUser.passwordHash.isNotEmpty) {
        hasAnyStoredPassword = true;
        if (PasswordHasher.verify(currentPassword, localUser.passwordHash) ||
            localUser.passwordHash == currentPassword) {
          verified = true;
        }
      }
    }

    // Jika tidak ada password tersimpan sama sekali (misal akun demo lokal awal), izinkan selama terisi
    if (!verified && hasAnyStoredPassword) {
      throw Exception('Kata sandi lama salah.');
    }

    // 4. Perbarui di Firebase Auth jika tersedia
    if (user != null && user.email != null) {
      try {
        if (canUpdateFirebaseAuth) {
          await user.updatePassword(newPassword);
        } else if (!user.providerData.any((p) => p.providerId == 'password')) {
          final cred = EmailAuthProvider.credential(
            email: user.email!,
            password: newPassword,
          );
          await user.linkWithCredential(cred);
        }
      } catch (_) {}
    }

    // 5. Perbarui di Cloud Firestore
    if (_firestore != null) {
      try {
        final targetId = user?.uid ?? firestoreDocId;
        if (targetId != null) {
          await _firestore!.collection('users').doc(targetId).set({
            'has_password': true,
            'password_hash': newPassword,
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (_) {}
    }

    // 6. Simpan hash baru ke SQLite lokal
    if (cleanEmail.isNotEmpty) {
      await DatabaseHelper.instance.updateUserPassword(
        email: cleanEmail,
        passwordHash: PasswordHasher.hash(newPassword),
      );
    }
  }
}
