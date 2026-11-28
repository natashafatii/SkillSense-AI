import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/services/replay/replay_playback_controller.dart';
import 'package:skillsense_ai/services/session_scope.dart';

void main() {
  test(
    'only bounded HTTPS grants for playable states are accepted and never reflected',
    () {
      for (final data in [
        {
          'state': 'ready',
          'url': 'http://private.example.test/signed',
          'expires_in': 180,
        },
        {
          'state': 'ready',
          'url': 'https://secret@private.example.test/signed',
          'expires_in': 180,
        },
        {
          'state': 'ready',
          'url': 'https://private.example.test/signed',
          'expires_in': 181,
        },
        {
          'state': 'failed',
          'url': 'https://private.example.test/signed',
          'expires_in': 180,
        },
      ]) {
        expect(() => ReplayAccess.parse(data), throwsFormatException);
      }
      final grant = ReplayAccess.parse({
        'state': 'partial',
        'url': 'https://private.example.test/signed?token=synthetic',
        'expires_in': 180,
        'gaps': [
          {'start': 1, 'end': 2},
        ],
      });
      expect(grant.gaps.single.start, 1);
      expect(grant.toString(), isNot(contains('synthetic')));
    },
  );
  testWidgets('refresh failure cannot extend cutoff and late grant is fenced', (
    tester,
  ) async {
    var calls = 0;
    final pending = Completer<ReplayAccess>();
    final c = ReplayPlaybackController(
      'synthetic',
      load: (_) async {
        if (++calls == 1) {
          return ReplayAccess.parse({
            'state': 'ready',
            'url': 'https://private.example.test/signed',
            'expires_in': 2,
          });
        }
        return pending.future;
      },
    );
    await c.refresh();
    expect(c.access.uri, isNotNull);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.access.uri, isNull);
    expect(c.access.state, 'expired');
    pending.complete(
      ReplayAccess.parse({
        'state': 'ready',
        'url': 'https://private.example.test/late',
        'expires_in': 180,
      }),
    );
    await tester.pump();
    expect(c.access.uri, isNull);
    c.dispose();
  });
  testWidgets('ownership denial clears playback immediately', (tester) async {
    var deny = false;
    final c = ReplayPlaybackController(
      'synthetic',
      load: (_) async {
        if (deny) {
          throw DioException(
            requestOptions: RequestOptions(path: '/private'),
            response: Response(
              requestOptions: RequestOptions(path: '/private'),
              statusCode: 404,
            ),
          );
        }
        return ReplayAccess.parse({
          'state': 'ready',
          'url': 'https://private.example.test/signed',
          'expires_in': 180,
        });
      },
    );
    await c.refresh();
    deny = true;
    await c.refresh();
    expect(c.access.uri, isNull);
    expect(c.access.reason, 'access_unavailable');
    c.dispose();
  });
  testWidgets('logout fences a pending account response', (tester) async {
    final pending = Completer<ReplayAccess>();
    final c = ReplayPlaybackController(
      'synthetic',
      load: (_) => pending.future,
    );
    final loading = c.refresh();
    SessionScope.invalidate();
    pending.complete(
      ReplayAccess.parse({
        'state': 'ready',
        'url': 'https://private.example.test/signed',
        'expires_in': 180,
      }),
    );
    await loading;
    expect(c.access.uri, isNull);
    c.dispose();
  });
}
