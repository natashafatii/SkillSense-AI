import 'dart:convert';

// Recruiter fixture explicitly supplies its verified role to the private service.
import 'package:skillsense_ai/services/recruitment_workflow_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/dashboard/command_deck_screen.dart';
import 'package:skillsense_ai/screens/hr/analytics_screen.dart';
import 'package:skillsense_ai/screens/hr/create_role_screen.dart';
import 'package:skillsense_ai/screens/hr/interview_review_screen.dart';
import 'package:skillsense_ai/screens/hr/hr_pipeline_screen.dart';
import 'package:skillsense_ai/screens/hr/job_listings_screen.dart';
import 'package:skillsense_ai/screens/hr/live_monitor_screen.dart';
import 'package:skillsense_ai/screens/hr/recruiter_billing_screen.dart';
import 'package:skillsense_ai/screens/hr/recruiter_profile_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/auth_service.dart';
import 'package:skillsense_ai/services/profile_service.dart';
import 'package:skillsense_ai/widgets/recruiter_scaffold.dart';
import 'package:skillsense_ai/widgets/recruiter_side_nav.dart';
import 'package:skillsense_ai/widgets/workspace_rail_layout.dart';

void main() {
  setUp(() {
    // Verification lives outside test/ because that directory is ignored.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUserNotifier.value = {'email': 'owner@example.com'};
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => 'test-token');
  });
  tearDown(() {
    ApiClient.reset();
    AuthService.currentUserNotifier.value = null;
  });

  test(
    'removing a recruiter photo keeps the avatar empty after reload',
    () async {
      addTearDown(ProfileService.clearCache);
      final client = await ApiClient.getInstance();
      String? photo = 'https://example.test/photo.png';
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.path, '/recruiters/profile/');
            if (request.method == 'PATCH') {
              expect(request.data, {'profile_image': null});
              photo = null;
            }
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'user': {'profile_image_url': photo},
                  'company_logo': 'https://example.test/logo.png',
                },
              ),
            );
          },
        ),
      );

      final avatar = ProfileService.recruiterProfileImageUrlNotifier;
      await ProfileService.getRecruiterSettings();
      expect(avatar.value, photo);
      await ProfileService.patchRecruiterSettings({'profile_image': null});
      expect(avatar.value, isNull);
      await ProfileService.getRecruiterSettings();
      expect(avatar.value, isNull);
    },
  );

  testWidgets('Create Role blocks publishing a zero-question draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'create_role_draft_owner%40example.com': jsonEncode({
        'title': 'Engineer',
        'location': 'Karachi',
        'minimum': '100,000',
        'maximum': '200,000',
        'deadline': DateTime.now()
            .add(const Duration(days: 7))
            .toIso8601String(),
        'description': 'Build and maintain APIs.',
        'skills': [
          {'name': 'Python'},
        ],
        'mix': [0, 0, 0],
      }),
    });
    final requests = <String>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          handler.resolve(Response(requestOptions: request, statusCode: 400));
        },
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: CreateRoleScreen()));
    await tester.pumpAndSettle();
    final publish = find.byKey(const Key('create-role-publish'));
    await tester.ensureVisible(publish);
    await tester.tap(publish);
    await tester.pumpAndSettle();

    final error = find.text('Add at least one interview question.');
    expect(error.hitTestable(), findsOneWidget);
    expect(requests, isEmpty);

    final addQuestion = find.byKey(const Key('mix-plus-Behavioral'));
    await tester.ensureVisible(addQuestion);
    await tester.tap(addQuestion);
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    await tester.ensureVisible(publish);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(requests, ['/jobs/']);
  });

  testWidgets('mobile Create Role saves and restores an unfinished draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget app() => MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: const TextScaler.linear(1.3)),
        child: child!,
      ),
      home: const CreateRoleScreen(),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final draft = find.byKey(const Key('create-role-save-draft'));
    expect(draft.hitTestable(), findsOneWidget);
    expect(find.text('Preview').hitTestable(), findsOneWidget);
    expect(find.text('Publish role').hitTestable(), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).first,
      'Senior Django Developer',
    );
    await tester.tap(draft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Draft saved'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      jsonDecode(prefs.getString('create_role_draft_owner%40example.com')!),
      containsPair('title', 'Senior Django Developer'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Senior Django Developer',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('suggested skill chips fit fractional widths and scaled text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: CreateRoleScreen()));
    await tester.pumpAndSettle();
    final chip = tester.widget(find.byKey(const Key('suggested-skill-Python')));
    expect(tester.takeException(), isNull);

    for (final width in [77.3, 77.0813, 48.0]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: Center(
                  child: SizedBox(width: width, child: chip),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'Chip overflow at width=$width text scale=$scale',
        );
      }
    }
  });

  testWidgets(
    'Command Deck keeps its mobile navigation pinned below visible content',
    (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = await ApiClient.getInstance();
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: const {
                  'count': 0,
                  'next': null,
                  'previous': null,
                  'results': <Object>[],
                },
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: RecruiterScaffold(
            currentRoute: '/recruiter/command-deck',
            body: CommandDeckScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dock = tester.getRect(
        find.byKey(const Key('recruiter-mobile-main-nav')),
      );
      expect(dock.bottom, 800 - 24); // Existing 24px gesture-safe dock inset.
      expect(dock.width, 390 - 40); // Existing 20px horizontal margins.
      expect(dock.height, lessThan(80));
      final greeting = tester.getRect(
        find.textContaining('Welcome to SkillSense'),
      );
      expect(greeting.bottom, lessThan(dock.top));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'Create Role does not keep Command Deck polling in the background',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <String>[];
      final client = await ApiClient.getInstance();
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request.path);
            handler.resolve(
              Response(
                requestOptions: request,
                statusCode: 200,
                data: const {
                  'count': 0,
                  'next': null,
                  'previous': null,
                  'results': <Object>[],
                },
              ),
            );
          },
        ),
      );

      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: RecruiterScaffold(
            currentRoute: '/recruiter/command-deck',
            body: CommandDeckScreen(),
          ),
          routes: {
            '/recruiter/create-role': (_) => RecruiterScaffold(
              currentRoute: '/recruiter/create-role',
              body: CreateRoleScreen(),
            ),
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(requests, contains('/jobs/'));
      expect(find.byType(RecruiterSideNav), findsOneWidget);
      expect(find.byType(CommandDeckScreen), findsOneWidget);

      navigatorKey.currentState!.pushNamed('/recruiter/create-role');
      await tester.pumpAndSettle();
      requests.clear();
      await tester.pump(const Duration(seconds: 35));
      await tester.pump();

      expect(find.byType(CreateRoleScreen), findsOneWidget);
      expect(requests, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Billing and Analytics keep the shared rail and mobile dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AuthService.currentUserNotifier.value = {
      'email': 'workspace-nav@example.test',
    };
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) => handler.resolve(
          Response(
            requestOptions: request,
            statusCode: 200,
            data: const {'available': 0, 'reserved': 0},
          ),
        ),
      ),
    );
    const billing = RecruiterBillingScreen.route;
    const analytics = '/recruiter/analytics';
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const RecruiterScaffold(
          currentRoute: '/recruiter/command-deck',
          body: SizedBox.expand(),
        ),
        routes: {
          billing: (_) => const RecruiterScaffold(
            currentRoute: billing,
            body: RecruiterBillingScreen(),
          ),
          analytics: (_) => RecruiterScaffold(
            currentRoute: analytics,
            body: AnalyticsScreen(
              loadOverview: () async => const RecruiterAnalyticsRecords(
                jobs: [],
                applications: [],
                interviews: [],
              ),
            ),
          ),
        },
      ),
    );
    await tester.pumpAndSettle();

    final rail = find.byType(WorkspaceRailLayout);
    final canvas = find.byKey(const Key('recruiter-main-canvas'));
    navigator.currentState!.pushNamed(billing);
    await tester.pumpAndSettle();
    expect(tester.widget<WorkspaceRailLayout>(rail).expanded, isFalse);
    expect(tester.getTopLeft(canvas).dx, WorkspaceRailLayout.collapsedWidth);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();

    Future<void> tapKey(String key) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await tapKey('recruiter-collapse');
    await tapKey('recruiter-section-1');
    await tapKey('recruiter-section-3');
    final expandedInset = tester.getTopLeft(canvas).dx;
    final sectionHeader = find.text('INTELLIGENCE & WORKSPACE');
    final headerStyle = tester.widget<Text>(sectionHeader).style;
    for (final (key, route) in [
      ('billing', billing),
      ('analytics', analytics),
    ]) {
      await tapKey('recruiter-$key');
      expect(
        tester
            .widget<RecruiterSideNav>(find.byType(RecruiterSideNav))
            .currentRoute,
        route,
      );
      expect(tester.widget<WorkspaceRailLayout>(rail).expanded, isTrue);
      expect(tester.getTopLeft(canvas).dx, expandedInset);
      expect(tester.widget<Text>(sectionHeader).style, headerStyle);
      expect(find.byKey(const Key('recruiter-pipeline')), findsOneWidget);
    }

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final dock = find.byKey(const Key('recruiter-mobile-main-nav'));
    final analyticsDock = tester.getRect(dock);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(dock, findsOneWidget);
    expect(tester.getRect(dock), analyticsDock);
    for (final label in ['Overview', 'Pipeline', 'Interviews', 'Workspace']) {
      expect(
        find.descendant(of: dock, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('direct Create Role route only loads the header credit balance', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: request.path == '/billing/demo/'
                  ? const {'available': 9}
                  : const {
                      'count': 0,
                      'next': null,
                      'previous': null,
                      'results': <Object>[],
                    },
            ),
          );
        },
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/recruiter/create-role',
        home: RecruiterScaffold(
          currentRoute: '/recruiter/command-deck',
          body: CommandDeckScreen(),
        ),
        routes: {
          '/recruiter/create-role': (_) => RecruiterScaffold(
            currentRoute: '/recruiter/create-role',
            body: CreateRoleScreen(),
          ),
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 35));
    await tester.pump();

    expect(find.byType(CreateRoleScreen), findsOneWidget);
    expect(find.text('9 credits'), findsOneWidget);
    expect(requests, ['/billing/demo/']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden analytics and interview screens stop polling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: request.path == '/analytics/overview/'
                  ? <String, dynamic>{}
                  : <Object>[],
            ),
          );
        },
      ),
    );

    for (final screen in <Widget>[
      const LiveMonitorScreen(),
      InterviewReviewScreen(
        service: RecruitmentWorkflowService(role: () => 'RECRUITER'),
      ),
    ]) {
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: screen,
          routes: {'/recruiter/create-role': (_) => const CreateRoleScreen()},
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, isNotEmpty);

      navigatorKey.currentState!.pushNamed('/recruiter/create-role');
      await tester.pumpAndSettle();
      requests.clear();
      await tester.pump(const Duration(seconds: 35));
      await tester.pump();
      expect(
        requests,
        isEmpty,
        reason: '${screen.runtimeType} polled while hidden',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing recruiter endpoints are requested only once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          handler.reject(
            DioException(
              requestOptions: request,
              response: Response(requestOptions: request, statusCode: 404),
            ),
          );
        },
      ),
    );

    for (final (screen, endpoint) in <(Widget, String)>[
      (const CommandDeckScreen(), '/jobs/'),
      (const LiveMonitorScreen(), '/interviews/'),
      (
        InterviewReviewScreen(
          service: RecruitmentWorkflowService(role: () => 'RECRUITER'),
        ),
        '/interviews/',
      ),
    ]) {
      requests.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      expect(requests.where((path) => path == endpoint), hasLength(1));
      await tester.pump(const Duration(seconds: 65));
      await tester.pump();
      expect(requests.where((path) => path == endpoint), hasLength(1));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'recruiter screens avoid unsupported settings and analytics endpoints',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requests = <String>[];
      final client = await ApiClient.getInstance();
      client.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            requests.add(request.path);
            handler.resolve(Response(requestOptions: request, statusCode: 200));
          },
        ),
      );

      for (final screen in <Widget>[
        const RecruiterProfileScreen(),
        const AnalyticsScreen(),
      ]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 35));
        expect(
          requests.where(
            (path) =>
                path.startsWith('/settings') || path.startsWith('/analytics'),
          ),
          isEmpty,
          reason: '${screen.runtimeType} requested an unsupported endpoint',
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('workspace setup excludes Calendar while the feature is off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: {
                'calendar_connected': false,
                'workspace_setup': [
                  {'id': 'account', 'label': 'Verify email', 'complete': true},
                  {
                    'id': 'personal',
                    'label': 'Add personal details',
                    'complete': true,
                  },
                  {
                    'id': 'company',
                    'label': 'Add company details',
                    'complete': true,
                  },
                  {
                    'id': 'calendar',
                    'label': 'Connect your calendar',
                    'complete': false,
                  },
                ],
              },
            ),
          );
        },
      ),
    );

    await tester.pumpWidget(const MaterialApp(home: RecruiterProfileScreen()));
    await tester.pumpAndSettle();

    expect(find.text('100% complete'), findsOneWidget);
    expect(find.text('Verify email'), findsOneWidget);
    expect(find.text('Add personal details'), findsOneWidget);
    expect(find.text('Add company details'), findsOneWidget);
    expect(find.text('Connect your calendar'), findsNothing);
    expect(find.text('Connect'), findsNothing);
    expect(find.text('Help & Support'), findsOneWidget);
    expect(
      tester.getCenter(find.text('Help & Support')).dx,
      lessThan(tester.getCenter(find.text('Sign out')).dx),
    );
    expect(
      tester.getCenter(find.text('Help & Support')).dy,
      closeTo(tester.getCenter(find.text('Sign out')).dy, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('job list screens fetch once and stop on Create Role', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String>[];
    final client = await ApiClient.getInstance();
    client.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          requests.add(request.path);
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: const {
                'count': 0,
                'next': null,
                'previous': null,
                'results': <Object>[],
              },
            ),
          );
        },
      ),
    );

    for (final screen in <Widget>[
      const HrPipelineScreen(),
      const JobListingsScreen(),
    ]) {
      requests.clear();
      final navigatorKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          home: screen,
          routes: {'/recruiter/create-role': (_) => const CreateRoleScreen()},
        ),
      );
      await tester.pumpAndSettle();
      expect(requests.where((path) => path == '/jobs/'), hasLength(1));

      navigatorKey.currentState!.pushNamed('/recruiter/create-role');
      await tester.pumpAndSettle();
      requests.clear();
      await tester.pump(const Duration(seconds: 35));
      await tester.pump();
      expect(
        requests,
        isEmpty,
        reason: '${screen.runtimeType} fetched while hidden',
      );
    }
    expect(tester.takeException(), isNull);
  });
}
