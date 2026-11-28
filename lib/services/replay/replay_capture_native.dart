import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import '../api_client.dart';
import '../media/camera_adapter.dart';
import '../media/camera_adapter_native.dart';
import '../media/native_interview_media.dart';
import '../session_scope.dart';

class ReplayCapture {
  ReplayCapture(String sessionId)
    : _path = '/interview-sessions/$sessionId/replay/' {
    SessionScope.invalidations.addListener(_logout);
  }
  final String _path;
  final int _account = SessionScope.generation;
  final _clock = Stopwatch()..start();
  final _requests = CancelToken();
  Dio? _api;
  double? _serverToNative;
  int _uncertainty = 0,
      _clockAt = 0,
      _segments = 0,
      _draining = 0,
      _bytes = 0,
      _generation = 0;
  int? _captureAt;
  bool _acknowledged = false,
      _disposed = false,
      _starting = false,
      _blocked = false;
  AndroidCameraAdapter? _camera;
  String? _call;
  _Segment? _segment;
  bool get _sameAccount => _account == SessionScope.generation;
  Future<bool> _sampleClock() async {
    _api ??= await ApiClient.getInstance();
    final before = _clock.elapsedMilliseconds;
    final response = await _api!
        .get<Map<String, dynamic>>(_path, cancelToken: _requests)
        .timeout(const Duration(seconds: 2));
    final after = _clock.elapsedMilliseconds;
    if (response.data?['enabled'] != true ||
        response.data?['server_ms'] is! num) {
      return false;
    }
    final localBefore = _clock.elapsedMilliseconds;
    final native = await nativeInterviewMedia
        .invokeMethod<int>('clock')
        .timeout(const Duration(seconds: 2));
    final localAfter = _clock.elapsedMilliseconds;
    _uncertainty = ((after - before + localAfter - localBefore) / 2).ceil() + 2;
    if (native == null || _uncertainty > 180) return false;
    _serverToNative =
        (response.data!['server_ms'] as num).toDouble() -
        (before + after) / 2 +
        (localBefore + localAfter) / 2 -
        native;
    _clockAt = _clock.elapsedMilliseconds;
    return true;
  }

