import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/screens/hr/schedule_interview_screen.dart';
import 'package:skillsense_ai/services/notification_service.dart';
import 'package:skillsense_ai/widgets/global_search.dart';
import 'package:skillsense_ai/widgets/recruiter_top_bar.dart';

import 'interview_preparation_contract_test.dart'
    show applicationJson, mockClient, question, respond, setJson;

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  final job = Job.fromJson({
    'id': 'job-1',
    'recruiter': 'r',
    'title': 'Frontend Engineer',
    'description': 'Build products',
    'location': 'Lahore',
    'status': 'ACTIVE',
    'created_at': '2026-10-22T00:00:00Z',
    'updated_at': '2026-10-22T00:00:00Z',
  });
  final application = Application.fromJson({
    ...applicationJson(stage: 'SHORTLISTED'),
    'candidate_name': 'Ayesha Khan',
  });

  testWidgets('desktop scheduler uses recruiter search and notifications', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => NotificationService.publishUnread(0));
    NotificationService.publishUnread(1);
    await tester.pumpWidget(
      MaterialApp(
        routes: {
          '/recruiter/notifications': (_) =>
              const Scaffold(body: Text('Notifications page')),
        },
        home: ScheduleInterviewScreen(loadJobs: () async => []),
      ),
    );
    await tester.pumpAndSettle();

    final topBar = find.byType(RecruiterTopBar);
    final search = find.byKey(const Key('web-global-search-field'));
    final bell = find.byKey(const Key('recruiter-top-bell'));
    expect(tester.getSize(topBar).height, 58);
    expect(tester.getSize(search), const Size(298, 32));
    expect(find.text('Recruitment'), findsOneWidget);
    expect(find.text('Interviews'), findsOneWidget);
    expect(
      find.descendant(of: bell, matching: find.byType(CircleAvatar)),
      findsOneWidget,
    );
    await tester.tap(search);
    await tester.pumpAndSettle();
    final dialog = find.byType(GlobalSearchDialog);
    expect(dialog, findsOneWidget);
    Navigator.of(tester.element(dialog)).pop();
    await tester.pumpAndSettle();
    await tester.tap(bell);
    await tester.pumpAndSettle();
    expect(find.text('Notifications page'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 700.0, 701.0, 900.0, 1440.0]) {
    testWidgets('schedule uses reference breakpoints at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (_, child) => RepaintBoundary(
            key: const ValueKey('schedule-reference-capture'),
            child: child!,
          ),
          home: ScheduleInterviewScreen(
            loadJobs: () async => [job],
            loadForJob: (_) async => [application],
            loadBooked: (_) async => [],
            questionClient: mockClient(
              (r, h) => respond(
                r,
                h,
                setJson(
                  approved: true,
                  questions: [
                    question('q1', 'Tell us about your experience.', 0),
                    question('q2', 'Describe an accessible form.', 1),
                    question('q3', 'How do you test a responsive layout?', 2),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('3 questions'), findsOneWidget);
      expect(find.text('Tell us about your experience.'), findsOneWidget);
      final setup = find.byKey(const Key('schedule-candidate-card'));
      final invitation = find.byKey(const Key('schedule-invitation-card'));
      if (width > 700) {
        expect(
          tester.getTopLeft(invitation).dx,
          greaterThan(tester.getTopRight(setup).dx),
        );
      } else {
        expect(
          tester.getTopLeft(invitation).dy,
          greaterThan(tester.getBottomLeft(setup).dy),
        );
      }
      expect(
        tester.getSize(find.byKey(const Key('schedule-date'))).height,
        greaterThanOrEqualTo(width < 600 ? 48 : 40),
      );
      expect(
        tester.getSize(find.byKey(const Key('schedule-time'))).height,
        greaterThanOrEqualTo(width < 600 ? 48 : 40),
      );

      expect(find.text('Tell us about your experience.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (width == 390 || width == 1440) {
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byKey(const Key('schedule-scroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        position.jumpTo(0);
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('schedule-reference-capture')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final dir = await Directory(
            'verification/schedule-qa',
          ).create(recursive: true);
          await File(
            '${dir.path}/flutter-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
    });
  }

  testWidgets(
    'fixed scheduling enforces bookings and sends only the approved revision',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final day = DateTime.now().toUtc().add(const Duration(days: 3, hours: 5));
      final booked = DateTime.utc(day.year, day.month, day.day, 4);
      final sent = DateTime.utc(day.year, day.month, day.day, 5);
      var questions = setJson();
      var sendCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ScheduleInterviewScreen(
            loadJobs: () async => [job],
            loadForJob: (_) async => [application],
            loadBooked: (_) async => [
              Interview(
                id: 'booked',
                applicationId: 'other',
                scheduledAt: booked,
              ),
            ],
            questionClient: mockClient((r, h) {
              if (r.method == 'PATCH') {
                expect(r.data, {
                  'operation': 'approve',
                  'expected_revision': 8,
                });
                questions = setJson(revision: 9, approved: true);
              }
              respond(r, h, questions);
            }),
            sendInvite: (id, time, setId, revision) async {
              expect(id, application.id);
              expect(time, sent);
              expect(time.isUtc, isTrue);
              expect(setId, 'set-1');
              expect(revision, 9);
              sendCount++;
              return Interview(
                id: 'new',
                applicationId: id,
                scheduledAt: time,
                workflowState: 'SCHEDULED',
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final send = find.byKey(const Key('schedule-review-send'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull);

      await tester.tap(find.byKey(const Key('schedule-date')));
      await tester.pumpAndSettle();
      final dateDialog = find.byType(DatePickerDialog);
      await tester.tap(
        find
            .descendant(of: dateDialog, matching: find.byType(IconButton))
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: dateDialog, matching: find.byType(TextField)),
        '${day.month}/${day.day}/${day.year}',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('9:00 AM'), findsOneWidget);

      Future<void> setHour(String hour) async {
        await tester.tap(find.byKey(const Key('schedule-time')));
        await tester.pumpAndSettle();
        final timeDialog = find.byType(TimePickerDialog);
        if (hour != '9') {
          await tester.enterText(
            find
                .descendant(of: timeDialog, matching: find.byType(TextField))
                .first,
            hour,
          );
        }
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }

      await setHour('9');
      expect(
        find.text(
          'An interview is already booked at this time. Choose another time.',
        ),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await setHour('10');
      expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(sendCount, 0);
      expect(find.text('Manual wording'), findsOneWidget);

      final approve = find.text('Approve question set');
      await tester.ensureVisible(approve);
      await tester.tap(approve);
      await tester.pumpAndSettle();
      expect(find.text('Approved for scheduling'), findsOneWidget);
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(sendCount, 0);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Send invitation').last,
      );
      await tester.pumpAndSettle();
      expect(sendCount, 1);
      expect(
        find.text('Review evidence, reschedule or schedule another attempt'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'sends a flexible deadline and only the selected delivery channel',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final day = DateTime.now().toUtc().add(const Duration(days: 3, hours: 5));
      final deadline = DateTime.utc(day.year, day.month, day.day, 4);
      final posted = <Map<String, dynamic>>[];
      final interview = {
        'id': 'flexible-attempt',
        'application': application.id,
        'status': 'SCHEDULED',
        'workflow_state': 'SCHEDULED',
        'deadline_at': deadline.toIso8601String(),
      };
      final api = mockClient((request, handler) {
        switch ((request.method, request.path)) {
          case ('POST', '/interviews/'):
            posted.add(Map<String, dynamic>.from(request.data as Map));
            respond(request, handler, interview, status: 201);
          case ('GET', '/interviews/flexible-attempt/'):
            respond(request, handler, interview);
          case ('GET', '/applications/application-1/'):
            respond(request, handler, applicationJson(stage: 'SCHEDULED'));
          default:
            throw StateError(
              'Unexpected request ${request.method} ${request.path}',
            );
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ScheduleInterviewScreen(
            loadJobs: () async => [job],
            loadForJob: (_) async => [application],
            loadBooked: (_) async => [
              Interview(
                id: 'fixed',
                applicationId: 'other',
                scheduledAt: deadline,
              ),
            ],
            questionClient: mockClient(
              (r, h) => respond(r, h, setJson(approved: true)),
            ),
            interviewClient: api,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Flexible deadline'));
      await tester.pumpAndSettle();
      expect(find.text('Deadline date'), findsOneWidget);
      expect(find.text('Start by'), findsOneWidget);
      expect(find.text('Booked times'), findsNothing);

      await tester.tap(find.byKey(const Key('schedule-date')));
      await tester.pumpAndSettle();
      final dateDialog = find.byType(DatePickerDialog);
      await tester.tap(
        find
            .descendant(of: dateDialog, matching: find.byType(IconButton))
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: dateDialog, matching: find.byType(TextField)),
        '${day.month}/${day.day}/${day.year}',
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('schedule-time')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final send = find.byKey(const Key('schedule-review-send'));
      await tester.tap(find.text('Email invitation'));
      await tester.tap(find.text('In-app invitation'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.tap(find.text('In-app invitation'));
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(posted, isEmpty);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Send invitation').last,
      );
      await tester.pumpAndSettle();
      expect(posted, [
        {
          'application': application.id,
          'deadline_at': deadline.toIso8601String(),
          'notify_email': false,
          'question_set': 'set-1',
          'expected_revision': 8,
        },
      ]);
      expect(
        find.text('Review evidence or extend the deadline'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'flexible admission closes at the deadline and leaves a live interview joinable',
    () {
      final deadline = DateTime.utc(2030, 4, 20);
      Interview parse(String status) => Interview.fromJson({
        'id': 'deadline',
        'status': status,
        'workflow_state': status == 'LIVE' ? 'IN_PROGRESS' : 'SCHEDULED',
        'deadline_at': deadline.toIso8601String(),
        'question_readiness': {
          'state': 'READY',
          'approved_question_count': 2,
          'can_start': true,
        },
      });
      final invitation = parse('SCHEDULED');
      expect(
        invitation.canJoinAt(deadline.subtract(const Duration(days: 3))),
        isTrue,
      );
      expect(invitation.canJoinAt(deadline), isFalse);
      expect(
        parse('LIVE').canJoinAt(deadline.add(const Duration(hours: 1))),
        isTrue,
      );
    },
  );
}
