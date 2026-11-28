import 'package:skillsense_ai/widgets/recruiter_scaffold.dart';
import 'fixtures/app_fonts.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/models/recruitment_evidence.dart';
import 'package:skillsense_ai/screens/hr/rankings_screen.dart';
import 'package:skillsense_ai/services/recruitment_workflow_service.dart';
import 'package:skillsense_ai/services/session_scope.dart';

final names = [
  'Adeel Ahmed',
  'Sara Khan',
  'Bilal Raza',
  'Hina Ali',
  'Usman Shah',
  'Mariam Iqbal',
  'Omar Farooq',
  'Zain Abbas',
];
final scores = <double?>[92, 88, 88, 81, 74, 63, null, null];
List<Job> jobs() => [
  for (var i = 0; i < 16; i++)
    Job.fromJson({
      'id': 'job-$i',
      'recruiter': 'recruiter-1',
      'title': i == 0 ? 'Backend Engineer' : 'Engineering role $i',
      'department': 'Engineering',
      'description': 'Role description',
      'location': 'Remote',
      'status': 'ACTIVE',
      'created_at': '2026-11-01T12:00:00Z',
      'updated_at': '2026-11-01T12:00:00Z',
    }),
];

class RankingsFixtureService extends RecruitmentWorkflowService {
  final List<String> requests = [];
  bool failDetails = false;
  bool failReview = false;
  bool empty = false;
  @override
  Future<PaginatedResponse<RankingRow>> ranking(
    String jobId,
    int page, {
    CancelToken? cancelToken,
    int? pageSize,
  }) async => PaginatedResponse(
    count: empty ? 0 : names.length,
    results: empty
        ? []
        : [
            for (var i = 0; i < names.length; i++)
              RankingRow.fromJson({
                'id': 'app-$i',
                'candidate': 'candidate-$i',
                'candidate_name': names[i],
                'candidate_email': 'candidate$i@example.test',
                'score_status': scores[i] == null ? 'INCOMPLETE' : 'COMPLETE',
                'final_score': scores[i],
                'technical_score': 8.2,
                'behavioral_score': 7.5,
                'communication_score': 8,
              }),
          ],
  );
  @override
  Future<RecruitmentReview> review(
    String applicationId, {
    String? interviewId,
    CancelToken? cancelToken,
  }) async {
    if (failReview) throw StateError('Evidence unavailable');
    final index = int.parse(applicationId.split('-').last);
    final app = Application.fromJson(
      await request('/applications/$applicationId/'),
    );
    final questions = [
      for (var i = 0; i < 3; i++)
        {
          'id': 'q-$i',
          'text': 'Question $i',
          'category': ['TECHNICAL', 'BEHAVIORAL', 'SITUATIONAL'][i],
          'is_approved': true,
        },
    ];
    final attempt = RecruiterInterview.fromJson({
      'id': 'interview-$index',
      'application': applicationId,
      'status': index > 5 ? 'SCHEDULED' : 'DONE',
      'workflow_state': index > 5 ? 'SCHEDULED' : 'EVALUATED',
      'evaluation_status': index > 5 ? 'PENDING' : 'READY',
      'completion_outcome': 'USABLE',
      'completed_at': index > 5 ? null : '2026-11-12T12:00:00Z',
      'questions': questions,
    });
    return RecruitmentReview(
      application: app,
      decision: app.recruiterDecision,
      attempts: [attempt],
      interview: attempt,
      transcripts: null,
      evaluations: EvaluationHistory.fromJson({
        'evaluations': index > 5
            ? []
            : [
                {
                  'id': 'ev-$index',
                  'status': 'READY',
                  'revision': 1,
                  'score': 85,
                  'coverage': 1,
                  'questions': questions,
                  'published_at': '2026-11-12T12:00:00Z',
                  'answers': [
                    for (var i = 0; i < 3; i++)
                      {
                        'question_id': 'q-$i',
                        'status': 'ANSWERED',
                        'criteria': {'quality': .85},
                        'strengths': [
                          'Clear API design supported by concrete examples.',
                        ],
                        'gaps': [
                          'Verify database query optimization in follow-up.',
                        ],
                      },
                  ],
                },
              ],
      }),
      scores: ScoreHistory.fromJson({'history': []}),
      actions: [],
      feedback: [],
    );
  }

