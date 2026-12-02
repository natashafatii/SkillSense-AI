import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/hr/recruiter_calendar_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/widgets/recruiter_scaffold.dart';

import 'fixtures/app_fonts.dart';

void main() {
  testWidgets(
    'switches real calendar ranges and refreshes a candidate reschedule',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => 'test-token');
      addTearDown(() {
        ApiClient.reset();
        ApiClient.setTokenSupplier(() async => null);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 980);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final today = DateTime.now();
      final civil = DateTime.utc(today.year, today.month, today.day);
      String key(DateTime date) => date.toIso8601String().substring(0, 10);
      final requests = <RequestOptions>[];
      var rebooking = false;
      final dio = await ApiClient.getInstance();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request);
            Object data = {'count': 0, 'results': [], 'next': null};
            if (request.path == '/interview-calendar/calendar-row/') {
              rebooking = true;
              data = {'revision': 2};
            } else if (request.path == '/interview-calendar/') {
              final from = request.queryParameters['start'] as String;
              final until = request.queryParameters['end'] as String;
              final date = key(civil);
              data = {
                'today': date,
                'next': null,
                'results': [
                  if (from.compareTo(date) <= 0 && until.compareTo(date) > 0)
                    {
                      'id': 'calendar-row',
                      'application_id': 'candidate-app',
                      'candidate_name': 'Ayesha Noor',
                      'job_title': 'Backend Engineer',
                      'local_date': date,
                      'local_time': '10:00',
                      'status': rebooking ? 'reschedule_requested' : 'booked',
                      'revision': rebooking ? 2 : 1,
                      'can_cancel': true,
                      'can_request_reschedule': !rebooking,
                    },
                ],
              };
            }
            handler.resolve(
              Response(requestOptions: request, data: data, statusCode: 200),
            );
          },
        ),
      );

      const capture = bool.fromEnvironment('CAPTURE_CALENDAR_REVIEW');
      if (capture) await tester.runAsync(loadAppTestFonts);
      const previewKey = ValueKey('calendar-preview');
      Future<void> captureView(String name) async {
        if (!capture) return;
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(previewKey),
          );
          final image = await boundary.toImage(pixelRatio: 1);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final directory = Directory('.dart_tool/calendar-review')
            ..createSync(recursive: true);
          File(
            '${directory.path}/$name.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Inter'),
          home: const RepaintBoundary(
            key: previewKey,
            child: RecruiterScaffold(
              currentRoute: RecruiterCalendarScreen.route,
              body: RecruiterCalendarScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      RequestOptions lastRead() => requests.lastWhere(
        (request) => request.path == '/interview-calendar/',
      );
      int span() => DateTime.parse(lastRead().queryParameters['end'] as String)
          .difference(
            DateTime.parse(lastRead().queryParameters['start'] as String),
          )
          .inDays;
      expect(span(), 7);
      expect(find.text('Ayesha Noor'), findsOneWidget);
      await captureView('desktop-week');

      await tester.tap(find.text('1 Day'));
      await tester.pumpAndSettle();
      expect(span(), 1);
      expect(find.text('Start time'), findsOneWidget);
      await captureView('desktop-day');
      await tester.tap(find.text('Ayesha Noor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request reschedule'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField),
        'Please choose a new start.',
      );
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(requests.singleWhere((request) => request.method == 'POST').data, {
        'action': 'request_reschedule',
        'expected_revision': 1,
        'message': 'Please choose a new start.',
      });
      expect(find.text('Reschedule requested'), findsOneWidget);

      await tester.tap(find.text('1 Month'));
      await tester.pumpAndSettle();
      expect(span(), inInclusiveRange(28, 42));
      expect(find.text('Day agenda'), findsOneWidget);
      expect(find.text('Due by'), findsNothing);
      await captureView('desktop-month');
      tester.view.physicalSize = const Size(390, 940);
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 Days'));
      await tester.pumpAndSettle();
      expect(span(), 7);
      expect(find.text('Ayesha Noor'), findsOneWidget);
      await captureView('mobile-week');
      expect(tester.takeException(), isNull);
    },
  );
}
