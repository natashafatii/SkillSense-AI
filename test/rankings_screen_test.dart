import 'package:skillsense_ai/widgets/recruiter_scaffold.dart';
import 'fixtures/app_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/job.dart';
import 'package:skillsense_ai/models/paginated_response.dart';
import 'package:skillsense_ai/models/recruitment_evidence.dart';
import 'package:skillsense_ai/screens/hr/rankings_screen.dart';
import 'package:skillsense_ai/services/recruitment_workflow_service.dart';

class _RankingService extends RecruitmentWorkflowService {
  @override
  Future<PaginatedResponse<RankingRow>> ranking(
    String jobId,
    int page, {
    int? pageSize,
    CancelToken? cancelToken,
  }) async => PaginatedResponse(
    count: 4,
    results: [
      for (final (id, name, score) in [
        ('a', 'Amina Malik', 88),
        ('b', 'Hamza Ali', 84),
        ('c', 'Sara Ahmed', 84),
        ('d', 'Usman Raza', null),
      ])
        RankingRow.fromJson({
          'id': id,
          'candidate_name': name,
          'candidate_email': '$id@example.com',
          'score_status': score == null ? 'PENDING' : 'COMPLETE',
          'final_score': score,
          'technical_score': 8.5,
          'behavioral_score': 8,
          'communication_score': 9,
          'shap_top_driver': 'API design',
        }),
    ],
  );
}

Future<List<Job>> _jobs() async => [
  Job.fromJson({
    'id': 'backend',
    'recruiter': 'r',
    'title': 'Backend Engineer',
    'description': '',
    'location': '',
    'status': 'ACTIVE',
    'created_at': '2026-11-01T12:00:00Z',
    'updated_at': '2026-11-01T12:00:00Z',
  }),
];

void main() {
  setUpAll(loadAppTestFonts);
  Future<void> mount(
    WidgetTester tester,
    Size size, {
    bool dark = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        home: RepaintBoundary(
          key: const ValueKey('capture'),
          child: RecruiterScaffold(
            currentRoute: '/recruiter/rankings',
            body: RankingsScreen(service: _RankingService(), loadJobs: _jobs),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('desktop keeps shared ranks, filters, and compares real scores', (
    tester,
  ) async {
    await mount(tester, const Size(1440, 1100));
    expect(find.text('Applicant Rankings'), findsWidgets);
    expect(find.text('tied'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.enterText(
      find.byKey(const Key('rankings-applicant-search')),
      'Sara',
    );
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 of 4 applicants'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    await tester.enterText(
      find.byKey(const Key('rankings-applicant-search')),
      '',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).at(1));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 of 3 selected:'), findsOneWidget);
    await tester.tap(find.text('Compare applicants'));
    await tester.pumpAndSettle();
    expect(find.text('Compare applicants'), findsWidgets);
    expect(find.text('88/100, rank 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final (name, size, dark) in [
    ('desktop', const Size(1440, 1100), false),
    ('tablet', const Size(820, 1180), false),
    ('mobile', const Size(390, 844), false),
    ('night', const Size(1440, 1100), true),
  ]) {
    testWidgets('$name layout has no overflow', (tester) async {
      await mount(tester, size, dark: dark);
      expect(tester.takeException(), isNull);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory('build/ranking-previews')
          ..createSync(recursive: true);
        await File(
          '${dir.path}/$name.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