  @override
  Future<Json> request(
    String path, {
    Json? data,
    CancelToken? cancelToken,
    Json? query,
  }) async {
    requests.add(path);
    if (failDetails) throw StateError('Unavailable');
    final index = int.parse(path.split('/')[2].split('-').last);
    return {
      'id': 'app-$index',
      'candidate': 'candidate-$index',
      'candidate_name': names[index],
      'candidate_email': 'candidate$index@example.test',
      'job': 'job-0',
      'job_title': 'Backend Engineer',
      'created_at':
          '2026-11-${(index + 1).toString().padLeft(2, '0')}T12:00:00Z',
      'status': index > 5
          ? 'SCHEDULED'
          : index == 0
          ? 'DECISION'
          : 'INTERVIEWED',
      'version': 7,
      if (index == 0)
        'decision': {'outcome': 'HIRE', 'created_at': '2026-11-12T12:00:00Z'},
      if (index == 4)
        'decision': {'outcome': 'REJECT', 'created_at': '2026-11-12T12:00:00Z'},
      'assessment': {
        'id': 'assessment-$index',
        'revision': 1,
        'status': 'SUCCEEDED',
        'match_score': 94 - index * 3,
      },
    };
  }
}

void main() {
  setUpAll(loadAppTestFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  Future<void> render(
    WidgetTester tester,
    Size size, {
    RankingsFixtureService? service,
    double scale = 1,
    bool dark = false,
  }) async {
    debugDisableShadows = false;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Inter',
          brightness: dark ? Brightness.dark : Brightness.light,
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: RecruiterScaffold(
          currentRoute: '/recruiter/rankings',
          body: RankingsScreen(
            service: service ?? RankingsFixtureService(),
            loadJobs: () async => jobs(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final size in [
    const Size(1440, 900),
    const Size(1024, 768),
    const Size(900, 900),
    const Size(390, 844),
    const Size(320, 740),
  ]) {
    testWidgets('rankings layout at ${size.width}', (tester) async {
      await render(tester, size);
      expect(tester.takeException(), isNull);
      expect(find.text('Applicant Rankings'), findsWidgets);
      if (size.width == 1440) {
        expect(find.text('2'), findsWidgets);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/rankings_desktop.png'),
        );
      }
      if (size.width < 1001) {
        final scroll = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first;
        for (var step = 0; step < 5; step++) {
          await tester.drag(scroll, const Offset(0, -500));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    });
  }
  testWidgets('search, decision filters and maximum comparison selection', (
    tester,
  ) async {
    await render(tester, const Size(1440, 900));
    await tester.enterText(
      find.byKey(const Key('rankings-applicant-search')),
      'Sara',
    );
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 8 applicants'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('rankings-applicant-search')),
      '',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('decision-filter-pending')));
    await tester.pumpAndSettle();
    expect(find.text('Showing 6 of 8 applicants'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('decision-filter-all')));
    await tester.pumpAndSettle();
    final checkboxes = find.byType(Checkbox);
    for (var i = 0; i < 3; i++) {
      await tester.tap(checkboxes.at(i));
      await tester.pumpAndSettle();
    }
    expect(tester.widget<Checkbox>(checkboxes.at(3)).onChanged, isNull);
    expect(find.text('Compare applicants'), findsOneWidget);
    await tester.tap(find.text('Clear selection'));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(checkboxes.at(3)).onChanged, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
  testWidgets(
    'job picker searches, handles no results and switches the cohort',
    (tester) async {
      await render(tester, const Size(1440, 900));
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backend Engineer'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('job-search')), findsOneWidget);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rankings_job_picker.png'),
      );
      await tester.enterText(
        find.byKey(const ValueKey('job-search')),
        'no matching role',
      );
      await tester.pumpAndSettle();
      expect(find.text('No jobs match'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('job-search')),
        'Engineering role 13',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Engineering role 13').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('job-search')), findsNothing);
      expect(find.text('Engineering role 13'), findsOneWidget);
      expect(find.text('Clear selection'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    },
  );

  testWidgets(
    'candidate report shows measured competencies and source evidence',
    (tester) async {
      await render(tester, const Size(1440, 900));
      final candidate = find
          .byKey(const ValueKey('rankings-candidate-app-0'))
          .first;
      await tester.ensureVisible(candidate);
      await tester.pumpAndSettle();
      await tester.tap(candidate);
      await tester.pumpAndSettle();
      expect(find.text('Candidate report'), findsOneWidget);
      expect(
        find.text('Clear API design supported by concrete examples.'),
        findsOneWidget,
      );
      expect(
        find.text('Verify database query optimization in follow-up.'),
        findsOneWidget,
      );
      expect(find.text('Interview score 85/100'), findsOneWidget);
      expect(find.text('Open evidence review'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rankings_candidate_report.png'),
      );
      await tester.tap(find.byTooltip('Close dialog'));
      await tester.pumpAndSettle();
      expect(find.text('Candidate report'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    },
  );
  testWidgets('candidate report remains usable when detailed evidence fails', (
    tester,
  ) async {
    await render(
      tester,
      const Size(1440, 900),
      service: RankingsFixtureService()..failReview = true,
    );
    await tester.tap(find.text('Adeel Ahmed').first);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Detailed evidence is unavailable.'),
      findsOneWidget,
    );
    expect(find.text('Combined 92/100, rank 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
  testWidgets(
    'compare three applicants retains tied ranks and actual evidence',
    (tester) async {
      await render(tester, const Size(1440, 900));
      for (var index = 0; index < 3; index++) {
        await tester.tap(find.byType(Checkbox).at(index));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Compare applicants'));
      await tester.pumpAndSettle();
      expect(find.text('92/100, rank 1'), findsOneWidget);
      expect(find.text('88/100, rank 2'), findsNWidgets(2));
      expect(find.text('8.5/10'), findsNWidgets(9));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rankings_comparison.png'),
      );
      await tester.tap(find.byTooltip('Close dialog'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Checkbox>(find.byType(Checkbox).first).value,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    },
  );
  testWidgets(
    'comparison reports missing evidence without hiding ranking values',
    (tester) async {
      await render(
        tester,
        const Size(1440, 900),
        service: RankingsFixtureService()..failReview = true,
      );
      for (var index = 0; index < 2; index++) {
        await tester.tap(find.byType(Checkbox).at(index));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Compare applicants'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Some detailed evidence'), findsOneWidget);
      expect(find.text('92/100, rank 1'), findsOneWidget);
      expect(find.text('Evidence unavailable'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
      SessionScope.invalidate();
      await tester.pumpAndSettle();
      expect(find.text('Session changed.'), findsWidgets);
      expect(find.text('92/100, rank 1'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    },
  );

  for (final size in [
    const Size(320, 740),
    const Size(1024, 700),
    const Size(1920, 1080),
  ]) {
    testWidgets('large text and dark mode at ${size.width}', (tester) async {
      await render(tester, size, scale: 1.5, dark: true);
      expect(tester.takeException(), isNull);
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
        expect(tester.takeException(), isNull);
      }
      tester.state<ScrollableState>(scroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      final candidate = find
          .byKey(const ValueKey('rankings-candidate-app-0'))
          .first;
      await tester.ensureVisible(candidate);
      await tester.pumpAndSettle();
      await tester.tap(candidate);
      await tester.pumpAndSettle();
      expect(find.text('Candidate report'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    });
  }
  testWidgets(
    'empty cohort and unavailable details do not fabricate decisions',
    (tester) async {
      await render(
        tester,
        const Size(1440, 900),
        service: RankingsFixtureService()..empty = true,
      );
      expect(find.text('No applicants yet'), findsOneWidget);
      expect(find.text('No scores yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
      await render(
        tester,
        const Size(1440, 900),
        service: RankingsFixtureService()..failDetails = true,
      );
      expect(find.text('Unavailable'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('decision-filter-pending')));
      await tester.pumpAndSettle();
      expect(find.text('Showing 0 of 8 applicants'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    },
  );
  testWidgets('short desktop keeps both panes usable', (tester) async {
    await render(tester, const Size(1440, 600));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
  testWidgets('mobile comparison scrolls across all selected applicants', (
    tester,
  ) async {
    await render(tester, const Size(390, 844));
    for (var index = 0; index < 3; index++) {
      final checkbox = find.byType(Checkbox).at(index);
      await tester.ensureVisible(checkbox);
      await tester.tap(checkbox);
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text('Compare applicants'));
    await tester.tap(find.text('Compare applicants'));
    await tester.pumpAndSettle();
    expect(find.text('92/100, rank 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/rankings_mobile_comparison.png'),
    );
    final horizontal = find
        .descendant(
          of: find.byType(Dialog),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        )
        .first;
    await tester.drag(horizontal, const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
  testWidgets('job picker removes stale workspace data after session changes', (
    tester,
  ) async {
    await render(tester, const Size(1440, 900));
    await tester.tap(find.text('Backend Engineer'));
    await tester.pumpAndSettle();
    SessionScope.invalidate();
    await tester.pumpAndSettle();
    expect(find.text('Engineering role 1'), findsNothing);
    expect(find.byKey(const ValueKey('job-search')), findsNothing);
    expect(find.text('Session changed.'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
}
