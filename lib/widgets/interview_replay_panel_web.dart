import 'dart:async';
import 'dart:js_interop';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../services/api_client.dart';
import '../services/session_scope.dart';
import '../services/replay/replay_playback_controller.dart';

class InterviewReplayPanel extends StatefulWidget {
  const InterviewReplayPanel({super.key, required this.interviewId});
  final String interviewId;

  @override
  State<InterviewReplayPanel> createState() => _InterviewReplayPanelState();
}

class _InterviewReplayPanelState extends State<InterviewReplayPanel> {
  final _cancel = CancelToken();
  final _account = SessionScope.generation;
  final _events = web.AbortController();
  Timer? _refresh;
  web.HTMLVideoElement? _video;
  String? _source;
  String _state = 'loading';
  String? _reason;
  bool _busy = false, _errorRetried = false;
  num _position = 0;
  bool _resume = false, _restoring = false;
  ReplayAccess? _access;

  bool get _current => mounted && _account == SessionScope.generation;

  @override
  void initState() {
    super.initState();
    SessionScope.invalidations.addListener(_invalidate);
    unawaited(_load());
  }

  void _invalidate() {
    _cancel.cancel();
    _refresh?.cancel();
    _clearSource();
    if (mounted) setState(() => _state = 'unavailable');
  }

  void _clearSource() {
    _source = null;
    final video = _video;
    if (video != null) {
      video.pause();
      video.removeAttribute('src');
      video.load();
      _video = null;
    }
  }

  Future<void> _load() async {
    if (_busy || !_current) return;
    _busy = true;
    _refresh?.cancel();
    try {
      final dio = await ApiClient.getInstance();
      final response = await dio.get<Map<String, dynamic>>(
        '/interviews/${widget.interviewId}/replay/',
        cancelToken: _cancel,
      );
      if (!_current) return;
      final access = ReplayAccess.parse(response.data!);
      final source = access.uri?.toString();
      final ttl = access.ttl;
      setState(() {
        _state = access.state;
        _access = access;
        _reason = access.reason;
        if (source != null && ttl != null && ttl > 0) {
          _source = source;
        } else {
          _clearSource();
        }
      });
      if (source != null && ttl != null && ttl > 0) {
        _replaceSource();
        if (ttl > 1) {
          _refresh = Timer(
            Duration(seconds: ttl > 20 ? ttl - 15 : ttl - 1),
            () {
              _errorRetried = false;
              unawaited(_load());
            },
          );
        }
      } else {
        if (access.state == 'processing' || access.state == 'recording') {
          _refresh = Timer(const Duration(seconds: 15), _load);
        }
      }
    } on DioException catch (error) {
      if (!_current) return;
      final status = error.response?.statusCode;
      if (status == 401 || status == 403 || status == 404) {
        _clearSource();
        setState(() {
          _state = 'unavailable';
          _reason = 'access_unavailable';
        });
      } else {
        setState(() {
          _state = 'connection_error';
          final data = error.response?.data;
          final reason = data is Map ? data['reason'] : null;
          _reason = reason is String ? reason : null;
        });
      }
    } catch (_) {
      if (_current) setState(() => _state = 'connection_error');
    } finally {
      _busy = false;
    }
  }

  void _replaceSource() {
    final video = _video;
    final source = _source;
    if (video == null ||
        source == null ||
        video.getAttribute('src') == source) {
      return;
    }
    if (!_restoring && video.readyState > 0) {
      _position = video.currentTime;
      _resume = !video.paused && !video.ended;
    }
    _restoring = true;
    video.src = source;
    video.load();
  }

