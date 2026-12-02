import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/recruitment_evidence.dart';
import 'package:skillsense_ai/screens/hr/recruitment_review_screen.dart';
import 'package:skillsense_ai/screens/hr/interview_review_screen.dart';
import 'package:skillsense_ai/services/recruitment_workflow_service.dart';

final questions = List.generate(
  9,
  (i) => <String, dynamic>{
    'id': 'q$i',
    'text': [
      'Tell me about a time you resolved a challenging problem.',
      'How would you design a scalable notification system?',
      'What would you do if a release failed in production?',
    ][i % 3],
    'category': ['BEHAVIORAL', 'TECHNICAL', 'SITUATIONAL'][i % 3],
    'is_approved': true,
  },
);
final attempt = RecruiterInterview.fromJson({
  'id': 'interview-1',
  'application': 'app-1',
  'status': 'DONE',
  'workflow_state': 'EVALUATED',
  'evaluation_status': 'READY',
  'completion_outcome': 'USABLE',
  'scheduled_at': '2026-11-06T16:00:00Z',
  'completed_at': '2026-11-06T17:00:00Z',
  'questions': questions,
});
RecruitmentReview fixture({String? outcome}) => RecruitmentReview(
  application: Application(
    id: 'app-1',
    candidate: 'candidate-1',
    candidateEmail: 'umer@example.test',
    job: 'job-1',
    jobTitle: 'Software Engineer',
    candidateName: 'Umer Shahzad',
    version: 7,
    status: outcome == null
        ? ApplicationStatus.interviewed
        : ApplicationStatus.decision,
    createdAt: DateTime.utc(2026, 11, 1),
  ),
  decision: outcome == null
      ? null
      : RecruiterDecision.fromJson({
          'outcome': outcome,
          'reason': 'Reviewed evidence and role requirements.',
          'created_at': '2026-11-06T19:00:00Z',
          'actor': 'Recruiter',
        }),
  attempts: [attempt],
  interview: attempt,
  transcripts: TranscriptHistory.fromJson({
    'selected_revision': 'tr-1',
    'selection_version': 1,
    'revisions': [
      {
        'id': 'tr-1',
        'number': 1,
        'source': 'RETELL',
        'content_hash': 'hash',
        'text': 'Transcript',
        'turns': List.generate(
          27,
          (i) => {
            'id': 't$i',
            'role': i.isEven ? 'interviewer' : 'candidate',
            'text': 'This is the recorded answer for turn $i.',
            'start_seconds': i * 10,
          },
        ),
      },
    ],
  }),
  evaluations: EvaluationHistory.fromJson({
    'evaluations': [
      {
        'id': 'ev-1',
        'revision': 3,
        'status': 'READY',
        'score': 36.7,
        'coverage': 1,
        'published_at': '2026-11-06T18:48:00Z',
        'transcript_revision': 1,
        'transcript_hash': 'hash',
        'questions': questions,
        'answers': List.generate(
          9,
          (i) => {
            'question_id': 'q$i',
            'status': 'ANSWERED',
            'criteria': {'quality': .367},
            'strengths': ['Clear communication'],
            'gaps': ['Needs more technical detail'],
            'evidence': [
              {
                'turn_id': 't${i * 2 + 1}',
                'quote': 'This is the recorded answer.',
              },
            ],
          },
        ),
        'extraction': {
          'questions': [
            {
              'question_id': 'q0',
              'state': 'ANSWERED',
              'answer_turn_ids': List.generate(22, (i) => 't$i'),
            },
          ],
          'unmatched_turn_ids': ['t22', 't23', 't24', 't25', 't26'],
        },
      },
    ],
  }),
  scores: ScoreHistory.fromJson({
    'current': {
      'status': 'COMPLETE',
      'evaluation_id': 'ev-1',
      'source_revisions': {'evaluation': 'ev-1'},
      'screening_match_percentage': 81.6,
      'interview_performance_percentage': 36.7,
      'combined_recommendation_percentage': 54.6,
      'answer_coverage': 1,
      'coverage': 1,
      'weights': {'match': .4, 'interview': .6, 'behavioral': 0},
    },
    'history': [],
  }),
  actions: [
    WorkflowAction.fromJson({
      'id': 'act-1',
      'action': 'evaluation.published',
      'reason': 'Interview evaluation completed.',
      'created_at': '2026-11-06T18:48:00Z',
    }),
  ],
  feedback: [
    for (var i = 3; i > 0; i--)
      FeedbackReviewRevision.fromJson({
        'id': 'feedback-$i',
        'revision': i,
        'edit_version': 1,
        'status': i == 3 ? 'READY' : 'FAILED',
        if (i != 3) 'error_code': 'EVALUATION_UNAVAILABLE',
        if (i == 3) ...{
          'evaluation': 'ev-1',
          'released_at': '2026-11-06T18:55:00Z',
          'contract_version': 'FEEDBACK_V1',
          'content': {
            'interview_summary': {
              'text': 'Your interview has been reviewed.',
              'performance_percentage': 36.7,
              'answer_coverage': 1,
              'assessed_questions': 9,
              'total_questions': 9,
            },
            'performance_dimensions': [],
            'strengths': [],
            'gaps': [],
            'improvement_suggestions': [],
            'limitations': [],
          },
        },
        'prepared_at': '2026-11-06T18:48:00Z',
      }),
  ],
);

