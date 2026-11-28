import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/voice/voice_contract.dart';
import 'package:skillsense_ai/services/media/interview_media_controller.dart';
import 'package:skillsense_ai/services/publisher/candidate_publisher_controller.dart';
import 'package:skillsense_ai/services/voice/interview_lifecycle_controller.dart';
import 'package:skillsense_ai/services/voice/voice_lifecycle_backend.dart';
import 'package:skillsense_ai/widgets/candidate_interview_workspace.dart';
import 'interview_analysis_integration_test.dart' as fixtures;

// Presentation-only fixture. No provider, camera, authentication, or backend calls.
class _Flow extends InterviewLifecycleController {
  _Flow(
    InterviewMediaController media,
    CandidatePublisherController publisher, {
    this.stage = InterviewLifecycleState.idle,
    this.done = false,
    this.report = false,
    this.outcome = 'COMPLETED',
  }) : super(
         fixtures.identity,
         media,
         publisher,
         backend: VoiceLifecycleBackend(contractConfirmed: true),
       );
  InterviewLifecycleState stage;
  bool withPreparedQuestion = false;
  void showPreparedQuestionAt(InterviewLifecycleState state) {
    withPreparedQuestion = true;
    stage = state;
    if (state == InterviewLifecycleState.live) {
      voiceConnectedAt = DateTime.now();
    }
    notifyListeners();
  }

  @override
  DateTime? voiceConnectedAt;
  @override
  ({int? number, String? question, String answer}) get exchange =>
      withPreparedQuestion
      ? (
          number: 1,
          question: 'How did you design the API?',
          answer: 'An example answer.',
        )
      : super.exchange;
  final bool done, report;
  final String outcome;
  int finishes = 0, refreshes = 0;
  bool recovery = false;
  @override
  bool get showCompletionRecovery => recovery;
  @override
  InterviewLifecycleState get state => stage;
  @override
  bool get finishRequested =>
      done || stage == InterviewLifecycleState.awaitingCompletion;
  @override
  VoiceSessionSnapshot? get snapshot => VoiceSessionSnapshot.fromJson({
    'interview_id': 'interview-1',
    'interview_session_id': 'session-1',
    'revision': 1,
    'video_required': true,
    'video_sealed': done,
    'finish_requested': finishRequested,
    'interview_status': done ? 'DONE' : 'LIVE',
    'conversation_outcome': outcome,
    'workflow_state': done && outcome == 'COMPLETED'
        ? 'EVALUATED'
        : 'INTERRUPTED',
    'audio_ended_at': done ? '2026-10-18T12:00:00Z' : null,
    'report_ready': report,
    if (withPreparedQuestion) ...{
      'started_at': '2026-10-18T11:00:00Z',
      'conversation': {'question_number': 1, 'total': 6},
    },
    'analysis_status': report ? 'partial' : 'processing',
    'retell_session_id': 'test-only-call',
  }, interviewId: 'interview-1');
  @override
  Future<void> finish() async {
    finishes++;
  }

  @override
  Future<void> restore() async {
    refreshes++;
  }
}

