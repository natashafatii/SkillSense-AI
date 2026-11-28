import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../services/replay/replay_playback_controller.dart';

class InterviewReplayPanel extends StatefulWidget {
  const InterviewReplayPanel({
    super.key,
    required this.interviewId,
    this.playback,
  });
  final String interviewId;
  @visibleForTesting
  final ReplayPlaybackController? playback;
  @override
  State<InterviewReplayPanel> createState() => _ReplayState();
}

class _ReplayState extends State<InterviewReplayPanel>
    with WidgetsBindingObserver {
  late ReplayPlaybackController _access;
  VideoPlayerController? _video;
  Uri? _source;
  int _epoch = 0;
  bool _foreground = true, _loadingVideo = false, _videoFailed = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _create();
  }

  void _create() {
    _access =
        widget.playback ??
              ReplayPlaybackController(
                widget.interviewId,
                load: Platform.isAndroid
                    ? null
                    : (_) async => const ReplayAccess('unavailable'),
              )
          ..addListener(_changed);
    unawaited(_access.refresh());
  }

  @override
  void didUpdateWidget(InterviewReplayPanel old) {
    super.didUpdateWidget(old);
    if (old.interviewId != widget.interviewId) {
      _access.removeListener(_changed);
      _access.dispose();
      _clear();
      _create();
    }
  }

  void _clear() {
    _epoch++;
    _source = null;
    _loadingVideo = false;
    final video = _video;
    _video = null;
    if (video != null) {
      // Stop buffered playback at the grant boundary before asynchronous teardown.
      unawaited(video.pause().catchError((Object _) {}));
      unawaited(video.dispose());
    }
  }

  void _changed() {
    if (!mounted || !_foreground) return;
    final uri = _access.access.uri;
    if (uri == null) {
      _clear();
    } else if (uri != _source) {
      unawaited(_replace(uri));
    }
    setState(() {});
  }

  Future<void> _replace(Uri uri) async {
    final epoch = ++_epoch;
    final previous = _video;
    final position = previous?.value.position ?? Duration.zero;
    final playing = previous?.value.isPlaying ?? false;
    // Retire the previous decoder before any asynchronous replacement work.
    // It must not outlive the foreground/account lease while a seek is pending.
    _video = null;
    if (previous != null) {
      unawaited(previous.pause().catchError((Object _) {}));
      unawaited(previous.dispose());
    }
    _source = uri;
    _loadingVideo = true;
    _videoFailed = false;
    final video = VideoPlayerController.networkUrl(
      uri,
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    bool current() =>
        mounted && _foreground && epoch == _epoch && _access.access.uri == uri;
    var committed = false;
    try {
      await video.initialize().timeout(const Duration(seconds: 15));
      if (!current()) return;
      if (position > Duration.zero) {
        await video
            .seekTo(
              position < video.value.duration ? position : video.value.duration,
            )
            .timeout(const Duration(seconds: 10));
      }
      if (!current()) return;
      _video = video;
      committed = true;
      if (playing) await video.play();
      if (current()) setState(() => _loadingVideo = false);
    } catch (_) {
      if (current()) {
        _clear();
        setState(() => _videoFailed = true);
      }
    } finally {
      if (!committed) await video.dispose();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _clear();
    } else {
      unawaited(_access.refresh());
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _access.removeListener(_changed);
    _access.dispose();
    _clear();
    super.dispose();
  }

  String _time(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid && widget.playback == null) {
      return const Card(
        child: ListTile(
          title: Text('Interview Replay'),
          subtitle: Text('Replay is unavailable on this device.'),
        ),
      );
    }
    final access = _access.access, video = _video;
    final firstCamera = access.firstCameraPosition;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Interview Replay',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (access.state == 'partial')
              const Text('Partial replay. Some camera footage is missing.'),
            if (access.gaps.isNotEmpty)
              Text(
                'Camera gaps ${access.gaps.map((g) => '${_time(Duration(milliseconds: (g.start * 1000).round()))}–${_time(Duration(milliseconds: (g.end * 1000).round()))}').join(', ')}',
              ),
            if (video != null) ...[
              if (firstCamera != null && firstCamera < video.value.duration)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => video.seekTo(firstCamera),
                    child: Text(
                      'Jump to camera footage at ${_time(firstCamera)}',
                    ),
                  ),
                ),
              AspectRatio(
                aspectRatio: video.value.aspectRatio,
                child: VideoPlayer(video),
              ),
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: video,
                builder: (context, value, _) => Column(
                  children: [
                    VideoProgressIndicator(video, allowScrubbing: true),
                    Row(
                      children: [
                        IconButton(
                          tooltip: value.isPlaying
                              ? 'Pause replay'
                              : 'Play replay',
                          onPressed: () =>
                              value.isPlaying ? video.pause() : video.play(),
                          icon: Icon(
                            value.isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                        ),
                        Text(
                          '${_time(value.position)} / ${_time(value.duration)}',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ] else if (_loadingVideo)
              const LinearProgressIndicator()
            else
              Semantics(
                liveRegion: true,
                child: Text(
                  _videoFailed
                      ? 'Replay playback could not start.'
                      : switch (access.state) {
                          'loading' => 'Checking for a recording…',
                          'recording' => 'Recording is in progress.',
                          'processing' => 'Replay is being processed.',
                          'failed' => 'Replay processing failed.',
                          'expired' => 'This replay access has expired.',
                          'connection_error' => 'Replay could not be loaded.',
                          _ => switch (access.reason) {
                            'playback_disabled' =>
                              'Replay playback is disabled.',
                            'alignment_unverified' =>
                              'The audio and camera recording could not be synchronized.',
                            'camera_recording_missing' || 'no_verified_video' =>
                              'No camera recording was saved for this attempt.',
                            'audio_pending' ||
                            'audio_host_unconfigured' ||
                            'audio_origin_unavailable' =>
                              'Replay could not retrieve the interview audio.',
                            'access_unavailable' =>
                              'Replay access is unavailable.',
                            _ => 'Replay is unavailable.',
                          },
                        },
                ),
              ),
            TextButton(
              onPressed: () => _access.refresh(),
              child: const Text('Refresh replay access'),
            ),
          ],
        ),
      ),
    );
  }
}
