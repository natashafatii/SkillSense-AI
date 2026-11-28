import 'package:skillsense_ai/services/notification_service.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/app_notification.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/screens/hr/job_listings_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/api_exception.dart';
import 'package:skillsense_ai/services/auth_service.dart';
import 'package:skillsense_ai/services/session_scope.dart';

Map<String, dynamic> notificationJson(String id, {bool read = false}) => {
  'id': id,
  'type': 'application_received',
  'message':
      'A new application has been received for one of your jobs. Sign in to review it.',
  'is_read': read,
  'created_at': '2026-10-15T21:10:08Z',
};

PaginatedResponse<AppNotification> page(String id, {bool more = false}) =>
    PaginatedResponse(
      count: more ? 2 : 1,
      next: more ? 'next-page' : null,
      results: [AppNotification.fromJson(notificationJson(id))],
    );

void main() {
  setUp(() {
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'recruiter-token');
  });
  tearDown(ApiClient.reset);

  testWidgets('fetches authenticated API data and marks the real row read', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <RequestOptions>[];
    var read = false;
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request);
          if (request.method == 'PATCH') read = true;
          final data = switch (request.path) {
            '/notifications/' => {
              'count': 1,
              'next': null,
              'previous': null,
              'results': [notificationJson('saved-row')],
            },
            '/notifications/unread-count/' => {'unread_count': read ? 0 : 1},
            '/notifications/saved-row/' => notificationJson(
              'saved-row',
              read: true,
            ),
            _ => throw StateError('Unexpected request ${request.path}'),
          };
          handler.resolve(
            Response(requestOptions: request, statusCode: 200, data: data),
          );
        },
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: RecruiterNotificationsScreen(refreshInterval: Duration.zero),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Application received'), findsOneWidget);
    expect(
      find.textContaining('A new application has been received'),
      findsOneWidget,
    );
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('You’re all caught up.'), findsNothing);
    expect(
      requests.map((r) => r.path),
      containsAll(['/notifications/', '/notifications/unread-count/']),
    );
    expect(
      requests.every(
        (r) => r.headers['Authorization'] == 'Bearer recruiter-token',
      ),
      isTrue,
    );
    await tester.tap(find.byTooltip('Mark as read'));
    await tester.pumpAndSettle();
    expect(NotificationService.unread.value, 0);
    expect(find.byTooltip('Mark as read'), findsNothing);
    expect(requests.where((r) => r.method == 'PATCH').single.data, {
      'is_read': true,
    });
    expect(requests.last.path, '/notifications/unread-count/');
    expect(tester.takeException(), isNull);
  });

  testWidgets('API failure displays retry instead of the fake empty state', (
    tester,
  ) async {
    var fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: Duration.zero,
          loadNotifications: (_) async {
            if (fail) {
              throw const ApiException(
                message: 'Unable to reach notifications.',
              );
            }
            return const PaginatedResponse(
              count: 0,
              results: <AppNotification>[],
            );
          },
          loadUnreadCount: () async => 0,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Couldn't load notifications. Retry."), findsWidgets);
    expect(find.text('You’re all caught up.'), findsNothing);
    fail = false;
    await tester.tap(find.widgetWithText(TextButton, 'Retry').first);
    await tester.pumpAndSettle();
    expect(find.text('You’re all caught up.'), findsOneWidget);
  });

  testWidgets('refresh and pagination fetch data and merge by ID', (
    tester,
  ) async {
    final pages = <int>[];
    var fresh = false;
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: Duration.zero,
          loadNotifications: (number) async {
            pages.add(number);
            return page(
              fresh
                  ? 'new-row'
                  : number == 1
                  ? 'first'
                  : 'second',
              more: !fresh && number == 1,
            );
          },
          loadUnreadCount: () async => fresh ? 3 : 2,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('first')), findsOneWidget);
    expect(find.byKey(const ValueKey('second')), findsOneWidget);
    fresh = true;
    await tester.tap(find.byTooltip('Refresh notifications'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2, 1]);
    expect(find.byKey(const ValueKey('new-row')), findsOneWidget);
    expect(find.byKey(const ValueKey('first')), findsNothing);
    expect(find.text('3 unread'), findsOneWidget);
  });

  testWidgets('failed mark-read preserves unread state and permits retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: Duration.zero,
          loadNotifications: (_) async => page('one'),
          loadUnreadCount: () async => 1,
          markRead: (_) async => throw const ApiException(message: 'Failure'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mark as read'));
    await tester.pumpAndSettle();
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.byTooltip('Mark as read'), findsOneWidget);
    expect(find.text("Couldn't load notifications. Retry."), findsOneWidget);
  });

  testWidgets('polling picks up a notification arriving while screen is open', (
    tester,
  ) async {
    var loads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: const Duration(seconds: 30),
          loadNotifications: (_) async {
            loads++;
            return loads == 1
                ? const PaginatedResponse(
                    count: 0,
                    results: <AppNotification>[],
                  )
                : page('arrived');
          },
          loadUnreadCount: () async => loads > 1 ? 1 : 0,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('You’re all caught up.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('arrived')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('account change clears rows and discards stale in-flight data', (
    tester,
  ) async {
    final pending = Completer<PaginatedResponse<AppNotification>>();
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: Duration.zero,
          loadNotifications: (_) => pending.future,
          loadUnreadCount: () async => 1,
        ),
      ),
    );
    await tester.pump();
    SessionScope.invalidate();
    AuthService.currentUserNotifier.value = null;
    // Force a notifier change even when the prior value was already null.
    AuthService.currentUserNotifier.value = {'id': 'new-account'};
    AuthService.currentUserNotifier.value = null;
    pending.complete(page('old-account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('old-account')), findsNothing);
    expect(NotificationService.unread.value, 0);
  });

  testWidgets('notification list fits mobile width', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: RecruiterNotificationsScreen(
          refreshInterval: Duration.zero,
          loadNotifications: (_) async => page('mobile'),
          loadUnreadCount: () async => 1,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Application received'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
