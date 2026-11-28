import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/screens/application_screening_screen.dart';
import 'package:skillsense_ai/services/application_service.dart';

// Exported by Django's test_filter_identity_score_and_counts, not an invented API shape.
Map<String, dynamic> fixture() => Map<String, dynamic>.from(
  jsonDecode(
        File('test/fixtures/screening_application.json').readAsStringSync(),
      )
      as Map,
);

void main() {
  test(
    'real backend shortlist response parses with assessment and readiness',
    () {
      final app = Application.fromJson(fixture());
      expect(app.status, ApplicationStatus.screened);
      expect(app.status.value, 'SHORTLISTED');
      expect(app.eligibleForInterview, isTrue);
      expect(app.resumeScore, 82);
      expect(app.assessment!['status'], 'SUCCEEDED');
    },
  );

  test('manual screening action sends version and reason', () async {
    final app = Application.fromJson(
      fixture()
        ..['allowed_actions'] = ['shortlist']
        ..['status'] = 'UNDER_REVIEW',
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.path, '/applications/${app.id}/shortlist/');
          expect(options.data, {
            'expected_version': app.version,
            'reason': 'Verified experience manually',
          });
          handler.resolve(Response(requestOptions: options, data: fixture()));
        },
      ),
    );
    final result = await ApplicationService.screeningAction(
      app,
      'shortlist',
      reason: 'Verified experience manually',
      client: dio,
    );
    expect(result.status.value, 'SHORTLISTED');
  });

  test('shortlist selector sends readiness filter on every page', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.invalid'));
    final row = fixture();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.queryParameters['eligible_for_interview'], 'true');
          expect(options.queryParameters['status'], 'SHORTLISTED');
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'count': 1,
                'next': null,
                'results': [row],
              },
            ),
          );
        },
      ),
    );
    expect(
      await ApplicationService.listAllForJob(
        row['job'] as String,
        status: 'SHORTLISTED',
        eligibleForInterview: true,
        client: dio,
      ),
      hasLength(1),
    );
  });

  testWidgets('processing stays visible until assessment completes', (
    tester,
  ) async {
    var calls = 0;
    final pending = fixture();
    pending['status'] = 'APPLIED';
    pending['match_score'] = null;
    pending['eligible_for_interview'] = false;
    pending['assessment'] = {
      ...pending['assessment'] as Map,
      'status': 'MATCHING',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ApplicationScreeningScreen(
          applicationId: pending['id'],
          loadApplication: (_) async =>
              Application.fromJson(++calls <= 2 ? pending : fixture()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your application has been received'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('You’ve been shortlisted'), findsOneWidget);
    expect(
      find.text(
        'The next step is interview scheduling. We’ll notify you when your interview details are ready.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('review and actionable failure render at mobile width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final row = fixture();
    row['status'] = 'APPLIED';
    row['eligible_for_interview'] = false;
    row['allowed_actions'] = ['retry-screening'];
    row['assessment'] = {
      ...row['assessment'] as Map,
      'status': 'FAILED',
      'error_message': 'Retry screening after the service recovers.',
      'recovery_action': 'RETRY',
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ApplicationScreeningScreen(
          applicationId: row['id'],
          loadApplication: (_) async => Application.fromJson(row),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'We couldn’t finish processing your resume. Use the available retry option or contact support if this continues.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry resume processing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
