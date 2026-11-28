import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/services/android_link_policy.dart';
import 'package:skillsense_ai/services/native_oauth_attempt.dart';
import 'package:skillsense_ai/services/role_home_route.dart';

void main() {
  test(
    'all backend roles have distinct homes; unknown roles return to sign-in',
    () {
      expect(homeRouteForRole('ADMIN'), '/admin/overview');
      expect(homeRouteForRole('RECRUITER'), '/recruiter/command-deck');
      expect(homeRouteForRole('CANDIDATE'), '/candidate/home');
      expect(homeRouteForRole(''), '/login/role');
    },
  );
  final policy = AndroidLinkPolicy('https://staging.example.test/api');
  const id = '12345678-1234-1234-1234-123456789abc';
  test('allows existing role routes and interview lobby only', () {
    expect(
      policy.route(
        Uri.parse('https://staging.example.test/candidate/jobs/$id'),
      ),
      '/candidate/jobs/$id',
    );
    expect(
      policy.route(Uri.parse('https://staging.example.test/interviews/$id')),
      '/candidate/interview-lobby',
    );
    for (final route in [
      '/admin/scoring',
      '/admin/models',
      '/admin/retention',
      '/admin/first-launch',
      '/admin/users',
      '/admin/audit',
      '/admin/analytics',
    ]) {
      expect(
        policy.route(Uri.parse('https://staging.example.test$route')),
        route,
      );
    }
  });
  for (final url in [
    'http://staging.example.test/admin/users',
    'https://evil.test/admin/users',
    'https://user@staging.example.test/admin/users',
    'https://staging.example.test:444/admin/users',
    'https://staging.example.test/admin/users?ticket=private',
    'https://staging.example.test/candidate/interview-session',
    'https://staging.example.test/candidate/jobs/not-a-uuid',
    'https://staging.example.test/admin/users#fragment',
  ]) {
    test('rejects untrusted or ambiguous link $url', () {
      expect(policy.route(Uri.parse(url)), isNull);
    });
  }
  final now = DateTime.utc(2026, 11, 25);
  NativeOAuthAttempt attempt() => NativeOAuthAttempt.create(
    authId: 'sign-in-1',
    signIn: true,
    role: 'CANDIDATE',
    now: now,
  );
  Uri callback(NativeOAuthAttempt a) => Uri.https(
    'staging.example.test',
    '/oauth/android/callback',
    {'state': a.nonce, 'rotating_token_nonce': 'synthetic'},
  );
  test(
    'cold restore retains binding; a callback can be consumed only once',
    () {
      final a = NativeOAuthAttempt.decode(attempt().encode());
      expect(
        a.consume(
          callback(a),
          currentAuthId: 'sign-in-1',
          signedIn: false,
          now: now,
        ),
        isTrue,
      );
      expect(
        a.consume(
          callback(a),
          currentAuthId: 'sign-in-1',
          signedIn: false,
          now: now,
        ),
        isFalse,
      );
      expect(a.encode(), isNot(contains('rotating_token_nonce')));
    },
  );
  test(
    'expired, future, replaced-account and signed-in attempts are rejected',
    () {
      for (final data in [
        (now.add(const Duration(minutes: 10)), 'sign-in-1', false),
        (now.subtract(const Duration(seconds: 1)), 'sign-in-1', false),
        (now, 'sign-in-2', false),
        (now, 'sign-in-1', true),
      ]) {
        final a = attempt();
        expect(
          a.consume(
            callback(a),
            now: data.$1,
            currentAuthId: data.$2,
            signedIn: data.$3,
          ),
          isFalse,
        );
      }
    },
  );
  test(
    'wrong state, duplicate nonce and missing credential do not consume',
    () {
      final a = attempt();
      for (final query in [
        'state=wrong&rotating_token_nonce=x',
        'state=${a.nonce}',
        'state=${a.nonce}&rotating_token_nonce=x&rotating_token_nonce=y',
      ]) {
        expect(
          a.consume(
            Uri.parse(
              'https://staging.example.test/oauth/android/callback?$query',
            ),
            currentAuthId: 'sign-in-1',
            signedIn: false,
            now: now,
          ),
          isFalse,
        );
      }
      expect(a.consumed, isFalse);
    },
  );
}