  Future<bool> prepare() async {
    if (_disposed || !_sameAccount || !Platform.isAndroid) return false;
    _serverToNative = null;
    _blocked = false;
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        if (await _sampleClock()) return !_acknowledged;
        if (!_sameAccount || _disposed) return false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  void acknowledge() => _acknowledged = true;
  void update(CameraAdapter camera, String? callId) {
    if (camera is! AndroidCameraAdapter ||
        !camera.cameraReady ||
        _disposed ||
        !_sameAccount) {
      return;
    }
    if (!identical(_camera, camera) || callId != _call) {
      stop(complete: false);
      _camera = camera;
      _call = callId;
    }
    unawaited(_begin());
  }

  Future<void> _begin() async {
    final camera = _camera, call = _call;
    if (_starting ||
        _blocked ||
        _segment != null ||
        _disposed ||
        !_sameAccount ||
        !_acknowledged ||
        camera == null ||
        !camera.cameraReady ||
        call == null ||
        _serverToNative == null ||
        _segments >= 16 ||
        _draining >= 2 ||
        _bytes >= 320 * 1024 * 1024) {
      return;
    }
    if (_captureAt != null &&
        _clock.elapsedMilliseconds - _captureAt! >= 3600000) {
      return;
    }
    _starting = true;
    final generation = _generation;
    NativeCameraLease? lease;
    _Segment? segment;
    try {
      if (!await _sampleClock() ||
          _disposed ||
          !_sameAccount ||
          generation != _generation) {
        return;
      }
      lease = await camera.acquireMediaSource();
      if (_disposed || !_sameAccount || generation != _generation) {
        await lease.close();
        return;
      }
      segment = _Segment(_nonce(), lease);
      _segment = segment;
      _segments++;
      _draining++;
      _captureAt ??= _clock.elapsedMilliseconds;
      final active = segment;
      final started = await nativeInterviewMedia
          .invokeMapMethod<String, dynamic>('recordStart', {
            'id': active.nonce,
            'key': lease.key,
          })
          .timeout(const Duration(seconds: 10));
      if (started == null || started['started_ms'] is! int) {
        throw const FormatException();
      }
      if (!identical(_segment, active) ||
          generation != _generation ||
          !_sameAccount) {
        if (!active.registration.isCompleted) {
          active.registration.complete(null);
        }
        return;
      }
      final age = _clock.elapsedMilliseconds - _clockAt;
      final uncertainty = _uncertainty + (age * .00005).ceil();
      if (uncertainty > 180) throw const FormatException();
      final body = <String, dynamic>{
        'acknowledged': true,
        'nonce': active.nonce,
        'call_id': call,
        'mime': 'video/mp4',
        'start_ms': (_serverToNative! + (started['started_ms'] as int)).round(),
        'uncertainty_ms': uncertainty,
      };
      active.body = body;
      final receipt = await _retry(
        () => _api!.post<Map<String, dynamic>>(
          _path,
          data: body,
          cancelToken: _requests,
        ),
      );
      final id = receipt?.data?['segment'];
      active.registration.complete(id is int ? id : null);
      if (id is! int) {
        if (identical(_segment, active) && generation == _generation) {
          _blocked = true;
          stop(complete: false);
        }
        return;
      }
      if (identical(_segment, active) && generation == _generation) {
        active.health = Timer.periodic(const Duration(seconds: 1), (_) async {
          if (active.checking || !identical(_segment, active)) return;
          active.checking = true;
          try {
            final healthy = await nativeInterviewMedia
                .invokeMethod<bool>('recordState', {'id': active.nonce})
                .timeout(const Duration(seconds: 2));
            if (healthy != true && identical(_segment, active)) {
              _end(active, false);
            }
          } catch (_) {
            if (identical(_segment, active)) _end(active, false);
          } finally {
            active.checking = false;
          }
        });
        active.timer = Timer(
          const Duration(seconds: 225),
          () => _end(active, true),
        );
        active.heartbeat = Timer.periodic(const Duration(seconds: 25), (
          _,
        ) async {
          if (active.beating || !identical(_segment, active) || !_sameAccount) {
            return;
          }
          active.beating = true;
          final response = await _retry(
            () => _api!.post<void>(
              _path,
              data: {...body, 'heartbeat': true},
              cancelToken: _requests,
            ),
          );
          active.beating = false;
          if (response == null &&
              identical(_segment, active) &&
              generation == _generation &&
              _sameAccount) {
            _blocked = true;
            stop(complete: false);
          }
        });
      }
    } catch (_) {
      if (segment != null) {
        if (!segment.registration.isCompleted) {
          segment.registration.complete(null);
        }
        _end(segment, false);
      } else {
        try {
          await lease?.close();
        } catch (_) {}
      }
    } finally {
      _starting = false;
    }
  }

  void _end(_Segment segment, bool complete) {
    if (segment.ending) return;
    segment.ending = true;
    segment.timer?.cancel();
    segment.heartbeat?.cancel();
    segment.health?.cancel();
    if (identical(_segment, segment)) _segment = null;
    unawaited(_seal(segment, complete));
  }

  Future<void> _seal(_Segment segment, bool complete) async {
    File? file;
    try {
      final result = await nativeInterviewMedia
          .invokeMapMethod<String, dynamic>('recordStop', {'id': segment.nonce})
          .timeout(const Duration(seconds: 10));
      await segment.lease.close();
      // A new segment may capture while this bounded file drains; at most two exist.
      if (!_disposed && _sameAccount) unawaited(_begin());
      final id = await segment.registration.future;
      if (result == null || result['path'] is! String) return;
      file = File(result['path'] as String);
      if (id == null || !_sameAccount) return;
      final length = await file.length();
      final elapsed = result['elapsed_ms'];
      if (length <= 0 ||
          length > 20 * 1024 * 1024 ||
          elapsed is! int ||
          elapsed <= 0 ||
          elapsed > 3600000 ||
          _bytes + length > 320 * 1024 * 1024) {
        return;
      }
      _bytes += length;
      var count = 0;
      var uploaded = true;
      final input = await file.open();
      try {
        while (true) {
          final bytes = await input.read(2 * 1024 * 1024);
          if (bytes.isEmpty) break;
          if (!_sameAccount) {
            uploaded = false;
            break;
          }
          final digest = sha256.convert(bytes).toString();
          final response = await _retry(
            () => _api!.put<void>(
              '$_path$id/chunks/$count/',
              data: bytes,
              cancelToken: _requests,
              options: Options(
                contentType: 'application/octet-stream',
                headers: {
                  'X-Replay-Elapsed': elapsed,
                  'X-Replay-Sha256': digest,
                },
              ),
            ),
          );
          if (response == null) {
            uploaded = false;
            break;
          }
          count++;
        }
      } finally {
        await input.close();
      }
      if (_sameAccount) {
        await _retry(
          () => _api!.post<void>(
            '$_path$id/seal/',
            data: {
              'elapsed_ms': elapsed,
              'count': count,
              'complete':
                  (complete || result['rollover'] == true) &&
                  uploaded &&
                  result['capture_complete'] == true,
            },
            cancelToken: _requests,
          ),
        );
      }
    } catch (_) {
      // Optional replay fails independently; the server reconciles any verified prefix.
    } finally {
      try {
        await segment.lease.close();
      } catch (_) {}
      try {
        await file?.delete();
      } catch (_) {}
      try {
        await nativeInterviewMedia.invokeMethod<void>('recordDelete', {
          'name': 'replay-${segment.nonce}.mp4',
        });
      } catch (_) {}
      _draining--;
      if (!_disposed && _sameAccount) unawaited(_begin());
    }
  }

  Future<Response<T>?> _retry<T>(Future<Response<T>> Function() send) async {
    for (var attempt = 0; attempt < 4 && _sameAccount; attempt++) {
      try {
        return await send().timeout(const Duration(seconds: 10));
      } on DioException catch (error) {
        final code = error.response?.statusCode;
        if (code != null && !const {429, 500, 502, 503, 504}.contains(code)) {
          return null;
        }
      } on TimeoutException {
        /* Same nonce/chunk/digest are reused after uncertainty. */
      } catch (_) {
        return null;
      }
      if (attempt < 3) {
        await Future<void>.delayed(Duration(seconds: 1 << attempt));
      }
    }
    return null;
  }

  void stop({required bool complete}) {
    _generation++;
    _camera = null;
    _call = null;
    final active = _segment;
    if (active != null) _end(active, complete);
  }

  void _logout() {
    _acknowledged = false;
    _requests.cancel();
    stop(complete: false);
  }

  void dispose() {
    SessionScope.invalidations.removeListener(_logout);
    _disposed = true;
    stop(complete: false);
  }

  String _nonce() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}

class _Segment {
  _Segment(this.nonce, this.lease);
  final String nonce;
  final NativeCameraLease lease;
  final registration = Completer<int?>();
  Map<String, dynamic>? body;
  Timer? timer, heartbeat, health;
  bool ending = false, beating = false, checking = false;
}
