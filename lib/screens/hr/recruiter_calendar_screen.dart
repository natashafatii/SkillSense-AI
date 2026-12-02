import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../constants/adaptive_colors.dart';
import '../../models/job.dart';
import '../../services/api_exception.dart';
import '../../services/job_service.dart';
import '../../services/recruiter_calendar_service.dart';
import '../../services/session_scope.dart';
import '../../theme/app_typography.dart';
import '../../widgets/recruiter_top_bar.dart';
import '../../widgets/recruiter_credit_scope.dart';
import '../application_screening_screen.dart';

enum _View {
  day('1 Day', 'day'),
  week('7 Days', 'week'),
  month('1 Month', 'month');

  const _View(this.label, this.period);
  final String label, period;
}

const _zones = {
  'Asia/Karachi': 'Pakistan · UTC+05:00',
  'Asia/Dubai': 'United Arab Emirates · UTC+04:00',
  'Europe/London': 'United Kingdom · London',
  'America/New_York': 'United States · New York',
};

const _shortDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

DateTime _civil(DateTime date) => DateTime.utc(date.year, date.month, date.day);
DateTime _offset(DateTime date, int days) => date.add(Duration(days: days));
DateTime _monday(DateTime date) => _offset(date, 1 - date.weekday);
DateTime _month(DateTime date, [int offset = 0]) =>
    DateTime.utc(date.year, date.month + offset);
String _shortMonth(DateTime date) => _months[date.month - 1].substring(0, 3);
String _fullDay(DateTime date) =>
    '${_days[date.weekday - 1]} ${date.day} ${_months[date.month - 1]}';
String _count(int count) => '$count ${count == 1 ? 'interview' : 'interviews'}';

class RecruiterCalendarScreen extends StatefulWidget {
  const RecruiterCalendarScreen({super.key});
  static const route = '/recruiter/interview-calendar';

  @override
  State<RecruiterCalendarScreen> createState() =>
      _RecruiterCalendarScreenState();
}