class ReviewFixtureService extends RecruitmentWorkflowService {
  ReviewFixtureService({this.outcome});
  final String? outcome;
  final commands = <(String, Json?)>[];
  @override
  Future<List<RecruiterInterview>> interviews({
    CancelToken? cancelToken,
    String? applicationId,
  }) async => [attempt];
  @override
  Future<Json> request(
    String path, {
    Json? data,
    CancelToken? cancelToken,
    Json? query,
  }) async {
    if (data != null) {
      commands.add((path, data));
      return {};
    }
    if (path == '/jobs/') {
      final firstPage = query?['page'] == 1;
      return {
        'count': 2,
        'next': firstPage ? '/jobs/?page=2' : null,
        'results': [
          {
            'id': firstPage ? 'job-1' : 'job-2',
            'title': firstPage ? 'Software Engineer' : 'Product Designer',
            'status': firstPage ? 'ACTIVE' : 'CLOSED',
            'department': firstPage ? 'Engineering' : 'Design',
            'recruiter': 'recruiter-1',
            'description': '',
            'location': '',
            'created_at': '2026-11-01T12:00:00Z',
            'updated_at': '2026-11-01T12:00:00Z',
          },
        ],
      };
    }
    if (path == '/applications/app-1/') {
      return {
        'id': 'app-1',
        'candidate': 'candidate-1',
        'candidate_name': 'Umer Shahzad',
        'candidate_email': 'umer@example.test',
        'job': 'job-1',
        'job_title': 'Software Engineer',
        'status': 'INTERVIEWED',
        'version': 7,
        'created_at': '2026-11-01T12:00:00Z',
      };
    }
    return {
      'current': {
        'status': 'COMPLETE',
        'combined_recommendation_percentage': 54.6,
      },
    };
  }

  @override
  Future<RecruitmentReview> review(
    String applicationId, {
    String? interviewId,
    CancelToken? cancelToken,
  }) async => fixture(outcome: outcome);
  @override
  Future<InterviewRecording> interviewRecording(
    String interviewId, {
    CancelToken? cancelToken,
  }) async => InterviewRecording.fromJson({});
}

