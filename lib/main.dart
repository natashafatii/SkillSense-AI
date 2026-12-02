import 'package:flutter/foundation.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:skillsense_ai/constants/adaptive_colors.dart';
import 'package:skillsense_ai/constants/app_colors.dart';
import 'package:skillsense_ai/constants/env_config.dart';

import 'models/job.dart';
import 'theme/app_typography.dart';
import 'models/interview_analysis_contract.dart';
import 'services/app_theme_controller.dart';
import 'services/media/interview_media_route_observer.dart';

// Conditional import: picks the web or native platform integration.
import 'services/platform_app_stub.dart'
    if (dart.library.js_interop) 'services/platform_app_web.dart'
    if (dart.library.io) 'services/platform_app_native.dart';

import 'screens/login/login_screen.dart';
import 'screens/login/role_selection_screen.dart' as login_role;
import 'screens/signup/signup_role_selection_screen.dart';
import 'screens/signup/candidate_register_screen.dart';
import 'screens/signup/hr_register_screen.dart';
import 'screens/signup/google_callback_screen.dart';
import 'screens/candidate/candidate_onboarding_flow.dart';
import 'screens/hr/hr_onboarding_flow.dart';
import 'screens/candidate/candidate_applications_screen.dart';
import 'screens/candidate/candidate_interview_booking_screen.dart';
import 'screens/candidate/candidate_feedback_report_screen.dart';
import 'screens/candidate/candidate_home_screen.dart';
import 'screens/candidate/candidate_interview_history_screen.dart';
import 'screens/candidate/candidate_interview_lobby_screen.dart';
import 'screens/candidate/candidate_interview_session_screen.dart';
import 'screens/candidate/candidate_job_detail_route.dart';
import 'screens/candidate/candidate_job_feed_screen.dart';
import 'screens/candidate/candidate_profile_settings_screen.dart';
import 'screens/candidate/candidate_notifications_screen.dart';
import 'screens/candidate/candidate_resume_management_screen.dart';
import 'screens/dashboard/command_deck_screen.dart';
import 'screens/hr/analytics_screen.dart';
import 'screens/admin/admin_entry.dart';
import 'screens/admin/aurora_tokens.dart';
import 'screens/hr/candidate_report_screen.dart';
import 'screens/hr/create_role_screen.dart';
import 'screens/hr/hr_pipeline_screen.dart';
import 'screens/hr/interview_review_screen.dart';
import 'screens/hr/live_monitor_screen.dart';
import 'screens/hr/recruiter_observation_screen.dart';
import 'screens/hr/rankings_screen.dart';
import 'screens/hr/recruiter_question_review_screen.dart';
import 'screens/hr/recruiter_billing_screen.dart';
import 'screens/hr/recruiter_calendar_screen.dart';

import 'screens/hr/job_listings_screen.dart';
import 'screens/hr/recruiter_job_detail_screen.dart';
import 'screens/hr/recruiter_profile_screen.dart';
import 'screens/signup/terms_privacy_screen.dart';
import 'screens/welcome/aperture_splash_screen.dart';
import 'screens/welcome/welcome_screen.dart';
import 'widgets/role_guard.dart';
import 'widgets/recruiter_scaffold.dart';
import 'services/api_client.dart';
import 'services/auth_service.dart';
import 'services/route_storage.dart';
import 'services/platform_links_stub.dart'
    if (dart.library.io) 'services/platform_links_native.dart';

bool get _useAndroidStartupSplash =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class _AndroidStartupSplash extends StatelessWidget {
  const _AndroidStartupSplash();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: Center(
      child: SvgPicture.asset(
        'assets/images/logo.svg',
        width: 80,
        height: 80,
        semanticsLabel: 'SkillSense is loading',
      ),
    ),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_useAndroidStartupSplash) {
    runApp(const MaterialApp(home: _AndroidStartupSplash()));
  }
  await initializePlatformLinks();

  final theme = await AppThemeController.load();

  Object? authInitializationError;
  try {
    // Initialise the platform-specific auth backend before rendering routes
    // that depend on the current session.
    await initializePlatformAuth(EnvConfig.clerkPublishableKey);
  } catch (error) {
    authInitializationError = error;
  }

  if (authInitializationError != null) {
    runApp(
      AppThemeScope(
        controller: theme,
        child: AuthInitializationFailure(error: authInitializationError),
      ),
    );
    return;
  }

  final launchUrl = Uri.base;
  final adminLaunch =
      adminLocation(launchUrl.fragment) ??
      adminLocation(
        Uri(
          path: launchUrl.path,
          query: launchUrl.hasQuery ? launchUrl.query : null,
        ).toString(),
      );
  runApp(
    // Both platforms use the verified session owned by AuthService.
    AppThemeScope(
      controller: theme,
      child: wrapWithPlatformAuth(
        publishableKey: EnvConfig.clerkPublishableKey,
        child: SkillSenseApp(initialAdminRoute: adminLaunch?.toString()),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    bindPlatformLinks(
      (route, arguments) {
        navigatorKey.currentState?.pushNamed(route, arguments: arguments);
      },
      () {
        final context = navigatorKey.currentContext;
        if (context != null) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'This link is invalid or expired. Please start again.',
              ),
            ),
          );
        }
      },
    );
  });
}

