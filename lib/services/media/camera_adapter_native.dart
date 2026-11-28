import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart' as camera;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:image/image.dart' as image;
import 'camera_adapter.dart';
import 'native_interview_media.dart';
import 'camera_adapter_stub.dart' show UnsupportedCameraAdapter;

CameraAdapter createCameraAdapter({bool coverPreview = false}) =>
    Platform.isAndroid
    ? AndroidCameraAdapter(coverPreview: coverPreview)
    : UnsupportedCameraAdapter();

/// CameraX owns one preview/capture source. No camera audio or recording use case.
class AndroidCameraAdapter extends CameraAdapter with WidgetsBindingObserver {
  AndroidCameraAdapter({this.coverPreview = false}) {
    WidgetsBinding.instance.addObserver(this);
  }
  final bool coverPreview;
  camera.CameraController? _camera;
  static AndroidCameraAdapter? _owner;
  static Future<void> _releaseFlight = Future<void>.value();
  static Future<void> _acquireFlight = Future<void>.value();
  Future<void>? _micFlight;
  rtc.MediaStream? _microphone;
  bool _disposed = false, _encoding = false;
  int _epoch = 0, _micEpoch = 0;
  List<camera.CameraDescription> _descriptions = [];
  MediaFailure? _failure;
  String? _sourceKey;
  int _sourceUsers = 0;
  bool _feeding = false, _streamStarting = false;
  Future<void> _streamFlight = Future<void>.value();

