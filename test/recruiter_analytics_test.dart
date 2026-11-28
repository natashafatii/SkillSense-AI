import 'fixtures/app_fonts.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/screens/hr/analytics_screen.dart';
import 'package:skillsense_ai/models/application.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/job.dart';

class TestFontManifest implements AssetManifest {
  @override
  List<String> listAssets() => [
    for (final family in ['Inter', 'SpaceGrotesk', 'JetBrainsMono'])
      for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        'assets/fonts/$family-$weight.ttf',
  ];
  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppTestFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  RecruiterAnalyticsRecords records() {
    final now = DateTime.now();
    return RecruiterAnalyticsRecords(
      jobs: [
        for (final id in ['one', 'two'])
          Job.fromJson({
            'id': id,
            'recruiter': 'r',
            'title': id == 'one' ? 'Backend Engineer' : 'Frontend Engineer',
            'description': 'Role',
            'location': 'Lahore',
            'status': 'ACTIVE',
            'created_at': now
                .subtract(const Duration(days: 45))
                .toIso8601String(),
            'updated_at': now.toIso8601String(),
          }),
      ],
      applications: [
        for (var n = 0; n < 3; n++)
          Application(
            id: 'a$n',
            candidate: 'c$n',
            candidateEmail: 'c$n@example.test',
            job: n == 0 ? 'one' : 'two',
            jobTitle: 'Role',
            status: ApplicationStatus.interviewed,
            createdAt: now.subtract(Duration(days: n == 2 ? 40 : 3)),
          ),
      ],
      interviews: [
        for (var n = 0; n < 3; n++)
          Interview(
            id: 'i$n',
            applicationId: 'a$n',
            status: 'DONE',
            scheduledAt: now.subtract(Duration(days: n == 2 ? 35 : 1)),
            completedAt: now,
          ),
      ],
      scores: {'i0': 80, 'i1': 45, 'i2': 100},
    );
  }

  testWidgets(
    'flexible invites count even when their deadline is outside the range',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now().toUtc();
      final fixture = records();
      final applications = [
        for (var index = 0; index < 4; index++)
          Application(
            id: 'flexible-app-$index',
            candidate: 'candidate-$index',
            candidateEmail: 'candidate@example.test',
            job: fixture.jobs.first.id,
            jobTitle: 'Role',
            status: index < 3
                ? ApplicationStatus.interviewed
                : ApplicationStatus.applied,
            createdAt: now.subtract(const Duration(days: 15)),
          ),
      ];
      final interviews = [
        for (var index = 0; index < 4; index++)
          RecruiterInterview.fromJson({
            'id': 'flexible-$index',
            'application': applications[index].id,
            'status': index < 3 ? 'DONE' : 'SCHEDULED',
            'completion_outcome': index < 3 ? 'USABLE' : 'PENDING',
            'created_at': now
                .subtract(const Duration(days: 12))
                .toIso8601String(),
            'scheduled_at': null,
            'deadline_at': now.add(const Duration(days: 14)).toIso8601String(),
            'completed_at': index < 3 ? now.toIso8601String() : null,
          }),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: AnalyticsScreen(
            loadOverview: () async => RecruiterAnalyticsRecords(
              jobs: fixture.jobs,
              applications: applications,
              interviews: interviews,
              scores: const {
                'flexible-0': 80,
                'flexible-1': 45,
                'flexible-2': 0,
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3 of 4 booked'), findsOneWidget);
      expect(find.text('75%'), findsWidgets);
      expect(
        find.text('4 booked · 3 completed in this period.'),
        findsOneWidget,
      );
      expect(find.text('3 published scores · out of 100'), findsOneWidget);
      for (final (booked, completed) in [(4, 0), (0, 3)]) {
        final bar = find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              widget.message?.endsWith(
                    ': $booked booked, $completed completed',
                  ) ==
                  true,
        );
        expect(bar, findsOneWidget);
        await tester.tap(bar);
        await tester.pumpAndSettle();
        expect(
          find.textContaining(': $booked booked · $completed completed.'),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [1440.0, 900.0, 390.0, 320.0]) {
    testWidgets('prototype layout at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: const Key('capture'),
            child: AnalyticsScreen(loadOverview: () async => records()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recruiting analytics'), findsOneWidget);
      expect(find.text('Interview activity'), findsOneWidget);
      expect(find.text('2 of 2 booked'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (width == 1440) {
        expect(
          find.text('2 booked · 3 completed in this period.'),
          findsOneWidget,
        );
        expect(find.text('3 published scores · out of 100'), findsOneWidget);
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('capture')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'build/analytics-desktop.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
        await tester.tap(find.text('All jobs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Backend Engineer').last);
        await tester.pumpAndSettle();
        expect(find.text('1 of 1 booked'), findsOneWidget);
        await tester.tap(find.text('Show all jobs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Last 4 weeks'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Last 8 weeks'));
        await tester.pumpAndSettle();
        expect(find.text('3 of 3 booked'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
