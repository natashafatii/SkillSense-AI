import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/candidate_profile.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/models/user.dart';
import 'package:skillsense_ai/screens/candidate/candidate_home_screen.dart';
import 'package:skillsense_ai/screens/candidate/candidate_profile_settings_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/media/interview_media_route_observer.dart';
import 'package:skillsense_ai/services/profile_service.dart';
import 'package:skillsense_ai/widgets/candidate_mobile_nav.dart';
import 'package:skillsense_ai/widgets/candidate_side_nav.dart';

import 'fixtures/app_fonts.dart';

CandidateProfile profile(int completion) => CandidateProfile(
  user: UserSummary(
    id: 'candidate',
    email: 'case@example.test',
    firstName: 'Test',
    lastName: 'Candidate',
    role: 'CANDIDATE',
    createdAt: DateTime.utc(2026),
  ),
  phone: '',
  location: '',
  linkedinUrl: '',
  portfolioUrl: 'https://example.test',
  headline: '',
  savedCompletionPercentage: completion,
);

Job job(String id, String title, double? score) => Job.fromJson({
  'id': id,
  'recruiter': 'recruiter',
  'title': title,
  'description': 'Requirements',
  'location': 'Lahore',
  'status': 'ACTIVE',
  'match_score': score,
  'created_at': '2026-10-01T00:00:00Z',
  'updated_at': '2026-10-01T00:00:00Z',
});

