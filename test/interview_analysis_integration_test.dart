import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/models/interview_analysis_contract.dart';
import 'package:skillsense_ai/services/interview_analysis_service.dart';
import 'package:skillsense_ai/services/media/camera_adapter.dart';
import 'package:skillsense_ai/services/media/bounded_frame_sampler.dart';
import 'package:skillsense_ai/services/media/interview_media_controller.dart';
import 'package:skillsense_ai/services/publisher/candidate_publisher_controller.dart';
import 'package:skillsense_ai/services/publisher/publisher_socket.dart';
import 'package:skillsense_ai/services/recruiter_observation_controller.dart';
import 'package:skillsense_ai/services/session_scope.dart';
import 'package:skillsense_ai/services/api_client.dart';
import 'package:skillsense_ai/widgets/recruiter_observation_panel.dart';
import 'package:skillsense_ai/widgets/live_monitor_cards.dart';
import 'package:skillsense_ai/widgets/live_observation_workspace.dart';
import 'package:skillsense_ai/models/voice/voice_contract.dart';
import 'package:skillsense_ai/services/voice/voice_lifecycle_backend.dart';
import 'package:skillsense_ai/services/voice/interview_lifecycle_controller.dart';

// Explicitly test-only B1/B3/B6 wire examples. No application credentials/media.
final identity = InterviewSessionIdentity(
  interviewId: 'interview-1',
  sessionId: 'session-1',
);
Map<String, dynamic> coverage({int processed = 0}) => {
  'received': processed,
  'admitted': processed,
  'processed': processed,
  'dropped': 0,
  'superseded': 0,
  'failed': 0,
  'expired': 0,
  'valid_gaze': 0,
  'unknown_gaze': processed,
};
Map<String, dynamic> ready({bool observer = false}) => {
  'type': 'ready',
  'protocol_version': 1,
  'lease_expires_at': DateTime.now()
      .toUtc()
      .add(const Duration(seconds: 60))
      .toIso8601String(),
  'auth_check_seconds': 5,
  if (observer) 'session_id': 'session-1',
  if (!observer) ...{
    'connection_generation': 'generation-1',
    'target_fps': 3,
    'max_message_bytes': 307200,
    'max_jpeg_bytes': 204800,
    'max_pixels': 921600,
    'max_width': 1280,
    'max_height': 1280,
  },
};
Map<String, dynamic> snapshot(int revision) => {
  'type': 'analysis.update',
  'session_id': 'session-1',
  'revision': revision,
  'server_ts': '2026-10-18T00:00:00Z',
  'status': 'processing',
  'coverage': coverage(processed: 1),
  'observations': [
    {
      'id': 'observation-1',
      'kind': 'gaze',
      'value': 'unknown',
      'confidence': null,
      'observed_at': '2026-10-18T00:00:00Z',
      'boxes': [],
    },
  ],
};
Map<String, dynamic> reportEnvelope({
  int revision = 1,
  String availability = 'ready',
}) => {
  'session_id': 'session-1',
  'revision': availability == 'ready' ? revision : 0,
  'availability': availability,
  'report': availability != 'ready'
      ? null
      : {
          'schema_version': 1,
          'revision': revision,
          'generated_at': '2026-10-18T00:00:00Z',
          'finalized_at': null,
          'status': 'processing',
          'final': false,
          'reason': null,
          'coverage': coverage(processed: 1),
          'gaze_centered_pct': null,
          'episodes': {
            'events': [],
            'events_truncated': false,
            'episode_counts': {'gaze_away': null},
            'observed_seconds': {'gaze_away': null},
          },
          'versions': {
            'pipeline_version': ['test-only-v1'],
          },
          'expression': {'status': 'disabled', 'label': null},
          'observations': snapshot(revision)['observations'],
        },
};

