import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:package_info_plus/package_info_plus.dart';

import 'api_client.dart';
import 'session_scope.dart';

const supportEmail = 'codearehman@gmail.com';
const supportScreenshotMaxBytes = 5 * 1024 * 1024;
typedef SupportScreenshot = ({String name, Uint8List bytes});

enum SupportKind {
  bug('Report a bug'),
  contact('Contact us');

  const SupportKind(this.label);
  final String label;
}

class SupportService {
  static Future<String> submit({
    required int session,
    required String submissionId,
    required SupportKind kind,
    required String subject,
    required String message,
    required CancelToken cancelToken,
    String? screen,
    SupportScreenshot? screenshot,
  }) async {
    final data = <String, String>{
      'submission_id': submissionId,
      'kind': kind.name,
      'subject': subject,
      'message': message,
    };
    if (kind == SupportKind.bug) {
      if (screen != null) data['screen'] = screen;
      data['platform'] = kIsWeb ? 'web' : defaultTargetPlatform.name;
      try {
        final info = await PackageInfo.fromPlatform().timeout(
          const Duration(seconds: 2),
        );
        data['app_version'] = '${info.version}+${info.buildNumber}';
      } catch (_) {
        // Diagnostics are optional and must not prevent submission.
      }
    }
    final client = await ApiClient.getInstance();
    if (session != SessionScope.generation) {
      throw StateError('Account session changed');
    }
    final attachment = kind == SupportKind.bug ? screenshot : null;
    final response = await client.post<Map<String, dynamic>>(
      '/support/requests/',
      data: attachment == null
          ? data
          : FormData.fromMap({
              ...data,
              'screenshot': MultipartFile.fromBytes(
                attachment.bytes,
                filename: attachment.name,
              ),
            }),
      cancelToken: cancelToken,
    );
    final reference = response.data?['reference'];
    if (reference is! String || reference.isEmpty) {
      throw const FormatException('Missing support reference');
    }
    return reference;
  }
}
