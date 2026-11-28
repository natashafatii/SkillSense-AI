import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'live_monitor_cards.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/api_client.dart';
import '../services/api_exception.dart';
import '../services/media/camera_adapter_native.dart';
import '../services/media/native_interview_media.dart';
import '../services/monitor_attempt.dart';
import '../services/session_scope.dart';
import '../services/voice/interview_lifecycle_controller.dart';
import '../services/voice/retell_gateway_client.dart';

bool get liveMonitorSupported => Platform.isAndroid;

class LiveMonitor extends StatefulWidget {
  const LiveMonitor({
    super.key,
    required this.sessionId,
    this.lifecycle,
    this.expanded = false,
    this.onExpand,
  });
  final bool expanded;
  final VoidCallback? onExpand;
  final String sessionId;
  final InterviewLifecycleController? lifecycle;
  @override
  State<LiveMonitor> createState() => _LiveMonitorState();
}

class _LiveMonitorState extends State<LiveMonitor> with WidgetsBindingObserver {
  final attempts = MonitorAttempt();
  final _account = SessionScope.generation;
  RTCVideoRenderer? _renderer;
  WebSocket? _socket;
  RTCPeerConnection? _viewer;
  NativeCameraLease? _camera;
  String? _publisherId, _generation;
  Map<String, dynamic>? _config;
  Future<void> _messages = Future<void>.value();
  Timer? _watchdog, _negotiation, _publisherPoll, _disconnectGrace;
  Stopwatch? _connectionWatch;
  final _audio = <MediaStreamTrack>[];
  String _status = 'idle';
  String _peerShape = 'none', _peerPhase = 'none';
  int _sharedFrames = 0;
  bool _sound = false, _joining = false, _disposed = false;
  bool? _lastMuted;
  Future<String?> Function()? _renewTicket;
  bool _renewing = false;
  bool get viewer => widget.lifecycle == null;
  bool current(int epoch) =>
      !_disposed &&
      mounted &&
      _account == SessionScope.generation &&
      epoch == attempts.epoch;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SessionScope.invalidations.addListener(_logout);
    widget.lifecycle?.addListener(_mirrorMute);
    if (!viewer) unawaited(join());
  }

  void _mirrorMute() {
    final life = widget.lifecycle;
    final id = _publisherId;
    if (life == null || id == null || _lastMuted == life.microphoneMuted) {
      return;
    }
    _lastMuted = life.microphoneMuted;
    unawaited(
      nativeInterviewMedia
          .invokeMethod<void>('publisherMute', {'id': id, 'muted': _lastMuted})
          .catchError((Object _) {}),
    );
  }

  void _logout() {
    stop();
    if (mounted) setState(() => _status = 'unavailable');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      stop();
      if (mounted) setState(() => _status = 'idle');
    }
  }

  void stop() {
    attempts.cancel();
    _renewTicket = null;
    _renewing = false;
    _watchdog?.cancel();
    _negotiation?.cancel();
    _publisherPoll?.cancel();
    final socket = _socket;
    _socket = null;
    unawaited(socket?.close());
    _dropPeer();
    _joining = false;
  }

  void _dropPeer() {
    _generation = null;
    _disconnectGrace?.cancel();
    _negotiation?.cancel();
    _publisherPoll?.cancel();
    final peer = _viewer;
    _viewer = null;
    if (peer != null) {
      unawaited(
        peer.close().then((_) => peer.dispose()).catchError((Object _) {}),
      );
    }
    _audio.clear();
    final renderer = _renderer;
    _renderer = null;
    if (renderer != null) {
      unawaited(renderer.dispose().catchError((Object _) {}));
    }
    final publisher = _publisherId;
    _publisherId = null;
    final camera = _camera;
    _camera = null;
    // This closes owned senders/sinks only; borrowed Retell tracks are never stopped.
    unawaited(() async {
      try {
        if (publisher != null) {
          await nativeInterviewMedia.invokeMethod<void>('publisherStop', {
            'id': publisher,
          });
        }
      } catch (_) {}
      try {
        await camera?.close();
      } catch (_) {}
    }());
  }

  void update(int epoch, String state, {Duration delay = Duration.zero}) {
    if (!current(epoch)) return;
    setState(() => _status = state == 'renewing' ? 'reconnecting' : state);
    if (state == 'live') attempts.failures = 0;
    if (state == 'reconnecting' || state == 'renewing') {
      if (!attempts.retry(
        () => join(reconnect: true),
        renewal: state == 'renewing',
        minimumDelay: delay,
      )) {
        stop();
        setState(() => _status = 'unavailable');
      }
    } else if (const {
      'ended',
      'unavailable',
      'busy',
      'relayUnavailable',
    }.contains(state)) {
      stop();
    }
  }

  Future<void> join({bool reconnect = false}) async {
    stop();
    final epoch = attempts.epoch;
    if (!current(epoch) || !Platform.isAndroid) return;
    final cancel = CancelToken();
    attempts.cleanup = () {
      cancel.cancel();
      _watchdog?.cancel();
      _negotiation?.cancel();
      _publisherPoll?.cancel();
      final socket = _socket;
      _socket = null;
      unawaited(socket?.close());
      _dropPeer();
      _joining = false;
    };
    setState(() {
      _joining = true;
      _status = reconnect ? 'reconnecting' : 'connecting';
    });
    try {
      final api = await ApiClient.getInstance();
      if (!current(epoch)) return;
      final role = viewer ? 'viewer' : 'camera';
      Future<String?> ticket() async {
        final response = await api.post(
          '/interview-sessions/${widget.sessionId}/ws-ticket/',
          data: {'purpose': role, 'transport': 'android'},
          cancelToken: cancel,
          options: Options(extra: {'refreshSessionToken': true}),
        );
        if (!current(epoch)) return null;
        final data = response.data as Map;
        final path = '/ws/monitor/${widget.sessionId}/$role/';
        if (data['socket_path'] != path ||
            data['protocol_version'] != 1 ||
            !DateTime.parse(
              data['expires_at'] as String,
            ).isAfter(DateTime.now()) ||
            !RegExp(
              r'^[A-Za-z0-9_-]{43}$',
            ).hasMatch(data['ticket'] as String)) {
          throw const FormatException();
        }
        return data['ticket'] as String;
      }

      final initialTicket = await ticket();
      if (initialTicket == null || !current(epoch)) return;
      _renewTicket = ticket;
      final path = '/ws/monitor/${widget.sessionId}/$role/';
      final base = Uri.parse(ApiClient.baseUrl);
      if (base.scheme != 'https' || base.userInfo.isNotEmpty) {
        throw const FormatException();
      }
      _connectionWatch = Stopwatch()..start();
      var expired = false;
      final pendingSocket = WebSocket.connect(
        base
            .replace(
              scheme: 'wss',
              path: path,
              queryParameters: {'ticket': initialTicket},
            )
            .toString(),
        headers: {'X-SkillSense-Transport': 'android'},
      );
      unawaited(
        pendingSocket.then((socket) {
          if (expired || !current(epoch)) unawaited(socket.close());
        }, onError: (Object _) {}),
      );
      final socket = await pendingSocket.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          expired = true;
          throw TimeoutException('Monitor connection');
        },
      );
      if (!current(epoch)) {
        await socket.close();
        return;
      }
      _socket = socket;
      void lost() {
        if (!current(epoch)) return;
        update(epoch, switch (socket.closeCode) {
          4410 => 'ended',
          4401 => 'renewing',
          4403 => 'unavailable',
          4409 when viewer && !reconnect => 'busy',
          _ => 'reconnecting',
        });
      }

      socket.listen(
        (raw) {
          if (current(epoch) && raw is String && raw.length <= 32768) {
            try {
              final type = (jsonDecode(raw) as Map)['type'];
              if (type == 'presence') _heartbeat(epoch);
              if (type == 'renew') {
                unawaited(_renew(epoch));
                return;
              }
            } catch (_) {}
          }
          _messages = _messages.catchError((Object _) {}).then((_) async {
            if (!current(epoch) || raw is! String || raw.length > 32768) return;
            try {
              await _message(
                epoch,
                jsonDecode(raw) as Map<String, dynamic>,
                reconnect,
              );
            } catch (_) {
              update(epoch, 'reconnecting');
            }
          });
        },
        onError: (Object _) => lost(),
        onDone: lost,
        cancelOnError: true,
      );
      _heartbeat(epoch);
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      final body = error.response?.data;
      final reason = body is Map ? body['error'] : null;
      update(
        epoch,
        code == 429
            ? 'reconnecting'
            : reason == 'session_not_publishable'
            ? 'ended'
            : reason == 'relay_unavailable'
            ? 'relayUnavailable'
            : [401, 403, 404, 409].contains(code)
            ? 'unavailable'
            : 'reconnecting',
        delay: ApiException.fromDioException(error).retryAfter ?? Duration.zero,
      );
    } catch (_) {
      update(epoch, 'reconnecting');
    }
  }

  Future<void> _renew(int epoch) async {
    final issue = _renewTicket;
    if (!current(epoch) || _renewing || issue == null) return;
    _renewing = true;
    try {
      final ticket = await issue();
      if (current(epoch) && ticket != null) {
        _send({'type': 'renew', 'ticket': ticket});
      }
    } catch (_) {
      // The server closes the old lease if it cannot be renewed.
    } finally {
      if (current(epoch)) _renewing = false;
    }
  }

  void _heartbeat(int epoch) {
    _watchdog?.cancel();
    _watchdog = Timer(
      const Duration(seconds: 12),
      () => update(epoch, 'reconnecting'),
    );
  }

  Future<void> _message(
    int epoch,
    Map<String, dynamic> data,
    bool reconnect,
  ) async {
    if (!current(epoch)) return;
    if (data['type'] == 'ready') {
      _config = Map<String, dynamic>.from(data['config'] as Map);
      update(epoch, 'waiting');
    } else if (data['type'] == 'presence') {
      _heartbeat(epoch);
      final next = data['generation'] as String?;
      if (next == _generation) return;
      _dropPeer();
      _generation = next;
      if (next == null) {
        update(epoch, 'waiting');
        return;
      }
      _negotiation = Timer(
        const Duration(seconds: 22),
        () => update(epoch, 'reconnecting'),
      );
      if (viewer) {
        final renderer = RTCVideoRenderer();
        await renderer.initialize();
        if (!current(epoch) || next != _generation) {
          await renderer.dispose();
          return;
        }
        _renderer = renderer;
        final peer = await createPeerConnection(_config!);
        if (!current(epoch) || next != _generation) {
          await peer.close();
          await peer.dispose();
          return;
        }
        _viewer = peer;
        final began = _connectionWatch ?? (Stopwatch()..start());
        var measured = false;
        renderer.onFirstFrameRendered = () async {
          if (!current(epoch) || _viewer != peer) return;
          _negotiation?.cancel();
          update(epoch, 'live');
          if (measured) return;
          measured = true;
          try {
            final stats = await peer.getStats();
            final byId = {for (final stat in stats) stat.id: stat};
            final transport = stats
                .where((s) => s.values['selectedCandidatePairId'] != null)
                .firstOrNull;
            final pair = byId[transport?.values['selectedCandidatePairId']];
            final relay = [
              pair?.values['localCandidateId'],
              pair?.values['remoteCandidateId'],
            ].any((id) => byId[id]?.values['candidateType'] == 'relay');
            if (current(epoch) && _viewer == peer) {
              _send({
                'type': 'metric',
                'generation': next,
                'milliseconds': began.elapsedMilliseconds,
                'relay': relay,
                'reconnect': reconnect,
              });
            }
          } catch (_) {}
        };
        peer.onTrack = (event) {
          if (!current(epoch) || _viewer != peer) return;
          if (event.track.kind == 'audio') {
            event.track.enabled = _sound;
            _audio.add(event.track);
          }
          if (event.streams.isNotEmpty) {
            renderer.srcObject = event.streams.first;
          }
          if (mounted) setState(() {});
        };
        peer.onConnectionState = (state) {
          if (!current(epoch) || _viewer != peer) return;
          _disconnectGrace?.cancel();
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
            update(epoch, 'reconnecting');
          } else if (state ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
            _disconnectGrace = Timer(const Duration(seconds: 6), () {
              if (_viewer == peer) update(epoch, 'reconnecting');
            });
          }
        };
      } else {
        final life = widget.lifecycle!;
        final adapter = life.media.adapter;
        final voice = life.voice;
        final tracks = voice is GatewayRetellVoiceClient
            ? voice.monitorTracks
            : null;
        if (adapter is! AndroidCameraAdapter || tracks == null) {
          throw StateError('Media unavailable');
        }
        final lease = await adapter.acquireMediaSource();
        if (!current(epoch) || next != _generation) {
          await lease.close();
          return;
        }
        _camera = lease;
        final id = '$epoch-$next';
        _publisherId = id;
        await nativeInterviewMedia.invokeMethod<void>('publisherStart', {
          'id': id,
          'key': lease.key,
          'config': _config,
          'microphone': tracks.microphone,
          'agent': tracks.agent,
          'microphone_muted': life.microphoneMuted,
        });
        if (!current(epoch) || next != _generation) return;
        final sdp = await _gatherPublisher(epoch, next, id);
        if (current(epoch) && next == _generation) {
          _send({'type': 'offer', 'generation': next, 'sdp': sdp});
        }
        var transientDisconnects = 0;
        var checkingPublisher = false;
        _publisherPoll = Timer.periodic(const Duration(seconds: 2), (_) async {
          if (!current(epoch) || id != _publisherId || checkingPublisher) {
            return;
          }
          final currentVoice = life.voice;
          final currentTracks = currentVoice is GatewayRetellVoiceClient
              ? currentVoice.monitorTracks
              : null;
          if (currentTracks != tracks) {
            update(epoch, 'reconnecting');
            return;
          }
          checkingPublisher = true;
          try {
            final state = await nativeInterviewMedia
                .invokeMapMethod<String, dynamic>('publisherState', {'id': id});
            if (!current(epoch) || id != _publisherId) return;
            _peerPhase = state?['connection'] as String? ?? 'none';
            _sharedFrames = (state?['frame_count'] as num?)?.toInt() ?? 0;
            if (state?['connection'] == 'connected') {
              transientDisconnects = 0;
              _negotiation?.cancel();
              update(epoch, 'live');
            } else if (const {
                  'failed',
                  'closed',
                }.contains(state?['connection']) ||
                (_peerPhase == 'disconnected' && ++transientDisconnects >= 4)) {
              update(epoch, 'reconnecting');
            }
          } catch (_) {
            if (id == _publisherId) update(epoch, 'reconnecting');
          } finally {
            checkingPublisher = false;
          }
        });
      }
    } else if (data['generation'] == _generation && _generation != null) {
      final generation = _generation!;
      if (viewer && data['type'] == 'offer' && _viewer != null) {
        final peer = _viewer!;
        await peer.setRemoteDescription(
          RTCSessionDescription(data['sdp'] as String, 'offer'),
        );
        for (final transceiver in await peer.getTransceivers()) {
          await transceiver.setDirection(TransceiverDirection.RecvOnly);
        }
        await peer.setLocalDescription(await peer.createAnswer());
        for (
          var i = 0;
          i < 200 &&
              peer.iceGatheringState !=
                  RTCIceGatheringState.RTCIceGatheringStateComplete;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (!current(epoch) || generation != _generation) return;
        }
        if (peer.iceGatheringState !=
            RTCIceGatheringState.RTCIceGatheringStateComplete) {
          throw TimeoutException('ICE gathering');
        }
        final answer = await peer.getLocalDescription();
        if (current(epoch) && generation == _generation) {
          _send({
            'type': 'answer',
            'generation': generation,
            'sdp': answer!.sdp,
          });
        }
      } else if (!viewer && data['type'] == 'answer' && _publisherId != null) {
        await nativeInterviewMedia.invokeMethod<void>('publisherAnswer', {
          'id': _publisherId,
          'sdp': data['sdp'],
        });
      }
    }
  }

  Future<String> _gatherPublisher(
    int epoch,
    String generation,
    String id,
  ) async {
    for (
      var i = 0;
      i < 200 && current(epoch) && generation == _generation;
      i++
    ) {
      final state = await nativeInterviewMedia.invokeMapMethod<String, dynamic>(
        'publisherState',
        {'id': id},
      );
      if (state?['gathering'] == 'complete') {
        _peerShape =
            '${(state?['media_sections'] as List? ?? []).join(',')}:${(state?['directions'] as List? ?? []).join(',')}';
        return state!['sdp'] as String;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw TimeoutException('ICE gathering');
  }

  void _send(Map<String, dynamic> data) {
    final text = jsonEncode(data);
    if (text.length > 32768 || _socket?.readyState != WebSocket.open) {
      throw const FormatException();
    }
    _socket!.add(text);
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    SessionScope.invalidations.removeListener(_logout);
    widget.lifecycle?.removeListener(_mirrorMute);
    stop();
    super.dispose();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(StringProperty('monitorPeerShape', _peerShape));
    properties.add(StringProperty('monitorPeerState', _peerPhase));
    properties.add(IntProperty('sharedCameraFrames', _sharedFrames));
  }

  @override
  Widget build(BuildContext context) {
    if (!viewer) {
      if (_status == 'live') {
        return const Chip(label: Text('Recruiter connected'));
      }
      if (const {'unavailable', 'relayUnavailable'}.contains(_status)) {
        return ActionChip(
          label: const Text('Retry live sharing'),
          onPressed: () {
            attempts.failures = 0;
            unawaited(join());
          },
        );
      }
      return const SizedBox.shrink();
    }
    final joined = _joining || attempts.retryPending;
    final message = switch (_status) {
      'waiting' => 'Waiting for the candidate’s camera and interview audio.',
      'connecting' || 'reconnecting' => 'Connecting to the live interview…',
      'live' => _sound ? 'Live with sound' : 'Live. Sound is muted.',
      'busy' => 'This interview already has a live viewer.',
      'ended' => 'This session has stopped sharing live video.',
      'relayUnavailable' => 'The server needs a configured media relay.',
      'unavailable' => 'Live playback could not connect. Try joining again.',
      _ => 'Join to watch the interview. Sound starts muted.',
    };
    return LiveMonitorViewerCard(
      status: _status,
      message: message,
      joined: joined,
      sound: _sound,
      expanded: widget.expanded,
      onExpand: _status == 'live' || widget.expanded ? widget.onExpand : null,
      video: _renderer == null
          ? null
          : RTCVideoView(
              _renderer!,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
            ),
      onJoinOrLeave: _status == 'ended'
          ? null
          : () {
              if (joined) {
                stop();
                setState(() {
                  _status = 'idle';
                  _sound = false;
                });
              } else {
                attempts.failures = 0;
                unawaited(join());
              }
            },
      onSound: _status == 'live'
          ? () {
              setState(() {
                _sound = !_sound;
                for (final track in _audio) {
                  track.enabled = _sound;
                }
              });
            }
          : null,
    );
  }
}
