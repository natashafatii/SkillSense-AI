// Dedicated decoder QA entry; never the packaged application entrypoint.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

void main() => runApp(const MaterialApp(home: ReplayProbe()));

class ReplayProbe extends StatefulWidget {
  const ReplayProbe({super.key});
  @override
  State<ReplayProbe> createState() => _ReplayProbeState();
}

class _ReplayProbeState extends State<ReplayProbe> {
  VideoPlayerController? video;
  String state = 'Run private replay decoder check';
  Future<void> run() async {
    final directory = await getTemporaryDirectory();
    final grant = File('${directory.path}/replay_qa_grant.json');
    final result = <String, dynamic>{
      'fixture':
          'Android decoder; staging authorized partial replay; grant acquired by dedicated host recruiter',
    };
    try {
      final data = jsonDecode(await grant.readAsString()) as Map;
      await grant.delete();
      final uri = Uri.parse(data['url'] as String);
      if (uri.scheme != 'https') throw StateError('HTTPS required');
      final controller = VideoPlayerController.networkUrl(uri);
      video = controller;
      await controller.initialize().timeout(const Duration(seconds: 25));
      result.addAll({
        'initialized': true,
        'width': controller.value.size.width,
        'height': controller.value.size.height,
        'duration_ms': controller.value.duration.inMilliseconds,
      });
      if (mounted) setState(() => state = 'Playing private replay');
      await controller.play();
      await Future<void>.delayed(const Duration(seconds: 3));
      result['playback_advanced'] =
          controller.value.position.inMilliseconds > 500;
      await controller.seekTo(const Duration(seconds: 5));
      await Future<void>.delayed(const Duration(seconds: 1));
      result['seek_position_ms'] = controller.value.position.inMilliseconds;
      await controller.pause();
      result['paused'] = !controller.value.isPlaying;
      await controller.dispose();
      video = null;
      if (mounted) setState(() => state = 'Replay decoder check saved');
    } catch (_) {
      result['failure'] = 'private_replay_decoder_unavailable';
      await video?.dispose();
      video = null;
      if (mounted) setState(() => state = 'Replay decoder check failed');
    } finally {
      if (await grant.exists()) await grant.delete();
      await File(
        '${directory.path}/native_replay_probe.json',
      ).writeAsString(jsonEncode(result));
    }
  }

  @override
  void dispose() {
    unawaited(video?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          FilledButton(onPressed: run, child: Text(state)),
          if (video?.value.isInitialized ?? false)
            Expanded(child: VideoPlayer(video!)),
        ],
      ),
    ),
  );
}
