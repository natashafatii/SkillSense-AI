import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/session_scope.dart';
import 'package:skillsense_ai/services/support_service.dart';
import 'package:skillsense_ai/widgets/support_actions.dart';

void main() {
  setUp(() {
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    PackageInfo.setMockInitialValues(
      appName: 'SkillSense',
      packageName: 'skillsense_ai',
      version: '1.2.3',
      buildNumber: '4',
      buildSignature: '',
    );
  });
  tearDown(ApiClient.reset);

  testWidgets(
    'mobile bug submission validates fields and reuses its retry ID',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <Map<String, dynamic>>[];
      final client = await ApiClient.getInstance();
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.path, '/support/requests/');
            requests.add(Map<String, dynamic>.from(request.data as Map));
            if (requests.length == 1) {
              handler.reject(
                DioException(
                  requestOptions: request,
                  type: DioExceptionType.connectionError,
                ),
              );
              return;
            }
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {'reference': 'SS-EXAMPLE'},
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReportProblemButton(screen: 'Interview lobby')),
        ),
      );
      await tester.tap(find.text('Report a problem'));
      await tester.pumpAndSettle();
      expect(find.text('Screen: Interview lobby'), findsOneWidget);
      expect(find.text('Attach image'), findsOneWidget);

      final send = find.text('Send request');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      expect(find.text('Enter a short summary.'), findsOneWidget);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Unable to start');
      await tester.enterText(fields.at(1), 'After the microphone check');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(
        find.text('We couldn’t confirm your request. Try again or email us.'),
        findsOneWidget,
      );
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.text('SS-EXAMPLE'), findsOneWidget);
      expect(requests, hasLength(2));
      expect(requests[0], requests[1]);
      expect(requests.first, containsPair('app_version', '1.2.3+4'));
      expect(requests.first, containsPair('kind', 'bug'));
      expect(requests.first, containsPair('screen', 'Interview lobby'));
    },
  );

  testWidgets('signed-out help shows the support email', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SupportEmailButton())),
    );
    await tester.tap(find.text('Need help?'));
    await tester.pumpAndSettle();
    expect(find.text('codearehman@gmail.com'), findsOneWidget);
    expect(find.text('Copy email'), findsOneWidget);
  });

  test('bug screenshot uses multipart and contact stays on JSON', () async {
    final requests = <Object?>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.data);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 201,
              data: {'reference': 'SS-EXAMPLE'},
            ),
          );
        },
      ),
    );
    for (final kind in SupportKind.values) {
      await SupportService.submit(
        session: SessionScope.generation,
        submissionId: '00000000000000000000000000000000',
        kind: kind,
        subject: 'Example',
        message: 'Message',
        cancelToken: CancelToken(),
        screenshot: (name: 'capture.png', bytes: Uint8List.fromList([1, 2, 3])),
      );
    }
    final bug = requests.first as FormData;
    expect(bug.files.single.key, 'screenshot');
    expect(bug.files.single.value.filename, 'capture.png');
    expect(Map.fromEntries(bug.fields)['kind'], 'bug');
    expect(requests.last, isA<Map<String, String>>());
    expect(requests.last, isNot(contains('screenshot')));
  });
}
