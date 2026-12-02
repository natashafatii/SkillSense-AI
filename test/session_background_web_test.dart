@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;
import 'package:skillsense_ai/services/media/camera_adapter.dart';
import 'package:skillsense_ai/services/media/camera_adapter_web.dart';
import 'package:skillsense_ai/services/media/interview_media_controller.dart';

void main() {
  for (final liveInterview in [false, true]) {
    test(
      'background preserves devices only for a live interview: $liveInterview',
      () async {
        var hidden = false;
        final canvas = web.HTMLCanvasElement()
          ..width = 320
          ..height = 240;
        final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
        void draw() => context.fillRect(0, 0, 320, 240);
        draw();
        final stream = canvas.callMethod<web.MediaStream>(
          'captureStream'.toJS,
          10.toJS,
        );
        final drawing = Timer.periodic(
          const Duration(milliseconds: 100),
          (_) => draw(),
        );
        final adapter = WebCameraAdapter(
          acquire: (_) async => stream,
          enumerateDevices: () async => <web.MediaDeviceInfo>[].toJS,
          pageHidden: () => hidden,
        );
        final media = InterviewMediaController(
          adapter: adapter,
          keepAliveInBackground: liveInterview,
        );
        try {
          await media.requestCamera();
          expect(media.cameraReady, isTrue, reason: media.cameraError?.message);
          hidden = true;
          web.document.dispatchEvent(web.Event('visibilitychange'));
          expect(media.cameraReady, liveInterview);
          if (liveInterview) {
            final frame = await adapter.encodeJpeg(CaptureLimits());
            expect(frame, isNotNull);
            expect(frame!.jpeg, isNotEmpty);
          }
          expect(
            stream.getVideoTracks().toDart.first.readyState,
            liveInterview ? 'live' : 'ended',
          );
          hidden = false;
          web.document.dispatchEvent(web.Event('visibilitychange'));
          expect(media.cameraReady, liveInterview);
        } finally {
          drawing.cancel();
          media.dispose();
        }
        expect(stream.getVideoTracks().toDart.first.readyState, 'ended');
      },
    );
  }
}
