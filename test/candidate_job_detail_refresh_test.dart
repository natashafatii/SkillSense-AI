import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/models/job_skill_match.dart';
import 'package:skillsense_ai/models/resume_detail.dart';
import 'package:skillsense_ai/screens/candidate/candidate_job_detail_screen.dart';
import 'package:skillsense_ai/services/api_exception.dart';

Job posting(String description, String skill) => Job.fromJson({
  'id': 'job-1',
  'recruiter': 'recruiter-1',
  'title': 'Backend engineer',
  'description': description,
  'location': 'Remote',
  'status': 'ACTIVE',
  'skills_required': [skill],
  'job_skills': [
    {'id': 1, 'job': 'job-1', 'skill_name': skill, 'is_required': true},
  ],
  'created_at': '2025-11-01T00:00:00Z',
  'updated_at': '2025-11-01T00:00:00Z',
});

void main() {
  test(
    'candidate comparison agrees with screening aliases and keeps distinct tools',
    () {
      final result = JobSkillMatch.cached(
        jobId: 'aliases-job',
        resumeId: 'aliases-resume',
        jobSkills: [
          'React',
          'Tailwind',
          'Material UI',
          'Bootstrap',
          'Git',
          'Node.js',
          'Python',
          'REST API',
          'GitHub',
          'React Native',
        ],
        resumeSkills: [
          'React_JS',
          'Tailwind-CSS',
          'MUI',
          'Bootstrap libraries',
          'Git / GitHub',
          'Node JS',
          'Py',
          'RESTful APIs',
        ],
      );
      expect(result.matched, [
        'React',
        'Tailwind',
        'Material UI',
        'Bootstrap',
        'Git',
        'Node.js',
        'Python',
        'REST API',
      ]);
      expect(result.missing, ['GitHub', 'React Native']);
    },
  );

  testWidgets('refreshes the posting and match on the open route', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final navigator = GlobalKey<NavigatorState>();
    var requests = 0;
    var resumeRequests = 0;
    var load = () async => posting('Original description', 'Python');
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: CandidateJobDetailScreen(
          jobId: 'job-1',
          loadJob: (_) {
            requests++;
            return load();
          },
          loadApplyResumes: () async => [
            {'id': 'resume-1', 'filename': 'Backend.pdf', 'status': 'PARSED'},
          ],
          loadApplyResumeDetail: (_) async {
            resumeRequests++;
            return const ResumeDetail(
              id: 'resume-1',
              status: ResumeStatus.parsed,
              skills: ['Python'],
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose a resume'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backend.pdf'));
    await tester.pumpAndSettle();
    expect(find.text('Python ✓'), findsOneWidget);
    expect(find.text('Original description'), findsOneWidget);

    final refresh = Completer<Job>();
    load = () => refresh.future;
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 2);
    expect(find.text('Original description'), findsOneWidget);
    refresh.complete(posting('Updated description', 'Go'));
    await tester.pumpAndSettle();
    expect(find.text('Updated description'), findsOneWidget);
    expect(find.text('Python'), findsNothing);
    expect(find.text('Python ✓'), findsNothing);
    expect(find.text('Go'), findsNWidgets(2));
    expect(find.text('MISSING · 1'), findsOneWidget);
    expect(find.text('Backend.pdf'), findsOneWidget);
    expect(resumeRequests, 1);

    load = () async =>
        throw const ApiException(statusCode: 503, message: 'Unavailable');
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Updated description'), findsOneWidget);

    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Another page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 3);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    load = () async =>
        throw const ApiException(statusCode: 404, message: 'Closed');
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('This job is no longer available.'), findsOneWidget);
    expect(find.text('Continue to application'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 15));
    expect(requests, 4);
  });
}
