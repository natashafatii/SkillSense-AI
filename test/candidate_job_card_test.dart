import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/screens/candidate/widgets/candidate_job_card.dart';

void main() {
  Future<void> showCard(
    WidgetTester tester, {
    bool hasResume = false,
    double? average,
    double? match,
  }) async {
    final job = Job(
      id: 'job-1',
      recruiter: 'recruiter-1',
      recruiterCompany: 'Company',
      title: 'Engineer',
      description: '',
      requirements: '',
      skillsRequired: const ['Python'],
      location: 'Lahore',
      jobType: JobType.onsite,
      experienceLevel: ExperienceLevel.entry,
      status: JobStatus.active,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      jobSkills: const [],
      averageScore: average,
      matchScore: match,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CandidateJobCard(
            job: job,
            isMobile: false,
            isHot: false,
            hasUploadedResume: hasResume,
            onApply: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('no resume never shows another applicant average or a score', (
    tester,
  ) async {
    await showCard(tester, average: 84, match: 72);
    expect(find.text('84'), findsNothing);
    expect(find.text('72'), findsNothing);
    expect(find.text('—'), findsOneWidget);
    expect(
      find.byTooltip('Upload a resume to see your match score.'),
      findsOneWidget,
    );
  });

  testWidgets('missing score does not default to 85', (tester) async {
    await showCard(tester, hasResume: true);
    expect(find.text('85'), findsNothing);
    expect(find.text('—'), findsOneWidget);
    expect(
      find.byTooltip('Match score available after application screening.'),
      findsOneWidget,
    );
  });

  testWidgets('shows personal assessment instead of applicant average', (
    tester,
  ) async {
    await showCard(tester, hasResume: true, average: 84, match: 72);
    expect(find.text('72'), findsOneWidget);
    expect(find.text('84'), findsNothing);
  });

  testWidgets('zero is a valid personal score', (tester) async {
    await showCard(tester, hasResume: true, match: 0);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('invalid personal score is unavailable', (tester) async {
    await showCard(tester, hasResume: true, match: double.nan);
    expect(find.text('—'), findsOneWidget);
  });
}
