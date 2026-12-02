import 'package:dio/dio.dart';

import 'api_client.dart';
import 'api_exception.dart';

class InterviewBooking {
  InterviewBooking.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      applicationId = json['application_id'] as String,
      jobTitle = json['job_title'] as String,
      companyName = json['company_name'] as String,
      jobDeadline = _civilDate(json['job_deadline']),
      bookingDeadline = _date(json['booking_deadline']),
      previousStart = _date(json['previous_start']),
      starts = (json['starts'] as List<dynamic>? ?? const [])
          .map((item) => DateTime.parse(item as String).toLocal())
          .toList(growable: false),
      interview = json['interview'] as Map<String, dynamic>?;

  final String id, applicationId, jobTitle, companyName;
  final DateTime? jobDeadline, bookingDeadline, previousStart;
  final List<DateTime> starts;
  final Map<String, dynamic>? interview;

  String? get interviewId => interview?['id'] as String?;
  bool get rescheduleRequested => interview?['reschedule_requested'] == true;
  bool get isCanceled => interview?['status'] == 'CANCELED';
  bool get canChooseTime => interviewId == null || rescheduleRequested;
  int? get rebookingRevision =>
      rescheduleRequested ? (interview?['revision'] as int?) : null;
  String get calendarMessage => interview?['calendar_message'] as String? ?? '';
  DateTime? get interviewTime =>
      _date(interview?['scheduled_at'] ?? interview?['deadline_at']);

  static DateTime? _civilDate(Object? value) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      return null;
    }
    return DateTime.tryParse(value);
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toLocal() : null;
}

class InterviewBookingService {
  static Future<T> _send<T>(Future<T> Function(Dio client) operation) async {
    try {
      return await operation(await ApiClient.getInstance());
    } on DioException catch (error) {
      final apiError = ApiException.fromDioException(error);
      if ((apiError.statusCode ?? 0) >= 500 || error.response?.data is String) {
        throw ApiException(
          statusCode: apiError.statusCode,
          retryAfter: apiError.retryAfter,
          message: 'Interview booking is temporarily unavailable. Try again.',
        );
      }
      throw apiError;
    }
  }

  static Future<List<InterviewBooking>> invitations({
    CancelToken? cancelToken,
  }) => _send((client) async {
    final result = await client.get<List<dynamic>>(
      '/interview-bookings/',
      cancelToken: cancelToken,
    );
    return result.data!
        .map((row) => InterviewBooking.fromJson(row as Map<String, dynamic>))
        .toList(growable: false);
  });

  static Future<InterviewBooking> availability(
    String id,
    DateTime from,
    DateTime until,
  ) => _send((client) async {
    final result = await client.get<Map<String, dynamic>>(
      '/interview-bookings/$id/',
      queryParameters: {
        'from': from.toUtc().toIso8601String(),
        'until': until.toUtc().toIso8601String(),
      },
    );
    return InterviewBooking.fromJson(result.data!);
  });

  static Future<InterviewBooking> confirm(
    String id,
    DateTime startsAt, {
    int? expectedRevision,
  }) => _send((client) async {
    final result = await client.post<Map<String, dynamic>>(
      '/interview-bookings/$id/',
      data: {
        'starts_at': startsAt.toUtc().toIso8601String(),
        if (expectedRevision != null) 'expected_revision': expectedRevision,
      },
    );
    return InterviewBooking.fromJson(result.data!);
  });
}
