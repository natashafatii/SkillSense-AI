import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/screens/hr/candidate_report_screen.dart';
import 'package:skillsense_ai/services/app_theme_controller.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/widgets/recruiter_scaffold.dart';
import 'package:skillsense_ai/widgets/recruiter_side_nav.dart';

import 'recruitment_workflow_contract_test.dart' as fixtures;

void main() {
  for (final width in [320.0, 1440.0]) {
    testWidgets('job picker fits and opens the applicant picker at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => 'report-test-token');
      addTearDown(ApiClient.reset);
      final client = await ApiClient.getInstance();
      final requests = <String>[];
      client.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request.path);
            final rows = switch (request.path) {
              '/jobs/' => [
                {
                  'id': 'job-1',
                  'title': 'Frontend Engineer',
                  'recruiter': 'owner',
                  'description': '',
                  'location': 'Remote',
                  'status': 'ACTIVE',
                  'created_at': '2026-10-22T08:00:00Z',
                  'updated_at': '2026-10-22T08:00:00Z',
                },
              ],
              '/applications/' => [
                {
                  ...fixtures.app(),
                  'job': 'job-1',
                  'candidate_name': 'Report Candidate',
                },
              ],
              _ => [],
            };
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {'count': rows.length, 'next': null, 'results': rows},
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: RecruiterScaffold(
            currentRoute: '/recruiter/candidate-report',
            body: CandidateReportScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.byType(DropdownMenu<String>);
      expect(find.text('Select a job'), findsOneWidget);
      expect(tester.getSize(picker).width, lessThanOrEqualTo(300));
      await tester.tap(
        find.descendant(of: picker, matching: find.byType(TextField)),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'Front',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Frontend Engineer').hitTestable().last);
      await tester.pumpAndSettle();
      expect(requests, contains('/applications/'));
      expect(find.text('Select an applicant'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 980.0, 1440.0]) {
    testWidgets('renders the source report and frozen evidence at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = fixtures.Fixture();
      final questions = [
        ...fixtures.interview()['questions'] as List,
        for (var index = 2; index <= 9; index++)
          {
            'id': 'question-$index',
            'text': 'Question $index · ${'Extended interview question. ' * 12}',
            'category': 'TECHNICAL',
          },
      ];
      final strengths = [
        for (var index = 1; index <= 12; index++)
          'Finding $index · ${'Extended evaluation finding. ' * 12}',
      ];
      fixture.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final Object result;
            if (request.path == '/interviews/') {
              result = [
                {...fixtures.interview(), 'questions': questions},
              ];
            } else if (request.path.endsWith('/evaluations/')) {
              final evaluation = fixtures.evaluation();
              final answer = (evaluation['answers'] as List).single as Map;
              result = {
                'transcript': {'state': 'READY'},
                'evaluations': [
                  {
                    ...evaluation,
                    'answers': [
                      {...answer, 'strengths': strengths},
                    ],
                  },
                ],
              };
            } else {
              handler.next(request);
              return;
            }
            fixture.requests.add(request);
            handler.resolve(
              Response(requestOptions: request, data: result, statusCode: 200),
            );
          },
        ),
      );
      final theme = AppThemeController(null);
      addTearDown(theme.dispose);
      theme.value = ThemeMode.dark;
      await tester.pumpWidget(
        AppThemeScope(
          controller: theme,
          child: ValueListenableBuilder<ThemeMode>(
            valueListenable: theme,
            builder: (context, mode, _) => MaterialApp(
              themeMode: mode,
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              home: RecruiterScaffold(
                currentRoute: '/recruiter/candidate-report',
                body: CandidateReportScreen(
                  applicationId: 'app',
                  workflow: fixture.service,
                  loadApplication: (_) async => Application.fromJson({
                    ...fixtures.app(),
                    'job': '',
                    'candidate_name': 'Report Candidate',
                    'decision': {
                      'outcome': 'HIRE',
                      'reason': 'Recorded rationale',
                    },
                    'match_score': 60.25,
                    'assessment': {
                      'revision': 1,
                      'status': 'SUCCEEDED',
                      'criteria_results': [
                        {
                          'kind': 'skill',
                          'requirement': 'SQL',
                          'status': 'PASS',
                          'evidence': 'Stored resume evidence',
                        },
                      ],
                    },
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Report Candidate'), findsWidgets);
      expect(find.text('Recorded rationale'), findsOneWidget);
      expect(find.text('Stored resume evidence'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('“yes”'), findsOneWidget);
      expect(find.text(strengths.last), findsNothing);
      final findings = find.text('View all findings (12)');
      await tester.ensureVisible(findings);
      await tester.tap(findings);
      await tester.pumpAndSettle();
      expect(find.text(strengths.last), findsOneWidget);
      await tester.tap(find.byTooltip('Close details'));
      await tester.pumpAndSettle();
      final frozenQuestion = find.text('Frozen wording');
      await tester.ensureVisible(frozenQuestion);
      await tester.tap(frozenQuestion);
      await tester.pumpAndSettle();
      expect(find.text('“yes”'), findsNothing);
      await tester.tap(frozenQuestion);
      await tester.pumpAndSettle();
      expect(find.text('“yes”'), findsOneWidget);
      expect(find.text('Server rationale'), findsOneWidget);
      final plan = find.text('View 9 questions');
      await tester.ensureVisible(plan);
      await tester.tap(plan);
      await tester.pumpAndSettle();
      expect(
        find.text((questions.last as Map)['text'] as String),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close details'));
      await tester.pumpAndSettle();
      expect(find.text('Unrated'), findsWidgets);

      final sharedSidebar = find.byType(RecruiterSideNav);
      final reportSections = find.byType(PopupMenuButton<int>);
      expect(sharedSidebar, width >= 900 ? findsOneWidget : findsNothing);
      expect(reportSections, width >= 900 ? findsOneWidget : findsNothing);
      if (width >= 900) {
        await tester.tap(reportSections);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(PopupMenuItem<int>, 'Answer evidence'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Answer evidence').hitTestable(), findsOneWidget);
      }
      expect(
        Theme.of(
          tester.element(find.text('Candidate report').first),
        ).brightness,
        Brightness.dark,
      );
      theme.value = ThemeMode.light;
      await tester.pumpAndSettle();
      expect(
        Theme.of(
          tester.element(find.text('Candidate report').first),
        ).brightness,
        Brightness.light,
      );
      final review = find.widgetWithText(FilledButton, 'Review decision');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      expect(find.text('Recruiter decision').hitTestable(), findsOneWidget);
      expect(
        fixture.requests.where(
          (request) => request.path.endsWith('/evaluations/'),
        ),
        hasLength(1),
      );
      expect(
        fixture.requests.where((request) => request.method == 'POST'),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
