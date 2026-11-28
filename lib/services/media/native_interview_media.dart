import 'package:flutter/services.dart';

/// Private platform port. Payloads contain media/SDP and must never be logged.
const nativeInterviewMedia = MethodChannel('skillsense/interview_media');

class NativeCameraLease {
  NativeCameraLease(this.key, this._release);
  final String key;
  final Future<void> Function() _release;
  bool _closed = false;
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _release();
  }

  @override
  String toString() => 'NativeCameraLease(<private>)';
}
