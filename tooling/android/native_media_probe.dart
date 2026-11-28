// Dedicated emulator/device QA entry. Never used by the packaged app entrypoint.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:skillsense_ai/services/media/camera_adapter.dart';
import 'package:skillsense_ai/services/media/camera_adapter_native.dart';
import 'package:skillsense_ai/services/media/native_interview_media.dart';

void main() => runApp(const MaterialApp(home: Probe()));

class Probe extends StatefulWidget {
  const Probe({super.key});
  @override
  State<Probe> createState() => _Probe();
}

class _Probe extends State<Probe> {
  final camera = AndroidCameraAdapter();
  String status = 'Run native media probe';
  Future<void> run() async {
    final report = <String, dynamic>{};
    NativeCameraLease? lease;
    try {
      final peer = await createPeerConnection({});
      await peer.close();
      await peer.dispose();
      await camera.openCamera();
      if (mounted) setState(() => status = 'Capturing CameraX source');
      lease = await camera.acquireMediaSource();
      final started = await nativeInterviewMedia
          .invokeMapMethod<String, dynamic>('recordStart', {
            'key': lease.key,
            'id': '00000000-0000-4000-8000-000000000001',
          });
      await Future<void>.delayed(const Duration(seconds: 3));
      final jpeg = await camera.encodeJpeg(CaptureLimits());
      report['analysis_during_capture'] = jpeg != null;
      await Future<void>.delayed(const Duration(seconds: 3));
      final segment = await nativeInterviewMedia
          .invokeMapMethod<String, dynamic>('recordStop', {
            'id': started!['id'],
          });
      final directory = await getTemporaryDirectory();
      final file = File(segment!['path'] as String);
      await file.copy('${directory.path}/native_media_probe.mp4');
      report.addAll({
        'elapsed_ms': segment['elapsed_ms'],
        'mime': segment['mime'],
        'bytes': await file.length(),
      });
      await file.delete();
      if (mounted) setState(() => status = 'Native media probe saved');
    } catch (_) {
      report['failure'] = 'native_media_unavailable';
      if (mounted) setState(() => status = 'Native media probe failed');
    } finally {
      await lease?.close();
      camera.stop();
      final directory = await getTemporaryDirectory();
      await File(
        '${directory.path}/native_media_probe.json',
      ).writeAsString(jsonEncode(report));
    }
  }

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          FilledButton(onPressed: run, child: Text(status)),
          Expanded(
            child: ListenableBuilder(
              listenable: camera,
              builder: (_, _) => camera.buildPreview(),
            ),
          ),
        ],
      ),
    ),
  );
}
