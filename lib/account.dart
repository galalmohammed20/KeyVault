import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'sync.dart';

/// Account identity only. No access to the local vault, encryption keys,
/// master password, backups, or stored account credentials.
class CloudProfile {
  final String email;
  final String? name;
  final bool emailVerified;
  const CloudProfile(this.email, this.emailVerified, {this.name});
}

class CloudConfig {
  final String apiKey, appId, messagingSenderId, projectId, googleClientId;
  const CloudConfig({
    this.apiKey = '',
    this.appId = '',
    this.messagingSenderId = '',
    this.projectId = '',
    this.googleClientId = '',
  });
  static const build = CloudConfig(
    apiKey: String.fromEnvironment('KV_FIREBASE_API_KEY'),
    appId: String.fromEnvironment('KV_FIREBASE_APP_ID'),
    messagingSenderId: String.fromEnvironment('KV_FIREBASE_SENDER_ID'),
    projectId: String.fromEnvironment('KV_FIREBASE_PROJECT_ID'),
    googleClientId: String.fromEnvironment('KV_GOOGLE_WEB_CLIENT_ID'),
  );
  bool get configured => [
    apiKey,
    appId,
    messagingSenderId,
    projectId,
  ].every((value) => value.trim().isNotEmpty);
  bool get googleConfigured =>
      configured && googleClientId.endsWith('.apps.googleusercontent.com');
}

abstract interface class AccountGateway {
  bool get configured;
  bool get googleConfigured;
  Future<CloudProfile?> open();
  Future<CloudProfile?> emailSignIn(String email, String password);
  Future<CloudProfile?> register(String email, String password);
  Future<CloudProfile?> googleSignIn();
  Future<void> sendVerification();
  Future<void> resetPassword(String email);
  Future<CloudProfile?> refresh();
  Future<void> signOut();
}

class FirebaseAccountGateway implements AccountGateway {
  final CloudConfig config;
  FirebaseAccountGateway({this.config = CloudConfig.build});
  FirebaseAuth? _auth;
  Future<void> _pending = Future<void>.value();
  // Leaving the account screen never blocks local access. A reopened screen
  // waits for any previous SDK operation rather than racing that operation.
  Future<T> _serial<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  bool _googleReady = false;
  @override
  bool get configured => config.configured;
  @override
  bool get googleConfigured => config.googleConfigured;
  CloudProfile? _profile(User? user) => user == null
      ? null
      : CloudProfile(
          user.email ?? '',
          user.emailVerified,
          name: user.displayName,
        );
  Future<FirebaseAuth> _initialize() async {
    if (!configured) throw StateError('Cloud account not configured');
    if (_auth != null) return _auth!;
    final app = Firebase.apps.isEmpty
        ? await Firebase.initializeApp(
            options: FirebaseOptions(
              apiKey: config.apiKey,
              appId: config.appId,
              messagingSenderId: config.messagingSenderId,
              projectId: config.projectId,
            ),
          )
        : Firebase.app();
    return _auth = FirebaseAuth.instanceFor(app: app);
  }

  /// Explicit sync only: obtain a verified Firebase identity and a fresh
  /// ID token. The master password and vault data never enter this gateway.
  Future<SyncIdentity> syncIdentity() => _serial(() async {
    final auth = await _initialize();
    final previous = await auth.authStateChanges().first;
    if (previous == null) throw const SyncFailure('signin');
    await previous.reload();
    final user = auth.currentUser;
    if (user == null ||
        user.uid != previous.uid ||
        !user.emailVerified ||
        user.email == null) {
      throw const SyncFailure('signin');
    }
    final token = await user.getIdToken(true);
    if (token == null || auth.currentUser?.uid != user.uid) {
      throw const SyncFailure('signin');
    }
    return SyncIdentity(config.projectId, user.uid, user.email!, token);
  });

  @override
  Future<CloudProfile?> open() => _serial(() async {
    final auth = await _initialize();
    return _profile(await auth.authStateChanges().first);
  });
  @override
  Future<CloudProfile?> emailSignIn(String email, String password) => _serial(
    () async => _profile(
      (await (await _initialize()).signInWithEmailAndPassword(
        email: email,
        password: password,
      )).user,
    ),
  );
  @override
  Future<CloudProfile?> register(String email, String password) => _serial(
    () async => _profile(
      (await (await _initialize()).createUserWithEmailAndPassword(
        email: email,
        password: password,
      )).user,
    ),
  );
  @override
  Future<CloudProfile?> googleSignIn() => _serial(() async {
    if (!googleConfigured) throw StateError('Google sign-in not configured');
    final auth = await _initialize();
    if (!_googleReady) {
      await GoogleSignIn.instance.initialize(
        serverClientId: config.googleClientId,
      );
      _googleReady = true;
    }
    final user = await GoogleSignIn.instance.authenticate();
    final idToken = user.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('No Google identity token');
    }
    return _profile(
      (await auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      )).user,
    );
  });
  @override
  Future<void> sendVerification() => _serial(() async {
    final user = (await _initialize()).currentUser;
    if (user == null) throw StateError('Sign in first');
    await user.sendEmailVerification();
  });
  @override
  Future<void> resetPassword(String email) => _serial(() async {
    try {
      await (await _initialize()).sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      // Never distinguish an unknown address from a successful request.
      if (error.code != 'user-not-found') rethrow;
    }
  });
  @override
  Future<CloudProfile?> refresh() => _serial(() async {
    final auth = await _initialize();
    await auth.currentUser?.reload();
    return _profile(auth.currentUser);
  });
  @override
  Future<void> signOut() => _serial(() async {
    await (await _initialize()).signOut();
    if (_googleReady) {
      // The Firebase session is signed out even if Google chooser cleanup fails.
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        /* no token logging */
      }
    }
  });
}
