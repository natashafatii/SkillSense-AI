import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:skillsense_ai/services/replay/replay_playback_controller.dart';
import 'package:skillsense_ai/widgets/interview_replay_panel_native.dart';

class Player extends VideoPlayerPlatform {
  int next = 0;
  Completer<void>? seekGate;
  final played = <int>[];
  final disposed = <int>[];
  final positions = <int, Duration>{};
  final events = <int, StreamController<VideoEvent>>{};
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = ++next;
    events[id] = StreamController<VideoEvent>();
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int id) {
    scheduleMicrotask(
      () => events[id]!.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 10),
          size: const Size(640, 360),
        ),
      ),
    );
    return events[id]!.stream;
  }

  @override
  Future<void> dispose(int id) async {
    disposed.add(id);
    await events[id]?.close();
  }

  @override
  Future<void> setLooping(int id, bool value) async {}
  @override
  Future<void> play(int id) async {
    played.add(id);
  }

  @override
  Future<void> pause(int id) async {}
  @override
  Future<void> setVolume(int id, double v) async {}
  @override
  Future<void> setPlaybackSpeed(int id, double v) async {}
  @override
  Future<void> seekTo(int id, Duration p) async {
    positions[id] = p;
    if (id > 1) await seekGate?.future;
  }

  @override
  Future<Duration> getPosition(int id) async => positions[id] ?? Duration.zero;
  @override
  Future<void> setMixWithOthers(bool v) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.expand();
}

void main() {
  testWidgets(
    'pending, failed and partial states clear stale playback while seeking and expiry stop the player',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final player = Player();
      VideoPlayerPlatform.instance = player;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      var state = const ReplayAccess('processing');
      final pending = Completer<ReplayAccess>();
      var renewing = false;
      final access = ReplayPlaybackController(
        'synthetic',
        load: (_) async => renewing ? pending.future : state,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InterviewReplayPanel(
                interviewId: 'synthetic',
                playback: access,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Replay is being processed.'), findsOneWidget);
      expect(player.next, 0);
      state = const ReplayAccess('failed');
      await access.refresh();
      await tester.pump();
      expect(find.text('Replay processing failed.'), findsOneWidget);
      state = ReplayAccess.parse({
        'state': 'partial',
        'url': 'https://private.example.test/signed?token=synthetic',
        'expires_in': 2,
        'gaps': [
          {'start': 0, 'end': 2},
        ],
      });
      await access.refresh();
      await tester.pumpAndSettle();
      expect(
        find.text('Partial replay. Some camera footage is missing.'),
        findsOneWidget,
      );
      expect(player.next, 1);
      await tester.tap(find.text('Jump to camera footage at 0:02'));
      await tester.pump();
      expect(player.positions[1], const Duration(seconds: 2));
      final bar = find.byType(VideoProgressIndicator);
      await tester.tapAt(tester.getCenter(bar));
      await tester.pump();
      expect(player.positions[1]!.inMilliseconds, closeTo(5000, 150));
      state = ReplayAccess.parse({
        'state': 'ready',
        'url': 'https://private.example.test/signed?token=synthetic',
        'expires_in': 2,
      });
      await access.refresh();
      await tester.pump();
      expect(
        find.text('Partial replay. Some camera footage is missing.'),
        findsNothing,
      );
      expect(find.byType(VideoPlayer), findsOneWidget);
      expect(player.positions[1]!.inMilliseconds, closeTo(5000, 150));
      renewing = true;
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 10));
      expect(find.text('This replay access has expired.'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      expect(player.disposed, contains(1));
      expect(find.byType(VideoPlayer), findsNothing);
      pending.complete(const ReplayAccess('ready'));
      await tester.pump();
      expect(find.byType(VideoPlayer), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'background during replacement seek releases both players and never resumes stale media',
    (tester) async {
      final previous = VideoPlayerPlatform.instance;
      final player = Player();
      VideoPlayerPlatform.instance = player;
      addTearDown(() => VideoPlayerPlatform.instance = previous);
      var revision = 1;
      final access = ReplayPlaybackController(
        'synthetic',
        load: (_) async => ReplayAccess.parse({
          'state': 'ready',
          'url': 'https://private.example.test/replay?revision=$revision',
          'expires_in': 180,
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InterviewReplayPanel(
              interviewId: 'synthetic',
              playback: access,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final controller = tester
          .widget<VideoPlayer>(find.byType(VideoPlayer))
          .controller;
      await controller.seekTo(const Duration(seconds: 3));
      await controller.play();
      await tester.pump();
      player.seekGate = Completer<void>();
      revision++;
      await access.refresh();
      await tester.pumpAndSettle();
      expect(player.next, 2);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      player.seekGate!.complete();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
      expect(player.disposed, containsAll([1, 2]));
      expect(player.played, isNot(contains(2)));
      expect(find.byType(VideoPlayer), findsNothing);
      await tester.pumpWidget(const SizedBox());
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
}
