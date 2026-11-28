import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skillsense_ai/services/media/camera_adapter.dart';
import 'package:skillsense_ai/services/media/interview_media_controller.dart';
import 'package:skillsense_ai/services/media/interview_media_route_observer.dart';
import 'package:skillsense_ai/widgets/interview_media_panel.dart';

// UI fixtures only: never acquire hardware or create model observations.
class _Camera extends CameraAdapter {
  @override
  bool cameraReady = false;
  int opens = 0, micChecks = 0, encodes = 0, stops = 0;
  bool denied = false;
  String selected = 'front';
  @override
  bool get supported => true;
  @override
  MediaFailure? get interruption => null;
  @override
  List<CameraDevice> get cameras => const [
    CameraDevice(
      'front',
      'HD User Facing camera with a very long device name (04f2:b64f)',
    ),
    CameraDevice('back', 'Second camera'),
  ];
  @override
  String? get selectedCameraId => selected;
  @override
  Widget buildPreview() => const ColoredBox(
    color: Color(0xFF263B4C),
    child: Center(
      child: Text('TEST CAMERA PREVIEW', style: TextStyle(color: Colors.white)),
    ),
  );
  @override
  Future<void> openCamera({String? deviceId}) async {
    opens++;
    if (denied) throw const MediaFailure(MediaFailureCode.denied);
    selected = deviceId ?? selected;
    cameraReady = true;
  }

  @override
  Future<void> testMicrophone() async {
    micChecks++;
  }

  @override
  Future<EncodedCameraFrame?> encodeJpeg(CaptureLimits limits) async {
    encodes++;
    return null;
  }

  @override
  void stop() {
    stops++;
    cameraReady = false;
  }
}

Future<void> _mount(
  WidgetTester tester,
  InterviewMediaController controller, {
  double width = 680,
  double textScale = 1,
  Brightness? brightness = Brightness.light,
  GlobalKey? captureKey,
}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      navigatorObservers: [interviewMediaRouteObserver],
      home: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: RepaintBoundary(
              key: captureKey,
              child: InterviewMediaPanel(
                controller: controller,
                brightness: brightness,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _release(
  WidgetTester tester,
  InterviewMediaController controller,
) async {
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

void main() {
  setUpAll(() async {
    if (Platform.environment['MEDIA_PANEL_CAPTURE'] == '1') {
      await (FontLoader(
        'Inter',
      )..addFont(rootBundle.load('assets/fonts/InterVariable.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
  });
  for (final width in [320.0, 390.0, 680.0]) {
    testWidgets('light lobby device panel fits $width under a dark app theme', (
      tester,
    ) async {
      final camera = _Camera();
      final controller = InterviewMediaController(adapter: camera);
      await _mount(tester, controller, width: width);
      final card = tester.widget<Material>(
        find.byKey(const Key('interview-device-card')),
      );
      expect(card.color, Colors.white);
      expect(camera.opens, 0); // Layout changes must never request permissions.
      expect(camera.encodes, 0);
      await tester.tap(find.text('Enable camera'));
      await tester.pumpAndSettle();
      expect(controller.cameraReady, isTrue);
      expect(find.text('Camera on'), findsOneWidget);
      expect(find.text('Test a camera frame'), findsNothing);
      expect(
        tester
            .getSize(find.byKey(const Key('interview-camera-preview')))
            .height,
        greaterThanOrEqualTo(180),
      );
      expect(tester.takeException(), isNull);
      await _release(tester, controller);
    });
  }

  testWidgets(
    'checks, camera selection and troubleshooting retain their actions',
    (tester) async {
      final camera = _Camera();
      final controller = InterviewMediaController(adapter: camera);
      final capture = GlobalKey();
      await _mount(tester, controller, captureKey: capture);
      await tester.tap(find.text('Enable camera'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check microphone'));
      await tester.pumpAndSettle();
      expect(camera.micChecks, 1);
      expect(controller.microphoneChecked, isTrue);
      expect(find.text('Microphone checked'), findsOneWidget);
      await tester.tap(find.byKey(const Key('interview-camera-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second camera').last);
      await tester.pumpAndSettle();
      expect(camera.selected, 'back');
      expect(camera.opens, 2);
      // The in-page menu preserves the existing check without acquiring the
      // microphone again when the camera changes.
      expect(controller.microphoneChecked, isTrue);
      expect(camera.micChecks, 1);

      if (Platform.environment['MEDIA_PANEL_CAPTURE'] == '1') {
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final picture = await boundary.toImage();
          final data = await picture.toByteData(format: ui.ImageByteFormat.png);
          await File(
            'verification/media_panel_light.png',
          ).writeAsBytes(data!.buffer.asUint8List());
          picture.dispose();
        });
      }
      await tester.ensureVisible(find.text('Camera troubleshooting'));
      await tester.tap(find.text('Camera troubleshooting'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Test a camera frame'));
      await tester.tap(find.text('Test a camera frame'));
      await tester.pumpAndSettle();
      expect(camera.encodes, 1);
      await tester.ensureVisible(find.text('Stop checks'));
      await tester.tap(find.text('Stop checks'));
      await tester.pumpAndSettle();
      expect(controller.cameraReady, isFalse);
      expect(controller.microphoneChecked, isFalse);
      expect(tester.takeException(), isNull);
      await _release(tester, controller);
    },
  );

  testWidgets('device panel supports large text on a narrow screen', (
    tester,
  ) async {
    final controller = InterviewMediaController(adapter: _Camera());
    await _mount(tester, controller, width: 320, textScale: 1.5);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Enable camera'));
    await tester.tap(find.text('Enable camera'));
    await tester.pumpAndSettle();
    expect(controller.cameraReady, isTrue);
    expect(tester.takeException(), isNull);
    await _release(tester, controller);
  });

  testWidgets('session device panel can retain its dark theme', (tester) async {
    final controller = InterviewMediaController(adapter: _Camera());
    await _mount(tester, controller, brightness: null);
    expect(
      tester
          .widget<Material>(find.byKey(const Key('interview-device-card')))
          .color,
      const Color(0xFF172132),
    );
    expect(tester.takeException(), isNull);
    await _release(tester, controller);
  });

  testWidgets(
    'permission failures remain visible without reporting camera ready',
    (tester) async {
      final camera = _Camera()..denied = true;
      final controller = InterviewMediaController(adapter: camera);
      await _mount(tester, controller);
      await tester.tap(find.text('Enable camera'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Permission was denied'), findsOneWidget);
      expect(find.text('Camera on'), findsNothing);
      expect(find.text('Retry camera'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _release(tester, controller);
    },
  );

  testWidgets(
    'covering the panel releases devices and returning does not reopen',
    (tester) async {
      final camera = _Camera();
      final controller = InterviewMediaController(adapter: camera);
      await _mount(tester, controller);
      await tester.tap(find.text('Enable camera'));
      await tester.pumpAndSettle();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Next page')),
        ),
      );
      await tester.pumpAndSettle();
      expect(camera.cameraReady, isFalse);
      expect(camera.stops, greaterThan(0));
      navigator.pop();
      await tester.pumpAndSettle();
      expect(camera.opens, 1);
      expect(controller.cameraReady, isFalse);
      await _release(tester, controller);
    },
  );
}
