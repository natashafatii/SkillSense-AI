import 'package:skillsense_ai/services/app_theme_controller.dart';
import 'dart:async';

import 'package:dio/dio.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/main.dart';
import 'package:skillsense_ai/screens/candidate/candidate_job_detail_route.dart';
import 'package:skillsense_ai/screens/candidate/candidate_job_feed_screen.dart';
import 'package:skillsense_ai/screens/login/login_screen.dart';
import 'package:skillsense_ai/screens/login/login_screen_web.dart';
import 'package:skillsense_ai/screens/signup/google_callback_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/auth_service.dart';
import 'package:skillsense_ai/services/auth_service_interface.dart';
import 'package:skillsense_ai/widgets/role_guard.dart';

class _RouteAuth extends AuthServiceInterface
    implements GoogleOAuthService, GoogleSignInService {
  _RouteAuth({this.isGoogleCallback = false, this.pendingGoogleSignIn = false});
  @override
  late Future<void> Function(String token) sessionValidator;
  @override
  final bool isGoogleCallback;
  @override
  final bool pendingGoogleSignIn;
  @override
  String? get pendingGoogleRole => 'RECRUITER';
  @override
  bool get isSignedIn => false;
  @override
  String? get userId => null;
  @override
  Stream<bool> get authStateChanges => const Stream.empty();
  @override
  Future<List<String>> completeGoogleSignUp(Map<String, String> fields) async =>
      throw StateError('TEST ONLY callback response');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PasswordAuth extends _RouteAuth {
  @override
  bool isSignedIn = false;

  @override
  String? get userId => isSignedIn ? 'recruiter-42' : null;

  @override
  String? get firstName => 'Test';

  @override
  String? get lastName => 'Recruiter';

  @override
  Future<SignInResult> login(String email, String password) async {
    await sessionValidator('test-token');
    isSignedIn = true;
    return const SignInResult.complete();
  }
}

Widget themed(Widget child) =>
    AppThemeScope(controller: AppThemeController(null), child: child);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.setInstanceForTesting(_RouteAuth());
  });

  testWidgets('job details preserve IDs in URLs and bare links open the feed', (
    tester,
  ) async {
    late MaterialApp app;
    late BuildContext routeContext;
    await tester.pumpWidget(
      themed(
        Builder(
          builder: (context) {
            routeContext = context;
            app = const SkillSenseApp().build(context) as MaterialApp;
            return const SizedBox();
          },
        ),
      ),
    );

    for (final arguments in <Object?>[null, '', '   ', 42]) {
      final route =
          app.onGenerateRoute!(
                RouteSettings(
                  name: '/candidate/job-detail',
                  arguments: arguments,
                ),
              )
              as PageRouteBuilder;
      expect(route.settings.name, '/candidate/jobs');
      final guard =
          route.pageBuilder(
                routeContext,
                const AlwaysStoppedAnimation(1.0),
                const AlwaysStoppedAnimation(0.0),
              )
              as RoleGuard;
      expect(guard.child, isA<CandidateJobFeedScreen>());
    }

    final legacy =
        app.onGenerateRoute!(
              const RouteSettings(
                name: '/candidate/job-detail',
                arguments: ' server-job-42 ',
              ),
            )
            as PageRouteBuilder;
    expect(legacy.settings.name, '/candidate/jobs/server-job-42');
    // Simulate refreshing the browser: only the URL survives, no arguments.
    final restored =
        app.onGenerateRoute!(RouteSettings(name: legacy.settings.name))
            as PageRouteBuilder;
    final guard =
        restored.pageBuilder(
              routeContext,
              const AlwaysStoppedAnimation(1.0),
              const AlwaysStoppedAnimation(0.0),
            )
            as RoleGuard;
    expect((guard.child as CandidateJobDetailRoute).arguments, 'server-job-42');
  });

  for (final adminRoute in <String?>[null, '/admin/overview']) {
    testWidgets('startup routing configuration for ${adminRoute ?? 'home'}', (
      tester,
    ) async {
      late MaterialApp app;
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) {
              app =
                  SkillSenseApp(initialAdminRoute: adminRoute).build(context)
                      as MaterialApp;
              return const SizedBox();
            },
          ),
        ),
      );
      if (adminRoute == null) {
        expect(app.home, isNotNull);
        expect(app.onGenerateInitialRoutes, isNull);
      } else {
        expect(app.home, isNull);
        expect(app.onGenerateInitialRoutes, isNotNull);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('password sign-in clears the guest route stack', (tester) async {
    final auth = _PasswordAuth();
    AuthService.setInstanceForTesting(auth);
    final client = ApiClient.authenticationClient;
    final identity = InterceptorsWrapper(
      onRequest: (request, handler) => handler.resolve(
        Response(
          requestOptions: request,
          data: {
            'clerk_id': 'recruiter-42',
            'role': 'RECRUITER',
            'is_active': true,
            'first_name': 'Test',
            'last_name': 'Recruiter',
          },
        ),
      ),
    );
    client.interceptors.add(identity);
    addTearDown(() => client.interceptors.remove(identity));
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: const Scaffold(body: Text('Welcome fixture')),
        routes: {
          '/login/role': (_) => const Scaffold(body: Text('Role fixture')),
          '/login/recruiter': (_) =>
              const LoginScreen(selectedRole: 'RECRUITER'),
          '/recruiter/command-deck': (_) =>
              const Scaffold(body: Text('Command deck fixture')),
        },
      ),
    );
    navigator.currentState!.pushNamed('/login/role');
    await tester.pumpAndSettle();
    navigator.currentState!.pushNamed('/login/recruiter');
    await tester.pumpAndSettle();

    final login = tester.widget<LoginScreenWeb>(find.byType(LoginScreenWeb));
    login.emailController.text = 'recruiter@example.test';
    login.passwordController.text = 'test-password';
    login.onLogin();
    await tester.pumpAndSettle();

    expect(find.text('Command deck fixture'), findsOneWidget);
    expect(await navigator.currentState!.maybePop(), isFalse);
    expect(AuthService.isAuthenticated, isTrue);
  });

  for (final signIn in [true, false]) {
    testWidgets('Google ${signIn ? 'sign-in' : 'sign-up'} boots actual app', (
      tester,
    ) async {
      AuthService.setInstanceForTesting(
        _RouteAuth(isGoogleCallback: true, pendingGoogleSignIn: signIn),
      );
      await tester.pumpWidget(themed(const SkillSenseApp()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.home, isNull);
      expect(app.onGenerateInitialRoutes, isNotNull);
      expect(find.text('TEST ONLY callback response'), findsOneWidget);
      expect(
        find.text('Completing Google ${signIn ? 'sign-in' : 'sign-up'}'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final path in [
    '/recruiter/command-deck',
    '/candidate/home',
    '/recruiter/jobs/job-42/pipeline',
    '/candidate/jobs/job-42',
  ]) {
    testWidgets('web launch at $path has one route', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = path;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await tester.pumpWidget(themed(const SkillSenseApp()));
      await tester.pumpAndSettle();

      final guard = tester.element(find.byType(RoleGuard));
      expect(ModalRoute.of(guard)?.settings.name, path);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, skip: !kIsWeb);
  }

  testWidgets(
    'consumed callback launch hash cannot reopen OAuth after cleanup',
    (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = '/oauth/callback';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      late MaterialApp app;
      await tester.pumpWidget(
        themed(
          Builder(
            builder: (context) {
              app = const SkillSenseApp().build(context) as MaterialApp;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(app.initialRoute, '/');
      expect(app.home, isNull);
      final routes = app.onGenerateInitialRoutes!('/oauth/callback');
      expect(routes.single.settings.name, '/');

      await tester.pumpWidget(themed(const SkillSenseApp()));
      await tester.pump(const Duration(milliseconds: 3100));
      await tester.pumpAndSettle();
      expect(find.byType(GoogleCallbackScreen), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
