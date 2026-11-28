import 'fixtures/app_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/screens/application_screening_screen.dart';
import 'package:skillsense_ai/widgets/question_preparation_panel.dart';
import 'package:skillsense_ai/widgets/screening_visuals.dart';
import 'application_screening_test.dart' as screening;
import 'recruitment_workflow_contract_test.dart' as review;
import 'package:skillsense_ai/screens/hr/recruitment_review_screen.dart';
import 'package:skillsense_ai/screens/hr/schedule_interview_screen.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/models/interview.dart';

Future<void> capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final target = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    final image = await target.toImage();
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('verification').createSync();
    File('verification/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
  });
}

void viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget shell(Widget child) => MaterialApp(
  theme: ThemeData(fontFamily: 'Inter'),
  home: RepaintBoundary(key: const ValueKey('capture'), child: child),
);

void main() {
  setUpAll(loadAppTestFonts);

  for (final size in [
    const Size(1440, 1000),
    const Size(390, 844),
    const Size(320, 720),
  ]) {
    testWidgets(
      'recruiter screening filters, paginates and records a reason at $size',
      (tester) async {
        viewport(tester, size);
        final row = screening.fixture();
        final assessment = row['assessment'] as Map;
        row.addAll({
          'candidate_name': 'Natasha Fatima',
          'job_title': 'Senior Software Engineer – Frontend and Mobile',
          'job_company': 'UmerCorps',
          'resume': null,
          'resume_id': null,
          'status': 'UNDER_REVIEW',
          'eligible_for_interview': false,
          'allowed_actions': ['shortlist', 'reject'],
          'assessment': {
            ...assessment,
            'match_score': 49.32,
            'threshold': 66,
            'outcome': 'UNDER_REVIEW',
            'eligibility': 'UNKNOWN',
            'missing_skills': [
              'React',
              'Vue.js',
              'React Native',
              'Next.js',
              'Redux',
            ],
            'criteria_results': [
              for (var i = 0; i < 11; i++)
                {
                  'kind': 'skill',
                  'requirement': 'Skill $i',
                  'status': i < 4 ? 'PASS' : 'UNKNOWN',
                  'evidence': i < 4 ? 'Evidence $i' : '',
                },
            ],
          },
        });
        var application = Application.fromJson(row);
        var actions = 0;
        await tester.pumpWidget(
          shell(
            ApplicationScreeningScreen(
              applicationId: application.id,
              roleProvider: () => 'RECRUITER',
              loadApplication: (_) async => application,
              performAction: (current, action, reason) async {
                actions++;
                expect(action, 'reject');
                expect(reason, 'Reviewed required skill evidence.');
                application = Application.fromJson({
                  ...row,
                  'status': 'REJECTED',
                  'allowed_actions': [],
                  'history': [
                    {
                      'source': 'MANUAL',
                      'from_status': 'UNDER_REVIEW',
                      'to_status': 'REJECTED',
                      'reason': reason,
                    },
                  ],
                });
                return application;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Manual screening decision required'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (size.width != 320) {
          await capture(tester, 'screening-${size.width.toInt()}');
        }
        if (size.width == 1440) {
          await tester.tap(find.byKey(const Key('web-global-search-field')));
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsOneWidget);
          await tester.enterText(find.byType(TextField).last, 'history');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.byType(Dialog))).pop();
          await tester.pumpAndSettle();
        }
        final next = find.text('Next');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(find.text('Skill 10'), findsOneWidget);
        final verified = find.text('Verified').first;
        await tester.ensureVisible(verified);
        await tester.tap(verified);
        await tester.pumpAndSettle();
        expect(find.text('Skill 10'), findsNothing);
        final reject = find.text('Reject application');
        await tester.ensureVisible(reject);
        await tester.tap(reject);
        await tester.pumpAndSettle();
        expect(actions, 0);
        expect(
          find.text('Enter a reason before shortlisting or rejecting.'),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.decoration?.hintText ==
                    'Explain the evidence or reasoning behind your decision.',
          ),
        );
        await tester.enterText(
          find.byWidgetPredicate(
            (w) =>
                w is TextField &&
                w.decoration?.hintText ==
                    'Explain the evidence or reasoning behind your decision.',
          ),
          'Reviewed required skill evidence.',
        );
        await tester.ensureVisible(reject);
        await tester.tap(reject);
        await tester.pumpAndSettle();
        expect(actions, 1);
        expect(find.text('Manually rejected'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets(
      'compact interview draft edits, approves and continues at $size',
      (tester) async {
        viewport(tester, size);
        final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'));
        final draft = <String, dynamic>{
          'id': 'draft',
          'revision': 2,
          'generation_status': 'READY',
          'approved_at': null,
          'questions': <Map<String, dynamic>>[
            for (final (index, category) in [
              'TECHNICAL',
              'BEHAVIORAL',
              'SITUATIONAL',
            ].indexed)
              {
                'id': 'question-$index',
                'category': category,
                'position': index,
                'source': 'GENERATED',
                'text':
                    'Describe how you would evaluate the evidence and verify the outcome for question $index.',
              },
          ],
        };
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              if (request.method == 'PATCH') {
                final data = request.data as Map;
                if (data['operation'] == 'add') {
                  (draft['questions'] as List).add({
                    'id': 'manual',
                    'category': data['category'],
                    'position': 3,
                    'source': 'MANUAL',
                    'text': data['text'],
                  });
                  draft['revision'] = 3;
                }
                if (data['operation'] == 'approve') {
                  draft['approved_at'] = '2026-11-22T12:00:00Z';
                }
              }
              handler.resolve(Response(requestOptions: request, data: draft));
            },
          ),
        );
        var scheduled = false;
        await tester.pumpWidget(
          shell(
            Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: QuestionPreparationPanel(
                  applicationId: 'a',
                  client: dio,
                  onApprovalChanged: (_, _) {},
                  onSchedule: () => scheduled = true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Interview coverage'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await capture(tester, 'screening-questions-${size.width.toInt()}');
        await tester.tap(find.text('Add question'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextFormField),
          'A real manually entered question.',
        );
        final save = find.descendant(
          of: find.byType(ScreeningDialog),
          matching: find.text('Add question'),
        );
        expect(save, findsOneWidget);
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect((draft['questions'] as List).length, 4);
        expect(find.text('A real manually entered question.'), findsOneWidget);
        final approve = find.text('Approve question set');
        await tester.ensureVisible(approve);
        await tester.tap(approve);
        await tester.pumpAndSettle();
        final schedule = find.text('Continue to scheduling');
        await tester.ensureVisible(schedule);
        await tester.tap(schedule);
        expect(scheduled, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final size in [
    const Size(1440, 1000),
    const Size(390, 844),
    const Size(320, 720),
  ]) {
    testWidgets('compact live review opens every section at $size', (
      tester,
    ) async {
      viewport(tester, size);
      final fixture = review.Fixture();
      await tester.pumpWidget(
        shell(
          RecruitmentReviewScreen(
            applicationId: 'app',
            service: fixture.service,
            compactScreening: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Interview evidence & decisions'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (size.width != 320) {
        await capture(tester, 'screening-review-${size.width.toInt()}');
      }
      for (final tab in [
        'Evidence',
        'Evaluation',
        'Feedback',
        'History',
        'Decision',
      ]) {
        final button = find.widgetWithText(TextButton, tab).first;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
        if (tab == 'Evaluation') {
          expect(find.text('Answers and extracted evidence'), findsOneWidget);
          if (size.width != 320) {
            await capture(tester, 'screening-evaluation-${size.width.toInt()}');
          }
        }
        if (tab == 'Decision') {
          expect(find.text('No decision yet'), findsOneWidget);
          expect(find.text('Hire'), findsOneWidget);
          if (size.width != 320) {
            await capture(tester, 'screening-decision-${size.width.toInt()}');
          }
        }
      }
    });
  }

  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets(
      'compact schedule pins the applicant and sends the approved revision at $size',
      (tester) async {
        viewport(tester, size);
        final row = screening.fixture();
        final app = Application.fromJson(row);
        final job = Job.fromJson({
          'id': app.job,
          'recruiter': 'r',
          'title': app.jobTitle,
          'description': 'Engineer',
          'location': 'Lahore',
          'status': 'ACTIVE',
          'created_at': '2026-10-22T00:00:00Z',
          'updated_at': '2026-10-22T00:00:00Z',
        });
        final dio = Dio();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: {
                    'id': 'set-1',
                    'revision': 4,
                    'generation_status': 'READY',
                    'approved_at': '2026-10-22T00:00:00Z',
                    'questions': [
                      {
                        'id': 'q1',
                        'position': 0,
                        'text': 'Explain transaction boundaries.',
                        'category': 'TECHNICAL',
                        'source': 'GENERATED',
                      },
                    ],
                  },
                ),
              );
            },
          ),
        );
        var sends = 0;
        await tester.pumpWidget(
          shell(
            ScheduleInterviewScreen(
              jobId: app.job,
              applicationId: app.id,
              compactScreening: true,
              questionClient: dio,
              loadJobs: () async => [job],
              loadForJob: (_) async => [app],
              loadBooked: (_) async => [],
              sendInvite: (id, time, draft, revision) async {
                sends++;
                expect(id, app.id);
                expect(draft, 'set-1');
                expect(revision, 4);
                expect(time.isAfter(DateTime.now()), isTrue);
                return Interview(
                  id: 'booked',
                  applicationId: id,
                  scheduledAt: time,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final send = find.widgetWithText(ScreeningButton, 'Send invitation');
        expect(tester.widget<ScreeningButton>(send).onPressed, isNull);
        expect(find.text('1 question approved · Revision 4'), findsOneWidget);
        await capture(tester, 'screening-schedule-${size.width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('schedule-date')));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Next month'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('15').last);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('schedule-time')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(tester.widget<ScreeningButton>(send).onPressed, isNotNull);
        await tester.ensureVisible(send);
        await tester.tap(send);
        await tester.pumpAndSettle();
        expect(sends, 1);
        expect(find.text('Scheduled interview'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
