import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/screens/hr/schedule_interview_screen.dart';

void main() {
  testWidgets(
    'sole waiting candidate shows generated draft without choosing a slot',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dio = Dio();
      final requests = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options.path);
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'id': 'set-1',
                  'revision': 4,
                  'generation_status': 'READY',
                  'approved_at': null,
                  'frozen_at': null,
                  'questions': [
                    {
                      'id': 'q1',
                      'position': 0,
                      'text': 'Explain Django transaction boundaries.',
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
      final job = Job.fromJson({
        'id': 'job-1',
        'recruiter': 'r',
        'title': 'Django engineer',
        'description': 'Build Django APIs',
        'location': 'Lahore',
        'status': 'ACTIVE',
        'created_at': '2026-10-22T00:00:00Z',
        'updated_at': '2026-10-22T00:00:00Z',
      });
      final app = Application.fromJson({
        'id': 'app-1',
        'candidate': 'c',
        'candidate_name': 'Candidate One',
        'job': 'job-1',
        'job_title': 'Django engineer',
        'status': 'SHORTLISTED',
        'version': 4,
        'eligible_for_interview': true,
        'assessment': {'status': 'SUCCEEDED'},
        'created_at': '2026-10-22T00:00:00Z',
      });
      await tester.pumpWidget(
        MaterialApp(
          home: ScheduleInterviewScreen(
            jobId: job.id,
            questionClient: dio,
            loadJobs: () async => [job],
            loadForJob: (_) async => [app],
            loadBooked: (_) async => [],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, ['/applications/app-1/question-set/']);
      expect(
        find.text('Explain Django transaction boundaries.'),
        findsOneWidget,
      );
      expect(find.text('Draft for review'), findsOneWidget);
      expect(find.text('8 questions'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