ThemeData _appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final tokens = dark ? AuroraTokens.auroraNight : AuroraTokens.auroraDay;
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
      surface: dark ? tokens.knob : null,
      onSurface: dark ? tokens.tx : null,
      onSurfaceVariant: dark ? tokens.tx2 : null,
      outlineVariant: dark ? const Color(0xFF495771) : null,
    ),
    scaffoldBackgroundColor: dark ? tokens.bg : null,
    useMaterial3: true,
    fontFamily: 'Inter',
    extensions: [tokens],
  );
}

Widget _appBuilder(BuildContext context, Widget? child) {
  final brightness = Theme.of(context).brightness;
  final overlay = brightness == Brightness.dark
      ? SystemUiOverlayStyle.light
      : SystemUiOverlayStyle.dark;
  return AnnotatedRegion<SystemUiOverlayStyle>(
    value: overlay.copyWith(statusBarColor: Colors.transparent),
    child: AppTypographyTheme(child: child ?? const SizedBox.shrink()),
  );
}

class AuthInitializationFailure extends StatelessWidget {
  final Object error;

  const AuthInitializationFailure({super.key, required this.error});

  @override
  Widget build(BuildContext context) {
    final message = error
        .toString()
        .replaceFirst('Bad state: ', '')
        .replaceFirst('TimeoutException: ', '');

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
      ),
      builder: _appBuilder,
      theme: _appTheme(Brightness.light),
      darkTheme: _appTheme(Brightness.dark),
      themeMode: AppThemeScope.of(context).value,
      home: Builder(
        builder: (context) => Scaffold(
          backgroundColor: context.themeCanvas(const Color(0xFFF8FAFC)),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_off_rounded,
                      size: 52,
                      color: context.themeForeground(const Color(0xFFB91C1C)),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Unable to start authentication',
                      textAlign: TextAlign.center,
                      style: AppType.h2.style(
                        context,
                        color: context.themeForeground(
                          TypographyColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: AppType.bodySm.style(
                        context,
                        color: context.themeForeground(
                          TypographyColors.secondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Check the network connection, then reload this page.',
                      textAlign: TextAlign.center,
                      style: AppType.caption.style(
                        context,
                        color: context.themeForeground(
                          TypographyColors.secondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Global navigator key â€” used for programmatic navigation without BuildContext.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class AppRouteObserver extends NavigatorObserver {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    final name = previousRoute?.settings.name;
    if (name != null && name != '/' && adminLocation(name) == null) {
      RouteStorage.saveLastRoute(name);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route.settings.name != null &&
        route.settings.name != '/' &&
        adminLocation(route.settings.name) == null) {
      RouteStorage.saveLastRoute(route.settings.name!);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute?.settings.name != null &&
        newRoute!.settings.name != '/' &&
        adminLocation(newRoute.settings.name) == null) {
      RouteStorage.saveLastRoute(newRoute.settings.name!);
    }
  }
}

class SkillSenseApp extends StatelessWidget {
  const SkillSenseApp({super.key, this.initialAdminRoute});
  final String? initialAdminRoute;

  Route<void> _adminRoute(RouteSettings settings, Uri location) {
    final arguments = settings.arguments;
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (context) {
        final brightness = Theme.of(context).brightness;
        return Theme(
          data: auroraTheme(
            brightness == Brightness.dark
                ? AuroraTokens.auroraNight
                : AuroraTokens.auroraDay,
            brightness,
          ),
          child: AdminEntry(
            location: location,
            analyticsTab: arguments is String ? arguments : null,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Configure ApiClient token supplier dynamically from the auth service.
    ApiClient.setTokenSupplier(
      AuthService.getSessionToken,
      refresh: AuthService.refreshSessionToken,
    );

    final platformRoute =
        WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    final adminLaunch =
        adminLocation(initialAdminRoute) ?? adminLocation(platformRoute);
    final googleCallback = adminLaunch == null && AuthService.isGoogleCallback;
    // The engine can capture a callback URL before auth initialization removes
    // it. Override the actual initial stack as well as the requested route.
    final consumedCallback =
        platformRoute.split('?').first == '/oauth/callback' &&
        !googleCallback &&
        adminLaunch == null;
    final webDeepLink = kIsWeb && platformRoute != '/';
    final home = adminLaunch == null && !googleCallback
        ? buildPlatformHome(
            signedInBuilder: (role) => RoleGuard(
              allowedRoles: const [
                EnvConfig.roleRecruiter,
                EnvConfig.roleCandidate,
                'ADMIN',
              ],
              loadingScreen: _useAndroidStartupSplash
                  ? const _AndroidStartupSplash()
                  : null,
              child: const _VerifiedHome(),
            ),
            signedOutWidget: const ApertureSplashScreen(),
          )
        : null;

    return MaterialApp(
      title: 'SkillSense AI',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        scrollbars: false,
      ),
      builder: _appBuilder,
      navigatorKey: navigatorKey,
      navigatorObservers: [AppRouteObserver(), interviewMediaRouteObserver],
      initialRoute:
          adminLaunch?.toString() ??
          (googleCallback
              ? '/oauth/callback'
              : consumedCallback
              ? '/'
              : null),
      onGenerateInitialRoutes: adminLaunch != null
          ? (_) => [
              _adminRoute(
                RouteSettings(name: adminLaunch.toString()),
                adminLaunch,
              ),
            ]
          : googleCallback
          ? (_) => [
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '/oauth/callback'),
                builder: (_) => const GoogleCallbackScreen(),
              ),
            ]
          : consumedCallback
          ? (_) => [
              MaterialPageRoute<void>(
                settings: const RouteSettings(name: '/'),
                builder: (_) => home!,
              ),
            ]
          : webDeepLink
          // A browser entry should open one page. Flutter's default generator
          // also creates routes for every prefix, which Back would reveal.
          ? (name) => [_generateRoute(RouteSettings(name: name))]
          : null,
      theme: _appTheme(Brightness.light),
      darkTheme: _appTheme(Brightness.dark),
      themeMode: AppThemeScope.of(context).value,
      home: consumedCallback || webDeepLink ? null : home,
      onGenerateRoute: _generateRoute,
    );
  }

  Route<dynamic> _generateRoute(RouteSettings settings) {
    // Old detail links carry their ID only in memory. Keep the ID in the
    // URL so refresh restores it; an unselected detail link opens the feed.
    if (settings.name == '/candidate/job-detail') {
      final id = CandidateJobDetailRoute.jobIdFrom(settings.arguments);
      settings = RouteSettings(
        name: id == null
            ? '/candidate/jobs'
            : '/candidate/jobs/${Uri.encodeComponent(id)}',
      );
    }
    final admin = adminLocation(settings.name);
    if (admin != null) return _adminRoute(settings, admin);

    if (settings.name != null && settings.name != '/') {
      RouteStorage.saveLastRoute(settings.name!);
    }

    final name = settings.name ?? '';
    Widget builder;

    // Deep link handling for job detail route: /candidate/jobs/:id
    if (name.startsWith('/candidate/jobs/') &&
        name.length > '/candidate/jobs/'.length) {
      final id = Uri.decodeComponent(name.substring('/candidate/jobs/'.length));
      builder = RoleGuard(
        allowedRoles: const [EnvConfig.roleCandidate],
        child: CandidateJobDetailRoute(
          arguments: id,
          chooseResumeOnOpen:
              settings.arguments == CandidateJobDetailIntent.apply,
        ),
      );
    } else if (name.startsWith('/recruiter/jobs/') &&
        name.endsWith('/pipeline') &&
        name.length > '/recruiter/jobs//pipeline'.length) {
      final id = Uri.decodeComponent(
        name.substring(
          '/recruiter/jobs/'.length,
          name.length - '/pipeline'.length,
        ),
      );
      builder = RoleGuard(
        allowedRoles: const [EnvConfig.roleRecruiter],
        child: HrPipelineScreen(jobId: id),
      );
    } else if (name.startsWith('/recruiter/jobs/') &&
        name.length > '/recruiter/jobs/'.length) {
      final id = Uri.decodeComponent(name.substring('/recruiter/jobs/'.length));
      builder = RoleGuard(
        allowedRoles: const [EnvConfig.roleRecruiter],
        child: RecruiterJobDetailScreen(jobId: id),
      );
    } else {
      switch (settings.name) {
        case '/login/candidate':
          builder = const LoginScreen(selectedRole: 'CANDIDATE');
          break;
        case '/login/recruiter':
          builder = const LoginScreen(selectedRole: 'RECRUITER');
          break;
        case '/auth':
        case '/login':
          builder = LoginScreen(selectedRole: settings.arguments as String?);
          break;
        case '/login/role':
          builder = const login_role.RoleSelectionScreen();
          break;
        case '/oauth/callback':
          builder = const GoogleCallbackScreen();
          break;
        case '/signup':
        case '/signup/role':
          builder = const SignupRoleSelectionScreen();
          break;
        case '/onboarding/candidate':
        case '/candidate/onboarding':
          builder = const CandidateOnboardingFlow();
          break;
        case '/onboarding/hr':
        case '/hr/onboarding':
          builder = const HrOnboardingFlow();
          break;
        case '/signup/candidate':
          builder = const CandidateRegisterScreen();
          break;
        case '/signup/hr':
          builder = const HrRegisterScreen();
          break;
        case '/terms':
        case '/terms-privacy':
          builder = const TermsPrivacyScreen();
          break;
        case '/welcome':
          builder = const WelcomeScreen();
          break;
        case '/dashboard':
        case '/recruiter/command-deck':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: CommandDeckScreen(),
          );
          break;
        case '/pipeline':
        case '/recruiter/pipeline':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: HrPipelineScreen(
              jobId: settings.arguments is String
                  ? settings.arguments as String
                  : settings.arguments is Map
                  ? (settings.arguments as Map)['jobId']?.toString()
                  : null,
            ),
          );
          break;
        case '/report':
        case '/recruiter/candidate-report':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: settings.arguments is RecruiterObservationTarget
                ? RecruiterObservationScreen(
                    target: settings.arguments! as RecruiterObservationTarget,
                  )
                : CandidateReportScreen(
                    applicationId: settings.arguments is String
                        ? settings.arguments! as String
                        : null,
                  ),
          );
          break;
        case '/monitor':
        case '/recruiter/live-monitor':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: LiveMonitorScreen(
              observationTarget:
                  settings.arguments is RecruiterObservationTarget
                  ? settings.arguments! as RecruiterObservationTarget
                  : null,
            ),
          );
          break;
        case '/create-role':
        case '/recruiter/create-role':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: CreateRoleScreen(
              key: const ValueKey('create-role-form-v2'),
              initialJob: settings.arguments is Job
                  ? settings.arguments as Job
                  : null,
            ),
          );
          break;
        case '/recruiter/schedule-interview':
        case RecruiterQuestionReviewScreen.route:
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RecruiterQuestionReviewScreen(
              jobId: settings.arguments is String
                  ? settings.arguments as String
                  : settings.arguments is Map
                  ? (settings.arguments as Map)['jobId']?.toString()
                  : null,
              applicationId: settings.arguments is Map
                  ? (settings.arguments as Map)['applicationId']?.toString()
                  : null,
            ),
          );
          break;
        case '/rankings':
        case '/recruiter/rankings':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RankingsScreen(
              jobId: settings.arguments is String
                  ? settings.arguments as String
                  : null,
            ),
          );
          break;
        case '/analytics':
        case '/recruiter/analytics':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: AnalyticsScreen(),
          );
          break;
        case '/schedule':
        case RecruiterCalendarScreen.route:
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RecruiterCalendarScreen(),
          );
          break;
        case '/review':
        case '/recruiter/interview-review':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: InterviewReviewScreen(),
          );
          break;
        case RecruiterBillingScreen.route:
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RecruiterBillingScreen(),
          );
          break;
        case '/recruiter/profile':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RecruiterProfileScreen(),
          );
          break;
        case '/recruiter/job-listings':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: JobListingsScreen(),
          );
          break;
        case '/recruiter/notifications':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleRecruiter],
            child: RecruiterNotificationsScreen(),
          );
          break;
        case '/candidate/home':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateHomeScreen(),
          );
          break;
        case '/candidate/applications':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateApplicationsScreen(),
          );
          break;
        case CandidateInterviewBookingScreen.route:
          builder = RoleGuard(
            allowedRoles: const [EnvConfig.roleCandidate],
            child: CandidateInterviewBookingScreen(
              applicationId: settings.arguments is String
                  ? settings.arguments as String
                  : null,
            ),
          );
          break;
        case '/candidate/jobs':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateJobFeedScreen(),
          );
          break;
        case '/candidate/job-detail':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateJobDetailRoute(arguments: settings.arguments),
          );
          break;
        case '/candidate/interview-lobby':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateInterviewLobbyScreen(
              interviewId: settings.arguments is String
                  ? settings.arguments as String
                  : null,
              identity: settings.arguments is InterviewSessionIdentity
                  ? settings.arguments as InterviewSessionIdentity
                  : null,
            ),
          );
          break;
        case '/candidate/interview-session':
          builder = RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: settings.arguments is InterviewSessionIdentity
                ? CandidateInterviewSessionScreen(
                    identity: settings.arguments as InterviewSessionIdentity,
                  )
                : const Scaffold(
                    body: Center(
                      child: Text('A valid interview session is required.'),
                    ),
                  ),
          );
          break;
        case '/candidate/feedback-report':
          builder = RoleGuard(
            allowedRoles: const [EnvConfig.roleCandidate],
            child: CandidateFeedbackReportScreen(
              reportId: settings.arguments is Map
                  ? (settings.arguments as Map)['reportId'] as String?
                  : null,
              interviewId: settings.arguments is Map
                  ? (settings.arguments as Map)['interviewId'] as String?
                  : null,
              applicationId: settings.arguments is Map
                  ? (settings.arguments as Map)['applicationId'] as String?
                  : null,
            ),
          );
          break;
        case '/candidate/resumes':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateResumeManagementScreen(),
          );
          break;
        case '/candidate/interviews':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateInterviewHistoryScreen(),
          );
          break;
        case '/candidate/notifications':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateNotificationsScreen(),
          );
          break;
        case '/candidate/profile':
          builder = const RoleGuard(
            allowedRoles: [EnvConfig.roleCandidate],
            child: CandidateProfileSettingsScreen(),
          );
          break;
        default:
          builder = const WelcomeScreen();
      }
    }
    const recruiterAliases = <String, String>{
      '/dashboard': '/recruiter/command-deck',
      '/pipeline': '/recruiter/pipeline',
      '/report': '/recruiter/candidate-report',
      '/monitor': '/recruiter/live-monitor',
      '/create-role': '/recruiter/create-role',
      '/schedule': RecruiterCalendarScreen.route,
      '/recruiter/schedule-interview': RecruiterQuestionReviewScreen.route,
      '/rankings': '/recruiter/rankings',
      '/analytics': '/recruiter/analytics',
      '/review': '/recruiter/interview-review',
    };
    final canonicalRecruiterRoute =
        recruiterAliases[settings.name] ?? settings.name;
    final isRecruiterRoute =
        canonicalRecruiterRoute?.startsWith('/recruiter/') ?? false;
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => isRecruiterRoute
          ? RecruiterScaffold(
              currentRoute: canonicalRecruiterRoute!,
              selectedRoute:
                  canonicalRecruiterRoute.startsWith('/recruiter/jobs/') &&
                      canonicalRecruiterRoute.endsWith('/pipeline')
                  ? '/recruiter/pipeline'
                  : canonicalRecruiterRoute.startsWith('/recruiter/jobs/')
                  ? '/recruiter/job-listings'
                  : null,
              body: builder,
            )
          : builder,
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }
}

class _VerifiedHome extends StatelessWidget {
  const _VerifiedHome();

  @override
  Widget build(BuildContext context) => AuthService.getUserRole() == 'ADMIN'
      ? AdminEntry(location: Uri(path: adminOverviewPath))
      : AuthService.getUserRole() == EnvConfig.roleRecruiter
      ? const RecruiterScaffold(
          currentRoute: '/recruiter/command-deck',
          body: CommandDeckScreen(),
        )
      : const CandidateHomeScreen();
}
