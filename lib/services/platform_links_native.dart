import 'dart:async';
import 'dart:io';
import 'package:app_links/app_links.dart';
import 'package:flutter/widgets.dart';
import 'android_link_policy.dart';
import 'api_client.dart';
import 'auth_service.dart';

final _pending = <Uri>[];
void Function(String, Object?)? _navigate;
void Function()? _reject;
StreamSubscription<Uri>? _subscription;

final _recovery = _OAuthRecoveryObserver();

class _OAuthRecoveryObserver extends WidgetsBindingObserver {
  Timer? _retry;
  int _generation = 0;
  bool _checking = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      check();
    } else {
      _generation++;
      _retry?.cancel();
    }
  }

  void check() {
    final generation = ++_generation;
    _retry?.cancel();
    unawaited(_poll(generation, 0));
  }

  Future<void> _poll(int generation, int failures) async {
    if (generation != _generation) return;
    if (!_checking) {
      _checking = true;
      try {
        if (await AuthService.recoverNativeGoogleCallback()) {
          _navigate?.call('/oauth/callback', null);
          return;
        }
      } finally {
        _checking = false;
      }
    }
    if (generation == _generation && failures < 3) {
      _retry = Timer(
        const Duration(seconds: 2),
        () => unawaited(_poll(generation, failures + 1)),
      );
    }
  }
}

Future<void> initializePlatformLinks() async {
  if (!Platform.isAndroid || _subscription != null) return;
  // Subscribe before authentication initialization to retain cold links.
  _subscription = AppLinks().uriLinkStream.listen(
    (uri) {
      if (_navigate == null) {
        // Bound memory use while startup/auth initialization is pending.
        if (_pending.length < 4) _pending.add(uri);
      } else {
        _dispatch(uri);
      }
    },
    onError: (_) {
      _reject?.call();
    },
  );
}

void bindPlatformLinks(
  void Function(String, Object?) navigate,
  void Function() reject,
) {
  _navigate = navigate;
  _reject = reject;
  if (Platform.isAndroid) {
    WidgetsBinding.instance.removeObserver(_recovery);
    WidgetsBinding.instance.addObserver(_recovery);
    _recovery.check();
  }
  for (final uri in List<Uri>.of(_pending)) {
    _dispatch(uri);
  }
  _pending.clear();
}

Future<void> _dispatch(Uri uri) async {
  final policy = AndroidLinkPolicy(ApiClient.baseUrl);
  if (policy.isCallback(uri)) {
    if (await AuthService.acceptNativeGoogleCallback(uri)) {
      _navigate?.call('/oauth/callback', null);
    } else {
      _reject?.call();
    }
    return;
  }
  final route = policy.route(uri);
  if (route == null) {
    _reject?.call();
    return;
  }
  _navigate?.call(
    route,
    route == '/candidate/interview-lobby' ? uri.pathSegments.last : null,
  );
}
