part of 'candidate_interview_booking_screen.dart';

mixin _BookingFlow
    on
        State<CandidateInterviewBookingScreen>,
        WidgetsBindingObserver,
        RouteAware {
  final _session = SessionScope.generation;
  DateTime get _today => _dateOnly(_inZone(DateTime.now()));
  bool _utc = false;
  bool _availabilityReady = false;
  bool _wasBackgrounded = false;
  bool _emptyProfileLoaded = false;
  bool _noCandidateActivity = false;
  Interview? _scheduledInterview;
  ModalRoute<dynamic>? _route;
  List<InterviewBooking> _invitations = [];
  InterviewBooking? _booking;
  String? _selectedId, _error;
  late DateTime _week = _today;
  DateTime? _day, _choice;
  DateTime? _customDate;
  TimeOfDay? _customTime;
  bool _loading = true, _saving = false;
  bool _custom = false, _showAll = false;
  int _loadVersion = 0;
  ForegroundPoller<List<InterviewBooking>>? _approvalPoller;

  bool get _current => mounted && _session == SessionScope.generation;
  bool get _blocked => _loading || _saving;

  DateTime? _lastBookingDay(InterviewBooking? booking) {
    final jobDate = booking?.jobDeadline;
    final cutoff = booking?.bookingDeadline;
    final jobDay = jobDate == null ? null : _dateOnly(jobDate);
    if (cutoff == null) return jobDay;
    final lastDayBeforeCutoff = _dateOnly(
      _inZone(cutoff.subtract(const Duration(seconds: 1))),
    );
    if (jobDay == null || lastDayBeforeCutoff.isBefore(jobDay)) {
      return lastDayBeforeCutoff;
    }
    return jobDay;
  }

  bool get _bookingWindowClosed {
    final lastDay = _lastBookingDay(_booking);
    final cutoff = _booking?.bookingDeadline;
    return (lastDay != null && lastDay.isBefore(_today)) ||
        (cutoff != null && !cutoff.isAfter(DateTime.now()));
  }

  bool _withinBookingWindow(DateTime time, InterviewBooking? booking) {
    final cutoff = booking?.bookingDeadline;
    final lastDay = _lastBookingDay(booking);
    return (cutoff == null || time.isBefore(cutoff)) &&
        (lastDay == null || !_dateOnly(_inZone(time)).isAfter(lastDay));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SessionScope.invalidations.addListener(_invalidate);
    ProfileService.currentProfileNotifier.addListener(_profileChanged);
    _loadInvitations();
  }

  @override
  void dispose() {
    _approvalPoller?.dispose();
    interviewMediaRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    ProfileService.currentProfileNotifier.removeListener(_profileChanged);
    SessionScope.invalidations.removeListener(_invalidate);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    interviewMediaRouteObserver.unsubscribe(this);
    _route = route;
    if (route != null) interviewMediaRouteObserver.subscribe(this, route);
  }

  @override
  void didPopNext() => unawaited(_refresh());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      if (_route?.isCurrent != false) unawaited(_refresh());
    }
  }

  void _profileChanged() {
    if (_current && _booking == null) setState(() {});
  }

  Future<void> _refresh() async {
    if (!_current || _blocked) return;
    await _loadInvitations(preferredId: _selectedId, refreshProfile: true);
  }

  void _invalidate() {
    if (!mounted) return;
    setState(() {
      _invitations = [];
      _booking = null;
      _selectedId = null;
      _scheduledInterview = null;
      _emptyProfileLoaded = false;
      _noCandidateActivity = false;
      _saving = false;
      _choice = null;
      _loading = false;
      _error = 'Your account session changed. Reopen interview booking.';
    });
  }

  DateTime _inZone(DateTime instant) =>
      _utc ? instant.toUtc() : instant.toLocal();

  DateTime _calendarDate(
    int year,
    int month,
    int day, [
    int hour = 0,
    int minute = 0,
  ]) => _utc
      ? DateTime.utc(year, month, day, hour, minute)
      : DateTime(year, month, day, hour, minute);

  DateTime _dateOnly(DateTime date) =>
      _calendarDate(date.year, date.month, date.day);

  DateTime _plusDays(DateTime date, int count) =>
      _calendarDate(date.year, date.month, date.day + count);

  Future<void> _loadInvitations({
    String? preferredId,
    bool refreshProfile = false,
  }) async {
    if (!_current) return;
    _approvalPoller?.stop();
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
      _choice = null;
    });
    try {
      final rows = await InterviewBookingService.invitations();
      if (!_current || version != _loadVersion) return;
      await _applyInvitations(
        rows,
        version,
        preferredId: preferredId,
        refreshProfile: refreshProfile,
      );
    } catch (error) {
      if (!_current || version != _loadVersion) return;
      setState(() {
        _error = _message(error);
        _availabilityReady = false;
        _loading = false;
      });
    }
  }

  Future<void> _applyInvitations(
    List<InterviewBooking> rows,
    int version, {
    String? preferredId,
    bool refreshProfile = false,
  }) async {
    final selected =
        rows.where((row) => row.id == preferredId).firstOrNull ??
        rows
            .where((row) => row.applicationId == widget.applicationId)
            .firstOrNull ??
        rows.where((row) => row.canChooseTime).firstOrNull ??
        rows
            .where(
              (row) => const {
                'SCHEDULED',
                'LIVE',
              }.contains(row.interview?['status']),
            )
            .firstOrNull ??
        rows.firstOrNull;
    setState(() {
      _invitations = rows;
      _scheduledInterview = null;
      _noCandidateActivity = false;
    });
    if (selected != null) {
      await _selectInvitation(selected);
      return;
    }
    setState(() {
      _booking = null;
      _selectedId = null;
    });

    // Directly scheduled interviews may have no self-booking invitation.
    try {
      final interviews = await InterviewService.listAll();
      if (!_current || version != _loadVersion) return;
      final now = DateTime.now();
      final upcoming =
          interviews
              .where(
                (interview) =>
                    interview.status == 'LIVE' ||
                    (interview.status == 'SCHEDULED' &&
                        (interview.timingAt?.isAfter(now) ?? false)),
              )
              .toList()
            ..sort((a, b) {
              if (a.status != b.status) return a.status == 'LIVE' ? -1 : 1;
              final aTime = a.timingAt;
              final bTime = b.timingAt;
              return aTime == null
                  ? (bTime == null ? 0 : 1)
                  : bTime == null
                  ? -1
                  : aTime.compareTo(bTime);
            });
      if (upcoming.isEmpty) {
        await _loadEmptyProfile(version, forceRefresh: refreshProfile);
        if (!_current || version != _loadVersion) return;
        if (interviews.isEmpty) await _checkCandidateActivity(version);
        if (!_current || version != _loadVersion) return;
      }
      setState(() {
        _scheduledInterview =
            upcoming
                .where((item) => item.applicationId == widget.applicationId)
                .firstOrNull ??
            upcoming.firstOrNull;
        _loading = false;
      });
    } catch (error) {
      if (!_current || version != _loadVersion) return;
      setState(() {
        _error = 'Unable to check your scheduled interviews. Try again.';
        _loading = false;
      });
    }
    if (_current && version == _loadVersion) _waitForApproval();
  }

  Future<void> _loadEmptyProfile(
    int version, {
    required bool forceRefresh,
  }) async {
    if (!forceRefresh && ProfileService.currentProfileNotifier.value != null) {
      return;
    }
    try {
      await ProfileService.getCandidateProfile(
        forceRefresh: forceRefresh,
        allowCachedOnError: false,
      );
      if (!_current || version != _loadVersion) return;
      setState(() => _emptyProfileLoaded = true);
    } catch (_) {
      // Invitation and interview states can still render without profile data.
    }
  }

  Future<void> _checkCandidateActivity(int version) async {
    final profile = ProfileService.currentProfileNotifier.value;
    final completion = profile?.completionPercentage;
    final incomplete = completion != null && completion < 100;
    if (!incomplete && !(profile == null && _emptyProfileLoaded)) return;
    try {
      final applications = await ApplicationService.listApplications(
        pageSize: 1,
      );
      if (!_current ||
          version != _loadVersion ||
          applications.count > 0 ||
          applications.results.isNotEmpty) {
        return;
      }
      final resumes = await ResumeService.listResumes();
      if (!_current || version != _loadVersion) return;
      setState(() => _noCandidateActivity = resumes.isEmpty);
    } catch (_) {
      // Unknown profile history uses the general booking empty state.
    }
  }

  void _waitForApproval() {
    _approvalPoller ??= ForegroundPoller<List<InterviewBooking>>(
      read: (token) => InterviewBookingService.invitations(cancelToken: token),
      isPending: (rows) => rows.isEmpty,
      isVisible: () => _current && ModalRoute.of(context)?.isCurrent == true,
      onData: (rows) {
        if (rows.isNotEmpty && !_blocked) {
          unawaited(_applyInvitations(rows, ++_loadVersion));
        }
      },
      onStopped: (_) {},
    );
    _approvalPoller!.start();
  }

  Future<void> _selectInvitation(InterviewBooking row) async {
    if (!_current) return;
    setState(() {
      _selectedId = row.id;
      _booking = row;
      _error = null;
      _week = _today;
      _custom = _showAll = false;
      _customDate = null;
      _customTime = null;
      _choice = null;
    });
    if (row.canChooseTime) {
      await _loadWeek(_today);
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _loadWeek(DateTime date, {bool preserveError = false}) async {
    final id = _selectedId;
    if (!_current || id == null) return;
    final version = ++_loadVersion;
    setState(() {
      _week = date;
      _day = date;
      _availabilityReady = false;
      _loading = true;
      _showAll = false;
      _choice = null;
      if (!preserveError) _error = null;
    });
    try {
      final booking = await InterviewBookingService.availability(
        id,
        date,
        _plusDays(date, 7),
      );
      if (!_current || version != _loadVersion) return;
      setState(() {
        _booking = booking;
        final first = booking.starts
            .where((time) => _withinBookingWindow(time, booking))
            .firstOrNull;
        _day = first == null ? date : _dateOnly(_inZone(first));
        final customDate = _customDate;
        final closingDay = _lastBookingDay(booking);
        if (customDate != null &&
            closingDay != null &&
            customDate.isAfter(closingDay)) {
          _customDate = null;
          _customTime = null;
        }
        _availabilityReady = true;
        _loading = false;
      });
      final lastDay = _lastBookingDay(booking);
      if (lastDay != null && date.isAfter(lastDay) && !_bookingWindowClosed) {
        await _loadWeek(_today, preserveError: preserveError);
      }
    } catch (error) {
      if (!_current || version != _loadVersion) return;
      setState(() {
        if (error is ApiException && error.statusCode == 404) {
          _booking = null;
          _error =
              'This invitation is no longer available. Refresh booking to check for a new invitation.';
        } else {
          _error = _message(error);
        }
        _loading = false;
      });
    }
  }

  String _message(Object error) => error is ApiException
      ? error.message
      : 'Interview booking is unavailable. Try again.';

  Future<void> _pickCustom({required bool date}) async {
    if (!_current || _blocked || _bookingWindowClosed) return;
    if (date) {
      final today = _today;
      final lastDate =
          _lastBookingDay(_booking) ?? _calendarDate(today.year + 10, 1, 1);
      final existing = _customDate;
      final picked = await showDatePicker(
        context: context,
        firstDate: today,
        lastDate: lastDate,
        initialDate:
            existing == null ||
                existing.isBefore(today) ||
                existing.isAfter(lastDate)
            ? today
            : existing,
      );
      if (!_current || picked == null) return;
      setState(() => _customDate = _dateOnly(picked));
    } else {
      final picked = await showTimePicker(
        context: context,
        initialTime:
            _customTime ?? TimeOfDay.fromDateTime(_inZone(DateTime.now())),
        initialEntryMode: TimePickerEntryMode.input,
      );
      if (!_current || picked == null) return;
      setState(() => _customTime = picked);
    }
    _selectCustomTime();
  }

  void _selectCustomTime() {
    final date = _customDate;
    final time = _customTime;
    if (date == null || time == null) return;
    final value = _calendarDate(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      _choice = null;
      if (value.hour != time.hour || value.minute != time.minute) {
        _error =
            'That time does not exist in your local time zone. Choose another time.';
      } else if (!value.isAfter(DateTime.now())) {
        _error = 'Choose a start time in the future.';
      } else if (!_withinBookingWindow(value, _booking)) {
        _error = 'Choose an interview start on or before the job closing date.';
      } else {
        _choice = value;
        _error = null;
      }
    });
  }

  Future<void> _confirm() async {
    final id = _selectedId;
    final time = _choice;
    if (!_current ||
        _blocked ||
        time == null ||
        id == null ||
        !_availabilityReady) {
      return;
    }
    if (!time.isAfter(DateTime.now())) {
      setState(() {
        _choice = null;
        _error = 'Choose a start time in the future.';
      });
      if (!_custom) await _loadWeek(_week, preserveError: true);
      return;
    }
    if (!_withinBookingWindow(time, _booking)) {
      setState(() {
        _choice = null;
        _error = 'Choose an interview start on or before the job closing date.';
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await InterviewBookingService.confirm(
        id,
        time,
        expectedRevision: _booking?.rebookingRevision,
      );
      if (!_current) return;
      setState(() {
        _booking = result;
        _invitations = [
          for (final invitation in _invitations)
            if (invitation.id == result.id) result else invitation,
        ];
        _choice = null;
      });
    } catch (error) {
      if (!_current) return;
      setState(() => _error = _message(error));
      if (error is ApiException && error.requiresStateRefresh) {
        await _loadWeek(_week, preserveError: true);
      }
    } finally {
      if (_current) setState(() => _saving = false);
    }
  }

  void _setMode(bool custom) {
    if (_custom == custom) return;
    setState(() {
      _custom = custom;
      _choice = null;
    });
    if (custom) _selectCustomTime();
  }

  void _selectStart(DateTime time) => setState(() => _choice = time);

  void _toggleSlotOptions() => setState(() => _showAll = !_showAll);

  void _selectDay(DateTime date) => setState(() {
    _day = date;
    _choice = null;
    _showAll = false;
  });
}
