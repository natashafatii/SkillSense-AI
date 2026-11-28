import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skillsense_ai/models/interview.dart';
import 'package:skillsense_ai/models/voice/voice_contract.dart';
import 'package:skillsense_ai/screens/candidate/candidate_interview_lobby_screen.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/services/api_exception.dart';
import 'package:skillsense_ai/services/media/interview_media_route_observer.dart';
import 'package:skillsense_ai/services/voice/voice_lifecycle_backend.dart';

import 'fixtures/interview_publisher_fixtures.dart';

class _RecordingBackend extends VoiceLifecycleBackend {
  _RecordingBackend() : super(contractConfirmed: true);

  final started = <String>[];

  @override
  bool get available => true;

  @override
  Future<VoiceSessionSnapshot> start(
    String interviewId, {
    required bool videoRequired,
    bool startNow = false,
    CancelToken? cancelToken,
  }) async {
    started.add(interviewId);
    throw const ApiException(statusCode: 400, message: 'Test start stopped.');
  }
}

Future<void> _mockInterviews() async {
  SharedPreferences.setMockInitialValues({});
  ApiClient.reset();
  ApiClient.setTokenSupplier(() async => 'test-token');
  addTearDown(() {
    ApiClient.reset();
    ApiClient.setTokenSupplier(() async => null);
  });
  final now = DateTime.now().toUtc();
  final frontend = {
    'id': 'frontend-interview',
    'application': 'frontend-application',
    'status': 'SCHEDULED',
    'deadline_at': now.add(const Duration(days: 2)).toIso8601String(),
  };
  final backend = {
    'id': 'backend-interview',
    'application': 'backend-application',
    'status': 'SCHEDULED',
    'deadline_at': now.add(const Duration(days: 1)).toIso8601String(),
  };
  Map<String, dynamic> application(String role, String id) => {
    'id': id,
    'job_title': role,
    'job_company': 'Example Software',
    'created_at': now.toIso8601String(),
  };

  final dio = await ApiClient.getInstance();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        final data = switch (request.path) {
          '/interviews/' => [frontend, backend],
          '/interviews/frontend-interview/' => frontend,
          '/applications/frontend-application/' => application(
            'Frontend Engineer',
            'frontend-application',
          ),
          '/applications/backend-application/' => application(
            'Backend Engineer',
            'backend-application',
          ),
          _ => <String, dynamic>{'results': [], 'unread_count': 0},
        };
        handler.resolve(
          Response(requestOptions: request, data: data, statusCode: 200),
        );
      },
    ),
  );
}

const _picker = ValueKey('lobby-interview-picker');

void main() {
  testWidgets('switches roles and starts only the chosen interview', (
    tester,
  ) async {
    await _mockInterviews();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1550, 1250);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final voice = _RecordingBackend();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [interviewMediaRouteObserver],
        home: CandidateInterviewLobbyScreen(
          mediaAdapter: PublisherCameraFixture(DateTime.now),
          voiceBackend: voice,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final picker = find.byKey(_picker);
    expect(
      tester.widget<PopupMenuButton<Interview>>(picker).initialValue?.id,
      'backend-interview',
    );
    expect(find.text('Choose an interview'), findsNothing);
    expect(
      tester.getTopLeft(picker).dy,
      greaterThan(tester.getTopLeft(find.text('YOUR INTERVIEW')).dy),
    );
    await tester.tap(find.text('Check camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check microphone'));
    await tester.pumpAndSettle();
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Frontend Engineer').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<PopupMenuButton<Interview>>(picker).initialValue?.id,
      'frontend-interview',
    );
    expect(find.text('Frontend Engineer'), findsOneWidget);
    expect(find.text('2 of 2 ready'), findsOneWidget);
    expect(voice.started, isEmpty);
    await tester.tap(find.byKey(const ValueKey('start-interview-now')));
    await tester.pumpAndSettle();
    expect(voice.started, ['frontend-interview']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'preselects an opened invitation and shows the chooser on mobile',
    (tester) async {
      await _mockInterviews();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          home: CandidateInterviewLobbyScreen(
            interviewId: 'frontend-interview',
            mediaAdapter: PublisherCameraFixture(DateTime.now),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final picker = find.byKey(_picker);
      expect(
        tester.widget<PopupMenuButton<Interview>>(picker).initialValue?.id,
        'frontend-interview',
      );
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backend Engineer').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PopupMenuButton<Interview>>(picker).initialValue?.id,
        'backend-interview',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
