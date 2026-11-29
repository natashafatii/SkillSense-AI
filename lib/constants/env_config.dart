import 'package:flutter/foundation.dart' show kReleaseMode;

/// Centralized Environment Configuration for SkillSense AI.
class EnvConfig {
  EnvConfig._();

  /// Clerk Publishable Key.
  /// Safe to be stored client-side.
  /// Can be overridden at compile time via:
  /// `--dart-define=CLERK_PUBLISHABLE_KEY=pk_test_...`
  static const _developmentKey =
      'pk_test_c3R1bm5pbmctc2x1Zy0xMy5jbGVyay5hY2NvdW50cy5kZXYk';
  static String get clerkPublishableKey {
    const configured = String.fromEnvironment('CLERK_PUBLISHABLE_KEY');
    if (configured.isNotEmpty) return configured;
    if (!kReleaseMode || const bool.fromEnvironment('SKILLSENSE_STAGING')) {
      return _developmentKey;
    }
    throw StateError('Set CLERK_PUBLISHABLE_KEY for the release build.');
  }

  /// Default user role key in metadata
  static const String roleMetadataKey = 'role';
  static const String roleRecruiter = 'RECRUITER';
  static const String roleCandidate = 'CANDIDATE';
}
