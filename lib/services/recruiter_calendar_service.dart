import 'package:dio/dio.dart';

import 'api_client.dart';
import 'api_exception.dart';

enum CalendarStatus {
  active('active', 'Hide canceled'),
  booked('booked', 'Booked'),
  inProgress('in_progress', 'In progress'),
  completed('completed', 'Completed'),
  requested('reschedule_requested', 'Reschedule requested'),
  canceled('canceled', 'Canceled');

  const CalendarStatus(this.wire, this.label);
  final String wire, label;
}

class CalendarInterview {
  CalendarInterview.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      applicationId = json['application_id'] as String,
      candidate = json['candidate_name'] as String,
      job = json['job_title'] as String,
      day = DateTime.parse('${json['local_date']}T00:00:00Z'),
      time = json['local_time'] as String,
      status = CalendarStatus.values.firstWhere(
        (item) => item.wire == json['status'],
      ),
      revision = json['revision'] as int,
      canCancel = json['can_cancel'] == true,
      canRequestReschedule = json['can_request_reschedule'] == true;

  final String id, applicationId, candidate, job, time;
  final DateTime day;
  final CalendarStatus status;
  final int revision;
  final bool canCancel, canRequestReschedule;
}

typedef CalendarRange = ({DateTime today, List<CalendarInterview> interviews});

class RecruiterCalendarService {
  static Future<T> _send<T>(Future<T> Function(Dio client) operation) async {
    try {
      return await operation(await ApiClient.getInstance());
    } on DioException catch (error) {
      final response = ApiException.fromDioException(error);
      if ((response.statusCode ?? 0) >= 500 || error.response?.data is String) {
        throw ApiException(
          statusCode: response.statusCode,
          message: 'The calendar is temporarily unavailable. Try again.',
        );
      }
      throw response;
    }
  }

  static Future<CalendarRange> load({
    required DateTime start,
    required DateTime end,
    required String zone,
    required CalendarStatus status,
    String? job,
    CancelToken? cancelToken,
  }) => _send((client) async {
    final interviews = <CalendarInterview>[];
    for (var page = 1; ; page++) {
      final result = await client.get<Map<String, dynamic>>(
        '/interview-calendar/',
        cancelToken: cancelToken,
        queryParameters: {
          'start': start.toIso8601String().substring(0, 10),
          'end': end.toIso8601String().substring(0, 10),
          'time_zone': zone,
          'status': status.wire,
          if (job != null) 'job': job,
          'page': page,
        },
      );
      final data = result.data!;
      interviews.addAll(
        (data['results'] as List<dynamic>).map(
          (item) => CalendarInterview.fromJson(item as Map<String, dynamic>),
        ),
      );
      if (data['next'] == null) {
        return (
          today: DateTime.parse('${data['today']}T00:00:00Z'),
          interviews: interviews,
        );
      }
    }
  });

  static Future<void> change(
    CalendarInterview interview, {
    required bool cancel,
    required String message,
  }) => _send((client) async {
    await client.post(
      '/interview-calendar/${interview.id}/',
      data: {
        'action': cancel ? 'cancel' : 'request_reschedule',
        'expected_revision': interview.revision,
        'message': message,
      },
    );
  });
}
