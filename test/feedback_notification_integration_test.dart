import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/candidate_feedback.dart';
import 'package:skillsense_ai/models/app_notification.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/models/recruitment_evidence.dart';
import 'package:skillsense_ai/services/feedback_service.dart';
import 'package:skillsense_ai/services/notification_service.dart';
import 'package:skillsense_ai/services/notification_navigation.dart';
import 'package:skillsense_ai/services/recruitment_review_controller.dart';
import 'package:skillsense_ai/services/session_scope.dart';
import 'package:skillsense_ai/screens/candidate/candidate_feedback_report_screen.dart';
import 'package:skillsense_ai/widgets/feedback_review_panel.dart';
import 'package:skillsense_ai/widgets/feedback_content_view.dart';
import 'recruitment_workflow_contract_test.dart' as previous;
import 'package:skillsense_ai/screens/candidate/candidate_interview_history_screen.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/services/media/interview_media_route_observer.dart';

Map<String, dynamic> content({Object? performance = 0}) => {
  'interview_summary': {
    'text': 'Measured summary',
    'performance_percentage': performance,
    'answer_coverage': 0.5,
    'assessed_questions': 1,
    'total_questions': 2,
  },
  'performance_dimensions': [
    {
      'id': 'technical.correctness',
      'label': 'Technical correctness',
      'percentage': 0,
      'assessed_answers': 1,
    },
  ],
  'strengths': [],
  'gaps': [
    {'dimension_id': 'technical.correctness', 'description': 'Supported gap'},
  ],
  'improvement_suggestions': [
    {
      'dimension_id': 'technical.correctness',
      'action': 'Practice transactions',
    },
  ],
  'limitations': ['Partial evidence'],
};
Map<String, dynamic> report({Object? performance = 0}) => {
  'id': 'report',
  'revision': 2,
  'contract_version': 'FEEDBACK_V1',
  'released_at': '2026-10-23T10:00:00Z',
  ...content(performance: performance),
  'recruiter_public_guidance': {
    'summary': 'Public coaching',
    'improvement_suggestions': ['Explain assumptions'],
  },
};
Map<String, dynamic> reviewJson({
  int edit = 3,
  bool released = false,
  bool retracted = false,
}) => {
  'id': 'report',
  'revision': 2,
  'contract_version': 'FEEDBACK_V1',
  'status': 'READY',
  'content_hash': 'frozen-hash',
  'content': content(),
  'evaluation': 'evaluation',
  'prepared_at': '2026-10-23T09:00:00Z',
  'released_at': released ? '2026-10-23T10:00:00Z' : null,
  'error_code': '',
  'edit_version': edit,
  'amendments': {
    'summary': 'Public coaching',
    'improvement_suggestions': ['Explain assumptions'],
  },
  'retracted_at': retracted ? '2026-10-23T11:00:00Z' : null,
};
CandidateFeedback envelope(
  String state, {
  String interview = 'interview',
  String application = 'app',
}) => CandidateFeedback.fromJson({
  'state': state,
  'interview': interview,
  'application': application,
  'report': report(),
});
const uuid = '11111111-1111-4111-8111-111111111111';
AppNotification notice(String type, {Object? links}) =>
    AppNotification.fromJson({
      'id': uuid,
      'type': type,
      'message': 'Server event',
      'links': links,
      'is_read': false,
      'created_at': '2026-10-23T10:00:00Z',
    });

