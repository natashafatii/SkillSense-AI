import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'android_link_policy.dart';
import 'native_oauth_attempt.dart';
import 'auth_service_interface.dart';
import 'clerk_config_stub.dart' if (dart.library.io) 'clerk_config_native.dart';

/// Factory called by the conditional import in `auth_service.dart`.
AuthServiceInterface createAuthService() => AuthServiceNative();

/// Native (iOS / Android) auth service backed by clerk_flutter / clerk_auth.
///
/// Behaviour is identical to the original static `AuthService` class that
/// was here before the platform split — only the shape changed (instance
/// methods implementing [AuthServiceInterface]).
class AuthServiceNative
    implements
        AuthServiceInterface,
        GoogleOAuthService,
        GoogleSignInService,
        NativeOAuthCallbackService,
        NativeOAuthRecoveryService,
        GoogleEmailVerification,
        EmailVerificationService {
  @override
  bool? isEmailVerified(String email) {
    if (!isSignedIn || email.trim().isEmpty) return null;
    for (final address
        in _auth?.client.user?.emailAddresses ?? <clerk.Email>[]) {
      if (address.emailAddress.toLowerCase() == email.trim().toLowerCase()) {
        return address.verification == null ? null : address.isVerified;
      }
    }
    return null;
  }

  @override
  bool isGoogleEmailVerified(String email) =>
      _auth?.client.user?.externalAccounts?.any(
        (account) =>
            const {'google', 'oauth_google'}.contains(account.provider) &&
            account.isVerified &&
            account.emailAddress.toLowerCase() == email.trim().toLowerCase(),
      ) ??
      false;
  clerk.Auth? _auth;
  final StreamController<bool> _authStreamController =
      StreamController<bool>.broadcast();

  @override
  late Future<void> Function(String token) sessionValidator;

  Future<void> _validateCompletedSession() async {
    if (_requireAuth.client.user == null ||
        _requireAuth.client.activeSession?.isActive != true) {
      throw StateError('Sign-in has not completed.');
    }
    final token = await _requireAuth.sessionToken();
    await sessionValidator(token.jwt);
    _authStreamController.add(true);
  }

  @override
  Future<void> initialize(String publishableKey) async {
    final config = createClerkAuthConfig(publishableKey: publishableKey);
    _auth = clerk.Auth(config: config);
    await _auth!.initialize();
    final prefs = await SharedPreferences.getInstance();
    try {
      final saved = prefs.getString(_attemptKey);
      if (saved != null) {
        final attempt = NativeOAuthAttempt.decode(saved);
        if (attempt.validAt(DateTime.now()) && !isSignedIn) _attempt = attempt;
      }
    } catch (_) {
      // Corrupt/old attempts cannot authorize a callback.
    }
    if (_attempt == null) await prefs.remove(_attemptKey);

    // Seed the initial auth state.
    _authStreamController.add(isSignedIn);
  }

  clerk.Auth get _requireAuth {
    final auth = _auth;
    if (auth == null) {
      throw StateError(
        'AuthServiceNative has not been initialised. '
        'Call initialize() first.',
      );
    }
    return auth;
  }

  @override
  Future<SignInResult> login(String email, String password) async {
    await _clearAttempt();
    await _requireAuth.attemptSignIn(
      strategy: clerk.Strategy.password,
      identifier: email,
      password: password,
    );

    if (_requireAuth.client.user == null) {
      if (_requireAuth.signIn?.needsSecondFactor == true ||
          _requireAuth.signIn?.needsClientTrust == true) {
        await _requireAuth.attemptSignIn(strategy: clerk.Strategy.emailCode);
        return const SignInResult.verificationRequired();
      }
      throw StateError('Sign-in has not completed.');
    }
    await _validateCompletedSession();
    return const SignInResult.complete();
  }

  @override
  Future<void> verifySignInCode(String code) async {
    await _requireAuth.attemptSignIn(
      strategy: clerk.Strategy.emailCode,
      code: code,
    );
    await _validateCompletedSession();
  }

  @override
  Future<void> resendSignInCode() async {
    await _requireAuth.attemptSignIn(strategy: clerk.Strategy.emailCode);
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    await _clearAttempt();
    await _requireAuth.attemptSignIn(
      strategy: clerk.Strategy.resetPasswordEmailCode,
      identifier: email,
    );
  }

  @override
  Future<SignInResult> resetPassword({
    required String code,
    required String newPassword,
  }) async {
    await _requireAuth.attemptSignIn(
      strategy: clerk.Strategy.resetPasswordEmailCode,
      code: code,
      password: newPassword,
    );
    if (_requireAuth.client.user == null &&
        (_requireAuth.signIn?.needsSecondFactor == true ||
            _requireAuth.signIn?.needsClientTrust == true)) {
      await _requireAuth.attemptSignIn(strategy: clerk.Strategy.emailCode);
      return const SignInResult.verificationRequired();
    }
    await _validateCompletedSession();
    return const SignInResult.complete();
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? companyName,
    required String role,
  }) async {
    await _clearAttempt();
    final metadata = <String, dynamic>{'role': role};
    if (companyName != null && companyName.trim().isNotEmpty) {
      metadata['company_name'] = companyName.trim();
    }
    try {
      await _requireAuth.attemptSignUp(
        strategy: clerk.Strategy.emailCode,
        emailAddress: email,
        password: password,
        passwordConfirmation: password,
        firstName: firstName,
        lastName: lastName,
        metadata: metadata,
      );
    } on clerk.ClerkError catch (error) {
      if (error.errors?.errors?.any(
            (item) => item.code == BreachedPasswordException.clerkCode,
          ) ??
          false) {
        throw const BreachedPasswordException();
      }
      rethrow;
    }
    // email code and call verifySignUpCode().
  }

  @override
  Future<void> resendSignUpCode() async {
    await _requireAuth.attemptSignUp(strategy: clerk.Strategy.emailCode);
  }

  @override
  Future<void> verifySignUpCode(String code) async {
    await _requireAuth.attemptSignUp(
      strategy: clerk.Strategy.emailCode,
      code: code,
    );
    await _validateCompletedSession();
  }

  @override
  Future<void> signOut() async {
    await _clearAttempt();
    await _requireAuth.signOut();
    _authStreamController.add(false);
  }

  @override
  Future<String?> getSessionToken() async {
    try {
      final tokenObj = await _requireAuth.sessionToken();
      return tokenObj.jwt;
    } catch (_) {
      return null;
    }
  }

  @override
  String getUserRole([String fallbackRole = 'CANDIDATE']) {
    final user = _auth?.client.user;
    if (user == null) return fallbackRole;

    final pubRole = user.publicMetadata?['role'];
    if (pubRole != null && pubRole.toString().isNotEmpty) {
      return pubRole.toString().toUpperCase();
    }

    final unsafeRole = user.unsafeMetadata?['role'];
    if (unsafeRole != null && unsafeRole.toString().isNotEmpty) {
      return unsafeRole.toString().toUpperCase();
    }

    return fallbackRole;
  }

  @override
  String? get userId => _auth?.client.user?.id;

  @override
  String? get firstName => _auth?.client.user?.firstName;

  @override
  String? get lastName => _auth?.client.user?.lastName;

  @override
  bool get isSignedIn =>
      _auth?.client.user != null &&
      _auth?.client.activeSession?.isActive == true;

  @override
  Stream<bool> get authStateChanges => _authStreamController.stream;

  static const _attemptKey = 'skillsense_native_oauth_attempt';
  NativeOAuthAttempt? _attempt;
  String? _callbackToken;
  @override
  bool get isGoogleCallback => _callbackToken != null;
  @override
  bool get pendingGoogleSignIn => _attempt?.signIn == true;
  @override
  String? get pendingGoogleRole => _attempt?.role;

  Future<Map<String, dynamic>?> _handoff(
    String action,
    NativeOAuthAttempt attempt,
  ) async {
    final proof = attempt.returnProof;
    final origin = AndroidLinkPolicy(ApiClient.baseUrl).origin;
    if (!Platform.isAndroid || proof == null || origin.scheme != 'https') {
      return null;
    }
    final client = http.Client();
    final request =
        http.Request('POST', origin.replace(path: '/oauth/android/handoff'))
          ..followRedirects = false
          ..headers.addAll({
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          })
          ..body = jsonEncode({
            'action': action,
            'state': attempt.nonce,
            'proof': proof,
          });
    try {
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;
      final value = jsonDecode(response.body);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  @override
  Future<bool> recoverGoogleCallback() async {
    final attempt = _attempt;
    if (attempt == null ||
        attempt.consumed ||
        isSignedIn ||
        !attempt.validAt(DateTime.now()) ||
        (attempt.signIn ? _auth?.signIn?.id : _auth?.signUp?.id) !=
            attempt.authId) {
      return false;
    }
    final result = await _handoff('claim', attempt);
    final nonce = result?['nonce'];
    if (!identical(_attempt, attempt) ||
        nonce is! String ||
        nonce.isEmpty ||
        nonce.length > 4096) {
      return false;
    }
    return acceptGoogleCallback(
      AndroidLinkPolicy(ApiClient.baseUrl).origin.replace(
        path: '/oauth/android/callback',
        queryParameters: {
          'state': attempt.nonce,
          'rotating_token_nonce': nonce,
        },
      ),
    );
  }

  Future<void> _clearAttempt() async {
    final previous = _attempt;
    _attempt = null;
    _callbackToken = null;
    await (await SharedPreferences.getInstance()).remove(_attemptKey);
    if (previous != null) unawaited(_handoff('clear', previous));
  }

  @override
  void clearGoogleRedirect() {
    unawaited(_clearAttempt());
  }

  @override
  Future<void> startGoogleSignIn({String? role}) =>
      _startGoogle(signIn: true, role: role);
  @override
  Future<void> startGoogleSignUp({required String role, String? companyName}) =>
      _startGoogle(signIn: false, role: role, companyName: companyName);

  Future<void> _startGoogle({
    required bool signIn,
    String? role,
    String? companyName,
  }) async {
    await _clearAttempt();
    final policy = AndroidLinkPolicy(ApiClient.baseUrl);
    if (policy.origin.scheme != 'https') {
      throw StateError('Google authentication requires an HTTPS API host.');
    }
    final seed = NativeOAuthAttempt.create(
      authId: '',
      signIn: signIn,
      role: role,
    );
    final redirect = policy.origin.replace(
      path: '/oauth/android/callback',
      queryParameters: {'state': seed.nonce},
    );
    var failure = 'Could not start Google authentication. Please try again.';
    try {
      final auth = _requireAuth;
      if (signIn) {
        await auth.oauthSignIn(
          strategy: clerk.Strategy.oauthGoogle,
          redirect: redirect,
        );
      } else {
        // This SDK version omits redirect_url from attemptSignUp's OAuth
        // create request. Use its public Frontend API adapter so the Clerk
        // client, metadata and callback all belong to the same attempt.
        await auth.fetchApiResponse(
          '/client/sign_ups',
          params: {
            'strategy': clerk.Strategy.oauthGoogle.toString(),
            'redirect_url': redirect.toString(),
            'unsafe_metadata': jsonEncode({
              'role': role,
              if (companyName?.trim().isNotEmpty == true)
                'company_name': companyName!.trim(),
            }),
          },
        );
      }
      final id = signIn ? auth.signIn?.id : auth.signUp?.id;
      final url = signIn
          ? auth
                .signIn
                ?.firstFactorVerification
                ?.externalVerificationRedirectUrl
          : auth
                .signUp
                ?.verifications[clerk.Field.externalAccount]
                ?.externalVerificationRedirectUrl;
      final authorization = Uri.tryParse(url ?? '');
      if (id == null ||
          id.isEmpty ||
          authorization == null ||
          authorization.scheme != 'https' ||
          authorization.host.isEmpty ||
          authorization.userInfo.isNotEmpty) {
        failure =
            'Google did not return a browser sign-in link. Please try again.';
        throw StateError(failure);
      }
      _attempt = NativeOAuthAttempt(
        nonce: seed.nonce,
        createdAt: seed.createdAt,
        authId: id,
        signIn: signIn,
        role: role,
        returnProof: seed.returnProof,
      );
      await (await SharedPreferences.getInstance()).setString(
        _attemptKey,
        _attempt!.encode(),
      );
      final registeredAttempt = _attempt!;
      await _handoff('register', registeredAttempt);
      if (!identical(_attempt, registeredAttempt)) return;
      failure =
          'Could not open the system browser. Check that a browser is enabled and try again.';
      if (!await launchUrl(
        authorization,
        mode: LaunchMode.externalApplication,
      )) {
        throw StateError('Unable to open the system browser.');
      }
    } catch (_) {
      await _clearAttempt();
      throw StateError(failure);
    }
  }

  @override
  Future<bool> acceptGoogleCallback(Uri uri) async {
    final attempt = _attempt;
    if (!AndroidLinkPolicy(ApiClient.baseUrl).isCallback(uri) ||
        attempt == null ||
        !attempt.consume(
          uri,
          signedIn: isSignedIn,
          currentAuthId: attempt.signIn ? _auth?.signIn?.id : _auth?.signUp?.id,
        )) {
      return false;
    }
    // Consume durable state before any exchange; process death cannot replay it.
    await (await SharedPreferences.getInstance()).remove(_attemptKey);
    // Another login/sign-out can have cleared/replaced the attempt during I/O.
    if (!identical(_attempt, attempt) || isSignedIn) return false;
    _callbackToken = uri.queryParameters['rotating_token_nonce'];
    unawaited(_handoff('clear', attempt));
    return true;
  }

  @override
  Future<List<String>> completeGoogleSignUp(Map<String, String> fields) async {
    final attempt = _attempt;
    if (attempt == null ||
        !attempt.consumed ||
        !attempt.validAt(DateTime.now())) {
      throw StateError('Google authentication expired. Please start again.');
    }
    await (await SharedPreferences.getInstance()).remove(_attemptKey);
    final token = _callbackToken;
    _callbackToken = null;
    try {
      if (token != null) {
        // The SDK helper prefers any sign-in object over the sign-up object.
        // Send the nonce only to the exact object that this callback consumed.
        final auth = _requireAuth;
        final currentId = attempt.signIn ? auth.signIn?.id : auth.signUp?.id;
        if (currentId != attempt.authId) {
          throw StateError('Google authentication expired.');
        }
        final collection = attempt.signIn ? 'sign_ins' : 'sign_ups';
        await auth.fetchApiResponse(
          '/client/$collection/${Uri.encodeComponent(attempt.authId)}',
          method: clerk.HttpMethod.get,
          params: {'rotating_token_nonce': token},
        );
      }
      if (attempt.signIn && _requireAuth.signIn?.isTransferable == true) {
        throw StateError('Please register this Google account first.');
      }
      if (!attempt.signIn) {
        await _requireAuth.transfer();
        if (!isSignedIn && fields.isNotEmpty) {
          await _requireAuth.attemptSignUp(
            strategy: clerk.Strategy.oauthGoogle,
            firstName: fields['first_name'],
            lastName: fields['last_name'],
            username: fields['username'],
          );
        }
        final missing =
            _requireAuth.signUp?.missingFields.map((f) => f.name).toList() ??
            <String>[];
        if (!isSignedIn && missing.isNotEmpty) return missing;
      }
      await _validateCompletedSession();
      return [];
    } catch (error) {
      await _clearAttempt();
      if (error is RoleMismatchException) rethrow;
      throw StateError(
        'Google authentication could not complete. Please start again.',
      );
    }
  }
}