class _RecruiterCalendarScreenState extends State<RecruiterCalendarScreen>
    with WidgetsBindingObserver {
  final _session = SessionScope.generation;
  final _scroll = ScrollController();
  _View _view = _View.week;
  CalendarStatus _status = CalendarStatus.active;
  String _zone = _zones.keys.first;
  String? _job, _error, _jobsError;
  late DateTime _today = _civil(DateTime.now());
  late DateTime _day = _today;
  List<Job> _jobs = [];
  List<CalendarInterview> _interviews = [];
  CancelToken? _request;
  bool _loading = true, _loadingJobs = true, _saving = false;

  bool get _current => mounted && SessionScope.generation == _session;
  bool get _compact => MediaQuery.sizeOf(context).width < 740;
  Color get _ink => context.themeForeground(const Color(0xFF16213A));
  Color get _muted => context.themeForeground(const Color(0xFF52617B));
  Color get _accent => context.themeForeground(const Color(0xFF244FCF));
  Color get _surface => context.themeSurface(Colors.white);
  Color get _subtle => context.themeSurface(const Color(0xFFF6F8FC));
  Color get _tint => context.themeSurface(const Color(0xFFEDF3FF));
  Color get _edge => context.themeOutline(const Color(0xFFDFE6F1));

  (DateTime, DateTime) get _range => switch (_view) {
    _View.day => (_day, _offset(_day, 1)),
    _View.week => (_monday(_day), _offset(_monday(_day), 7)),
    _View.month => (
      _monday(_month(_day)),
      _offset(_monday(_offset(_month(_day, 1), -1)), 7),
    ),
  };

  String get _title {
    if (_view == _View.day) return _fullDay(_day);
    if (_view == _View.month) return '${_months[_day.month - 1]} ${_day.year}';
    final first = _monday(_day), last = _offset(first, 6);
    final left = first.month == last.month
        ? '${first.day}'
        : '${first.day} ${_shortMonth(first)}${first.year == last.year ? '' : ' ${first.year}'}';
    return '$left–${last.day} ${_shortMonth(last)} ${last.year}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SessionScope.invalidations.addListener(_invalidate);
    unawaited(_loadJobs());
    unawaited(_load(followToday: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SessionScope.invalidations.removeListener(_invalidate);
    _request?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _current &&
        !_saving &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load(keepRows: true));
    }
  }

  void _invalidate() {
    _request?.cancel();
    if (!mounted) return;
    setState(() {
      _interviews = [];
      _jobs = [];
      _job = null;
      _loading = _loadingJobs = false;
      _error = 'Your account session changed. Reopen the calendar.';
    });
  }

  Future<void> _loadJobs() async {
    if (!_current) return;
    setState(() {
      _loadingJobs = true;
      _jobsError = null;
    });
    try {
      final jobs = await JobService.listAllJobs();
      if (_current) setState(() => _jobs = jobs);
    } catch (_) {
      if (_current) setState(() => _jobsError = 'Could not load jobs.');
    } finally {
      if (_current) setState(() => _loadingJobs = false);
    }
  }

  Future<void> _load({bool followToday = false, bool keepRows = false}) async {
    if (!_current) return;
    _request?.cancel();
    final token = _request = CancelToken();
    final (start, end) = _range;
    setState(() {
      _error = null;
      _loading = true;
      if (!keepRows) _interviews = [];
    });
    try {
      final data = await RecruiterCalendarService.load(
        start: start,
        end: end,
        zone: _zone,
        status: _status,
        job: _job,
        cancelToken: token,
      );
      if (!_current || token != _request) return;
      final previousRange = _range;
      setState(() {
        _today = data.today;
        if (followToday) _day = _today;
        _interviews = data.interviews;
        _loading = false;
      });
      if (followToday && previousRange != _range) await _load();
    } catch (error) {
      if (_current && token == _request) {
        setState(() {
          _error = error is ApiException
              ? error.message
              : 'The calendar could not be loaded.';
          _loading = false;
        });
      }
    }
  }

  void _move(int step) {
    setState(
      () => _day = switch (_view) {
        _View.day => _offset(_day, step),
        _View.week => _offset(_day, step * 7),
        _View.month => _month(_day, step),
      },
    );
    unawaited(_load());
  }

  void _changeView(_View view) {
    if (_view == view) return;
    setState(() => _view = view);
    unawaited(_load());
  }

  Widget _card(Widget child, {bool clip = false}) => Container(
    decoration: BoxDecoration(
      color: _surface,
      border: Border.all(color: _edge),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(
          color: Color(0x08243551),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ],
    ),
    clipBehavior: clip ? Clip.antiAlias : Clip.none,
    child: child,
  );

  TextStyle _body([Color? color]) =>
      AppType.caption.style(context, color: color ?? _muted);
  TextStyle _small([Color? color]) =>
      TextStyle(fontSize: 11, height: 1.4, color: color ?? _muted);

  (Color, Color) _statusColors(CalendarStatus status) {
    final (ink, fill) = switch (status) {
      CalendarStatus.inProgress => (
        const Color(0xFF096956),
        const Color(0xFFE6F6EE),
      ),
      CalendarStatus.requested => (
        const Color(0xFF624298),
        const Color(0xFFF1EAFA),
      ),
      CalendarStatus.completed || CalendarStatus.canceled => (
        const Color(0xFF52617B),
        const Color(0xFFEDF1F6),
      ),
      _ => (const Color(0xFF244FCF), const Color(0xFFEDF3FF)),
    };
    return (context.themeForeground(ink), context.themeSurface(fill));
  }

  Widget _chip(String text, {CalendarStatus status = CalendarStatus.booked}) {
    final (ink, fill) = _statusColors(status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        child: Text(
          text,
          style: _small(
            ink,
          ).copyWith(fontWeight: FontWeight.w600, height: 1.25),
        ),
      ),
    );
  }

  Widget _select<T>({
    required String label,
    required T value,
    required Map<T, String> choices,
    required ValueChanged<T> changed,
    bool enabled = true,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: _body(_ink).copyWith(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 5),
      DecoratedBox(
        decoration: BoxDecoration(
          color: _surface,
          border: Border.all(color: _edge),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isExpanded: true,
              itemHeight: null,
              dropdownColor: _surface,
              style: _body(_ink).copyWith(fontWeight: FontWeight.w500),
              items: [
                for (final entry in choices.entries)
                  DropdownMenuItem<T>(
                    value: entry.key,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 40),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          entry.value,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
              ],
              onChanged: !_current || !enabled
                  ? null
                  : (value) {
                      if (value != null) changed(value);
                    },
            ),
          ),
        ),
      ),
    ],
  );

  Widget _filters() {
    final job = _select(
      label: 'Job',
      value: _job ?? '',
      enabled: !_loadingJobs,
      choices: {'': 'All jobs', for (final job in _jobs) job.id: job.title},
      changed: (id) {
        setState(() => _job = id.isEmpty ? null : id);
        unawaited(_load());
      },
    );
    final status = _select(
      label: 'Status',
      value: _status,
      choices: {
        for (final status in CalendarStatus.values) status: status.label,
      },
      changed: (status) {
        setState(() => _status = status);
        unawaited(_load());
      },
    );
    final zone = _select(
      label: 'Time zone',
      value: _zone,
      choices: _zones,
      changed: (zone) {
        setState(() => _zone = zone);
        unawaited(_load());
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_compact) ...[
          job,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: status),
              const SizedBox(width: 8),
              Expanded(child: zone),
            ],
          ),
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                flex: 3,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: job,
                ),
              ),
              const SizedBox(width: 13),
              Flexible(
                flex: 2,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 164),
                  child: status,
                ),
              ),
              const Spacer(),
              Flexible(
                flex: 2,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 226),
                    child: zone,
                  ),
                ),
              ),
            ],
          ),
        if (_jobsError case final message?)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _current ? _loadJobs : null,
              child: Text('$message Retry'),
            ),
          ),
      ],
    );
  }

  Widget _control(String label, VoidCallback? press, {IconData? icon}) {
    final button = OutlinedButton(
      onPressed: press,
      style: OutlinedButton.styleFrom(
        foregroundColor: _muted,
        backgroundColor: _surface,
        side: BorderSide(color: _edge),
        minimumSize: const Size(34, 34),
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 9 : 5),
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      child: icon == null
          ? Text(
              label,
              style: _small(_ink).copyWith(fontWeight: FontWeight.w600),
            )
          : Icon(icon, size: 17),
    );
    return icon == null ? button : Tooltip(message: label, child: button);
  }

  Widget _viewPicker() => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: _subtle,
      border: Border.all(color: _edge),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final view in _View.values)
          Semantics(
            selected: _view == view,
            child: OutlinedButton(
              onPressed: _current ? () => _changeView(view) : null,
              style: OutlinedButton.styleFrom(
                backgroundColor: _view == view ? _surface : Colors.transparent,
                foregroundColor: _view == view ? _accent : _muted,
                side: BorderSide(
                  color: _view == view
                      ? _accent.withValues(alpha: .35)
                      : Colors.transparent,
                ),
                padding: EdgeInsets.symmetric(horizontal: _compact ? 6 : 12),
                minimumSize: const Size(0, 33),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                view.label,
                style: TextStyle(
                  fontSize: _compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _toolbar(int count) {
    final range = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 37,
          height: 37,
          decoration: BoxDecoration(
            color: _tint,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(Icons.calendar_month_outlined, size: 20, color: _accent),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _title,
                key: const Key('calendar-range'),
                style: AppType.h2.style(context, color: _ink),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  _loading ? 'Loading interviews…' : _count(count),
                  style: _body(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final controls = Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _viewPicker(),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _control(
              'Today',
              !_current
                  ? null
                  : () {
                      setState(() => _day = _today);
                      unawaited(_load(followToday: true));
                    },
            ),
            const SizedBox(width: 4),
            _control(
              'Previous ${_view.period}',
              !_current ? null : () => _move(-1),
              icon: Icons.chevron_left,
            ),
            const SizedBox(width: 4),
            _control(
              'Next ${_view.period}',
              !_current ? null : () => _move(1),
              icon: Icons.chevron_right,
            ),
          ],
        ),
      ],
    );
    return _card(
      Padding(
        padding: EdgeInsets.all(_compact ? 10 : 15),
        child: LayoutBuilder(
          builder: (context, bounds) => bounds.maxWidth < 670
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [range, const SizedBox(height: 8), controls],
                )
              : Row(
                  children: [
                    Expanded(child: range),
                    const SizedBox(width: 10),
                    controls,
                  ],
                ),
        ),
      ),
    );
  }

  Widget _appointment(
    CalendarInterview item, {
    bool week = false,
    bool agenda = false,
  }) {
    final time = Text(
      item.time,
      style: _body(_accent).copyWith(fontWeight: FontWeight.w700),
    );
    final name = Text(
      item.candidate,
      style: TextStyle(
        color: _ink,
        fontSize: week || agenda ? 12 : 14,
        fontWeight: FontWeight.w700,
      ),
    );
    final job = Text(item.job, style: week || agenda ? _small() : _body());
    final status = _chip(item.status.label, status: item.status);
    final compact = _compact || agenda;
    final stacked = week && !_compact;
    final content = stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              time,
              const SizedBox(height: 4),
              name,
              job,
              const SizedBox(height: 5),
              status,
            ],
          )
        : Row(
            children: [
              SizedBox(width: compact ? 55 : 100, child: time),
              Expanded(
                flex: 5,
                child: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [name, job],
                      )
                    : name,
              ),
              if (!compact) Expanded(flex: 4, child: job),
              if (compact)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 104),
                  child: status,
                )
              else
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: status,
                  ),
                ),
              const SizedBox(width: 6),
              if (!week && !agenda)
                Icon(Icons.chevron_right, size: 16, color: _muted),
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: week || agenda
            ? Border.all(color: _edge)
            : Border(top: BorderSide(color: _edge)),
        borderRadius: week || agenda ? BorderRadius.circular(8) : null,
      ),
      child: InkWell(
        onTap: () => _openInterview(item),
        borderRadius: week || agenda ? BorderRadius.circular(8) : null,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: week || agenda ? 8 : 16,
            vertical: week || agenda
                ? 8
                : _compact
                ? 13
                : 24,
          ),
          child: content,
        ),
      ),
    );
  }

  Widget _blank(String message) => Padding(
    padding: const EdgeInsets.all(15),
    child: Text(message, style: _body()),
  );

  Widget _dayView(List<CalendarInterview> rows) => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_compact)
          ColoredBox(
            color: _subtle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 100,
                    child: Text('Start time', style: _small()),
                  ),
                  Expanded(flex: 5, child: Text('Candidate', style: _small())),
                  Expanded(flex: 4, child: Text('Job', style: _small())),
                  Expanded(flex: 3, child: Text('Status', style: _small())),
                  const SizedBox(width: 22),
                ],
              ),
            ),
          ),
        if (rows.isEmpty)
          _blank('No interviews match the selected date and filters.'),
        for (final row in rows) _appointment(row),
      ],
    ),
    clip: true,
  );

  Widget _weekView(
    Map<DateTime, List<CalendarInterview>> byDate,
  ) => LayoutBuilder(
    builder: (context, bounds) {
      final columns = _compact
          ? 1
          : bounds.maxWidth >= 900
          ? 7
          : 4;
      final start = _monday(_day);
      final cards = List.generate(7, (index) {
        final day = _offset(start, index);
        final rows = byDate[day] ?? const <CalendarInterview>[];
        return _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                color: day == _day ? _tint : _subtle,
                child: InkWell(
                  onTap: () {
                    setState(() {
                      _day = day;
                      _view = _View.day;
                    });
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    unawaited(_load());
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        Expanded(
                          child: _compact
                              ? Text(
                                  '${_shortDays[index]} ${day.day} ${_shortMonth(day)}',
                                  style: AppType.h4.style(context, color: _ink),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(_shortDays[index], style: _small()),
                                    Text(
                                      '${day.day} ${_shortMonth(day)}',
                                      style: AppType.h4.style(
                                        context,
                                        color: _ink,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        _chip('${rows.length}'),
                      ],
                    ),
                  ),
                ),
              ),
              Divider(height: 1, color: _edge),
              if (rows.isEmpty) _blank('No interviews'),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.fromLTRB(7, 7, 7, 0),
                  child: _appointment(row, week: true),
                ),
              const SizedBox(height: 7),
            ],
          ),
          clip: true,
        );
      });
      if (columns == 1) {
        return Column(
          children: [
            for (final card in cards)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: card),
          ],
        );
      }
      return Column(
        children: [
          for (var start = 0; start < cards.length; start += columns)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var index = 0; index < columns; index++) ...[
                      if (index > 0) const SizedBox(width: 8),
                      Expanded(
                        child: start + index < cards.length
                            ? ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: columns == 7 ? 345 : 210,
                                ),
                                child: cards[start + index],
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _monthCell(DateTime date, List<CalendarInterview> rows) {
    final selected = _day == date;
    return Semantics(
      selected: selected,
      button: true,
      label: '${_fullDay(date)}, ${_count(rows.length)}',
      excludeSemantics: true,
      child: Material(
        color: selected
            ? _tint
            : date.month != _day.month
            ? _subtle
            : _surface,
        child: InkWell(
          onTap: () {
            final outside = date.month != _day.month;
            setState(() => _day = date);
            if (outside) unawaited(_load());
          },
          child: Container(
            height: _compact ? 44 : 82,
            padding: EdgeInsets.all(_compact ? 4 : 7),
            decoration: selected
                ? BoxDecoration(
                    border: Border.all(color: _accent.withValues(alpha: .4)),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: _compact ? 18 : 23,
                      height: _compact ? 18 : 23,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected
                            ? const Color(0xFF2851CC)
                            : date == _today
                            ? _tint
                            : Colors.transparent,
                      ),
                      child: Text(
                        '${date.day}',
                        style: _small(
                          selected
                              ? Colors.white
                              : date.month == _day.month
                              ? _ink
                              : _muted,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const Spacer(),
                    if (rows.isNotEmpty) _chip('${rows.length}'),
                  ],
                ),
                if (!_compact && rows.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Builder(
                    builder: (context) {
                      final first = rows.first;
                      final (ink, fill) = _statusColors(first.status);
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          color: fill,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            '${first.time} ${first.candidate}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _small(ink).copyWith(fontSize: 10),
                          ),
                        ),
                      );
                    },
                  ),
                  if (rows.length > 1)
                    Text('+${rows.length - 1} more', style: _small()),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _monthView(Map<DateTime, List<CalendarInterview>> byDate) {
    final (start, end) = _range;
    final visibleDays = end.difference(start).inDays;
    final agenda = byDate[_day] ?? const <CalendarInterview>[];
    final month = _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: _subtle,
            child: Row(
              children: [
                for (final name in _shortDays)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: _compact ? 2 : 10,
                        vertical: 8,
                      ),
                      child: Text(
                        name,
                        textAlign: _compact
                            ? TextAlign.center
                            : TextAlign.start,
                        style: _small().copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Table(
            border: TableBorder(
              horizontalInside: BorderSide(color: _edge),
              verticalInside: BorderSide(color: _edge),
              top: BorderSide(color: _edge),
            ),
            children: [
              for (var row = 0; row < visibleDays; row += 7)
                TableRow(
                  children: [
                    for (var day = row; day < row + 7; day++)
                      _monthCell(
                        _offset(start, day),
                        byDate[_offset(start, day)] ?? const [],
                      ),
                  ],
                ),
            ],
          ),
          if (!_compact) ...[
            Divider(height: 1, color: _edge),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Wrap(
                spacing: 14,
                runSpacing: 5,
                children: [
                  for (final status in [
                    CalendarStatus.booked,
                    CalendarStatus.inProgress,
                    CalendarStatus.completed,
                    CalendarStatus.requested,
                  ])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.circle,
                          color: _statusColors(status).$1,
                          size: 7,
                        ),
                        const SizedBox(width: 5),
                        Text(status.label, style: _small()),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
      clip: true,
    );
    final side = _card(
      Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Day agenda',
                    style: AppType.h2.style(context, color: _ink),
                  ),
                ),
                _chip(_count(agenda.length)),
              ],
            ),
            Text(_fullDay(_day), style: _body()),
            const SizedBox(height: 12),
            if (agenda.isEmpty)
              _blank('No interviews match the selected date and filters.'),
            for (final event in agenda)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _appointment(event, agenda: true),
              ),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, bounds) => bounds.maxWidth < 800
          ? Column(children: [month, const SizedBox(height: 12), side])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: month),
                const SizedBox(width: 16),
                SizedBox(
                  width: math.min(386, math.max(295, bounds.maxWidth * .32)),
                  child: side,
                ),
              ],
            ),
    );
  }

  Future<void> _openInterview(CalendarInterview interview) async {
    final action = await showDialog<_CalendarAction>(
      context: context,
      builder: (context) => _InterviewCalendarDialog(
        interview: interview,
        date: _fullDay(interview.day),
      ),
    );
    if (!mounted || !_current || action == null) return;
    if (action.openApplication) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ApplicationScreeningScreen(
            applicationId: interview.applicationId,
          ),
        ),
      );
      if (_current) await _load(keepRows: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await RecruiterCalendarService.change(
        interview,
        cancel: action.cancel,
        message: action.message,
      );
      if (!mounted || !_current) return;
      if (action.cancel) RecruiterCreditScope.refresh(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action.cancel ? 'Interview canceled.' : 'Reschedule request sent.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted || !_current) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is ApiException
                ? error.message
                : 'Could not update the interview.',
          ),
        ),
      );
    } finally {
      if (_current) {
        setState(() => _saving = false);
        await _load(keepRows: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final byDate = <DateTime, List<CalendarInterview>>{};
    for (final item in _interviews) {
      (byDate[item.day] ??= []).add(item);
    }
    final count = _view == _View.month
        ? _interviews.where((item) => item.day.month == _day.month).length
        : _interviews.length;
    return Column(
      children: [
        const RecruiterTopBar(
          pageTitle: 'Interview calendar',
          mobileTitle: 'Calendar',
          breadcrumbSegments: ['Interviews', 'Interview calendar'],
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await Future.wait([_load(keepRows: true), _loadJobs()]);
            },
            child: SingleChildScrollView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                _compact ? 16 : 32,
                _compact ? 23 : 31,
                _compact ? 16 : 32,
                30,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Interview calendar',
                      style: AppType.h1.style(
                        context,
                        color: _ink,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'See when candidates have booked interviews across your jobs.',
                    style: context.secondaryBody,
                  ),
                  const SizedBox(height: 21),
                  _filters(),
                  const SizedBox(height: 18),
                  _toolbar(count),
                  const SizedBox(height: 14),
                  if (_loading || _saving)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(),
                    ),
                  if (_error case final error?)
                    _card(
                      Padding(
                        padding: const EdgeInsets.all(13),
                        child: Row(
                          children: [
                            Expanded(child: Text(error)),
                            TextButton(
                              onPressed: !_current ? null : () => _load(),
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (!_loading || _interviews.isNotEmpty)
                    AbsorbPointer(
                      absorbing: _saving,
                      child: switch (_view) {
                        _View.day => _dayView(byDate[_day] ?? const []),
                        _View.week => _weekView(byDate),
                        _View.month => _monthView(byDate),
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CalendarAction {
  const _CalendarAction.application()
    : openApplication = true,
      cancel = false,
      message = '';
  const _CalendarAction.change({required this.cancel, required this.message})
    : openApplication = false;
  final bool openApplication, cancel;
  final String message;
}

class _InterviewCalendarDialog extends StatefulWidget {
  const _InterviewCalendarDialog({required this.interview, required this.date});
  final CalendarInterview interview;
  final String date;

  @override
  State<_InterviewCalendarDialog> createState() =>
      _InterviewCalendarDialogState();
}

class _InterviewCalendarDialogState extends State<_InterviewCalendarDialog> {
  final _message = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool? _cancel;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final interview = widget.interview;
    final cancel = _cancel;
    return AlertDialog(
      title: Text(
        cancel == null
            ? 'Interview details'
            : cancel
            ? 'Cancel interview'
            : 'Request reschedule',
      ),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(interview.candidate, style: AppType.h3.style(context)),
                Text(interview.job),
                const SizedBox(height: 10),
                Text('${widget.date} · ${interview.time}'),
                Text(interview.status.label),
                if (cancel == null &&
                    interview.status == CalendarStatus.requested) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'The original appointment stays on the calendar until the candidate confirms a replacement.',
                  ),
                ],
                if (cancel != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    cancel
                        ? 'The interview will leave the active calendar and the candidate will be notified.'
                        : 'The candidate chooses a new start. The original appointment stays booked until they confirm.',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _message,
                    maxLength: 500,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      labelText: cancel ? 'Reason' : 'Message to candidate',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Enter a message for the candidate.'
                        : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (cancel == null) ...[
          if (interview.canCancel)
            TextButton(
              onPressed: () => setState(() => _cancel = true),
              child: const Text('Cancel interview'),
            ),
          if (interview.canRequestReschedule)
            OutlinedButton(
              onPressed: () => setState(() => _cancel = false),
              child: const Text('Request reschedule'),
            ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, const _CalendarAction.application()),
            child: const Text('Open application'),
          ),
        ] else ...[
          TextButton(
            onPressed: () => setState(() => _cancel = null),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  _CalendarAction.change(
                    cancel: cancel,
                    message: _message.text.trim(),
                  ),
                );
              }
            },
            style: cancel
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError,
                  )
                : null,
            child: Text(cancel ? 'Cancel interview' : 'Send request'),
          ),
        ],
      ],
    );
  }
}