void main() {
  setUpAll(() async {
    for (final family in ['Inter', 'MaterialIcons']) {
      await (FontLoader(family)..addFont(
            rootBundle.load(
              family == 'Inter'
                  ? 'assets/fonts/InterVariable.ttf'
                  : 'fonts/MaterialIcons-Regular.otf',
            ),
          ))
          .load();
    }
  });
  setUp(() {
    // This test uses verification fixtures without any real account.
    SharedPreferences.setMockInitialValues({});
  });
  for (final size in [
    const Size(1440, 960),
    const Size(900, 900),
    const Size(390, 844),
  ]) {
    testWidgets('review tabs remain usable at ${size.width}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Inter'),
          home: RecruitmentReviewScreen(
            applicationId: 'app-1',
            interviewId: 'interview-1',
            service: ReviewFixtureService(),
            showInterviewDashboard: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Umer Shahzad'), findsOneWidget);
      if (size.width == 1440) {
        expect(find.text('Sent to candidate'), findsOneWidget);
      }
      for (final label in [
        'Overview',
        'Evidence',
        'Evaluation',
        'Feedback',
        'History',
      ]) {
        final tab = find.widgetWithText(Tab, label);
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$label at ${size.width}',
        );
        if (size.width <= 900) {
          final scroll = find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first;
          for (var step = 0; step < 4; step++) {
            await tester.drag(scroll, const Offset(0, -500));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$label scrolled at ${size.width}',
            );
          }
          tester.state<ScrollableState>(scroll).position.jumpTo(0);
          await tester.pumpAndSettle();
        }
        if (size.width == 1440) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              'goldens/interview_review_${label.toLowerCase()}.png',
            ),
          );
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
  testWidgets('decision and withdrawal retain reasons and reviewed versions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final service = ReviewFixtureService();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Inter'),
        home: RecruitmentReviewScreen(
          applicationId: 'app-1',
          service: service,
          showInterviewDashboard: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hire'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Confirm');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(service.commands, isEmpty);
    await tester.enterText(
      find.byType(TextField).last,
      'Reviewed all answer evidence.',
    );
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(service.commands.single.$2, containsPair('expected_version', 7));
    expect(service.commands.single.$2, containsPair('outcome', 'HIRE'));
    expect(
      service.commands.single.$2,
      containsPair('reason', 'Reviewed all answer evidence.'),
    );
    await tester.tap(find.widgetWithText(Tab, 'Evaluation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(questions.first['text'] as String).first);
    await tester.pumpAndSettle();
    expect(find.text('ANSWER EXCERPT'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Feedback'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview candidate content'));
    await tester.pumpAndSettle();
    expect(find.text('Your interview has been reviewed.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Withdraw feedback'));
    await tester.pumpAndSettle();
    final withdraw = find.widgetWithText(FilledButton, 'Withdraw report');
    expect(tester.widget<FilledButton>(withdraw).onPressed, isNull);
    await tester.enterText(
      find.byType(TextField).last,
      'Review updated evidence.',
    );
    await tester.pumpAndSettle();
    await tester.tap(withdraw);
    await tester.pumpAndSettle();
    expect(service.commands.last.$1, '/feedback/feedback-3/retract/');
    expect(service.commands.last.$2, containsPair('expected_version', 7));
    expect(service.commands.last.$2, containsPair('expected_edit_version', 1));
    expect(
      service.commands.last.$2,
      containsPair('reason', 'Review updated evidence.'),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('interview list search, filters and navigation use actual data', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: InterviewReviewScreen(service: ReviewFixtureService()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Umer Shahzad'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/interview_review_list.png'),
    );
    expect(find.text('Job, 1 open'), findsOneWidget);
    await tester.tap(find.text('All jobs'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('job-search')), 'Design');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Product Designer'));
    await tester.pumpAndSettle();
    expect(find.text('Umer Shahzad'), findsNothing);
    expect(find.text('All · 0'), findsOneWidget);
    expect(find.text('Needs decision · 0'), findsOneWidget);
    expect(find.text('54.6%'), findsNothing);

    await tester.tap(find.text('Product Designer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Software Engineer'));
    await tester.pumpAndSettle();
    expect(find.text('Umer Shahzad'), findsOneWidget);
    expect(find.text('Needs decision · 1'), findsOneWidget);
    expect(find.text('54.6%'), findsNWidgets(2));

    await tester.tap(find.text('Job, 1 open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All jobs'));
    await tester.pumpAndSettle();
    expect(find.text('All · 1'), findsOneWidget);
    expect(find.text('Umer Shahzad'), findsOneWidget);

    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.hintText == 'Search name or role',
      ),
      'no such candidate',
    );
    await tester.pumpAndSettle();
    expect(find.text('Umer Shahzad'), findsNothing);
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField && w.decoration?.hintText == 'Search name or role',
      ),
      'Umer',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Umer Shahzad'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Tab, 'Evidence'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  for (final outcome in ['HIRE', 'REJECT']) {
    testWidgets('recorded $outcome has matching outcome and reversal control', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 960);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Inter'),
          home: RecruitmentReviewScreen(
            applicationId: 'app-1',
            service: ReviewFixtureService(outcome: outcome),
            showInterviewDashboard: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(outcome), findsWidgets);
      expect(find.text('Reverse recorded decision'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'goldens/interview_review_${outcome.toLowerCase()}.png',
        ),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
  for (final size in [
    const Size(320, 740),
    const Size(1181, 820),
    const Size(1920, 1080),
  ]) {
    testWidgets('large text and dark theme at ${size.width}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Inter'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: RecruitmentReviewScreen(
            applicationId: 'app-1',
            service: ReviewFixtureService(),
            showInterviewDashboard: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final label in ['Evidence', 'Evaluation', 'Feedback', 'History']) {
        final tab = find.widgetWithText(Tab, label);
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: '$label at ${size.width}',
        );
        if (size.width < 1181 || size.width == 1181) {
          final scroll = find
              .byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.down,
              )
              .first;
          for (var step = 0; step < 5; step++) {
            await tester.drag(scroll, const Offset(0, -600));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$label large-text scrolled at ${size.width}',
            );
          }
          tester.state<ScrollableState>(scroll).position.jumpTo(0);
          await tester.pumpAndSettle();
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}
