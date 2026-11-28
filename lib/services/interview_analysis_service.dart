import 'package:dio/dio.dart';
import '../models/interview_analysis_contract.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

/// Uses the existing Clerk SDK token supplier/interceptor; no token cache or
/// independent refresh mechanism. Uses the reviewed G01–G14 contract.
class InterviewAnalysisService {
  final bool contractConfirmed;
  final Future<Dio> Function() _client;

  InterviewAnalysisService({
    this.contractConfirmed = const bool.fromEnvironment(
      'INTERVIEW_ANALYSIS_CONTRACT_CONFIRMED',
      defaultValue: true,
    ),
    Future<Dio> Function()? client,
  }) : _client = client ?? ApiClient.getInstance;

  Future<Object?> _request(
    String sessionId,
    String action, {
    bool post = false,
    bool refreshSessionToken = false,
    Object? data,
    CancelToken? cancelToken,
  }) async {
    requireInterviewIdentity(sessionId);
    if (!contractConfirmed) {
      throw StateError(
        'Interview Analysis requires backend B1 contract confirmation.',
      );
    }
    final dio = await _client();
    try {
      if (cancelToken?.isCancelled == true) {
        throw cancelToken!.cancelError!;
      }
      final response = await dio.request<Object?>(
        '/interview-sessions/$sessionId/$action/',
        data: data,
        cancelToken: cancelToken,
        options: Options(
          method: post ? 'POST' : 'GET',
          extra: refreshSessionToken ? {'refreshSessionToken': true} : null,
        ),
      );
      return response.data;
    } on DioException catch (error) {
      // Preserve cancellation for generation-aware callers.
      if (CancelToken.isCancel(error)) rethrow;
      throw ApiException.fromDioException(error);
    }
  }

  Future<SocketTicket> ticket(
    InterviewSessionIdentity identity,
    SocketPurpose purpose, {
    CancelToken? cancelToken,
  }) async => SocketTicket.fromJson(
    requireJsonObject(
      await _request(
        identity.sessionId,
        'ws-ticket',
        post: true,
        refreshSessionToken: purpose == SocketPurpose.publisher,
        data: {
          'purpose': purpose.name,
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            'transport': 'android',
        },
        cancelToken: cancelToken,
      ),
    ),
    sessionId: identity.sessionId,
    purpose: purpose,
  );

  Future<AnalysisStatus> status(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async => AnalysisStatus.fromJson(
    requireJsonObject(
      await _request(
        identity.sessionId,
        'analysis-status',
        cancelToken: cancelToken,
      ),
    ),
    sessionId: identity.sessionId,
  );

  Future<FinishVideoResult> finishVideo(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async => FinishVideoResult.fromJson(
    requireJsonObject(
      await _request(
        identity.sessionId,
        'finish-video',
        post: true,
        data: const <String, dynamic>{},
        cancelToken: cancelToken,
      ),
    ),
    sessionId: identity.sessionId,
  );

  /// Recruiter-only API: backend must enforce ownership. Never load in candidate UI.
  Future<RecruiterReportResult> recruiterReport(
    InterviewSessionIdentity identity, {
    CancelToken? cancelToken,
  }) async => RecruiterReportResult.fromJson(
    requireJsonObject(
      await _request(
        identity.sessionId,
        'behavioral-analysis',
        cancelToken: cancelToken,
      ),
    ),
    sessionId: identity.sessionId,
  );
}