class TestService extends InterviewAnalysisService {
  TestService() : super(contractConfirmed: true);
  int tickets = 0, finishes = 0, reads = 0;
  Completer<RecruiterReportResult>? deferred;
  Map<String, dynamic> envelope = reportEnvelope();
  @override
  Future<SocketTicket> ticket(
    InterviewSessionIdentity identity,
    SocketPurpose purpose, {
    CancelToken? cancelToken,
  }) async {
    return SocketTicket.fromJson(
      {
        'ticket': 'test-only-ticket-${++tickets}',
        'protocol_version': 1,
        'expires_at': DateTime.now()
            .toUtc()
            .add(const Duration(seconds: 30))
            .toIso8601String(),
        'socket_path':
            '/ws/analysis/session-1/${purpose == SocketPurpose.observer ? 'observe/' : ''}',
      },
      sessionId: identity.sessionId,
      purpose: purpose,
    );
  }

  @override
  Future<RecruiterReportResult> recruiterReport(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async {
    reads++;
    return deferred?.future ??
        RecruiterReportResult.fromJson(envelope, sessionId: identity.sessionId);
  }

  @override
  Future<FinishVideoResult> finishVideo(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async {
    finishes++;
    return FinishVideoResult.fromJson({
      'session_id': identity.sessionId,
      'video_state': 'finalizing',
      'finish_reason': 'candidate_finished',
    }, sessionId: identity.sessionId);
  }
}

class TestSocket implements PublisherSocket {
  TestSocket(this.message, this.disconnect);
  final void Function(Object?) message;
  final VoidCallback disconnect;
  final sent = <String>[];
  @override
  bool isOpen = true;
  @override
  int bufferedAmount = 0;
  @override
  void close() {
    isOpen = false;
  }

  @override
  void send(String data) {
    sent.add(data);
  }

  void emit(Map<String, dynamic> data) => message(jsonEncode(data));
}

class TestConnector implements PublisherSocketConnector {
  TestConnector({this.supported = true});

  final sockets = <TestSocket>[];
  final uris = <Uri>[];
  @override
  final bool supported;
  @override
  TestSocket connect(
    Uri uri, {
    required void Function(Object?) onMessage,
    required VoidCallback onDisconnect,
  }) {
    uris.add(uri);
    final socket = TestSocket(onMessage, onDisconnect);
    sockets.add(socket);
    return socket;
  }
}

class TestCamera extends CameraAdapter {
  @override
  bool cameraReady = false;
  int encodes = 0, stops = 0, micChecks = 0;
  Completer<EncodedCameraFrame?>? deferred;
  @override
  bool get supported => true;
  @override
  MediaFailure? interruption;
  void interrupt(MediaFailureCode code) {
    interruption = MediaFailure(code);
    cameraReady = false;
    notifyListeners();
  }

  @override
  List<CameraDevice> get cameras => const [];
  @override
  String? get selectedCameraId => null;
  @override
  Widget buildPreview() => const SizedBox();
  @override
  Future<void> openCamera({String? deviceId}) async {
    interruption = null;
    cameraReady = true;
  }

  @override
  Future<void> testMicrophone() async {
    micChecks++;
  }

  @override
  Future<EncodedCameraFrame?> encodeJpeg(CaptureLimits limits) async {
    encodes++;
    return deferred?.future ??
        EncodedCameraFrame(
          Uint8List.fromList([255, 216, 255, 217]),
          2,
          2,
          DateTime.now(),
        );
  }

  @override
  void stop() {
    stops++;
    cameraReady = false;
  }
}

RecruiterObservationController observer(
  TestService service,
  TestConnector connector,
) => RecruiterObservationController(
  RecruiterObservationTarget(
    identity: identity,
    applicationId: 'application-1',
  ),
  service: service,
  connector: connector,
  role: () => 'RECRUITER',
  apiBaseUri: Uri.parse('https://backend.example/api'),
);

VoiceSessionSnapshot voiceSnapshot() => VoiceSessionSnapshot.fromJson(
  {
    'interview_id': 'interview-1',
    'interview_session_id': 'session-1',
    'revision': 1,
    'video_required': true,
    'video_sealed': false,
    'finish_requested': false,
    'interview_status': 'LIVE',
    'audio_ended_at': null,
    'report_ready': false,
    'retell_session_id': 'test-only-call',
  },
  interviewId: 'interview-1',
  sessionId: 'session-1',
);

class TestVoiceBackend extends VoiceLifecycleBackend {
  int stops = 0;
  @override
  Future<void> stop(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async {
    stops++;
  }

  @override
  Future<VoiceSessionSnapshot> read(
    String interviewId, {
    String? sessionId,
    CancelToken? cancelToken,
  }) async => voiceSnapshot();
}

void main() {
  testWidgets(
    'candidate camera feedback is deduplicated, recovers and is fenced on reconnect',
    (tester) async {
      final media = InterviewMediaController(adapter: TestCamera());
      final connector = TestConnector();
      var now = DateTime.now();
      final publisher = CandidatePublisherController(
        identity,
        media,
        service: TestService(),
        connector: connector,
        apiBaseUri: Uri.parse('https://backend.example/api'),
        now: () => now,
        jitter: () => 0,
      );
      addTearDown(() {
        publisher.dispose();
        media.dispose();
      });
      await media.requestCamera();
      publisher.start();
      await tester.pump();
      final socket = connector.sockets.single;
      socket.emit({...ready(), 'camera_feedback': true});
      var notices = 0;
      publisher.addListener(() => notices++);
      void feedback(String status) =>
          socket.emit({'type': 'pong', 'camera_feedback': status});

      feedback('unknown');
      expect(notices, 0);
      feedback('no_face');
      expect(publisher.cameraFrameNotice, CameraFrameNotice.noFace);
      feedback('no_face');
      expect(notices, 1);
      feedback('unknown');
      expect(publisher.cameraFrameNotice, isNull);
      feedback('face_visible');
      expect(publisher.cameraFrameNotice, CameraFrameNotice.recovered);
      feedback('no_face');
      expect(publisher.cameraFrameNotice, isNull);
      now = now.add(const Duration(seconds: 21));
      feedback('poor_quality');
      expect(publisher.cameraFrameNotice, CameraFrameNotice.poorQuality);
      feedback('usable');
      expect(publisher.cameraFrameNotice, CameraFrameNotice.recovered);
      socket.disconnect();
      expect(publisher.cameraFrameNotice, isNull);
      await tester.pump(const Duration(milliseconds: 500));
      connector.sockets.last.emit({
        ...ready(),
        'connection_generation': 'generation-2',
        'camera_feedback': true,
      });
      socket.emit({'type': 'pong', 'camera_feedback': 'no_face'});
      expect(publisher.cameraFrameNotice, isNull);
      publisher.pause();
    },
  );

  testWidgets(
    'camera permission interruption and recovery preserve voice ownership',
    (tester) async {
      final camera = TestCamera();
      final media = InterviewMediaController(
        adapter: camera,
        interruptionPrompts: true,
      );
      addTearDown(media.dispose);
      await media.requestCamera();
      media.handoffToVoice(preserveCamera: true);
      camera.interrupt(MediaFailureCode.denied);
      expect(media.cameraPreviewNotice, CameraPreviewNotice.permissionRequired);
      camera.interrupt(MediaFailureCode.denied);
      expect(media.cameraPreviewNotice, CameraPreviewNotice.permissionRequired);
      expect(media.voiceOwnsMicrophone, isTrue);
      await media.requestCamera();
      expect(media.cameraPreviewNotice, CameraPreviewNotice.recovered);
      expect(media.voiceOwnsMicrophone, isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(media.cameraPreviewNotice, isNull);
      media.stop();
    },
  );

  testWidgets(
    'publisher sends ordinary frames after ready and camera replacement',
    (tester) async {
      final media = InterviewMediaController(adapter: TestCamera());
      final connector = TestConnector();
      final publisher = CandidatePublisherController(
        identity,
        media,
        service: TestService(),
        connector: connector,
        apiBaseUri: Uri.parse('https://backend.example/api'),
      );
      addTearDown(() {
        publisher.dispose();
        media.dispose();
      });
      await media.requestCamera();
      publisher.start();
      await tester.pump();
      final first = connector.sockets.single;
      first.emit({...ready(), 'gaze_calibration': true});
      await tester.pump(const Duration(milliseconds: 600));
      final firstFrame = requireJsonObject(jsonDecode(first.sent.single));
      expect(firstFrame['type'], 'frame');
      expect(firstFrame.containsKey('calibration_sample'), isFalse);

      await media.requestCamera(deviceId: 'another-fixture-camera');
      publisher.start();
      await tester.pump();
      final second = connector.sockets.last;
      second.emit({
        ...ready(),
        'connection_generation': 'generation-2',
        'gaze_calibration': true,
      });
      await tester.pump(const Duration(milliseconds: 500));
      final normal = requireJsonObject(jsonDecode(second.sent.last));
      expect(normal['type'], 'frame');
      expect(normal.containsKey('calibration_sample'), isFalse);
      publisher.pause();
    },
  );

  test(
    'fresh ticket requests obtain current Clerk supplier tokens without a second auth store',
    () async {
      var tokens = 0;
      final dio = Dio();
      dio.interceptors.add(
        ClerkTokenInterceptor(
          tokenSupplier: () async => 'test-only-clerk-${++tokens}',
        ),
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(
              request.headers['Authorization'],
              'Bearer test-only-clerk-$tokens',
            );
            expect(request.data, {
              'purpose': 'publisher',
              'transport': 'android',
            });
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'ticket': 'test-only-ticket-$tokens',
                  'protocol_version': 1,
                  'expires_at': DateTime.now()
                      .toUtc()
                      .add(const Duration(seconds: 30))
                      .toIso8601String(),
                  'socket_path': '/ws/analysis/session-1/',
                },
              ),
            );
          },
        ),
      );
      final service = InterviewAnalysisService(
        contractConfirmed: true,
        client: () async => dio,
      );
      final first = await service.ticket(identity, SocketPurpose.publisher);
      final second = await service.ticket(identity, SocketPurpose.publisher);
      expect(tokens, 2);
      expect(first.ticket, isNot(second.ticket));
    },
  );
  testWidgets(
    'pending HTTP result cannot erase a newer live observation revision',
    (tester) async {
      final service = TestService()
        ..deferred = Completer<RecruiterReportResult>();
      final connector = TestConnector();
      final controller = observer(service, connector);
      controller.start();
      await tester.pump();
      expect(connector.uris.single.hasFragment, isFalse);
      connector.sockets.single.emit(ready(observer: true));
      connector.sockets.single.emit(snapshot(3));
      service.deferred!.complete(
        RecruiterReportResult.fromJson(
          reportEnvelope(availability: 'pending'),
          sessionId: 'session-1',
        ),
      );
      await tester.pump();
      expect(controller.snapshot!.revision, 3);
      controller.dispose();
    },
  );
  testWidgets(
    'intentional finish releases local media immediately and leaves report unconfirmed',
    (tester) async {
      final camera = TestCamera();
      final media = InterviewMediaController(adapter: camera);
      final service = TestService();
      final connector = TestConnector();
      final publisher = CandidatePublisherController(
        identity,
        media,
        service: service,
        connector: connector,
        apiBaseUri: Uri.parse('https://backend.example/api'),
      );
      final backend = TestVoiceBackend();
      final lifecycle = InterviewLifecycleController(
        identity,
        media,
        publisher,
        backend: backend,
        analysis: service,
        initialSnapshot: voiceSnapshot(),
      );
      await media.requestCamera();
      media.handoffToVoice(preserveCamera: true);
      publisher.start();
      await tester.pump();
      final finish = lifecycle.finish();
      expect(camera.cameraReady, isFalse);
      expect(media.voiceOwnsMicrophone, isFalse);
      expect(connector.sockets.single.isOpen, isFalse);
      await tester.pump();
      await finish;
      expect(backend.stops, 1);
      expect(service.finishes, 1);
      expect(lifecycle.videoSealAcknowledged, isTrue);
      expect(lifecycle.state, InterviewLifecycleState.awaitingCompletion);
      expect(lifecycle.snapshot!.reportReady, isFalse);
      lifecycle.dispose();
      publisher.dispose();
      media.dispose();
    },
  );
  testWidgets(
    'observer lease renewal closes old transport without a finish request',
    (tester) async {
      final service = TestService();
      final connector = TestConnector();
      final controller = observer(service, connector);
      controller.start();
      await tester.pump();
      connector.sockets.single.emit(ready(observer: true));
      await tester.pump();
      // Simulate an unresponsive peer by allowing the bounded lease renewal timer
      // to run. No observations or interview completion are synthesized.
      await tester.pump(const Duration(seconds: 56));
      expect(connector.sockets.first.isOpen, isFalse);
      expect(service.finishes, 0);
      controller.dispose();
    },
  );
  test('frozen ready, error and candidate status schemas parse', () {
    final publisher =
        AnalysisMessage.parse(
              ready(),
              negotiatedVersion: 1,
              purpose: SocketPurpose.publisher,
              sessionId: 'session-1',
            )
            as ReadyMessage;
    expect(publisher.authorizationExpiresAt, isNotNull);
    expect(publisher.frameOrientation, isNull);
    expect(
      AnalysisMessage.parse(
        ready(observer: true),
        negotiatedVersion: 1,
        purpose: SocketPurpose.observer,
        sessionId: 'session-1',
      ),
      isA<ObserverReadyMessage>(),
    );
    expect(
      (AnalysisMessage.parse(
                {'type': 'error', 'reason': 'lease_expired'},
                negotiatedVersion: 1,
                purpose: SocketPurpose.publisher,
                sessionId: 'session-1',
              )
              as TransportErrorMessage)
          .code,
      'lease_expired',
    );
    expect(
      AnalysisStatus.fromJson({
        'session_id': 'session-1',
        'video_state': 'active',
        'analysis_state': 'processing',
      }, sessionId: 'session-1').status,
      AnalysisState.processing,
    );
  });
  test('finish response is video-only and uses lowercase states', () {
    expect(
      FinishVideoResult.fromJson({
        'session_id': 'session-1',
        'video_state': 'ended',
        'finish_reason': 'candidate_finished',
      }, sessionId: 'session-1').videoState,
      'ended',
    );
  });
  test('report envelope preserves unknown evidence and provenance arrays', () {
    final result = RecruiterReportResult.fromJson(
      reportEnvelope(),
      sessionId: 'session-1',
    );
    expect(result.report!.centeredPercentage, isNull);
    expect(result.report!.snapshot.coverage.unknown, 1);
    expect(result.report!.snapshot.eventSummaries!.single.eventCount, isNull);
    expect(result.report!.versions['pipeline_version'], 'test-only-v1');
  });
  for (final availability in ['pending', 'disabled', 'legacy_unverified']) {
    test('$availability is unavailable evidence, not fabricated success', () {
      expect(
        RecruiterReportResult.fromJson(
          reportEnvelope(availability: availability),
          sessionId: 'session-1',
        ).report,
        isNull,
      );
    });
  }
  test('mismatched session/revision and impossible accounting fail closed', () {
    expect(
      () =>
          RecruiterReportResult.fromJson(reportEnvelope(), sessionId: 'other'),
      throwsFormatException,
    );
    expect(
      () => RecruiterReportResult.fromJson({
        ...reportEnvelope(),
        'revision': 2,
      }, sessionId: 'session-1'),
      throwsFormatException,
    );
    expect(
      () => FrameCounts.fromJson({...coverage(), 'admitted': 1}),
      throwsFormatException,
    );
  });
  test('publisher cannot parse recruiter evidence', () {
    expect(
      () => AnalysisMessage.parse(
        snapshot(1),
        negotiatedVersion: 1,
        purpose: SocketPurpose.publisher,
        sessionId: 'session-1',
      ),
      throwsFormatException,
    );
  });
  test(
    'finish HTTP sends exactly an empty JSON object on frozen path',
    () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            expect(request.path, '/interview-sessions/session-1/finish-video/');
            expect(request.method, 'POST');
            expect(request.data, <String, dynamic>{});
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'session_id': 'session-1',
                  'video_state': 'finalizing',
                  'finish_reason': 'candidate_finished',
                },
              ),
            );
          },
        ),
      );
      await InterviewAnalysisService(
        contractConfirmed: true,
        client: () async => dio,
      ).finishVideo(identity);
    },
  );
  testWidgets(
    'publisher heartbeat, server drops, pending ack bound and disconnect recovery',
    (tester) async {
      final camera = TestCamera();
      final media = InterviewMediaController(adapter: camera);
      final service = TestService();
      final connector = TestConnector();
      final publisher = CandidatePublisherController(
        identity,
        media,
        service: service,
        connector: connector,
        apiBaseUri: Uri.parse('https://backend.example/api'),
        jitter: () => 0,
      );
      await media.requestCamera();
      publisher.start();
      await tester.pump();
      expect(connector.uris.single.hasFragment, isFalse);
      final socket = connector.sockets.single;
      socket.emit(ready());
      await tester.pump(const Duration(milliseconds: 500));
      expect(publisher.sent, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(publisher.sent, 1);
      socket.emit({
        'type': 'ack',
        'connection_generation': 'generation-1',
        'sequence': 0,
        'status': 'dropped',
        'reason': 'capacity',
      });
      await tester.pump(const Duration(milliseconds: 500));
      expect(publisher.sent, 2);
      expect(publisher.serverDropped, 1);
      expect(publisher.diagnostics['pending_ack'], 1);
      await tester.pump(const Duration(seconds: 3));
      expect(
        socket.sent.where((s) => jsonDecode(s)['type'] == 'ping'),
        hasLength(1),
      );
      socket.disconnect();
      await tester.pump(const Duration(seconds: 1));
      expect(service.tickets, 2);
      expect(service.finishes, 0);
      expect(media.cameraReady, isTrue);
      publisher.dispose();
      media.dispose();
      expect(camera.cameraReady, isFalse);
    },
  );
  testWidgets('publisher conflict is terminal without completing interview', (
    tester,
  ) async {
    final camera = TestCamera();
    final media = InterviewMediaController(adapter: camera);
    final service = TestService();
    final connector = TestConnector();
    final publisher = CandidatePublisherController(
      identity,
      media,
      service: service,
      connector: connector,
      apiBaseUri: Uri.parse('https://backend.example/api'),
    );
    await media.requestCamera();
    publisher.start();
    await tester.pump();
    connector.sockets.single.emit({
      'type': 'error',
      'reason': 'publisher_conflict',
    });
    expect(publisher.state, PublisherState.terminal);
    expect(service.finishes, 0);
    publisher.dispose();
    media.dispose();
  });
  testWidgets(
    'sampler holds one encode across stop/restart and fences late result',
    (tester) async {
      final camera = TestCamera()..cameraReady = true;
      final deferred = Completer<EncodedCameraFrame?>();
      camera.deferred = deferred;
      final sampler = BoundedFrameSampler(camera);
      int delivered = 0;
      sampler.start(CaptureLimits(), (_) async {
        delivered++;
      });
      await tester.pump(const Duration(seconds: 2));
      expect(camera.encodes, 1);
      sampler.stop();
      sampler.start(CaptureLimits(), (_) async {
        delivered++;
      });
      await tester.pump(const Duration(seconds: 1));
      expect(camera.encodes, 1);
      deferred.complete(
        EncodedCameraFrame(Uint8List.fromList([1]), 1, 1, DateTime.now()),
      );
      await tester.pump();
      expect(delivered, 0);
      expect(sampler.diagnostics['queued_frames'], 0);
      sampler.dispose();
      camera.dispose();
    },
  );
  testWidgets(
    'observer subscribes first, highest revision wins HTTP race and missed update recovers',
    (tester) async {
      final service = TestService()
        ..deferred = Completer<RecruiterReportResult>();
      final connector = TestConnector();
      final controller = observer(service, connector);
      controller.start();
      await tester.pump();
      expect(service.reads, 0);
      final socket = connector.sockets.single;
      socket.emit(ready(observer: true));
      socket.emit(snapshot(3));
      service.deferred!.complete(
        RecruiterReportResult.fromJson(
          reportEnvelope(revision: 2),
          sessionId: 'session-1',
        ),
      );
      await tester.pump();
      expect(controller.snapshot!.revision, 3);
      expect(controller.report, isNull);
      service.deferred = null;
      service.envelope = reportEnvelope(revision: 4);
      controller.refresh();
      await tester.pump();
      expect(controller.snapshot!.revision, 4);
      expect(controller.report, isNotNull);
      await tester.pump(const Duration(seconds: 5));
      expect(socket.sent, contains('{"type":"ping"}'));
      socket.emit({'type': 'error', 'reason': 'access_denied'});
      expect(controller.snapshot, isNull);
      expect(socket.isOpen, isFalse);
      controller.dispose();
    },
  );
  testWidgets('live monitor lays out media and snapshots independently', (
    tester,
  ) async {
    final connector = TestConnector();
    final service = TestService();
    requireJsonObject(
      requireJsonObject(service.envelope['report'])['coverage'],
    )['usable_frames'] = 1;
    final controller = observer(service, connector);
    addTearDown(controller.dispose);
    controller.start();
    await tester.pump();
    connector.sockets.single.emit(ready(observer: true));
    await tester.pump();

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LiveObservationWorkspace(
              controller: controller,
              expanded: false,
              media: const LiveMonitorViewerCard(
                status: 'live',
                message: 'Sound is muted.',
                video: SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );

    final media = find.text('Live interview');
    final observations = find.text('Observations');
    expect(
      tester.getTopLeft(observations).dx,
      greaterThan(tester.getTopLeft(media).dx),
    );
    expect(find.text('Gaze: unknown'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Pause updates'));
    await tester.pump();
    expect(find.text('Updates paused'), findsOneWidget);
    expect(find.text('Camera live'), findsOneWidget);
    await tester.tap(find.text('Evidence coverage'));
    await tester.pump();
    expect(find.text('Valid gaze frames'), findsOneWidget);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pump();
    expect(
      tester.getTopLeft(observations).dy,
      greaterThan(tester.getTopLeft(media).dy),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('pending observer report displays no fabricated evidence', (
    tester,
  ) async {
    final service = TestService()
      ..envelope = reportEnvelope(availability: 'pending');
    final connector = TestConnector();
    final controller = observer(service, connector);
    controller.start();
    await tester.pump();
    connector.sockets.single.emit(ready(observer: true));
    await tester.pump();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RecruiterObservationPanel(controller: controller),
          ),
        ),
      ),
    );
    expect(find.text('Behavioral report processing'), findsOneWidget);
    expect(controller.notice, contains('pending'));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
  testWidgets(
    'HTTP-only observer converges and fences previous-session reads',
    (tester) async {
      final service = TestService();
      final controller = observer(service, TestConnector(supported: false));
      addTearDown(controller.dispose);
      controller.start();
      await tester.pump();
      expect(controller.report?.isFinal, isFalse);

      final finalEnvelope = reportEnvelope(revision: 2);
      requireJsonObject(finalEnvelope['report'])['final'] = true;
      service.envelope = finalEnvelope;
      await tester.pump(const Duration(seconds: 15));
      expect(controller.report?.isFinal, isTrue);
      expect(controller.report?.snapshot.revision, 2);

      final oldRequest = Completer<RecruiterReportResult>();
      service.deferred = oldRequest;
      controller.refresh();
      service.deferred = null;
      service.envelope = {
        ...reportEnvelope(revision: 1),
        'session_id': 'session-2',
      };
      controller.select(
        RecruiterObservationTarget(
          identity: InterviewSessionIdentity(
            interviewId: 'interview-2',
            sessionId: 'session-2',
          ),
          applicationId: 'application-2',
        ),
      );
      expect(controller.report, isNull);
      await tester.pump();
      oldRequest.complete(
        RecruiterReportResult.fromJson(finalEnvelope, sessionId: 'session-1'),
      );
      await tester.pump();
      expect(controller.report?.snapshot.sessionId, 'session-2');
      expect(controller.report?.snapshot.revision, 1);
      controller.pause();
    },
  );
  testWidgets(
    'voice owns mic checks independently; account change releases camera/socket and fences callbacks',
    (tester) async {
      final camera = TestCamera();
      final media = InterviewMediaController(adapter: camera);
      final service = TestService();
      final connector = TestConnector();
      final publisher = CandidatePublisherController(
        identity,
        media,
        service: service,
        connector: connector,
        apiBaseUri: Uri.parse('https://backend.example/api'),
      );
      await media.requestCamera();
      media.handoffToVoice(preserveCamera: true);
      await media.checkMicrophone();
      expect(camera.micChecks, 0);
      expect(media.cameraReady, isTrue);
      publisher.start();
      await tester.pump();
      final socket = connector.sockets.single;
      SessionScope.invalidate();
      socket.emit(ready());
      expect(socket.isOpen, isFalse);
      expect(camera.cameraReady, isFalse);
      expect(publisher.isCurrent, isFalse);
      expect(service.finishes, 0);
      publisher.dispose();
      media.dispose();
    },
  );
}
