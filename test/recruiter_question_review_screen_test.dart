import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/hr/recruiter_question_review_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/widgets/question_preparation_panel.dart';

void main() {
  testWidgets('review pickers search and reset the candidate on job change', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    addTearDown(() {
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => null);
    });

    const date = '2026-10-01T09:00:00Z';
    Map<String, Object> job(String id, String title, String department) => {
      'id': id,
      'title': title,
      'department': department,
      'status': 'ACTIVE',
      'recruiter': 'recruiter-1',
      'description': '',
      'location': '',
      'created_at': date,
      'updated_at': date,
    };
    final eligibleRequests = <Object?>[];
    final dio = await ApiClient.getInstance();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final jobId = request.queryParameters['job'];
          if (request.path == '/applications/') {
            eligibleRequests.add(
              request.queryParameters['eligible_for_interview'],
            );
          }
          final results = switch (request.path) {
            '/jobs/' => [
              job('frontend', 'Frontend Engineer', 'Engineering'),
              job('design', 'Product Designer', 'Design'),
            ],
            '/applications/' when jobId == 'frontend' => [
              {
                'id': 'application-1',
                'job': 'frontend',
                'candidate_name': 'Jordan Lee',
                'candidate_email': 'jordan@example.com',
                'created_at': date,
                'eligible_for_interview': true,
              },
            ],
            _ => <Map<String, Object>>[],
          };
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: request.path.endsWith('/question-set/')
                  ? {'generation_status': 'FAILED'}
                  : {'count': results.length, 'results': results},
            ),
          );
        },
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RecruiterQuestionReviewScreen())),
    );
    await tester.pumpAndSettle();

    final candidateSearch = find.widgetWithText(
      TextField,
      'Search names or emails',
    );
    await tester.tap(find.text('Choose a candidate'));
    await tester.pumpAndSettle();
    expect(candidateSearch, findsNothing);

    await tester.tap(find.text('Choose a job'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('job-search')),
      'engineering',
    );
    await tester.pumpAndSettle();
    expect(find.text('Product Designer'), findsNothing);
    await tester.tap(find.text('Frontend Engineer'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Choose a candidate'));
    await tester.pumpAndSettle();
    await tester.enterText(candidateSearch, 'unknown@example.com');
    await tester.pumpAndSettle();
    expect(find.text('No candidates match'), findsOneWidget);
    await tester.enterText(candidateSearch, 'jordan@example.com');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jordan Lee'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<QuestionPreparationPanel>(
            find.byType(QuestionPreparationPanel),
          )
          .applicationId,
      'application-1',
    );

    await tester.tap(find.text('Frontend Engineer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Product Designer'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a candidate'), findsOneWidget);
    expect(find.byType(QuestionPreparationPanel), findsNothing);
    expect(eligibleRequests, ['true', 'true']);
  });
}
