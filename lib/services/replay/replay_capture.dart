export 'replay_capture_stub.dart'
    if (dart.library.io) 'replay_capture_native.dart'
    if (dart.library.js_interop) 'replay_capture_web.dart';
