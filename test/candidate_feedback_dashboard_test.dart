import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/candidate_feedback.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/services/feedback_service.dart';
import 'package:skillsense_ai/widgets/candidate_feedback_dashboard.dart';

Map<String, dynamic> feedback({bool questionScores = false}) => {
  'interview': 'attempt-1',
  'application': 'application-1',
  'role_title': 'Backend developer',
  'interview_date': '2026-11-06T18:55:00Z',
  'state': 'RELEASED',
  'report': {
    'id': 'report-1',
    'revision': 3,
    'contract_version': questionScores ? 'FEEDBACK_V2' : 'FEEDBACK_V1',
    'released_at': '2026-11-07T12:30:00Z',
    'interview_summary': {
      'text': 'This feedback covers the available evidence.',
      'performance_percentage': 37,
      'answer_coverage': questionScores ? 1 : 0.5,
      'assessed_questions': 1,
      'total_questions': questionScores ? 1 : 2,
    },
    'performance_dimensions': [
      {
        'id': 'examples',
        'label': 'Specific examples',
        'percentage': 23.3,
        'assessed_answers': 1,
      },
    ],
    'strengths': [
      if (questionScores)
        {'dimension_id': 'examples', 'description': 'Named the outcome.'},
    ],
    'gaps': [
      {'dimension_id': 'examples', 'description': 'Explain what you did.'},
    ],
    'improvement_suggestions': [
      {'dimension_id': 'examples', 'action': 'Practice one concrete example.'},
    ],
    'limitations': ['Missing evidence does not count as a zero score.'],
    if (questionScores)
      'evaluated_questions': [
        {
          'text': 'Describe a recent project.',
          'category': 'Behavioral',
          'percentage': 37,
        },
      ],
  },
};

void main() {
  test(
    'released filter includes later pages and excludes other states',
    () async {
      final pages = <int>[];
      final result = await FeedbackService.forIdentity(
        releasedOnly: true,
        loadPage: (page) async {
          pages.add(page);
          return PaginatedResponse(
            count: 4,
            next: page == 1 ? '/feedback/?page=2' : null,
            results: [
              if (page == 1)
                for (final state in ['PENDING', 'UNAVAILABLE', 'RETRACTED'])
                  CandidateFeedback.fromJson({
                    'interview': state,
                    'application': 'application-1',
                    'state': state,
                    'report': null,
                  }),
              if (page == 2) CandidateFeedback.fromJson(feedback()),
            ],
          );
        },
      );
      expect(pages, [1, 2]);
      expect(result.results.single.roleTitle, 'Backend developer');
      expect(
        result.results.single.interviewDate,
        DateTime.utc(2026, 11, 6, 18, 55),
      );
    },
  );

  testWidgets('older feedback stays readable on mobile at 200% text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(
              child: CandidateFeedbackDashboard(
                content: CandidateFeedback.fromJson(feedback()).report!,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('37%'), findsOneWidget);
    expect(find.bySemanticsLabel('Evidence coverage · 50%'), findsOneWidget);
    expect(find.text('1 answer each'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Specific examples · 23.3% · 1 assessed answer'),
      findsOneWidget,
    );
    expect(
      find.text('Missing evidence does not count as a zero score.'),
      findsOneWidget,
    );
    expect(find.text('Practice one concrete example.'), findsOneWidget);
    expect(find.text('What worked'), findsNothing);
    expect(find.text('Question by question'), findsNothing);
  });

  testWidgets('populated strengths and question scores render on desktop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CandidateFeedbackDashboard(
              content: CandidateFeedback.fromJson(
                feedback(questionScores: true),
              ).report!,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.bySemanticsLabel('Evidence coverage · 100%'), findsOneWidget);
    expect(find.text('Named the outcome.'), findsOneWidget);
    expect(find.text('Describe a recent project.'), findsOneWidget);
    expect(find.text('Behavioral · 37%'), findsOneWidget);
  });
}
