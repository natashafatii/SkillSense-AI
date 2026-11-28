import 'fixtures/app_fonts.dart';
import 'package:dio/dio.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/widgets/question_preparation_panel.dart';

void main() {
  setUpAll(loadAppTestFonts);
  testWidgets('stale removal keeps the question visible and requires refresh', (
    tester,
  ) async {
    size(tester);
    final dio = Dio();
    var reads = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'PATCH') {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.badResponse,
                response: Response(requestOptions: options, statusCode: 409),
              ),
            );
            return;
          }
          reads++;
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'id': 's',
                'revision': reads,
                'generation_status': 'READY',
                'approved_at': null,
                'frozen_at': null,
                'questions': [
                  {
                    'id': 'q',
                    'position': 0,
                    'text': 'Keep this wording.',
                    'category': 'BEHAVIORAL',
                    'source': 'GENERATED',
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: QuestionPreparationPanel(
              applicationId: 'a',
              client: dio,
              onApprovalChanged: (_, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove question 1'));
    await tester.pumpAndSettle();
    expect(find.text('Keep this wording.'), findsOneWidget);
    expect(find.text('Request failed (HTTP 409).'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton && widget.tooltip == 'Remove question 1',
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('I reviewed the refreshed draft'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton && widget.tooltip == 'Remove question 1',
            ),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'manual add and specific removal use current revisions and invalidate approval',
    (tester) async {
      size(tester);
      final dio = Dio();
      final writes = <Map<String, dynamic>>[];
      final rows = <Map<String, dynamic>>[
        {
          'id': 'q1',
          'position': 0,
          'text': 'Explain a Django transaction.',
          'category': 'TECHNICAL',
          'source': 'GENERATED',
        },
      ];
      var revision = 6;
      String? approved = '2026-10-22T00:00:00Z';
      String? selectedSet;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.method == 'PATCH') {
              final body = Map<String, dynamic>.from(options.data);
              writes.add(body);
              if (body['operation'] == 'add') {
                rows.add({
                  'id': 'manual-1',
                  'position': 1,
                  'text': body['text'],
                  'category': body['category'],
                  'source': 'MANUAL',
                });
              } else if (body['operation'] == 'remove') {
                rows.removeWhere((row) => row['id'] == body['id']);
                for (var i = 0; i < rows.length; i++) {
                  rows[i]['position'] = i;
                }
              }
              revision++;
              approved = null;
            }
            handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'id': 'set-1',
                  'revision': revision,
                  'approved_at': approved,
                  'frozen_at': null,
                  'generation_status': 'READY',
                  'questions': rows
                      .map((row) => Map<String, dynamic>.from(row))
                      .toList(),
                },
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RepaintBoundary(
                key: const Key('question-panel-preview'),
                child: QuestionPreparationPanel(
                  applicationId: 'app-1',
                  client: dio,
                  onApprovalChanged: (id, _) => selectedSet = id,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(selectedSet, 'set-1');
      await tester.tap(find.text('Add question'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add question'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a question.'), findsOneWidget);
      expect(writes, isEmpty);
      await tester.enterText(
        find.byType(TextFormField),
        '  Describe your approach to retries.  ',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add question'));
      await tester.pumpAndSettle();
      expect(writes.single, {
        'operation': 'add',
        'expected_revision': 6,
        'text': 'Describe your approach to retries.',
        'category': 'TECHNICAL',
      });
      expect(selectedSet, isNull);
      expect(find.text('Source: MANUAL'), findsOneWidget);
      expect(find.text('Approve this set'), findsOneWidget);
      if (const bool.fromEnvironment('QUESTION_PANEL_PREVIEW')) {
        await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('question-panel-preview')),
          );
          final image = await boundary.toImage(pixelRatio: 1.5);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('verification').create(recursive: true);
          await File(
            'verification/question_panel_preview.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.tap(find.byTooltip('Remove question 1'));
      await tester.pumpAndSettle();
      expect(writes.last, {
        'operation': 'remove',
        'expected_revision': 7,
        'id': 'q1',
      });
      expect(find.text('Explain a Django transaction.'), findsNothing);
      expect(find.text('Describe your approach to retries.'), findsOneWidget);
      expect(find.byTooltip('Remove question 1'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove question 1'));
      await tester.pumpAndSettle();
      final approve = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Approve this set'),
      );
      expect(approve.onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [360.0, 1100.0]) {
    testWidgets(
      'frozen question cards are read-only and fit at width $width under a dark theme',
      (tester) async {
        size(tester, width: width);
        final dio = Dio();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response(
                requestOptions: options,
                data: {
                  'id': 's',
                  'revision': 4,
                  'generation_status': 'READY',
                  'approved_at': 'now',
                  'frozen_at': 'now',
                  'questions': [
                    {
                      'id': 'q',
                      'position': 0,
                      'text':
                          'Explain how you would investigate a production service with intermittent database failures and delayed background jobs.',
                      'category': 'SITUATIONAL',
                      'source': 'GENERATED',
                    },
                  ],
                },
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: QuestionPreparationPanel(
                  applicationId: 'a',
                  client: dio,
                  onApprovalChanged: (_, _) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byTooltip('Remove question 1'), findsNothing);
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Add question'),
              )
              .onPressed,
          isNull,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('fallback provenance and regeneration use the current revision', (
    tester,
  ) async {
    size(tester);
    final dio = Dio();
    final writes = <Map<String, dynamic>>[];
    var regenerated = false;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.method == 'PATCH') {
            regenerated = true;
            writes.add(Map<String, dynamic>.from(options.data as Map));
          }
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'id': 'set-1',
                'revision': regenerated ? 4 : 3,
                'generation_status': regenerated ? 'QUEUED' : 'FALLBACK',
                'fallback_reason': 'GENERATOR_UNAVAILABLE',
                'approved_at': null,
                'frozen_at': null,
                'questions': regenerated
                    ? []
                    : [
                        {
                          'id': 'q1',
                          'position': 0,
                          'text': 'Template wording',
                          'category': 'BEHAVIORAL',
                          'source': 'TEMPLATE',
                        },
                        {
                          'id': 'q2',
                          'position': 1,
                          'text': 'Recruiter addition',
                          'category': 'TECHNICAL',
                          'source': 'MANUAL',
                        },
                      ],
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuestionPreparationPanel(
            applicationId: 'app-1',
            client: dio,
            onApprovalChanged: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Template fallback'), findsOneWidget);
    expect(find.text('Source: TEMPLATE'), findsOneWidget);
    expect(find.text('Source: MANUAL'), findsOneWidget);
    await tester.tap(find.text('Regenerate unapproved draft'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    await tester.tap(find.text('Regenerate draft'));
    await tester.pumpAndSettle();
    expect(writes.single, {'operation': 'regenerate', 'expected_revision': 3});
    expect(find.text('Question generation is queued.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('approved set offers no regeneration or repeated approval', (
    tester,
  ) async {
    size(tester);
    final dio = Dio();
    String? approvedSet;
    int? approvedRevision;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              data: {
                'id': 'set-2',
                'revision': 6,
                'generation_status': 'READY',
                'approved_at': '2026-10-22T00:00:00Z',
                'frozen_at': null,
                'questions': [
                  {
                    'id': 'approved-q',
                    'text': 'Approved wording',
                    'category': 'TECHNICAL',
                    'source': 'GENERATED',
                    'position': 0,
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuestionPreparationPanel(
            applicationId: 'app-2',
            client: dio,
            onApprovalChanged: (id, revision) {
              approvedSet = id;
              approvedRevision = revision;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Regenerate unapproved draft'), findsNothing);
    expect(find.text('Approve this set'), findsNothing);
    expect(approvedSet, 'set-2');
    expect(approvedRevision, 6);
  });
}

void size(WidgetTester tester, {double width = 1100}) {
  tester.view.physicalSize = Size(width, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}
