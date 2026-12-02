import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/media/interview_media_route_observer.dart';
import 'package:skillsense_ai/widgets/recruiter_credit_scope.dart';
import 'package:skillsense_ai/widgets/recruiter_top_bar.dart';

void main() {
  testWidgets('shows confirmed recruiter credits and refreshes after billing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    addTearDown(() {
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => null);
    });
    var available = 0;
    final dio = await ApiClient.getInstance();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response(
            requestOptions: request,
            data: {'available': available},
            statusCode: 200,
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [interviewMediaRouteObserver],
        home: const Scaffold(
          body: RecruiterCreditScope(
            child: RecruiterTopBar(pageTitle: 'Command deck'),
          ),
        ),
        routes: {
          '/recruiter/billing': (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back from billing'),
            ),
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 credits'), findsOneWidget);
    await tester.tap(find.byKey(const Key('recruiter-top-credits')));
    await tester.pumpAndSettle();
    available = 9;
    await tester.tap(find.text('Back from billing'));
    await tester.pumpAndSettle();
    expect(find.text('9 credits'), findsOneWidget);
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not put a credit control in the candidate top bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RecruiterTopBar(pageTitle: 'Book interview', candidate: true),
        ),
      ),
    );
    expect(find.byKey(const Key('recruiter-top-credits')), findsNothing);
  });
}
