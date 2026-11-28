import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../api_client.dart';
import '../session_scope.dart';

class ReplayAccess {
  const ReplayAccess(
    this.state, {
    this.reason,
    this.uri,
    this.ttl,
    this.gaps = const [],
  });
  final String state;
  final String? reason;
  final Uri? uri;
  final int? ttl;
  final List<({double start, double end})> gaps;

  /// End of the opening camera gap, on the original audio timeline.
  Duration? get firstCameraPosition {
    if (state != 'partial') return null;
    final ordered = [...gaps]..sort((a, b) => a.start.compareTo(b.start));
    var end = 0.0;
    for (final gap in ordered) {
      if (gap.start > end) break;
      if (gap.end > end) end = gap.end;
    }
    final milliseconds = (end * 1000).ceil();
    return milliseconds == 0 ? null : Duration(milliseconds: milliseconds);
  }

  factory ReplayAccess.parse(Map data) {
    final state = data['state'];
    if (state is! String ||
        !const {
          'recording',
          'processing',
          'partial',
          'ready',
          'failed',
          'expired',
          'unavailable',
        }.contains(state)) {
      throw const FormatException('Replay state unavailable.');
    }
    final url = data['url'];
    final uri = url is String ? Uri.tryParse(url) : null;
    final ttl = data['expires_in'];
    if (url != null &&
        (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            uri.hasFragment ||
            ttl is! int ||
            ttl <= 0 ||
            ttl > 180 ||
            !const {'ready', 'partial'}.contains(state))) {
      throw const FormatException('Replay access unavailable.');
    }
    final gaps = <({double start, double end})>[];
    for (final gap in (data['gaps'] as List? ?? const [])) {
      if (gap is Map && gap['start'] is num && gap['end'] is num) {
        final start = (gap['start'] as num).toDouble(),
            end = (gap['end'] as num).toDouble();
        if (start.isFinite &&
            end.isFinite &&
            start >= 0 &&
            end >= start &&
            end <= 3610) {
          gaps.add((start: start, end: end));
        }
      }
    }
    return ReplayAccess(
      state,
      reason: data['reason'] is String ? data['reason'] as String : null,
      uri: uri,
      ttl: ttl is int ? ttl : null,
      gaps: gaps,
    );
  }
  @override
  String toString() => 'ReplayAccess($state, <private>)';
}

typedef ReplayAccessLoader = Future<ReplayAccess> Function(CancelToken cancel);

class ReplayPlaybackController extends ChangeNotifier {
  ReplayPlaybackController(String interviewId, {ReplayAccessLoader? load})
    : _load =
          load ??
          ((cancel) async {
            final api = await ApiClient.getInstance();
            final response = await api.get<Map<String, dynamic>>(
              '/interviews/$interviewId/replay/',
              cancelToken: cancel,
            );
            return ReplayAccess.parse(response.data!);
          }) {
    SessionScope.invalidations.addListener(invalidate);
  }
  final ReplayAccessLoader _load;
  final int _account = SessionScope.generation;
  final _cancel = CancelToken();
  Timer? _refresh, _cutoff;
  bool _disposed = false, _busy = false;
  int _epoch = 0;
  ReplayAccess access = const ReplayAccess('loading');
  int get epoch => _epoch;
  bool get current => !_disposed && _account == SessionScope.generation;
  Future<void> refresh() async {
    if (!current || _busy) return;
    _busy = true;
    final epoch = _epoch;
    _refresh?.cancel();
    try {
      final result = await _load(_cancel).timeout(const Duration(seconds: 15));
      if (!current || epoch != _epoch) return;
      access = result;
      _cutoff?.cancel();
      if (result.uri != null) {
        _cutoff = Timer(Duration(seconds: result.ttl!), () => _expire());
        _refresh = Timer(
          Duration(
            seconds: result.ttl! > 20 ? result.ttl! - 15 : result.ttl! - 1,
          ),
          refresh,
        );
      } else if (const {'recording', 'processing'}.contains(result.state)) {
        _refresh = Timer(const Duration(seconds: 15), refresh);
      }
      notifyListeners();
    } on DioException catch (error) {
      if (!current || epoch != _epoch) return;
      if (const {401, 403, 404}.contains(error.response?.statusCode)) {
        _cutoff?.cancel();
        access = const ReplayAccess(
          'unavailable',
          reason: 'access_unavailable',
        );
      } else if (access.uri == null) {
        access = const ReplayAccess('connection_error');
      }
      // A transient refresh failure never extends the old authorization lease.
      notifyListeners();
    } catch (_) {
      if (current && epoch == _epoch) {
        if (access.uri == null) access = const ReplayAccess('connection_error');
        notifyListeners();
      }
    } finally {
      if (epoch == _epoch) _busy = false;
    }
  }

  void _expire() {
    if (!current) return;
    _epoch++;
    _busy = false;
    _refresh?.cancel();
    access = const ReplayAccess('expired', reason: 'access_expired');
    notifyListeners();
  }

  void invalidate() {
    if (_disposed) return;
    _epoch++;
    _busy = false;
    _cancel.cancel();
    _refresh?.cancel();
    _cutoff?.cancel();
    access = const ReplayAccess('unavailable', reason: 'access_unavailable');
    notifyListeners();
  }

  @override
  void dispose() {
    SessionScope.invalidations.removeListener(invalidate);
    invalidate();
    _disposed = true;
    super.dispose();
  }
}
