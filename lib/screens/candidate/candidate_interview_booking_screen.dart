import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/interview.dart';
import '../../services/api_exception.dart';
import '../../services/application_service.dart';
import '../../services/foreground_poller.dart';
import '../../services/interview_booking_service.dart';
import '../../services/interview_service.dart';
import '../../services/media/interview_media_route_observer.dart';
import '../../services/profile_service.dart';
import '../../services/resume_service.dart';
import '../../services/session_scope.dart';
import '../../widgets/candidate_scaffold.dart';
import '../../widgets/recruiter_top_bar.dart';

part 'candidate_interview_booking_flow.dart';
part 'candidate_interview_booking_picker.dart';

class CandidateInterviewBookingScreen extends StatefulWidget {
  const CandidateInterviewBookingScreen({super.key, this.applicationId});

  final String? applicationId;
  static const route = '/candidate/interview-booking';

  @override
  State<CandidateInterviewBookingScreen> createState() =>
      _CandidateInterviewBookingScreenState();
}

class _CandidateInterviewBookingScreenState
    extends State<CandidateInterviewBookingScreen>
    with WidgetsBindingObserver, RouteAware, _BookingFlow {
  MaterialLocalizations get _locale => MaterialLocalizations.of(context);
  String _dateLabel(DateTime date) => _locale.formatMediumDate(date);
  String _timeLabel(DateTime date) =>
      TimeOfDay.fromDateTime(date).format(context);
  String _dateAndTime(DateTime instant) {
    final date = _inZone(instant);
    return '${_dateLabel(date)} · ${_timeLabel(date)}';
  }

  String _zoneLabel(DateTime date) =>
      _utc ? 'Coordinated Universal Time (UTC)' : _deviceZoneLabel(date);

  String _deviceZoneLabel(DateTime instant) {
    final date = instant.toLocal();
    final offset = date.timeZoneOffset;
    final minutes = offset.inMinutes.abs();
    final hours = (minutes ~/ 60).toString().padLeft(2, '0');
    final remainder = (minutes % 60).toString().padLeft(2, '0');
    final sign = offset.isNegative ? '−' : '+';
    final name = date.timeZoneName;
    final formattedOffset = 'UTC$sign$hours:$remainder';
    return name.isEmpty ? formattedOffset : '$name ($formattedOffset)';
  }

  _BookingColors get _colors =>
      _BookingColors(Theme.of(context).brightness == Brightness.dark);

  Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );

  Widget _card(
    Widget child, {
    EdgeInsetsGeometry? padding,
    bool floating = false,
  }) {
    final colors = _colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(floating ? 12 : 15),
        border: Border.all(color: colors.line),
        boxShadow: colors.dark
            ? null
            : floating
            ? const [
                BoxShadow(
                  color: Color(0x1513203A),
                  blurRadius: 20,
                  offset: Offset(0, 6),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x0813203A),
                  blurRadius: 5,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: child,
    );
  }

  Widget _sectionTitle(String title) => Semantics(
    header: true,
    child: Text(
      title,
      style: _type(20, 650, height: 1.3, spacing: -.4, color: _colors.ink),
    ),
  );

  Widget _body(String text, {double size = 13, Color? color}) =>
      Text(text, style: _type(size, 400, color: color ?? _colors.body));

  Widget _label(String text, {double size = 13}) =>
      Text(text, style: _type(size, 650, color: _colors.ink));

  Widget _statusIcon(IconData icon, {bool warning = false}) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: warning ? _colors.warningSurface : _colors.mint,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(
      icon,
      size: 21,
      color: warning ? _colors.warning : _colors.accent,
    ),
  );

  ButtonStyle _outlineStyle({double size = 14}) => OutlinedButton.styleFrom(
    foregroundColor: _colors.accent,
    backgroundColor: _colors.card,
    disabledForegroundColor: _colors.muted,
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
    side: BorderSide(color: _colors.line),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    textStyle: _type(size, 670),
  );

  ButtonStyle _linkStyle() => TextButton.styleFrom(
    foregroundColor: _colors.accent,
    minimumSize: const Size(44, 36),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: EdgeInsets.zero,
    alignment: AlignmentDirectional.centerStart,
    textStyle: _type(14, 650),
  );

  Widget _confirmButton() => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      backgroundColor: _colors.action,
      foregroundColor: _colors.onAction,
      disabledBackgroundColor: _colors.subtle,
      disabledForegroundColor: _colors.muted,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      side: BorderSide(
        color: _choice == null || _blocked ? _colors.line : _colors.action,
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: _type(14, 670),
    ),
    onPressed: _blocked || _choice == null || !_availabilityReady
        ? null
        : _confirm,
    child: Text(
      _saving ? 'Saving…' : 'Confirm booking',
      textAlign: TextAlign.center,
    ),
  );

  InputDecoration _fieldDecoration() {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color),
    );
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: _colors.card,
      constraints: const BoxConstraints(minHeight: 42),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      border: border(_colors.line),
      enabledBorder: border(_colors.line),
      disabledBorder: border(_colors.line),
      focusedBorder: border(_colors.accent),
    );
  }

  void _setZone(bool utc, InterviewBooking booking) {
    if (_utc == utc || _blocked) return;
    setState(() {
      _utc = utc;
      _week = _today;
      _day = _week;
      _choice = null;
      _customDate = null;
      _customTime = null;
    });
    if (booking.canChooseTime) unawaited(_loadWeek(_week));
  }

  Widget _details(
    InterviewBooking booking, {
    required bool narrow,
    required bool mobile,
  }) {
    final instant = _choice ?? booking.interviewTime ?? _day ?? DateTime.now();
    final company = booking.companyName.trim();
    final summary = booking.canChooseTime ? _choice : booking.interviewTime;
    return _card(
      padding: EdgeInsets.all(narrow ? 16 : 23),
      _column([
        _sectionTitle('Interview details'),
        SizedBox(height: narrow ? 12 : 18),
        Row(
          children: [
            Container(
              width: 39,
              height: 39,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _colors.mint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: company.isEmpty
                  ? Icon(
                      Icons.business_outlined,
                      size: 19,
                      color: _colors.accent,
                    )
                  : Text(
                      company.characters.first.toUpperCase(),
                      style: _type(15, 750, color: _colors.accent),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _column([
                _label('Job'),
                const SizedBox(height: 4),
                Semantics(
                  label: 'Job',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(_selectedId),
                    initialValue: _selectedId,
                    isExpanded: true,
                    decoration: _fieldDecoration(),
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 17,
                    ),
                    dropdownColor: _colors.card,
                    style: _type(14, 650, color: _colors.ink),
                    items: [
                      for (final row in _invitations)
                        DropdownMenuItem(
                          value: row.id,
                          child: Text(
                            row.jobTitle,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (id) {
                            if (id == null || id == _selectedId) return;
                            unawaited(
                              _selectInvitation(
                                _invitations.firstWhere((row) => row.id == id),
                              ),
                            );
                          },
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  children: [
                    if (company.isNotEmpty) ...[
                      _body(company, color: _colors.muted),
                      _body('·', color: _colors.muted),
                    ],
                    _body('Online AI interview', color: _colors.muted),
                  ],
                ),
              ]),
            ),
          ],
        ),
        Divider(height: 33, thickness: 1, color: _colors.line),
        _label('Time zone'),
        const SizedBox(height: 6),
        Semantics(
          label: 'Time zone',
          child: DropdownButtonFormField<bool>(
            initialValue: _utc,
            isExpanded: true,
            decoration: _fieldDecoration(),
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 17),
            dropdownColor: _colors.card,
            style: _type(13, 400, color: _colors.ink),
            items: [
              DropdownMenuItem(
                value: false,
                child: Text(
                  _deviceZoneLabel(instant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const DropdownMenuItem(
                value: true,
                child: Text(
                  'Coordinated Universal Time (UTC)',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            onChanged: _blocked
                ? null
                : (utc) {
                    if (utc != null) _setZone(utc, booking);
                  },
          ),
        ),
        if (!narrow &&
            ((booking.canChooseTime && !_bookingWindowClosed) ||
                summary != null)) ...[
          const SizedBox(height: 14),
          Container(
            constraints: BoxConstraints(minHeight: mobile ? 0 : 72),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _colors.subtle,
              border: Border.all(color: _colors.line),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Semantics(
              liveRegion: true,
              child: _column([
                _label(
                  booking.canChooseTime
                      ? 'Your selected time'
                      : booking.isCanceled
                      ? 'Previous time'
                      : 'Booked time',
                  size: 15,
                ),
                const SizedBox(height: 3),
                _body(
                  summary == null
                      ? 'Choose a date and start time.'
                      : '${_dateAndTime(summary)} · ${_zoneLabel(_inZone(summary))}',
                ),
              ]),
            ),
          ),
        ],
        if (!mobile && booking.canChooseTime && !_bookingWindowClosed) ...[
          const SizedBox(height: 12),
          _confirmButton(),
          const SizedBox(height: 12),
          _body(
            'You’ll return to Skill Sense to join your interview at the booked time.',
          ),
        ],
      ]),
    );
  }

  Widget _invitation(InterviewBooking booking, bool narrow) {
    final reschedule = booking.rescheduleRequested;
    final currentTime = booking.interviewTime;
    final previousStart = booking.previousStart;
    final preferred =
        previousStart != null && _withinBookingWindow(previousStart, booking)
        ? previousStart
        : null;
    final closingDay = booking.jobDeadline ?? _lastBookingDay(booking);
    return _card(
      padding: EdgeInsets.symmetric(
        horizontal: narrow ? 14 : 19,
        vertical: narrow ? 12 : 16,
      ),
      Row(
        children: [
          _statusIcon(
            reschedule ? Icons.event_repeat_outlined : Icons.check_rounded,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: _column([
              _label(
                reschedule
                    ? 'Choose a new interview time'
                    : 'You’re invited to interview',
                size: 15,
              ),
              const SizedBox(height: 3),
              if (reschedule) ...[
                if (currentTime != null)
                  _body('Current booking · ${_dateAndTime(currentTime)}'),
                if (booking.calendarMessage.isNotEmpty)
                  _body(booking.calendarMessage),
                _body(
                  'Your current appointment stays booked until you confirm a new time.',
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: _linkStyle(),
                    onPressed: () => _openLobby(booking.interviewId!),
                    child: const Text('Open current interview lobby'),
                  ),
                ),
              ] else
                _body(
                  'The recruiter has approved your interview. Choose a start time to book it.',
                ),
              if (closingDay != null) ...[
                const SizedBox(height: 3),
                _body('Job closes ${_locale.formatFullDate(closingDay)}.'),
              ],
              if (preferred != null && !_bookingWindowClosed) ...[
                const SizedBox(height: 3),
                _body(
                  'Your previously requested time is awaiting recruiter approval.',
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: _linkStyle(),
                    onPressed: _blocked
                        ? null
                        : () {
                            final time = _inZone(preferred);
                            setState(() {
                              _custom = true;
                              _customDate = _dateOnly(time);
                              _customTime = TimeOfDay.fromDateTime(time);
                            });
                            _selectCustomTime();
                          },
                    child: Text(
                      'Use previously requested time · ${_dateAndTime(preferred)}',
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ],
      ),
    );
  }

  Widget _picker(InterviewBooking booking, bool narrow) => _column([
    _invitation(booking, narrow),
    SizedBox(height: narrow ? 12 : 16),
    _card(
      padding: EdgeInsets.all(narrow ? 16 : 23),
      _column([
        _sectionTitle('Choose a start time'),
        const SizedBox(height: 3),
        if (_bookingWindowClosed) ...[
          _body(
            'Interview booking closed when the job reached its closing date.',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: _linkStyle(),
              onPressed: _blocked ? null : _refresh,
              child: const Text('Refresh booking'),
            ),
          ),
        ] else ...[
          _body(
            'Pick a suggested time or view every available 30-minute start.',
          ),
          const SizedBox(height: 18),
          _modeSwitch(),
          SizedBox(height: narrow ? 16 : 22),
          if (_custom) _customPicker() else _offeredTimes(booking, narrow),
        ],
      ]),
    ),
  ]);

  void _openLobby(String id) => Navigator.of(
    context,
  ).pushNamed('/candidate/interview-lobby', arguments: id);

  Widget _result({
    required IconData icon,
    required String title,
    required String message,
    List<Widget> actions = const [],
    bool warning = false,
  }) => _card(
    padding: const EdgeInsets.all(28),
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 285),
      child: Align(
        alignment: AlignmentDirectional.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statusIcon(icon, warning: warning),
              const SizedBox(height: 14),
              _sectionTitle(title),
              const SizedBox(height: 7),
              if (message.isNotEmpty) _body(message, size: 14),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _interviewResult({
    required String id,
    required String? status,
    required DateTime? time,
    required bool deadline,
    String message = '',
  }) {
    final canceled = status == 'CANCELED';
    final finished = status == 'DONE';
    final ended =
        status == 'SCHEDULED' &&
        deadline &&
        time != null &&
        !time.isAfter(DateTime.now());
    final timing = time == null
        ? ''
        : '${deadline ? 'Start by ' : ''}${_dateAndTime(time)} · ${_zoneLabel(_inZone(time))}';
    return _result(
      icon: switch (status) {
        'CANCELED' => Icons.event_busy_outlined,
        'LIVE' => Icons.sensors_rounded,
        _ => ended ? Icons.schedule : Icons.check_rounded,
      },
      title: switch (status) {
        'CANCELED' => 'Interview canceled',
        'DONE' => 'Interview completed',
        'LIVE' => 'Interview in progress',
        'SCHEDULED' => ended ? 'Interview deadline passed' : 'Interview booked',
        _ => 'Interview details',
      },
      warning: canceled || ended,
      message: [
        if (timing.isNotEmpty) timing,
        if (message.isNotEmpty) message,
        if (status == 'SCHEDULED' && !ended)
          'Open the interview lobby to prepare and join at your scheduled time.',
        if (status == 'LIVE') 'Open the interview lobby to continue.',
      ].join('\n'),
      actions: [
        if (!canceled && !finished)
          OutlinedButton(
            style: _outlineStyle(),
            onPressed: () => _openLobby(id),
            child: const Text('Open interview lobby'),
          ),
        TextButton(
          style: _linkStyle(),
          onPressed: _blocked ? null : _refresh,
          child: const Text('Refresh booking'),
        ),
      ],
    );
  }

  Widget _emptyState() {
    final profile = ProfileService.currentProfileNotifier.value;
    final completion = profile?.completionPercentage;
    final needsProfile =
        _noCandidateActivity &&
        ((profile == null && _emptyProfileLoaded) ||
            (completion != null && completion < 100));
    final complete = completion == 100;
    return _result(
      icon: needsProfile
          ? Icons.person_add_alt_1_outlined
          : complete
          ? Icons.verified_user_outlined
          : Icons.event_available_outlined,
      title: needsProfile
          ? 'Complete your profile'
          : complete
          ? 'Profile complete'
          : 'No interviews ready to book',
      message: needsProfile
          ? 'Add your details so recruiters can learn more about you. Interview invitations appear here when they’re ready to book.'
          : complete
          ? 'Your candidate profile is ready. When a recruiter invites you to book an interview, it will appear here.'
          : 'When a recruiter approves your interview questions, the invitation will appear here.',
      actions: [
        OutlinedButton(
          style: _outlineStyle(),
          onPressed: () => Navigator.of(context).pushNamed(
            needsProfile ? '/candidate/profile' : '/candidate/applications',
          ),
          child: Text(needsProfile ? 'Complete profile' : 'View applications'),
        ),
        TextButton(
          style: _linkStyle(),
          onPressed: _blocked ? null : _refresh,
          child: const Text('Refresh invitations'),
        ),
      ],
    );
  }

  Widget _errorCard(String error) => Semantics(
    liveRegion: true,
    child: _card(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      _column([
        _body(error, color: _colors.warning),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: _linkStyle(),
            onPressed: !_current || _blocked ? null : _refresh,
            child: const Text('Refresh booking'),
          ),
        ),
      ]),
    ),
  );

  Widget _mobileAction() => _card(
    floating: true,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    LayoutBuilder(
      builder: (context, constraints) {
        final summary = Semantics(
          liveRegion: true,
          child: Text(
            _choice == null ? 'Choose a start time' : _dateAndTime(_choice!),
            style: _type(13, 400, color: _colors.muted, tabular: true),
          ),
        );
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(245)) {
          return _column([
            summary,
            const SizedBox(height: 4),
            _confirmButton(),
          ]);
        }
        return Row(
          children: [
            Expanded(child: summary),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 148),
              child: _confirmButton(),
            ),
          ],
        );
      },
    ),
  );

  Widget _panel({required bool mobile, required bool narrow}) {
    final booking = _booking;
    if (booking == null && _loading) {
      return _card(
        padding: const EdgeInsets.all(28),
        Center(
          child: CircularProgressIndicator(
            color: _colors.accent,
            semanticsLabel: 'Loading interview booking',
          ),
        ),
      );
    }
    if (booking == null) {
      final interview = _scheduledInterview;
      if (interview != null) {
        return _interviewResult(
          id: interview.id,
          status: interview.status,
          time: interview.timingAt,
          deadline: interview.isFlexible,
        );
      }
      return _error == null ? _emptyState() : const SizedBox.shrink();
    }
    final content = booking.canChooseTime
        ? _picker(booking, narrow)
        : _interviewResult(
            id: booking.interviewId!,
            status: booking.interview?['status'] as String?,
            time: booking.interviewTime,
            deadline: booking.interview?['deadline_at'] != null,
            message: booking.calendarMessage,
          );
    final details = _details(booking, narrow: narrow, mobile: mobile);
    if (narrow) {
      return _column([details, const SizedBox(height: 12), content]);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final detailsWidth = width < 1010
            ? (width * .34).clamp(245.0, 345.0)
            : (width * .29).clamp(330.0, 445.0);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: content),
            const SizedBox(width: 22),
            SizedBox(width: detailsWidth, child: details),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final mobile = screen.width < CandidateScaffold.mobileBreakpoint;
    final showAction =
        mobile && _booking?.canChooseTime == true && !_bookingWindowClosed;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final dockGap = 96 + bottomInset;
    final colors = _colors;
    final booked =
        _booking != null && !_booking!.canChooseTime ||
        _scheduledInterview != null;
    final intro = booked
        ? 'Review your interview details and open the interview lobby.'
        : _booking?.canChooseTime == true || _loading
        ? 'Choose an available start time or enter one that works for you.'
        : 'Manage your interview invitations and bookings here.';

    return CandidateScaffold(
      currentRoute: CandidateInterviewBookingScreen.route,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colors.gradientStart, colors.gradientEnd],
            stops: colors.dark ? null : const [0, .48],
          ),
        ),
        child: Column(
          children: [
            RecruiterTopBar(
              pageTitle: 'Book interview',
              candidate: true,
              mobileTitleStyle: _type(
                (screen.width * .0425).clamp(15.0, 24.0),
                650,
                color: colors.ink,
              ),
              onBackTap: () {
                final navigator = Navigator.of(context);
                if (navigator.canPop()) {
                  navigator.pop();
                } else {
                  navigator.pushReplacementNamed('/candidate/applications');
                }
              },
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final narrow =
                      constraints.maxWidth <= 650 || textScale > 1.35;
                  final padding = mobile || narrow ? 16.0 : 40.0;
                  final headingSize = mobile
                      ? (screen.width * .05).clamp(26.0, 32.0)
                      : 34.0;
                  final stackedAction =
                      constraints.maxWidth - 62 <
                      MediaQuery.textScalerOf(context).scale(245);
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: RefreshIndicator(
                          color: colors.accent,
                          onRefresh: _refresh,
                          child: SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: EdgeInsets.fromLTRB(
                              padding,
                              32,
                              padding,
                              showAction
                                  ? dockGap +
                                        (stackedAction ? 75 : 53) * textScale +
                                        18
                                  : mobile
                                  ? dockGap + 8
                                  : 32,
                            ),
                            child: _column([
                              Semantics(
                                header: true,
                                child: Text(
                                  'Book your interview',
                                  style: _type(
                                    headingSize,
                                    690,
                                    height: 1.16,
                                    spacing: -headingSize * .035,
                                    color: colors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              _body(intro, size: 14),
                              SizedBox(height: narrow ? 22 : 32),
                              if (_error case final error?) ...[
                                _errorCard(error),
                                const SizedBox(height: 14),
                              ],
                              _panel(mobile: mobile, narrow: narrow),
                            ]),
                          ),
                        ),
                      ),
                      if (showAction)
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: dockGap,
                          child: _mobileAction(),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

TextStyle _type(
  double size,
  double weight, {
  Color? color,
  double height = 1.5,
  double? spacing,
  bool tabular = false,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  fontWeight: FontWeight.w400,
  fontVariations: [FontVariation('wght', weight)],
  height: height,
  letterSpacing: spacing,
  color: color,
  fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
);

class _BookingColors {
  const _BookingColors(this.dark);

  final bool dark;
  Color get card => dark ? const Color(0xFF111A2C) : Colors.white;
  Color get subtle => dark ? const Color(0xFF0D1625) : const Color(0xFFF6F8FB);
  Color get ink => dark ? const Color(0xFFEEF2F9) : const Color(0xFF0F172A);
  Color get body => dark ? const Color(0xFFB4BFD1) : const Color(0xFF46566E);
  Color get muted => dark ? const Color(0xFFA0AEC3) : const Color(0xFF53657D);
  Color get line => dark ? const Color(0xFF293750) : const Color(0xFFDCE4EE);
  Color get accent => dark ? const Color(0xFF61D9BF) : const Color(0xFF087D69);
  Color get action => dark ? const Color(0xFF5AE6C4) : const Color(0xFF087565);
  Color get mint => dark ? const Color(0xFF0F2D29) : const Color(0xFFE1F5EF);
  Color get onAction => dark ? const Color(0xFF071C17) : Colors.white;
  Color get warning => dark ? const Color(0xFFF0B45A) : const Color(0xFF845500);
  Color get warningSurface =>
      dark ? const Color(0xFF33260E) : const Color(0xFFFFF3DC);
  Color get gradientStart =>
      dark ? const Color(0xFF1A2A43) : const Color(0xFFE0EFEB);
  Color get gradientEnd =>
      dark ? const Color(0xFF111827) : const Color(0xFFF8FAFC);
}
