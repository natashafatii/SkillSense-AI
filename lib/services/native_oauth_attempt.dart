import 'dart:convert';
import 'dart:math';

/// A persisted, expiring attempt contains no provider or session credential.
/// The Clerk sign-in/sign-up ID binds a callback to the SDK's pending object.
class NativeOAuthAttempt {
  NativeOAuthAttempt({
    required this.nonce,
    required this.createdAt,
    required this.authId,
    required this.signIn,
    this.role,
    this.returnProof,
  });
  factory NativeOAuthAttempt.create({
    required String authId,
    required bool signIn,
    String? role,
    DateTime? now,
  }) {
    final random = Random.secure();
    return NativeOAuthAttempt(
      nonce: base64UrlEncode(List.generate(32, (_) => random.nextInt(256))),
      createdAt: now ?? DateTime.now(),
      authId: authId,
      signIn: signIn,
      role: role,
      returnProof: base64UrlEncode(
        List.generate(32, (_) => random.nextInt(256)),
      ),
    );
  }
  factory NativeOAuthAttempt.decode(String value) {
    final map = jsonDecode(value) as Map<String, dynamic>;
    return NativeOAuthAttempt(
      nonce: map['nonce'] as String,
      createdAt: DateTime.parse(map['createdAt'] as String),
      authId: map['authId'] as String,
      signIn: map['signIn'] as bool,
      role: map['role'] as String?,
      returnProof: map['returnProof'] as String?,
    );
  }
  final String nonce;
  final DateTime createdAt;
  final String authId;
  final bool signIn;
  final String? role;
  final String? returnProof;
  bool consumed = false;
  bool validAt(DateTime now) =>
      !now.isBefore(createdAt) &&
      now.difference(createdAt) < const Duration(minutes: 10);
  bool consume(
    Uri uri, {
    required String? currentAuthId,
    required bool signedIn,
    DateTime? now,
  }) {
    if (consumed ||
        signedIn ||
        !validAt(now ?? DateTime.now()) ||
        currentAuthId != authId ||
        uri.queryParametersAll['state']?.length != 1 ||
        uri.queryParameters['state'] != nonce ||
        uri.queryParametersAll['rotating_token_nonce']?.length != 1 ||
        (uri.queryParameters['rotating_token_nonce']?.isEmpty ?? true)) {
      return false;
    }
    consumed = true;
    return true;
  }

  String encode() => jsonEncode({
    'nonce': nonce,
    'createdAt': createdAt.toIso8601String(),
    'authId': authId,
    'signIn': signIn,
    'role': role,
    'returnProof': returnProof,
  });
}
