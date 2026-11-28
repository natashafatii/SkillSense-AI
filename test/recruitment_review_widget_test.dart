import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/screens/hr/recruitment_review_screen.dart';
import 'recruitment_workflow_contract_test.dart' as f;

Future<void> mount(
  WidgetTester tester,
  f.Fixture fixture, {
  Size size = const Size(1440, 1800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: RecruitmentReviewScreen(
        applicationId: 'app',
        service: fixture.service,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tab(WidgetTester tester, String name) async {
  final target = find.widgetWithText(Tab, name);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, String title) async {
  final target = find.text(title).first;
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'historical attempt resets selectors and cannot authorize current decisions',
    (tester) async {
      final fixture = f.Fixture();
      await mount(tester, fixture);
      await tester.tap(find.byKey(const ValueKey('interview')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attempt 1').last);
      await tester.pumpAndSettle();
      await tab(tester, 'Evaluation');
      expect(
        find.byKey(const ValueKey('transcript-older-new')),
        findsOneWidget,
      );
      expect(
        find.text('Select the latest attempt to record or reverse a decision.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Hire'))
            .onPressed,
        isNull,
      );
      expect(fixture.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a transcript leaving the history window is not silently replaced',
    (tester) async {
      final fixture = f.Fixture();
      await mount(tester, fixture);
      await tab(tester, 'Evaluation');
      await tester.tap(find.byKey(const ValueKey('transcript-interview-new')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Revision 1 · provider').last);
      await tester.pumpAndSettle();
      fixture.hideOldTranscript = true;
      await tester.tap(find.byTooltip('Refresh').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('no newer transcript has been substituted'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(
                OutlinedButton,
                'Use this transcript and re-evaluate',
              ),
            )
            .onPressed,
        isNull,
      );
      expect(fixture.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'insufficient evidence permits transcript correction but blocks normal decision',
    (tester) async {
      final fixture = f.Fixture()
        ..completionOutcome = 'INSUFFICIENT_EVIDENCE'
        ..workflow = 'INSUFFICIENT_EVIDENCE';
      await mount(tester, fixture);
      await tab(tester, 'Evaluation');
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(
                OutlinedButton,
                'Use this transcript and re-evaluate',
              ),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Hire'))
            .onPressed,
        isNull,
      );
      expect(fixture.requests.where((r) => r.method != 'GET'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'frozen evidence remains inspectable and a stale decision retains its reason',
    (tester) async {
      final fixture = f.Fixture();
      await mount(tester, fixture);
      await tab(tester, 'History');
      await reveal(tester, 'Score policy and source inputs');
      expect(find.text('Server scores'), findsOneWidget);
      await tab(tester, 'Evaluation');
      await reveal(tester, 'Evaluation details and frozen evidence');
      expect(find.textContaining('Frozen transcript 1'), findsOneWidget);
      expect(find.textContaining('No extraction record'), findsOneWidget);
      await reveal(tester, 'Frozen wording · ANSWERED');
      await tester.tap(find.text('“yes” — turn').first);
      await tester.pumpAndSettle();
      expect(find.text('Frozen turn turn'), findsOneWidget);
      expect(find.text('user\nHi 😀 yes'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      final hire = find.widgetWithText(FilledButton, 'Hire');
      await tester.ensureVisible(hire);
      await tester.tap(hire);
      await tester.pumpAndSettle();
      expect(find.textContaining('Application version 7'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason (required)'),
        'Preserved recruiter wording',
      );
      await tester
          .pumpAndSettle(); // Rebuild the reason-gated confirmation before tapping.
      fixture.conflict = true;
      fixture.version = 8;
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Your input is retained.'), findsOneWidget);
      expect(fixture.requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(tester.widget<FilledButton>(hire).onPressed, isNull);
      await tester.tap(find.byTooltip('Refresh').first);
      await tester.pumpAndSettle();
      await reveal(tester, 'I reviewed the current versions');
      await tester.tap(hire);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(TextField, 'Reason (required)'),
            )
            .controller!
            .text,
        'Preserved recruiter wording',
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'mobile evidence layout only performs authorized reads, never provider commands',
    (tester) async {
      final fixture = f.Fixture();
      await mount(tester, fixture, size: const Size(390, 844));
      for (var step = 0; step < 9; step++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -650));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(fixture.requests.every((r) => r.method == 'GET'), isTrue);
      expect(
        fixture.requests.any(
          (r) =>
              r.path.contains('start-voice-session') ||
              r.path.contains('sync-voice-session') ||
              r.path.contains('end-voice-session'),
        ),
        isFalse,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
