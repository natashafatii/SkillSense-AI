import 'fixtures/app_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/candidate_feedback.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/screens/candidate/candidate_feedback_report_screen.dart';

import 'candidate_feedback_dashboard_test.dart' show feedback;

String uriKey(ByteData message) =>
    Uri.decodeFull(const StringCodec().decodeMessage(message)!);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final envelope = feedback();
  final report = envelope['report'] as Map<String, dynamic>;
  const dimensions = [
    ('reflection', 'Reflection and collaboration', 30.0),
    ('examples', 'Specific examples', 23.3),
    ('judgment', 'Situational judgment', 50.0),
    ('situational', 'Situational reasoning', 40.0),
    ('accuracy', 'Technical accuracy', 43.3),
    ('reasoning', 'Technical reasoning', 33.3),
  ];

  report['interview_summary'] = {
    'text':
        'Specific examples are your biggest opportunity. This report covers the available evidence.',
    'performance_percentage': 36.7,
    'answer_coverage': 1,
    'assessed_questions': 9,
    'total_questions': 9,
  };
  report['performance_dimensions'] = [
    for (final (id, label, score) in dimensions)
      {'id': id, 'label': label, 'percentage': score, 'assessed_answers': 3},
  ];
  report['gaps'] = [
    for (final (id, label, _) in dimensions)
      {
        'dimension_id': id,
        'description': 'Give a clearer example of ${label.toLowerCase()}.',
      },
  ];
  report['improvement_suggestions'] = [
    for (final (id, _, _) in dimensions)
      {
        'dimension_id': id,
        'action':
            'Practice explaining your assumptions, alternatives, trade-offs and how you would verify the result.',
      },
  ];
  final rows = [
    CandidateFeedback.fromJson({
      'interview': 'pending',
      'application': 'pending-application',
      'state': 'PENDING',
      'role_title': 'Platform engineer',
    }),
    CandidateFeedback.fromJson(envelope),
    CandidateFeedback.fromJson({
      'interview': 'unavailable',
      'application': 'unavailable-application',
      'state': 'UNAVAILABLE',
      'role_title': 'Software engineer',
    }),
  ];

  setUpAll(loadAppTestFonts);

  for (final (label, size, scale) in [
    ('wide-desktop', const Size(1920, 900), 1.0),
    ('desktop', const Size(1440, 980), 1.0),
    ('mobile', const Size(390, 844), 1.0),
    ('large-text', const Size(320, 812), 2.0),
  ]) {
    testWidgets('feedback layout at $label', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final surface = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: surface,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: CandidateFeedbackReportScreen(
              loadFeedback: (_) async =>
                  PaginatedResponse(count: rows.length, results: rows),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (scale == 1) {
        await tester.pumpAndSettle();
        final capture =
            surface.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final previousShadows = debugDisableShadows;
        debugDisableShadows = false;
        capture.markNeedsPaint();
        await tester.pump();
        debugDisableShadows = previousShadows;
        await tester.runAsync(() async {
          final image = await capture.toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '.dart_tool/feedback-$label.png',
          ).writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
      final practiceLabels = find.text('Mark as practised');
      final practice = practiceLabels.first;
      await tester.ensureVisible(practice);
      await tester.pumpAndSettle();
      await tester.tap(practice);
      await tester.pumpAndSettle();
      expect(find.text('1 OF 6 PRACTISED'), findsOneWidget);

      if (size.width > 900 && scale == 1) {
        final search = find.byKey(const Key('feedback-practice-search'));
        await tester.enterText(search, 'no-such-skill');
        await tester.pumpAndSettle();
        expect(find.text('No tips match “no-such-skill”.'), findsOneWidget);
        await tester.enterText(search, '');
        await tester.pumpAndSettle();
        expect(find.text('1 OF 6 PRACTISED'), findsOneWidget);
      }

      final unavailable = find.text('Software engineer');
      await tester.ensureVisible(unavailable);
      await tester.pumpAndSettle();
      await tester.tap(unavailable);
      await tester.pumpAndSettle();
      expect(find.text('No report for this attempt'), findsOneWidget);
      expect(find.text('Your practice plan'), findsNothing);

      final released = find.text('Backend developer');
      await tester.ensureVisible(released);
      await tester.pumpAndSettle();
      await tester.tap(released);
      await tester.pumpAndSettle();
      expect(find.text('1 OF 6 PRACTISED'), findsOneWidget);

      final filter = find.text('Released feedback');
      await tester.ensureVisible(filter);
      await tester.pumpAndSettle();
      await tester.tap(filter);
      await tester.pumpAndSettle();
      expect(find.text('1 SHOWN'), findsOneWidget);
      expect(find.text('Software engineer'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