  void _createVideo(Object element) {
    final video = element as web.HTMLVideoElement;
    _video = video;
    video.controls = true;
    video.preload = 'metadata';
    video.setAttribute('playsinline', '');
    video.setAttribute('aria-label', 'Interview Replay');
    video.setAttribute('controlslist', 'nodownload');
    video.style
      ..width = '100%'
      ..height = '100%'
      ..backgroundColor = '#111827';
    final options = web.AddEventListenerOptions(signal: _events.signal);
    video.addEventListener(
      'timeupdate',
      ((web.Event _) {
        if (!_restoring && _current && identical(video, _video)) {
          _position = video.currentTime;
        }
      }).toJS,
      options,
    );
    video.addEventListener(
      'loadedmetadata',
      ((web.Event _) {
        if (!_current || !identical(video, _video)) return;
        if (_position > 0 && video.duration.isFinite) {
          video.currentTime = _position.clamp(0, video.duration).toDouble();
        }
        _restoring = false;
        if (_resume) {
          unawaited(
            video.play().toDart.then<void>((_) {}, onError: (Object _) {}),
          );
        }
      }).toJS,
      options,
    );
    video.addEventListener(
      'error',
      ((web.Event _) {
        if (!_current || !identical(video, _video) || _source == null) return;
        if (!_errorRetried) {
          _errorRetried = true;
          unawaited(_load());
        } else {
          setState(() => _state = 'connection_error');
        }
      }).toJS,
      options,
    );
    _replaceSource();
  }

  @override
  void dispose() {
    SessionScope.invalidations.removeListener(_invalidate);
    _events.abort();
    _refresh?.cancel();
    _cancel.cancel();
    _clearSource();
    super.dispose();
  }

  String _time(num value) {
    final seconds = value.round();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final playable = _source != null;
    final access = _access;
    final gaps = access?.gaps ?? const [];
    final firstCamera = access?.firstCameraPosition;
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
            const SizedBox(height: 8),
            if (playable)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: HtmlElementView.fromTagName(
                  tagName: 'video',
                  onElementCreated: _createVideo,
                ),
              ),
            if (_state == 'partial') ...[
              const Text('Partial replay. Some camera footage is missing.'),
              if (gaps.isNotEmpty)
                Text(
                  'Camera gaps ${gaps.map((gap) => '${_time(gap.start)}–${_time(gap.end)}').join(', ')}',
                ),
              if (playable && firstCamera != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () {
                      final video = _video;
                      if (!_current || video == null) return;
                      final seconds = firstCamera.inMilliseconds / 1000;
                      _position = seconds;
                      if (video.readyState > 0 && seconds < video.duration) {
                        video.currentTime = seconds;
                      }
                    },
                    child: Text(
                      'Jump to camera footage at ${_time(firstCamera.inMilliseconds / 1000)}',
                    ),
                  ),
                ),
            ],
            if (_state == 'connection_error') ...[
              Text(
                _reason == 'storage_unavailable'
                    ? 'Replay storage is temporarily unavailable.'
                    : 'Replay could not be loaded.',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    _errorRetried = false;
                    unawaited(_load());
                  },
                  child: const Text('Retry replay'),
                ),
              ),
            ] else if (!playable)
              Text(switch (_state) {
                'loading' => 'Checking for a recording…',
                'recording' => 'Recording is in progress.',
                'processing' => 'Replay is being processed.',
                'failed' => 'Replay processing failed.',
                'expired' => 'This replay has expired.',
                _ => switch (_reason) {
                  'camera_recording_missing' || 'no_verified_video' =>
                    'No camera recording was saved for this attempt.',
                  'playback_disabled' => 'Replay playback is disabled.',
                  'capture_not_started' => 'Camera recording has not started.',
                  'audio_pending' ||
                  'audio_host_unconfigured' ||
                  'audio_origin_unavailable' =>
                    'Replay could not retrieve the interview audio.',
                  'alignment_unverified' =>
                    'The audio and camera recording could not be synchronized.',
                  'access_unavailable' => 'Replay access is unavailable.',
                  _ => 'Replay is unavailable.',
                },
              }),
          ],
        ),
      ),
    );
  }
}
