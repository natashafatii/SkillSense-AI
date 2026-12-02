import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/app_notification.dart';
import 'package:skillsense_ai/screens/candidate/candidate_interview_booking_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/notification_navigation.dart';
import 'package:skillsense_ai/widgets/candidate_scaffold.dart';
import 'package:skillsense_ai/widgets/candidate_mobile_nav.dart';
import 'package:skillsense_ai/widgets/recruiter_top_bar.dart';

void main() {
  testWidgets('limits both booking calendars to the job closing day', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    addTearDown(() {
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => null);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 940);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final now = DateTime.now();
    final closingDay = DateTime(now.year, now.month, now.day + 1);
    final nextDay = DateTime(now.year, now.month, now.day + 2);
    final closingTime = closingDay.add(const Duration(hours: 12));
    final jobDate = closingDay.toIso8601String().split('T').first;
    final invitation = {
      'id': 'invitation',
      'application_id': 'application',
      'job_title': 'Backend Engineer',
      'company_name': 'Company',
      'job_deadline': jobDate,
      'booking_deadline': DateTime.utc(
        nextDay.year,
        nextDay.month,
        nextDay.day,
      ).toIso8601String(),
      'interview': null,
    };
    final dio = await ApiClient.getInstance();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final Object data = switch (request.path) {
            '/interview-bookings/' => [invitation],
            '/interview-bookings/invitation/' => {
              ...invitation,
              'starts': [
                closingTime.toUtc().toIso8601String(),
                nextDay.toUtc().toIso8601String(),
              ],
            },
            _ => {'results': [], 'unread_count': 0},
          };
          handler.resolve(
            Response(requestOptions: request, data: data, statusCode: 200),
          );
        },
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(home: CandidateInterviewBookingScreen()),
    );
    await tester.pumpAndSettle();
    final localizations = DefaultMaterialLocalizations();
    expect(
      find.byTooltip(localizations.formatFullDate(closingDay)),
      findsOneWidget,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            (widget.message?.startsWith(
                  localizations.formatFullDate(nextDay),
                ) ??
                false),
      ),
      findsNothing,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == 'Next week',
            ),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.text('Custom time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose date'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<DatePickerDialog>(find.byType(DatePickerDialog)).lastDate,
      closingDay,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps server tracebacks off the booking screen and can retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
    addTearDown(() {
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => null);
    });
    final dio = await ApiClient.getInstance();
    var fail = true;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          if (fail && request.path == '/interview-bookings/') {
            handler.reject(
              DioException.badResponse(
                statusCode: 500,
                requestOptions: request,
                response: Response(
                  requestOptions: request,
                  statusCode: 500,
                  data:
                      'ProgrammingError at /api/interview-bookings/\nTraceback details',
                ),
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: request,
              data: request.path == '/interview-bookings/'
                  ? <Object>[]
                  : {'results': [], 'unread_count': 0},
              statusCode: 200,
            ),
          );
        },
      ),
    );

    await tester.pumpWidget(
      const MaterialApp(home: CandidateInterviewBookingScreen()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('ProgrammingError'), findsNothing);
    expect(
      find.text('Interview booking is temporarily unavailable. Try again.'),
      findsOneWidget,
    );
    fail = false;
    await tester.tap(find.text('Refresh booking'));
    await tester.pumpAndSettle();
    expect(find.text('No interviews ready to book'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'booking is in the mobile nav and starts empty until questions are approved',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => 'test-token');
      addTearDown(() {
        ApiClient.reset();
        ApiClient.setTokenSupplier(() async => null);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var approved = false;
      final invitation = {
        'id': 'invitation',
        'application_id': 'application',
        'job_title': 'Backend Engineer',
        'company_name': 'Recruiter company',
        'interview': null,
      };
      final dio = await ApiClient.getInstance();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final Object data = switch (request.path) {
              '/interview-bookings/' => approved ? [invitation] : [],
              '/interview-bookings/invitation/' => {
                ...invitation,
                'starts': [],
              },
              _ => {'results': [], 'unread_count': 0},
            };
            handler.resolve(
              Response(requestOptions: request, data: data, statusCode: 200),
            );
          },
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: CandidateInterviewBookingScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('No interviews ready to book'), findsOneWidget);
      expect(find.text('Custom time'), findsNothing);
      expect(
        tester
            .widget<CandidateMobileNav>(find.byType(CandidateMobileNav))
            .currentRoute,
        CandidateInterviewBookingScreen.route,
      );
      await tester.tap(find.text('Interviews'));
      await tester.pumpAndSettle();
      expect(find.text('Book interview'), findsWidgets);
      approved = true;
      await tester.tap(find.text('Refresh invitations'));
      await tester.pumpAndSettle();
      expect(find.text('No interviews ready to book'), findsNothing);
      expect(find.text('Backend Engineer'), findsOneWidget);
      expect(find.text('Custom time'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test('booking notification routes only to the appropriate workspace', () {
    final notification = AppNotification(
      id: 'notice',
      type: 'interview_booking_open',
      message: '',
      isRead: false,
      createdAt: DateTime.utc(2026),
      links: NotificationLinks.fromJson({
        'application_id': '36dfff02-1596-4895-9208-2a8f38983406',
      }),
    );
    final target = NotificationTarget.resolve(notification, 'CANDIDATE');
    expect(target?.destination, NotificationDestination.booking);
    expect(NotificationTarget.resolve(notification, 'RECRUITER'), isNull);
  });

  testWidgets(
    'switches jobs, refreshes a taken start, and opens the booked lobby',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      ApiClient.reset();
      ApiClient.setTokenSupplier(() async => 'test-token');
      addTearDown(() {
        ApiClient.reset();
        ApiClient.setTokenSupplier(() async => null);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1480, 1050);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final tomorrow = DateTime.now().add(const Duration(days: 1));
      DateTime at(int hour) =>
          DateTime(tomorrow.year, tomorrow.month, tomorrow.day, hour);
      String timestamp(DateTime date) => date.toUtc().toIso8601String();
      Map<String, dynamic> row(String id, String role) => {
        'id': id,
        'application_id': 'application-$id',
        'job_title': role,
        'company_name': 'Company $id',
        'booking_deadline': timestamp(at(23)),
        'expired': false,
        'interview': null,
      };
      final engineering = row('engineering', 'Backend Engineer');
      final design = row('design', 'Product Designer');
      final posts = <RequestOptions>[];
      var designReads = 0;
      Object? lobbyArgument;
      final dio = await ApiClient.getInstance();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            void reply(Object data) => handler.resolve(
              Response(requestOptions: request, data: data, statusCode: 200),
            );
            switch (request.path) {
              case '/interview-bookings/':
                reply([engineering, design]);
              case '/interview-bookings/engineering/':
                reply({
                  ...engineering,
                  'starts': [timestamp(at(9))],
                });
              case '/interview-bookings/design/':
                if (request.method == 'POST') {
                  posts.add(request);
                  if (posts.length == 1) {
                    handler.reject(
                      DioException.badResponse(
                        statusCode: 409,
                        requestOptions: request,
                        response: Response(
                          requestOptions: request,
                          statusCode: 409,
                          data: {
                            'detail': 'That start is no longer available.',
                          },
                        ),
                      ),
                      true,
                    );
                  } else {
                    reply({
                      ...design,
                      'interview': {
                        'id': 'booked-interview',
                        'scheduled_at': timestamp(at(20)),
                        'status': 'SCHEDULED',
                      },
                    });
                  }
                } else {
                  reply({
                    ...design,
                    'starts': [
                      if (designReads++ == 0) timestamp(at(18)),
                      timestamp(at(20)),
                    ],
                  });
                }
              default:
                reply(<String, dynamic>{'results': [], 'unread_count': 0});
            }
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: const CandidateInterviewBookingScreen(
            applicationId: 'application-engineering',
          ),
          routes: {
            '/candidate/interview-lobby': (context) {
              lobbyArgument = ModalRoute.of(context)?.settings.arguments;
              return const Scaffold(body: Text('Lobby reached'));
            },
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CandidateScaffold), findsOneWidget);
      expect(find.byType(RecruiterTopBar), findsOneWidget);
      expect(find.text('Company engineering'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Product Designer').last);
      await tester.pumpAndSettle();
      expect(find.text('Company design'), findsOneWidget);
      final slots = find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.byType(ChoiceChip),
      );
      final afternoon = find.widgetWithText(ChoiceChip, '6:00 PM');
      final evening = find.widgetWithText(ChoiceChip, '8:00 PM');
      expect(slots, findsWidgets);
      await tester.tap(afternoon);
      await tester.pump();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();
      expect(find.text('That start is no longer available.'), findsOneWidget);
      expect(afternoon, findsNothing);
      await tester.tap(evening);
      await tester.pump();
      await tester.tap(find.text('Confirm booking'));
      await tester.pumpAndSettle();
      expect(find.text('Interview booked'), findsOneWidget);
      expect((posts.last.data as Map)['starts_at'], timestamp(at(20)));
      await tester.tap(find.text('Open interview lobby'));
      await tester.pumpAndSettle();
      expect(lobbyArgument, 'booked-interview');
      expect(tester.takeException(), isNull);
    },
  );
}
