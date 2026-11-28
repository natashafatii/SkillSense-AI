import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/candidate_feedback.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/screens/candidate/candidate_feedback_report_screen.dart';

import 'candidate_feedback_dashboard_test.dart' show feedback;

void main() {
  testWidgets(
    'feedback retains its scroll position without exposing IDs during refresh',
    (tester) async {
      final released = CandidateFeedback.fromJson(feedback());
      final data = PaginatedResponse(count: 1, results: [released]);
      final pending = Completer<PaginatedResponse<CandidateFeedback>>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: CandidateFeedbackReportScreen(
            loadFeedback: (_) async => ++calls == 1 ? data : pending.future,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Report details'), findsNothing);
      expect(find.text('Copy attempt IDs'), findsNothing);
      final tip = find.text('Mark as practised').first;
      await tester.ensureVisible(tip);
      await tester.pumpAndSettle();
      final scroll = tester
          .state<ScrollableState>(
            find.ancestor(of: tip, matching: find.byType(Scrollable)).first,
          )
          .position;
      final offset = scroll.pixels;
      await tester.pump(const Duration(seconds: 30));
      expect(calls, 2);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tip, findsOneWidget);
      expect(scroll.pixels, offset);
      pending.complete(data);
      await tester.pumpAndSettle();
      expect(tip, findsOneWidget);
      expect(scroll.pixels, offset);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