class Fixture {
  final previous.Fixture base = previous.Fixture();
  final requests = <RequestOptions>[];
  bool conflict = false, released = false, retracted = false;
  int edit = 3;
  Fixture() {
    base.dio.interceptors.insert(
      0,
      InterceptorsWrapper(
        onRequest: (r, h) {
          if (r.path.endsWith('/feedback-review/')) {
            h.resolve(
              Response(
                requestOptions: r,
                data: {
                  'reports': [
                    reviewJson(
                      edit: edit,
                      released: released,
                      retracted: retracted,
                    ),
                  ],
                },
              ),
            );
          } else if (r.path.startsWith('/feedback/') && r.method == 'POST') {
            requests.add(r);
            if (conflict) {
              edit++;
              h.reject(
                DioException(
                  requestOptions: r,
                  response: Response(
                    requestOptions: r,
                    statusCode: 409,
                    data: {'detail': 'Stale feedback preview'},
                  ),
                ),
              );
            } else {
              if (r.path.endsWith('/release/')) released = true;
              if (r.path.endsWith('/retract/')) {
                retracted = true;
                edit++;
                base.version++;
              }
              if (r.path.endsWith('/edit/')) {
                edit++;
                base.version++;
              }
              h.resolve(
                Response(
                  requestOptions: r,
                  data: reviewJson(
                    edit: edit,
                    released: released,
                    retracted: retracted,
                  ),
                ),
              );
            }
          } else {
            h.next(r);
          }
        },
      ),
    );
  }
  RecruitmentReviewController controller() =>
      RecruitmentReviewController('app', service: base.service);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real Django endpoint responses parse in Flutter without DTO substitutions',
    () {
      final data =
          jsonDecode(
                File(
                  'verification/backend_feedback_contract.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      final released = CandidateFeedback.fromJson(
        Map<String, dynamic>.from(data['released']),
      );
      expect(released.state, FeedbackState.released);
      expect(released.report!.performance, 40);
      expect(
        released.report!.publicSummary,
        'Explain assumptions before the solution.',
      );
      final review = FeedbackReviewRevision.fromJson(
        Map<String, dynamic>.from(data['review']),
      );
      expect(review.content!.performance, released.report!.performance);
      expect(review.editVersion.value, 2);
      expect(
        CandidateFeedback.fromJson(
          Map<String, dynamic>.from(data['retracted']),
        ).report,
        isNull,
      );
      final inbox = PaginatedResponse<AppNotification>.fromJson(
        Map<String, dynamic>.from(data['withdrawal_notifications']),
        AppNotification.fromJson,
      );
      final retracted = inbox.results.firstWhere(
        (n) => n.event == NotificationEvent.feedbackRetracted,
      );
      expect(
        NotificationTarget.resolve(retracted, 'CANDIDATE')!.path,
        '/feedback/${released.report!.id}/',
      );
      expect(retracted.links.application!.value, released.applicationId);
      final text = jsonEncode(data['released']);
      for (final secret in [
        'SECRET_RECRUITER_NOTE',
        'PRIVATE_MODEL_TEXT',
        'integrity_flags',
        'attention',
      ]) {
        expect(text, isNot(contains(secret)));
      }
    },
  );
  testWidgets('recruiter releases only after seeing the exact safe preview', (
    tester,
  ) async {
    final f = Fixture();
    final controller = f.controller();
    await tester.runAsync(() => controller.refresh(poll: false));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AnimatedBuilder(
              animation: controller,
              builder: (_, __) => FeedbackReviewPanel(controller: controller),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Review and release'));
    await tester.pumpAndSettle();
    expect(find.text('Measured summary'), findsOneWidget);
    expect(find.text('Public coaching'), findsOneWidget);
    expect(f.requests, isEmpty);
    await tester.tap(find.text('Release this exact preview'));
    await tester.pumpAndSettle();
    expect(f.requests.single.data, {
      'expected_revision': 2,
      'expected_edit_version': 3,
    });
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  test(
    'identity lookup searches later pages without unsupported query filters',
    () async {
      final dio = Dio();
      final pages = <int>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            final page = r.queryParameters['page'] as int;
            pages.add(page);
            h.resolve(
              Response(
                requestOptions: r,
                data: {
                  'count': 2,
                  'next': page == 1 ? 'next-page' : null,
                  'previous': null,
                  'results': [
                    {
                      'state': 'UNRELEASED',
                      'application': 'app',
                      'interview': page == 1 ? 'other' : 'target',
                      'report': null,
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final rows = await FeedbackService.forIdentity(
        interviewId: 'target',
        client: dio,
      );
      expect(rows.results.single.interviewId, 'target');
      expect(pages, [1, 2]);
    },
  );
  testWidgets(
    'public guidance requires acknowledgment and submits exact draft versions',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = Fixture();
      final c = f.controller();
      await tester.runAsync(() => c.refresh(poll: false));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnimatedBuilder(
              animation: c,
              builder: (_, __) => SingleChildScrollView(
                child: FeedbackReviewPanel(controller: c),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Edit public guidance'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Private reason for guidance edit or withdrawal (required)',
        ),
        'Reviewed practice guidance',
      );
      final save = find.widgetWithText(
        FilledButton,
        'Save public guidance — preview again before release',
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(
        find.widgetWithText(TextField, 'Public coaching summary'),
        'Explain your assumptions',
      );
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(f.requests.single.path, '/feedback/report/edit/');
      expect(f.requests.single.data['expected_version'], 7);
      expect(f.requests.single.data['expected_edit_version'], 3);
      expect(f.requests.single.data['public_acknowledged'], true);
      expect(
        f.requests.single.data['amendments']['summary'],
        'Explain your assumptions',
      );
      expect(c.review!.feedback.single.editVersion.value, 4);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'reasoned withdrawal refreshes dependent review and disables re-release',
    (tester) async {
      final f = Fixture()..released = true;
      final c = f.controller();
      await tester.runAsync(() => c.refresh(poll: false));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AnimatedBuilder(
                animation: c,
                builder: (_, __) => FeedbackReviewPanel(controller: c),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Withdraw feedback'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Private reason (required)'),
        'Review corrected evidence',
      );
      await tester.pump();
      expect(f.requests, isEmpty);
      await tester.tap(find.text('Withdraw report'));
      await tester.pumpAndSettle();
      expect(f.requests.single.path, '/feedback/report/retract/');
      expect(f.requests.single.data, {
        'expected_version': 7,
        'expected_edit_version': 3,
        'reason': 'Review corrected evidence',
      });
      expect(find.text('Withdrawn · cannot be released again'), findsOneWidget);
      expect(find.text('Review and release'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
  testWidgets(
    'returning to covered feedback rereads withdrawal before displaying content',
    (tester) async {
      var state = 'RELEASED';
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [interviewMediaRouteObserver],
          home: CandidateFeedbackReportScreen(
            loadFeedback: (_) async =>
                PaginatedResponse(count: 1, results: [envelope(state)]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Covered')),
        ),
      );
      await tester.pumpAndSettle();
      state = 'RETRACTED';
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text('Measured summary'), findsNothing);
      expect(find.text('This feedback report was withdrawn'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'interview history has no sample scores and links by interview/application identity',
    (tester) async {
      Object? arguments;
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateInterviewHistoryScreen(
            loadApplications: () async => [],
            loadFeedback: () async => [
              CandidateFeedback.fromJson({
                'interview': 'ended',
                'application': 'app',
                'state': 'RELEASED',
                'report': report(),
              }),
            ],
            loadInterviews: () async => [
              Interview.fromJson({
                'id': 'ended',
                'application': 'app',
                'status': 'DONE',
                'workflow_state': 'EVALUATED',
                'completed_at': '2026-10-23T10:00:00Z',
              }),
              Interview.fromJson({
                'id': 'scheduled',
                'application': 'app',
                'status': 'SCHEDULED',
              }),
            ],
          ),
          onGenerateRoute: (settings) {
            arguments = settings.arguments;
            return MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Feedback target')),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Feedback released'), findsOneWidget);
      expect(find.text('Interview scheduled'), findsNothing);
      expect(find.textContaining('TechVerse'), findsNothing);
      await tester.ensureVisible(find.text('Feedback released'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Feedback released'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('View feedback'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View feedback'));
      await tester.pumpAndSettle();
      expect(arguments, {'interviewId': 'ended', 'applicationId': 'app'});
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final state in [
    'PENDING',
    'FAILED',
    'UNAVAILABLE',
    'UNRELEASED',
    'RETRACTED',
    'FUTURE',
  ]) {
    test('$state discards even accidentally supplied report content', () {
      expect(envelope(state).report, isNull);
    });
  }
  test(
    'genuine zero, missing measurement, coverage and public guidance remain distinct',
    () {
      final zero = CandidateFeedbackReport.fromJson(report());
      expect(zero.performance, 0);
      expect(zero.coverage, 0.5);
      expect(zero.dimensions.single.percentage, 0);
      expect(zero.publicSummary, 'Public coaching');
      expect(
        CandidateFeedbackReport.fromJson(report(performance: null)).performance,
        isNull,
      );
    },
  );
  for (final invalid in [-1, 101, double.nan, double.infinity, '80']) {
    test(
      'reject invalid feedback measurement $invalid',
      () => expect(
        () => CandidateFeedbackReport.fromJson(report(performance: invalid)),
        throwsFormatException,
      ),
    );
  }
  test('unsupported contract and impossible counts fail closed', () {
    expect(
      () => CandidateFeedbackReport.fromJson(
        report()..['contract_version'] = 'future',
      ),
      throwsFormatException,
    );
    final data = report();
    (data['interview_summary'] as Map)['assessed_questions'] = 3;
    expect(() => CandidateFeedbackReport.fromJson(data), throwsFormatException);
  });
  test(
    'candidate service uses opt-in list and report-specific identity',
    () async {
      final dio = Dio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            requests.add(r);
            h.resolve(
              Response(
                requestOptions: r,
                data: r.path == '/feedback/'
                    ? {
                        'count': 1,
                        'next': null,
                        'previous': null,
                        'results': [
                          {
                            'state': 'RETRACTED',
                            'interview': 'interview',
                            'application': 'app',
                            'report': null,
                          },
                        ],
                      }
                    : {
                        'state': 'RETRACTED',
                        'interview': 'interview',
                        'application': 'app',
                        'report': null,
                      },
              ),
            );
          },
        ),
      );
      expect(
        (await FeedbackService.list(client: dio)).results.single.report,
        isNull,
      );
      expect(requests.single.queryParameters, {
        'candidate': 'me',
        'contract': 'feedback-v1',
        'page': 1,
      });
      expect(
        (await FeedbackService.detail(uuid, client: dio)).state,
        FeedbackState.retracted,
      );
      expect(requests.last.path, '/feedback/$uuid/');
    },
  );
  test(
    'recruiter edit, release and retraction send exact independent versions',
    () async {
      final f = Fixture();
      final c = f.controller();
      addTearDown(c.dispose);
      await c.refresh(poll: false);
      final r = c.review!, row = r.feedback.single;
      await f.base.service.editFeedback(
        r,
        row,
        commandReason: 'Reviewed practice',
        acknowledged: true,
        amendments: {'summary': 'Public text'},
      );
      expect(f.requests.last.data, {
        'expected_version': 7,
        'expected_edit_version': 3,
        'reason': 'Reviewed practice',
        'public_acknowledged': true,
        'amendments': {'summary': 'Public text'},
      });
      await c.refresh(poll: false);
      await f.base.service.releaseFeedback(c.review!.feedback.single);
      expect(f.requests.last.data, {
        'expected_revision': 2,
        'expected_edit_version': 4,
      });
      await c.refresh(poll: false);
      await f.base.service.retractFeedback(
        c.review!,
        c.review!.feedback.single,
        'Corrected evidence review',
      );
      expect(f.requests.last.data, {
        'expected_version': 8,
        'expected_edit_version': 4,
        'reason': 'Corrected evidence review',
      });
    },
  );
  test(
    'private fields or missing public acknowledgment cannot be submitted',
    () async {
      final f = Fixture(), c = Fixture().controller();
      addTearDown(c.dispose);
      await c.refresh(poll: false);
      await expectLater(
        f.base.service.editFeedback(
          c.review!,
          c.review!.feedback.single,
          commandReason: 'Reason',
          acknowledged: false,
          amendments: {'summary': 'x'},
        ),
        throwsArgumentError,
      );
      await expectLater(
        f.base.service.editFeedback(
          c.review!,
          c.review!.feedback.single,
          commandReason: 'Reason',
          acknowledged: true,
          amendments: {'score': 100},
        ),
        throwsArgumentError,
      );
      expect(f.requests, isEmpty);
    },
  );
  test(
    '409 refreshes feedback but blocks replay until deliberate review',
    () async {
      final f = Fixture();
      final c = f.controller();
      addTearDown(c.dispose);
      await c.refresh(poll: false);
      final preview = c.review!;
      f.conflict = true;
      expect(
        await c.command(
          (_) => f.base.service.releaseFeedback(preview.feedback.single),
          reviewed: preview,
        ),
        isFalse,
      );
      expect(c.requiresReview, isTrue);
      expect(c.review!.feedback.single.editVersion.value, 4);
      expect(
        await c.command(
          (_) => f.base.service.releaseFeedback(preview.feedback.single),
        ),
        isFalse,
      );
      expect(f.requests, hasLength(1));
    },
  );
  test(
    'changed edit version while preview is open blocks release before HTTP',
    () async {
      final f = Fixture();
      final c = f.controller();
      addTearDown(c.dispose);
      await c.refresh(poll: false);
      final preview = c.review!;
      f.edit++;
      await c.refresh(poll: false);
      expect(
        await c.command(
          (_) => f.base.service.releaseFeedback(preview.feedback.single),
          reviewed: preview,
        ),
        isFalse,
      );
      expect(f.requests, isEmpty);
      expect(c.requiresReview, isTrue);
    },
  );
  for (final event in NotificationEvent.values.where(
    (v) => v != NotificationEvent.unknown,
  )) {
    test('${event.wire} resolves only for its intended role', () {
      final n = notice(
        event.wire,
        links: {
          'application_id': uuid,
          'interview_id': uuid,
          'question_set_id': uuid,
          'evaluation_id': uuid,
          'score_revision_id': uuid,
          'feedback_report_id': uuid,
        },
      );
      final candidate = {
        NotificationEvent.interviewScheduled,
        NotificationEvent.applicationStatusChanged,
        NotificationEvent.feedbackReleased,
        NotificationEvent.feedbackRetracted,
      }.contains(event);
      expect(
        NotificationTarget.resolve(n, candidate ? 'CANDIDATE' : 'RECRUITER'),
        isNotNull,
      );
      expect(
        NotificationTarget.resolve(n, candidate ? 'RECRUITER' : 'CANDIDATE'),
        isNull,
      );
    });
  }
  test('historical, unknown, malformed and URL links cannot navigate', () {
    expect(
      NotificationTarget.resolve(notice('feedback_released'), 'CANDIDATE'),
      isNull,
    );
    expect(
      NotificationTarget.resolve(
        notice('future', links: {'feedback_report_id': uuid}),
        'CANDIDATE',
      ),
      isNull,
    );
    expect(
      NotificationTarget.resolve(
        notice(
          'feedback_retracted',
          links: {'feedback_report_id': 'https://evil.invalid'},
        ),
        'CANDIDATE',
      ),
      isNull,
    );
  });
  test(
    'mark read sends exactly a JSON boolean and count comes from the server',
    () async {
      final dio = Dio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (r, h) {
            requests.add(r);
            h.resolve(
              Response(
                requestOptions: r,
                data: r.method == 'PATCH'
                    ? {
                        'id': uuid,
                        'type': 'feedback_retracted',
                        'message': 'Withdrawn',
                        'is_read': true,
                        'created_at': '2026-10-23T10:00:00Z',
                      }
                    : {'unread_count': 9},
              ),
            );
          },
        ),
      );
      await NotificationService.markRead(uuid, client: dio);
      expect(requests.single.data, {'is_read': true});
      expect(await NotificationService.unreadCount(client: dio), 9);
      NotificationService.publishUnread(9);
      SessionScope.invalidate();
      expect(NotificationService.unread.value, 0);
    },
  );
  testWidgets('withdrawal clears previously released content on refresh', (
    tester,
  ) async {
    var state = 'RELEASED';
    await tester.pumpWidget(
      MaterialApp(
        home: CandidateFeedbackReportScreen(
          loadFeedback: (_) async =>
              PaginatedResponse(count: 1, results: [envelope(state)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Measured summary'), findsOneWidget);
    state = 'RETRACTED';
    await tester.tap(find.byTooltip('Refresh feedback'));
    await tester.pumpAndSettle();
    expect(find.text('Measured summary'), findsNothing);
    expect(find.text('This feedback report was withdrawn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'candidate selects application identity rather than first result',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateFeedbackReportScreen(
            applicationId: 'app',
            loadFeedback: (_) async => PaginatedResponse(
              count: 2,
              results: [
                envelope('RELEASED', application: 'foreign'),
                envelope('UNRELEASED'),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Measured summary'), findsNothing);
      expect(find.text('Awaiting recruiter release'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('session switch discards released content and late requests', (
    tester,
  ) async {
    final pending = Completer<PaginatedResponse<CandidateFeedback>>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: CandidateFeedbackReportScreen(
          loadFeedback: (_) async {
            calls++;
            if (calls == 1) {
              return PaginatedResponse(
                count: 1,
                results: [envelope('RELEASED')],
              );
            }
            return pending.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Refresh feedback'));
    await tester.pump();
    SessionScope.invalidate();
    pending.complete(
      PaginatedResponse(count: 1, results: [envelope('RELEASED')]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Measured summary'), findsNothing);
    expect(find.textContaining('session changed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'same safe renderer previews guidance separately from measured evidence',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedbackContentView(
              content: FeedbackContent.fromJson({
                ...content(),
                'recruiter_public_guidance': {
                  'summary': '<script>literal</script>',
                },
              }),
            ),
          ),
        ),
      );
      expect(find.text('<script>literal</script>'), findsOneWidget);
      expect(find.text('Recruiter guidance'), findsOneWidget);
      expect(find.textContaining('0.0%'), findsWidgets);
    },
  );
  testWidgets(
    'retracted report has preview history but cannot be released or edited',
    (tester) async {
      final f = Fixture()
        ..released = true
        ..retracted = true;
      final c = f.controller();
      await tester.runAsync(() => c.refresh(poll: false));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FeedbackReviewPanel(controller: c),
            ),
          ),
        ),
      );
      expect(find.text('Review and release'), findsNothing);
      expect(find.text('Edit public guidance'), findsNothing);
      expect(find.text('Withdraw feedback'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