void main() {
  setUpAll(() async {
    if (kIsWeb) {
      // Bundled fonts are needed only for local render captures.
      return;
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    for (final entry in {
      'Inter': 'InterVariable.ttf',
      'Space Grotesk': 'SpaceGrotesk.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load('assets/fonts/${entry.value}'))).load();
    }
  });

  Future<_Flow> mount(
    WidgetTester tester,
    Size size, {
    bool done = false,
    bool report = false,
    InterviewLifecycleState stage = InterviewLifecycleState.idle,
    VoidCallback? onHome,
    VoidCallback? onHistory,
    VoidCallback? onJoin,
    double textScale = 1,
    String outcome = 'COMPLETED',
  }) async {
    final media = InterviewMediaController(adapter: fixtures.TestCamera());
    final publisher = CandidatePublisherController(fixtures.identity, media);
    final flow = _Flow(
      media,
      publisher,
      stage: stage,
      done: done,
      report: report,
      outcome: outcome,
    );
    addTearDown(() {
      flow.dispose();
      publisher.dispose();
      media.dispose();
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('render'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: ListenableBuilder(
            listenable: flow,
            builder: (context, child) => CandidateInterviewWorkspace(
              interviewId: 'interview-1',
              lifecycle: flow,
              media: media,
              publisher: publisher,
              onJoin: onJoin ?? () {},
              onHome: onHome ?? () {},
              onHistory: onHistory ?? () {},
              onFeedback: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return flow;
  }

  testWidgets(
    'natural ending shows confirmation screen before completed screen',
    (tester) async {
      final flow = await mount(
        tester,
        const Size(1024, 1000),
        stage: InterviewLifecycleState.awaitingCompletion,
      );
      expect(find.text('Wrapping things up.'), findsOneWidget);
      expect(find.text('Retry finish'), findsNothing);
      expect(find.text('Refresh status'), findsNothing);
      flow.recovery = true;
      flow.showPreparedQuestionAt(InterviewLifecycleState.awaitingCompletion);
      await tester.pump();
      expect(find.text('Retry finish'), findsOneWidget);
      expect(find.text('Refresh status'), findsOneWidget);
      expect(find.byKey(const Key('session-join')), findsNothing);
      expect(find.text('Video connection needs attention'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await mount(
        tester,
        const Size(1024, 1000),
        done: true,
        outcome: 'COMPLETED',
      );
      expect(find.text('Interview complete.'), findsOneWidget);
      expect(find.byKey(const Key('session-join')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a prepared question stays hidden until audio connects', (
    tester,
  ) async {
    final flow = await mount(tester, const Size(1440, 1000));
    flow.showPreparedQuestionAt(InterviewLifecycleState.idle);
    await tester.pump();
    expect(find.text('How did you design the API?'), findsNothing);
    expect(find.text('QUESTION 1 OF 6'), findsNothing);
    expect(find.textContaining(RegExp(r'^\d+:\d{2}$')), findsNothing);
    expect(find.text('Join interview'), findsOneWidget);

    flow.showPreparedQuestionAt(InterviewLifecycleState.joining);
    await tester.pump();
    expect(find.text('Connecting to your interview…'), findsOneWidget);
    expect(find.text('How did you design the API?'), findsNothing);

    flow.showPreparedQuestionAt(InterviewLifecycleState.live);
    await tester.pump();
    expect(find.text('How did you design the API?'), findsOneWidget);
    expect(find.text('QUESTION 1 OF 6'), findsOneWidget);
    expect(find.text('00:00'), findsOneWidget);
  });

  testWidgets('mobile preview is square and expanded text stays outside it', (
    tester,
  ) async {
    final flow = await mount(tester, const Size(390, 820));
    flow.showPreparedQuestionAt(InterviewLifecycleState.live);
    await tester.pump();
    final stage = find.byKey(const Key('session-camera-stage'));
    final compact = tester.getRect(stage);
    expect(compact.width, closeTo(compact.height, .01));
    expect(compact.left, lessThan(30));
    expect(compact.top, greaterThan(500));
    await tester.tap(find.byTooltip('Expand your camera to full screen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final expanded = tester.getRect(stage);
    final question = tester.getRect(find.byKey(const Key('expanded-question')));
    final answer = tester.getRect(find.byKey(const Key('expanded-answer')));
    expect(expanded.width, greaterThan(compact.width));
    expect(question.bottom, lessThan(expanded.top));
    expect(answer.top, greaterThan(expanded.bottom));
    expect(tester.takeException(), isNull);
  });

  for (final width in [1440.0, 1024.0, 768.0, 390.0, 320.0]) {
    testWidgets('room and completion fit ${width.toInt()}px', (tester) async {
      await mount(tester, Size(width, 1000));
      expect(tester.takeException(), isNull);
      expect(find.text('Let’s get you connected.'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('session-camera-stage'))).height,
        lessThanOrEqualTo(430),
      );
      await tester.pumpWidget(const SizedBox());
      await mount(tester, Size(width, 1000), done: true, report: true);
      expect(tester.takeException(), isNull);
      expect(find.text('Interview complete.'), findsOneWidget);
      expect(find.text('Feedback status'), findsOneWidget);
      expect(find.byKey(const Key('session-camera-stage')), findsNothing);
      expect(find.text('Interview voice and completion'), findsNothing);
    });
  }

  testWidgets(
    'end, join, dashboard, and history controls invoke real callbacks',
    (tester) async {
      var joins = 0, homes = 0, history = 0;
      final flow = await mount(
        tester,
        const Size(1440, 1000),
        onJoin: () => joins++,
      );
      await tester.tap(find.byKey(const Key('session-join')));
      expect(joins, 1);
      await tester.ensureVisible(find.byKey(const Key('session-finish')));
      await tester.tap(find.byKey(const Key('session-finish')));
      await tester.pumpAndSettle();
      expect(flow.finishes, 0);
      await tester.tap(find.widgetWithText(FilledButton, 'End interview'));
      await tester.pumpAndSettle();
      expect(flow.finishes, 1);
      await tester.pumpWidget(const SizedBox());
      await mount(
        tester,
        const Size(1024, 1000),
        done: true,
        onHome: () => homes++,
        onHistory: () => history++,
      );
      await tester.tap(find.text('Interview history'));
      final details = find.byKey(const Key('session-connection-details'));
      await tester.ensureVisible(details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      final dashboard = find.byKey(const Key('session-return-home'));
      await tester.ensureVisible(dashboard);
      await tester.tap(dashboard);
      expect((homes, history), (1, 1));
    },
  );

  testWidgets('pending finish is never presented as confirmed completion', (
    tester,
  ) async {
    await mount(
      tester,
      const Size(390, 844),
      stage: InterviewLifecycleState.awaitingCompletion,
    );
    expect(find.text('Wrapping things up.'), findsOneWidget);
    expect(find.text('Interview complete.'), findsNothing);
    expect(find.text('Confirming session end'), findsOneWidget);
    expect(find.text('Back to dashboard'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final outcome in ['INTERRUPTED', 'UNVERIFIED', 'ENDED_EARLY']) {
    testWidgets('terminal $outcome never claims all questions were completed', (
      tester,
    ) async {
      await mount(tester, const Size(1024, 1000), done: true, outcome: outcome);
      expect(find.text('Interview complete.'), findsNothing);
      expect(find.text('SESSION SAVED'), findsNothing);
      expect(find.text('Feedback status'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('mobile large text remains readable without overflow', (
    tester,
  ) async {
    await mount(tester, const Size(390, 1000), textScale: 1.5);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await mount(tester, const Size(390, 1000), textScale: 1.5, done: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'connection details are expandable and keep reference out of primary UI',
    (tester) async {
      await mount(tester, const Size(1024, 1100));
      expect(find.textContaining('Session reference:'), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('session-connection-details')),
      );
      await tester.tap(find.text('Connection details'));
      await tester.pumpAndSettle();
      expect(find.text('Session reference: interview-1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('render room and completion previews', (tester) async {
    if (kIsWeb) return;
    final directory = Platform.environment['INTERVIEW_RENDER_DIR'];
    if (directory == null) return;
    for (final entry in {
      'room_desktop': (1440.0, false),
      'complete_desktop': (1440.0, true),
      'room_mobile': (390.0, false),
      'complete_mobile': (390.0, true),
    }.entries) {
      await mount(
        tester,
        Size(entry.value.$1, 1000),
        done: entry.value.$2,
        report: entry.value.$2,
      );
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('render')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(directory).create(recursive: true);
        await File(
          '$directory/interview_${entry.key}.png',
        ).writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      await tester.pumpWidget(const SizedBox());
    }
  });
}