  /// Borrow CameraX's ImageAnalysis source, never a second camera or microphone.
  Future<NativeCameraLease> acquireMediaSource() async {
    final epoch = _epoch;
    final preceding = _streamFlight;
    final operation = () async {
      await preceding;
      if (!cameraReady || epoch != _epoch) {
        throw const MediaFailure(MediaFailureCode.interrupted);
      }
      if (_sourceKey == null) {
        _streamStarting = true;
        try {
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (_encoding &&
              cameraReady &&
              epoch == _epoch &&
              DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          if (_encoding || !cameraReady || epoch != _epoch) {
            throw const MediaFailure(MediaFailureCode.cancelled);
          }
          final key = '${identityHashCode(this)}-$_epoch';
          await nativeInterviewMedia.invokeMethod<void>('sourceStart', {
            'key': key,
          });
          if (!cameraReady || epoch != _epoch) {
            await nativeInterviewMedia.invokeMethod<void>('sourceStop', {
              'key': key,
            });
            throw const MediaFailure(MediaFailureCode.cancelled);
          }
          _sourceKey = key;
          try {
            await _camera!.startImageStream(
              (frame) => _shareFrame(key, epoch, frame),
            );
          } catch (_) {
            _sourceKey = null;
            await nativeInterviewMedia.invokeMethod<void>('sourceStop', {
              'key': key,
            });
            rethrow;
          }
        } finally {
          _streamStarting = false;
        }
      }
      _sourceUsers++;
    }();
    _streamFlight = operation.catchError((Object _) {});
    await operation;
    final key = _sourceKey!;
    return NativeCameraLease(key, () async {
      final preceding = _streamFlight;
      final releasing = () async {
        await preceding;
        if (key != _sourceKey || epoch != _epoch) return;
        if (--_sourceUsers > 0) return;
        _sourceKey = null;
        try {
          await _camera?.stopImageStream();
        } catch (_) {}
        await nativeInterviewMedia.invokeMethod<void>('sourceStop', {
          'key': key,
        });
      }();
      _streamFlight = releasing.catchError((Object _) {});
      await releasing;
    });
  }

  Future<void> _shareFrame(
    String key,
    int epoch,
    camera.CameraImage frame,
  ) async {
    if (_feeding || !cameraReady || epoch != _epoch || key != _sourceKey) {
      return;
    }
    _feeding = true;
    final controller = _camera!;
    final orientation = switch (controller.value.deviceOrientation) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final front =
        controller.description.lensDirection ==
        camera.CameraLensDirection.front;
    final rotation =
        (controller.description.sensorOrientation +
            (front ? orientation : -orientation) +
            360) %
        360;
    try {
      await nativeInterviewMedia.invokeMethod<void>('sourceFrame', {
        'key': key,
        'width': frame.width,
        'height': frame.height,
        'rotation': rotation,
        'planes': [
          for (final plane in frame.planes)
            {
              'bytes': plane.bytes,
              'row': plane.bytesPerRow,
              'pixel': plane.bytesPerPixel,
            },
        ],
      });
    } catch (_) {
      // Optional monitoring/replay may fail; candidate preview/analysis/voice continue.
    } finally {
      _feeding = false;
    }
  }

  @override
  bool get supported => !_disposed;
  @override
  bool get cameraReady =>
      !_disposed && _camera?.value.isInitialized == true && _failure == null;
  @override
  MediaFailure? get interruption => _failure;
  @override
  List<CameraDevice> get cameras => [
    for (final d in _descriptions) CameraDevice(d.name, d.lensDirection.name),
  ];
  @override
  String? get selectedCameraId => _camera?.description.name;
  @override
  Widget buildPreview() {
    final controller = _camera;
    if (controller == null || !cameraReady) return const SizedBox.shrink();
    // CameraX's preview implementation applies front-camera mirroring and
    // display rotation. Never flip again; JPEG analysis remains unmirrored.
    final preview = camera.CameraPreview(controller);
    return ValueListenableBuilder<camera.CameraValue>(
      valueListenable: controller,
      child: preview,
      builder: (context, value, child) {
        final size = value.previewSize;
        if (size == null) return const SizedBox.shrink();
        final orientation = value.isRecordingVideo
            ? value.recordingOrientation
            : value.previewPauseOrientation ??
                  value.lockedCaptureOrientation ??
                  value.deviceOrientation;
        final portrait =
            orientation == DeviceOrientation.portraitUp ||
            orientation == DeviceOrientation.portraitDown;
        return ClipRect(
          child: FittedBox(
            fit: coverPreview ? BoxFit.cover : BoxFit.contain,
            child: SizedBox(
              width: portrait ? size.shortestSide : size.longestSide,
              height: portrait ? size.longestSide : size.shortestSide,
              child: child,
            ),
          ),
        );
      },
    );
  }

  @override
  Future<void> refreshCameras() async {
    final epoch = _epoch;
    final descriptions = await camera.availableCameras();
    if (_disposed || epoch != _epoch) return;
    _descriptions = descriptions;
    notifyListeners();
  }

  @override
  Future<void> openCamera({String? deviceId}) {
    final previous = _owner;
    previous?.stop();
    stop();
    _owner = this;
    final epoch = _epoch;
    final pending = _acquireFlight;
    final opening = () async {
      await pending;
      await _releaseFlight;
      if (_disposed || epoch != _epoch || _owner != this) return;
      camera.CameraController? controller;
      try {
        final devices = await camera.availableCameras();
        if (_disposed || epoch != _epoch || _owner != this) return;
        _descriptions = devices;
        final selected = deviceId != null
            ? devices.where((d) => d.name == deviceId).firstOrNull
            : devices
                      .where(
                        (d) =>
                            d.lensDirection == camera.CameraLensDirection.front,
                      )
                      .firstOrNull ??
                  devices.firstOrNull;
        if (selected == null) {
          throw const MediaFailure(MediaFailureCode.notFound);
        }
        controller = camera.CameraController(
          selected,
          camera.ResolutionPreset.medium,
          enableAudio: false,
          imageFormatGroup: camera.ImageFormatGroup.nv21,
        );
        await controller.initialize();
        if (_disposed || epoch != _epoch || _owner != this) {
          await controller.dispose();
          return;
        }
        _camera = controller;
        controller.addListener(_cameraChanged);
        notifyListeners();
      } catch (error) {
        await controller?.dispose();
        if (_disposed || epoch != _epoch) return;
        _failure = error is MediaFailure
            ? error
            : MediaFailure(
                error is camera.CameraException &&
                        error.code.contains('AccessDenied')
                    ? MediaFailureCode.denied
                    : MediaFailureCode.interrupted,
              );
        notifyListeners();
        throw _failure!;
      }
    }();
    _acquireFlight = opening.catchError((Object _) {});
    return opening;
  }

  void _cameraChanged() {
    if (_disposed || _camera == null || !_camera!.value.hasError) return;
    _failure = const MediaFailure(MediaFailureCode.interrupted);
    _stopCamera();
    notifyListeners();
  }

  @override
  Future<void> testMicrophone() {
    if (_micFlight != null) return _micFlight!;
    final epoch = ++_micEpoch;
    return _micFlight = () async {
      rtc.MediaStream? stream;
      try {
        stream = await rtc.navigator.mediaDevices.getUserMedia({
          'audio': true,
          'video': false,
        });
        _microphone = stream;
        if (_disposed || epoch != _micEpoch) {
          throw const MediaFailure(MediaFailureCode.cancelled);
        }
        if (stream.getAudioTracks().isEmpty) {
          throw const MediaFailure(MediaFailureCode.notFound);
        }
      } catch (error) {
        if (error is MediaFailure) rethrow;
        throw const MediaFailure(MediaFailureCode.denied);
      } finally {
        if (stream != null) {
          for (final track in stream.getTracks()) {
            await track.stop();
          }
          await stream.dispose();
        }
        _microphone = null;
      }
    }().whenComplete(() => _micFlight = null);
  }

  @override
  void stopMicrophone() {
    _micEpoch++;
    for (final track in _microphone?.getTracks() ?? <rtc.MediaStreamTrack>[]) {
      unawaited(track.stop());
    }
  }

  @override
  Future<void> releaseMicrophone() async {
    stopMicrophone();
    try {
      await _micFlight;
    } catch (_) {
      /* Cancelled preflight releases in finally. */
    }
  }

  @override
  Future<EncodedCameraFrame?> encodeJpeg(CaptureLimits limits) async {
    if (!cameraReady || _encoding || _streamStarting) return null;
    _encoding = true;
    final epoch = _epoch, controller = _camera!;
    File? temporary;
    final captured = DateTime.now().toUtc();
    try {
      final key = _sourceKey;
      if (key != null) {
        // Sample the shared analysis source while monitoring/recording. Still
        // capture can stall ImageAnalysis on constrained CameraX devices.
        Map<String, dynamic>? sample;
        try {
          sample = await nativeInterviewMedia.invokeMapMethod<String, dynamic>(
            'sourceJpeg',
            {'key': key},
          );
        } catch (_) {
          return null;
        }
        final bytes = sample?['jpeg'];
        final age = sample?['age_ms'];
        if (bytes is! Uint8List ||
            age is! int ||
            age > 750 ||
            bytes.length > 4 * 1024 * 1024 ||
            epoch != _epoch ||
            !cameraReady) {
          return null;
        }
        final result = await compute(encodeNativeCameraFrame, (bytes, limits));
        if (result == null || epoch != _epoch || !cameraReady) return null;
        return EncodedCameraFrame(
          result.$1,
          result.$2,
          result.$3,
          DateTime.now().toUtc().subtract(Duration(milliseconds: age)),
        );
      }
      // CameraX ImageCapture shares the bound camera with the preview. It
      // supplies EXIF orientation; normalize it off the UI isolate below.
      final shot = await controller.takePicture();
      temporary = File(shot.path);
      if (!cameraReady ||
          epoch != _epoch ||
          await temporary.length() > 4 * 1024 * 1024) {
        return null;
      }
      final result = await compute(encodeNativeCameraFrame, (
        await temporary.readAsBytes(),
        limits,
      ));
      if (!cameraReady || epoch != _epoch || result == null) return null;
      return EncodedCameraFrame(result.$1, result.$2, result.$3, captured);
    } catch (_) {
      if (!_disposed && epoch == _epoch) {
        _failure = const MediaFailure(MediaFailureCode.interrupted);
        _stopCamera();
        notifyListeners();
      }
      return null;
    } finally {
      try {
        if (temporary != null && await temporary.exists()) {
          await temporary.delete();
        }
      } catch (_) {
        /* Private cache cleanup retried by OS. */
      }
      _encoding = false;
    }
  }

  void _stopCamera() {
    final key = _sourceKey;
    _sourceKey = null;
    _sourceUsers = 0;
    if (key != null) {
      unawaited(
        nativeInterviewMedia
            .invokeMethod<void>('sourceStop', {'key': key})
            .catchError((Object _) {}),
      );
    }
    final controller = _camera;
    _camera = null;
    if (controller != null) {
      controller.removeListener(_cameraChanged);
      final preceding = _releaseFlight;
      _releaseFlight = () async {
        await preceding;
        try {
          await controller.dispose();
        } catch (_) {}
      }();
    }
  }

  @override
  void stop() {
    _epoch++;
    stopMicrophone();
    _stopCamera();
    if (_owner == this) _owner = null;
    _failure = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed ||
        _disposed ||
        (_camera == null && _microphone == null)) {
      return;
    }
    stop();
    _failure = const MediaFailure(MediaFailureCode.background);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }
}

/// Normalize JPEG EXIF rotation, then resize/compress in an isolate. Never mirror
/// analysis pixels; preview mirroring is a local presentation transform only.
(Uint8List, int, int)? encodeNativeCameraFrame(
  (Uint8List, CaptureLimits) input,
) {
  final decoded = image.decodeImage(input.$1);
  final source = decoded == null ? null : image.bakeOrientation(decoded);
  if (source == null) return null;
  final limits = input.$2;
  final (width, height) = limits.dimensions(source.width, source.height);
  final resized = image.copyResize(source, width: width, height: height);
  for (final quality in [(limits.quality * 100).round(), 50, 30]) {
    final jpeg = image.encodeJpg(resized, quality: quality);
    if (limits.accepts(
      EncodedCameraFrame(
        jpeg,
        width,
        height,
        DateTime.fromMillisecondsSinceEpoch(0),
      ),
    )) {
      return (jpeg, width, height);
    }
  }
  return null;
}
