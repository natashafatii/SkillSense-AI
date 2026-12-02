import 'package:skillsense_ai/screens/signup/email_verification_screen.dart';
import 'package:skillsense_ai/widgets/candidate_mobile_nav.dart';
import 'package:skillsense_ai/widgets/mobile_nav_tab.dart';
import 'package:skillsense_ai/widgets/web_auth_left_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/login/login_screen.dart';
import 'package:skillsense_ai/screens/login/forgot_password_screen_web.dart';
import 'package:skillsense_ai/screens/login/check_email_screen_web.dart';
import 'package:skillsense_ai/screens/login/set_new_password_screen_web.dart';
import 'package:skillsense_ai/screens/login/role_selection_screen.dart';
import 'package:skillsense_ai/screens/signup/candidate_register_screen.dart';
import 'package:skillsense_ai/screens/signup/hr_register_screen.dart';
import 'package:skillsense_ai/screens/signup/signup_role_selection_screen.dart';
import 'package:skillsense_ai/screens/welcome/welcome_screen.dart';
import 'package:skillsense_ai/services/app_theme_controller.dart';
import 'package:skillsense_ai/main.dart';
import 'package:skillsense_ai/screens/candidate/candidate_onboarding_flow.dart';
import 'package:skillsense_ai/screens/hr/hr_onboarding_flow.dart';

void main() {
  testWidgets('recruiter web registration fields share the same height', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: HrRegisterScreen()));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(5));
    final passwordHeight = tester.getSize(fields.at(3)).height;
    expect(passwordHeight, greaterThanOrEqualTo(44));
    for (final field in fields.evaluate()) {
      expect(tester.getSize(find.byWidget(field.widget)).height, passwordHeight);
    }
  });

  for (final width in [320.0, 390.0, 1000.0]) {
    testWidgets('six OTP fields fit and center at width $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 760);
      tester.view.devicePixelRatio = 1;
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: const EmailVerificationScreen(
            email: 'synthetic@example.test',
            role: 'CANDIDATE',
          ),
        ),
      );
      await tester.pump();
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(6));
      final first = tester.getRect(fields.first);
      final last = tester.getRect(fields.last);
      expect(first.left, greaterThan(0));
      expect(last.right, lessThan(width));
      expect((first.left + last.right) / 2, closeTo(width / 2, 0.01));
      await tester.enterText(fields.first, '4');
      await tester.pump();
      expect(
        tester.widget<TextField>(fields.at(1)).focusNode!.hasFocus,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'candidate dock keeps its icons and label sizes with submenu open',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? destination;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            bottomNavigationBar: CandidateMobileNav(
              currentRoute: '/candidate/jobs',
              onNavigate: (route) => destination = route,
            ),
          ),
        ),
      );
      final tabs = find.byType(MobileNavTab);
      final icons = tester
          .widgetList<MobileNavTab>(tabs)
          .map((tab) => tab.icon)
          .toList();
      final labels = find.descendant(of: tabs, matching: find.byType(Text));
      expect(
        tester.widgetList<Text>(labels).map((t) => t.style!.fontSize).toSet(),
        {11.0},
      );
      await tester.tap(
        find.byKey(const ValueKey('candidate-mobile-category-2')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widgetList<MobileNavTab>(tabs).map((tab) => tab.icon),
        icons,
      );
      expect(labels, findsNWidgets(5));
      expect(
        tester.widgetList<Text>(labels).map((t) => t.style!.fontSize).toSet(),
        {11.0},
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('candidate-mobile-submenu-2')),
          matching: find.text('Applications'),
        ),
      );
      await tester.pumpAndSettle();
      expect(destination, '/candidate/applications');
      expect(tester.takeException(), isNull);
    },
  );

  for (final role in ['candidate', 'recruiter']) {
    testWidgets(
      '$role registration accepts test email aliases and validates the entire address',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(390, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final theme = AppThemeController(null);
        addTearDown(theme.dispose);
        await tester.pumpWidget(
          AppThemeScope(
            controller: theme,
            child: MaterialApp(
              home: role == 'candidate'
                  ? const CandidateRegisterScreen()
                  : const HrRegisterScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final input = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.keyboardType == TextInputType.emailAddress,
        );
        expect(tester.getRect(input).bottom, lessThan(560));
        expect(tester.getSize(input).height, lessThanOrEqualTo(52));
        final field = find.ancestor(
          of: input,
          matching: find.byType(TextFormField),
        );
        final state = tester.state<FormFieldState<String>>(field);
        for (final email in [
          'synthetic+clerk_test@example.test',
          'synthetic@example.technology',
        ]) {
          state.didChange(email);
          expect(state.validate(), isTrue);
        }
        for (final email in [
          'synthetic@example.test trailing',
          'synthetic@@example.test',
          'missing-domain',
        ]) {
          state.didChange(email);
          expect(state.validate(), isFalse);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  for (final role in ['candidate', 'hr']) {
    testWidgets('signed-out $role introduction reaches registration', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = AppThemeController(null);
      addTearDown(theme.dispose);
      await tester.pumpWidget(
        AppThemeScope(controller: theme, child: const SkillSenseApp()),
      );
      await tester.pumpAndSettle();
      navigatorKey.currentState!.pushNamed('/onboarding/$role');
      await tester.pumpAndSettle();
      expect(
        find.byType(
          role == 'candidate' ? CandidateOnboardingFlow : HrOnboardingFlow,
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      final buttons = find.byType(ElevatedButton);
      await tester.ensureVisible(buttons.last);
      await tester.pumpAndSettle();
      await tester.tap(buttons.last);
      await tester.pumpAndSettle();
      expect(
        find.byType(
          role == 'candidate' ? CandidateRegisterScreen : HrRegisterScreen,
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets('password reset uses a split background only at desktop widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var returnedToSignIn = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: ForgotPasswordScreenWeb(
          onBack: () => returnedToSignIn = true,
          onSend: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final background = find.byType(WebAuthBackground);
    final leftPanel = find.byType(WebAuthLeftPanel);
    expect(background, findsNothing);
    expect(leftPanel, findsNothing);
    await tester.tap(find.byType(TextButton));
    expect(returnedToSignIn, isTrue);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(background, findsOneWidget);
    expect(leftPanel, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final entry in <String, Widget>{
    'welcome': const WelcomeScreen(),
    'role selection': const RoleSelectionScreen(),
    'signup role selection': const SignupRoleSelectionScreen(),
    'candidate login': const LoginScreen(selectedRole: 'CANDIDATE'),
    'recruiter login': const LoginScreen(selectedRole: 'RECRUITER'),
    'candidate registration': const CandidateRegisterScreen(),
    'recruiter registration': const HrRegisterScreen(),
    'password reset request': ForgotPasswordScreenWeb(
      onBack: () {},
      onSend: (_) {},
    ),
    'reset code': CheckEmailScreenWeb(
      email: 'synthetic@example.test',
      onContinue: (_) {},
      onBackToSignIn: () {},
      onUseDifferentEmail: () {},
    ),
    'new password': SetNewPasswordScreenWeb(
      email: 'synthetic@example.test',
      code: '424242',
      onSetPassword: (_) async {},
      onIgnore: () {},
    ),
  }.entries) {
    testWidgets('${entry.key} fits a small Android screen with large text', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = AppThemeController(null);
      addTearDown(theme.dispose);
      final previousErrorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrint(details.toString());
        previousErrorHandler?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousErrorHandler);
      await tester.pumpWidget(
        AppThemeScope(
          controller: theme,
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: entry.value,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(
        tester.takeException(),
        isNull,
        reason: 'Keyboard overlaps or overflows ${entry.key}',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
