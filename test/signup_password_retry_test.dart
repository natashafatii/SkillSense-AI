import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/constants/app_constants.dart';
import 'package:skillsense_ai/screens/signup/candidate_register_screen.dart';
import 'package:skillsense_ai/screens/signup/email_verification_screen.dart';
import 'package:skillsense_ai/screens/signup/hr_register_screen.dart';
import 'package:skillsense_ai/services/auth_service.dart';
import 'package:skillsense_ai/services/auth_service_interface.dart';

class _RejectFirstPassword extends AuthServiceInterface {
  final submittedPasswords = <String>[];

  @override
  late Future<void> Function(String token) sessionValidator;

  @override
  bool get isSignedIn => false;

  @override
  Future<void> signUp({
    required String email,
    required String password,
    String? firstName,
    String? lastName,
    String? companyName,
    required String role,
  }) async {
    submittedPasswords.add(password);
    if (submittedPasswords.length == 1) {
      throw const BreachedPasswordException();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _field(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

void main() {
  for (final candidate in [true, false]) {
    final role = candidate ? 'Candidate' : 'Recruiter';
    testWidgets('$role can replace a rejected signup password', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final previousAuth = AuthService.instance;
      final auth = _RejectFirstPassword();
      AuthService.setInstanceForTesting(auth);
      addTearDown(() => AuthService.setInstanceForTesting(previousAuth));

      await tester.pumpWidget(
        MaterialApp(
          home: candidate
              ? const CandidateRegisterScreen()
              : const HrRegisterScreen(),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> enter(String hint, String value) async {
        await tester.enterText(_field(hint), value);
        await tester.pump();
      }

      final email = candidate
          ? 'Enter your email address'
          : 'Enter your work email address';
      const password = 'Create a password (min 8 characters)';
      const confirmation = 'Re-enter your password';
      const rejected = 'rejected-test-password1!';
      const replacement = 'replacement-test-password2!';

      if (candidate) {
        await enter('Enter your first name', 'Test');
        await enter('Enter your last name', 'Candidate');
        await enter('Enter your phone number', '3123456789');
      } else {
        await enter('Enter your full name', 'Test Recruiter');
        await enter('Enter your company name', 'Example Company');
      }
      await enter(email, 'test@example.com');
      await enter(confirmation, rejected);
      await enter(password, rejected);

      final submit = find.text(
        candidate
            ? AppConstants.candidateRegisterCtaText
            : AppConstants.hrRegisterCtaText,
      );
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(auth.submittedPasswords, [rejected]);
      expect(find.text(BreachedPasswordException.message), findsOneWidget);
      expect(
        tester.widget<TextField>(_field(password)).focusNode!.hasFocus,
        isTrue,
      );
      expect(tester.widget<TextField>(_field(password)).controller!.text, '');
      expect(
        tester.widget<TextField>(_field(confirmation)).controller!.text,
        '',
      );
      expect(
        tester.widget<TextField>(_field(email)).controller!.text,
        'test@example.com',
      );

      tester.testTextInput.enterText(replacement);
      await tester.pump();
      expect(
        tester.widget<TextField>(_field(password)).controller!.text,
        replacement,
      );
      expect(find.text(BreachedPasswordException.message), findsNothing);
      await enter(confirmation, replacement);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(auth.submittedPasswords, [rejected, replacement]);
      expect(find.byType(EmailVerificationScreen), findsOneWidget);
    });
  }
}
