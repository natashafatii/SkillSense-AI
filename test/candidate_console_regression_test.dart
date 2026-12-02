import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/candidate_feedback.dart';
import 'package:skillsense_ai/models/candidate_profile.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/models/user.dart';
import 'package:skillsense_ai/screens/candidate/candidate_feedback_report_screen.dart';
import 'package:skillsense_ai/services/feedback_service.dart';
import 'package:skillsense_ai/services/profile_service.dart';
import 'package:skillsense_ai/services/session_scope.dart';
import 'package:skillsense_ai/widgets/applicant_avatar_image.dart';
import 'package:skillsense_ai/widgets/candidate_avatar_image.dart';
import 'package:skillsense_ai/widgets/candidate_side_nav.dart';

Map<String, dynamic> report() => {
  'id': 'report-1',
  'revision': 1,
  'contract_version': 'FEEDBACK_V1',
  'released_at': '2026-10-22T12:00:00Z',
  'interview_summary': {
    'text': 'Validated answer summary',
    'performance_percentage': 0,
    'answer_coverage': 1,
    'assessed_questions': 1,
    'total_questions': 1,
  },
  'performance_dimensions': [],
  'strengths': [],
  'gaps': [],
  'improvement_suggestions': [],
  'limitations': [],
};
CandidateFeedback row(String state) => CandidateFeedback.fromJson({
  'interview': 'interview-$state',
  'application': 'application-1',
  'state': state,
  'report': report(),
});
PaginatedResponse<CandidateFeedback> page(List<CandidateFeedback> rows) =>
    PaginatedResponse(
      count: rows.length,
      next: null,
      previous: null,
      results: rows,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CandidateSideNav.resetPreferencesForTesting();
    ProfileService.currentProfileNotifier.value = CandidateProfile(
      user: UserSummary(
        id: 'candidate',
        email: 'candidate@example.test',
        role: 'CANDIDATE',
        createdAt: DateTime(2026),
      ),
      phone: '',
      location: '',
      linkedinUrl: '',
      portfolioUrl: '',
      headline: '',
    );
  });

  testWidgets('candidate avatars crop photos to a circle at high density', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetDevicePixelRatio);
    const url = 'https://img.clerk.com/example?width=32&height=32&fit=crop&v=1';
    final profile = ProfileService.currentProfileNotifier.value!
        .withProfileImageUrl(url);

    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            SizedBox.square(
              dimension: 80,
              child: CandidateAvatarImage(
                profile: profile,
                initialsStyle: const TextStyle(),
              ),
            ),
            const SizedBox.square(
              dimension: 36,
              child: ApplicantAvatarImage(
                imageUrl: url,
                initials: 'C',
                initialsStyle: TextStyle(),
              ),
            ),
          ],
        ),
      ),
    );

    final images = tester.widgetList<Image>(find.byType(Image));
    expect(images.map((image) => image.fit), [BoxFit.cover, BoxFit.cover]);
    expect(
      find.ancestor(of: find.byType(Image), matching: find.byType(ClipOval)),
      findsNWidgets(2),
    );
    final urls = images.map(
      (image) => Uri.parse((image.image as NetworkImage).url),
    );
    expect(urls.map((url) => url.queryParameters['width']), ['240', '192']);
    expect(urls.map((url) => url.queryParameters['height']), ['240', '192']);
    expect(urls.map((url) => url.queryParameters['fit']), [
      'scale-down',
      'scale-down',
    ]);
    expect(urls.map((url) => url.queryParameters['v']), ['1', '1']);
  });

  test(
    'feedback requests the supported contract and preserves pagination',
    () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.path, '/feedback/');
            expect(options.queryParameters, {
              'candidate': 'me',
              'contract': 'feedback-v1',
              'page': 2,
            });
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'count': 21,
                  'next': null,
                  'previous': '/feedback/?page=1',
                  'results': [
                    {
                      'interview': 'i',
                      'application': 'a',
                      'state': 'PENDING',
                      'report': null,
                    },
                  ],
                },
              ),
            );
          },
        ),
      );
      final result = await FeedbackService.list(page: 2, client: dio);
      expect(result.hasPrevious, isTrue);
      expect(result.results.single.report, isNull);
    },
  );

  test('unreleased and retracted payloads cannot reveal report content', () {
    for (final state in [
      'PENDING',
      'FAILED',
      'UNAVAILABLE',
      'UNRELEASED',
      'RETRACTED',
    ]) {
      expect(row(state).report, isNull);
    }
    expect(row('RELEASED').report!.performance, 0);
    final malformed = report();
    (malformed['interview_summary'] as Map)['performance_percentage'] =
        double.nan;
    expect(
      () => CandidateFeedbackReport.fromJson(malformed),
      throwsFormatException,
    );
  });

  testWidgets(
    'sidebar expansion and collapse have no intermediate Flex overflow',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                CandidateSideNav(
                  currentRoute: '/candidate/home',
                  onNavigate: (_) {},
                ),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var cycle = 0; cycle < 4; cycle++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        for (var frame = 0; frame < 15; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull);
        }
        expect(
          tester.getSize(find.byType(CandidateSideNav)).width,
          cycle.isEven ? 272 : 60,
        );
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('candidate sidebar opens Book interview from Interview Hub', (
    tester,
  ) async {
    final routes = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CandidateSideNav(
            currentRoute: '/candidate/home',
            initialExpanded: true,
            onNavigate: routes.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('BOOK INTERVIEW'), findsNothing);
    expect(find.text('Book interview'), findsNothing);

    await tester.tap(find.text('INTERVIEW HUB'));
    await tester.pumpAndSettle();
    expect(find.text('Interview lobby'), findsOneWidget);
    expect(find.text('Feedback'), findsOneWidget);
    await tester.tap(find.text('Book interview'));
    await tester.pumpAndSettle();
    expect(routes.last, '/candidate/interview-booking');
  });

  testWidgets(
    'an empty completed-interview list does not claim feedback is processing',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateFeedbackReportScreen(
            loadFeedback: (_) async => page([]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No feedback yet.'), findsOneWidget);
      expect(find.text('Feedback is being prepared'), findsNothing);
      expect(find.textContaining('Results are still processing'), findsNothing);
      expect(
        find.textContaining('Interview answer performance:'),
        findsNothing,
      );
    },
  );

  testWidgets('failed feedback shows retry and never sample results', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: CandidateFeedbackReportScreen(
          loadFeedback: (_) async => throw Exception('HTTP 400'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to load feedback. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('Interview answer performance:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'released genuine zero is shown; unreleased content stays hidden',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateFeedbackReportScreen(
            loadFeedback: (_) async =>
                page([row('UNRELEASED'), row('RELEASED')]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AWAITING RELEASE'), findsOneWidget);
      await tester.tap(find.text('RELEASED').first);
      await tester.pumpAndSettle();
      expect(find.text('Validated answer summary'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'an old response cannot restore feedback after session invalidation',
    (tester) async {
      final pending = Completer<PaginatedResponse<CandidateFeedback>>();
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateFeedbackReportScreen(
            loadFeedback: (_) => pending.future,
          ),
        ),
      );
      SessionScope.invalidate();
      pending.complete(page([row('RELEASED')]));
      await tester.pumpAndSettle();
      expect(find.text('Validated answer summary'), findsNothing);
      expect(find.textContaining('Your session changed.'), findsOneWidget);
    },
  );
}