Application application({
  ApplicationStatus status = ApplicationStatus.scheduled,
}) => Application(
  id: status == ApplicationStatus.scheduled ? 'application' : 'interviewed',
  candidate: 'candidate',
  candidateEmail: 'case@example.test',
  job: 'job',
  jobTitle: 'Scheduled role',
  jobCompany: 'Scheduled employer',
  status: status,
  createdAt: DateTime.utc(2026),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Home and Profile use the same saved completion after an edit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1450, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'profile-test-token');
    ProfileService.clearCache();
    addTearDown(ApiClient.reset);
    addTearDown(() => ApiClient.setTokenSupplier(() async => null));
    addTearDown(ProfileService.clearCache);
    final client = await ApiClient.getInstance();
    var savedCompletion = 44;
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (request.path != '/candidates/profile/') {
            handler.resolve(Response(requestOptions: request, data: []));
            return;
          }
          if (request.method == 'PATCH') savedCompletion = 56;
          handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'user': profile(44).user.toJson(),
                'phone': '+923001234567',
                'location': savedCompletion == 56 ? 'Lahore' : '',
                'completion_percentage': savedCompletion,
              },
            ),
          );
        },
      ),
    );
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: CandidateHomeScreen(
          loadUser: () async {},
          loadApplications: () async => [],
          loadJobs: () async => [],
          loadInterviews: () async => [],
          loadResumes: () async => [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('44%'), findsOneWidget);
    expect(find.text('Help & Support'), findsNothing);

    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => const CandidateProfileSettingsScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.text('44%'), findsNWidgets(2));
    expect(find.text('43%'), findsNothing);
    expect(find.text('Help & Support'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Help & Support')).dx,
      lessThan(tester.getCenter(find.text('Sign out')).dx),
    );
    expect(
      tester.getCenter(find.text('Help & Support')).dy,
      closeTo(tester.getCenter(find.text('Sign out')).dy, 1),
    );

    await tester.runAsync(
      () => ProfileService.updateCandidateProfile({'location': 'Lahore'}),
    );
    await tester.pumpAndSettle();
    expect(find.text('56%'), findsNWidgets(2));
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .56,
    );
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('56%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, width, completion, hasHistory) in [
    ('new candidate', 320.0, 33, false),
    ('scheduled interview', 1450.0, 33, true),
    ('no upcoming interview', 1450.0, 33, true),
    ('complete profile', 860.0, 100, true),
    ('failed interview request', 390.0, 33, false),
  ]) {
    testWidgets('$label uses account data at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final scheduled = label == 'scheduled interview';
      if (scheduled) await tester.runAsync(loadAppTestFonts);
      final failed = label == 'failed interview request';
      final jobs = [
        job('explore', 'Unscored role', null),
        if (hasHistory) job('matched', 'Ranked role', 88),
      ];
      var interviewReads = 0;
      Object? routeArguments;
      final home = CandidateHomeScreen(
        loadUser: () async {},
        loadProfile: () async => profile(completion),
        loadApplications: () async => [
          if (hasHistory) application(),
          if (scheduled) application(status: ApplicationStatus.interviewed),
        ],
        loadResumes: () async => hasHistory
            ? [
                {'id': 'resume'},
              ]
            : [],
        loadJobs: () async => jobs,
        loadInterviews: () async {
          interviewReads++;
          if (failed) throw StateError('Interview request failed');
          return scheduled && interviewReads == 1
              ? [
                  Interview(
                    id: 'scheduled-id',
                    applicationId: 'application',
                    scheduledAt: DateTime.now().add(
                      const Duration(days: 2, hours: 3),
                    ),
                  ),
                ]
              : [];
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: [interviewMediaRouteObserver],
          theme: label == 'complete profile'
              ? ThemeData.dark()
              : ThemeData.light(),
          builder: scheduled
              ? (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.25)),
                  child: child!,
                )
              : null,
          home: home,
          onGenerateRoute: (settings) {
            routeArguments = settings.arguments;
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => Scaffold(body: Text(settings.name!)),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('New user'), findsNothing);
      expect(find.text('Interview set'), findsNothing);
      expect(
        find.byType(CandidateSideNav),
        width >= 900 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(CandidateMobileNav),
        width < 900 ? findsOneWidget : findsNothing,
      );
      if (completion == 100) {
        expect(find.text('Profile complete'), findsOneWidget);
      } else {
        expect(find.text('33%'), findsOneWidget);
      }
      if (hasHistory) {
        expect(find.text('Matched for you'), findsOneWidget);
        expect(find.text('Ranked role'), findsOneWidget);
        expect(find.text('Unscored role'), findsNothing);
      } else {
        expect(find.text('Jobs to explore'), findsOneWidget);
        expect(find.text('Unscored role'), findsOneWidget);
        expect(find.text('MATCHED'), findsNothing);
      }
      if (scheduled) {
        final scheduledStatus = tester.getRect(
          find.text('Interview scheduled'),
        );
        final interviewedStatus = tester.getRect(find.text('Interviewed'));
        expect(scheduledStatus.height, closeTo(interviewedStatus.height, .5));
        expect(scheduledStatus.right, closeTo(interviewedStatus.right, .5));
        expect(
          find.byKey(const Key('candidate-home-interview-countdown')),
          findsOneWidget,
        );
        expect(
          find.text('Scheduled employer · AI-guided video interview'),
          findsOneWidget,
        );
        await tester.tap(find.text('Open interview lobby'));
        await tester.pumpAndSettle();
        expect(find.text('/candidate/interview-lobby'), findsOneWidget);
        expect(routeArguments, 'scheduled-id');
        Navigator.of(
          tester.element(find.text('/candidate/interview-lobby')),
        ).pop();
        await tester.pumpAndSettle();
        expect(interviewReads, 2);
        expect(find.text('No upcoming interviews'), findsOneWidget);
      } else if (failed) {
        expect(
          find.text('Unable to load upcoming interviews.'),
          findsOneWidget,
        );
        expect(find.text('No upcoming interviews'), findsNothing);
      } else {
        expect(
          find.text(
            hasHistory
                ? 'No upcoming interviews'
                : 'Your first interview starts here',
          ),
          findsOneWidget,
        );
      }
      if (label == 'no upcoming interview') {
        expect(
          tester
              .getSize(find.byKey(const ValueKey('candidate-home-empty-hero')))
              .height,
          inInclusiveRange(164, 185),
        );
        expect(
          tester
              .getSize(
                find.byKey(const ValueKey('candidate-home-applications')),
              )
              .height,
          closeTo(554, 4),
        );

        final hero = tester.getTopLeft(find.text('No upcoming interviews'));
        final apps = tester.getTopLeft(find.text('Your applications'));
        final profile = tester.getTopLeft(find.text('Profile strength'));
        final matches = tester.getTopLeft(find.text('Matched for you'));
        expect(apps.dy, greaterThan(hero.dy));
        expect(apps.dx, closeTo(hero.dx, 10));
        expect(profile.dx, greaterThan(apps.dx));
        expect(matches.dy, greaterThan(profile.dy));
        expect(
          find.widgetWithText(FilledButton, 'Browse jobs'),
          findsOneWidget,
        );
        expect(find.textContaining('Good '), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
