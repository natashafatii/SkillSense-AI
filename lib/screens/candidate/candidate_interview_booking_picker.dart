part of 'candidate_interview_booking_screen.dart';

extension _BookingTimePicker on _CandidateInterviewBookingScreenState {
  Widget _modeSwitch() {
    Widget segment(String label, bool custom) {
      final selected = _custom == custom;
      return Expanded(
        child: Semantics(
          selected: selected,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 41),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              textStyle: _type(14, 650),
              foregroundColor: selected ? _colors.accent : _colors.muted,
              backgroundColor: selected ? _colors.card : Colors.transparent,
              side: BorderSide(
                color: selected ? _colors.line : Colors.transparent,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _blocked ? null : () => _setMode(custom),
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _colors.subtle,
        border: Border.all(color: _colors.line),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          segment('Available times', false),
          const SizedBox(width: 4),
          segment('Custom time', true),
        ],
      ),
    );
  }

  Widget _option({
    required Widget label,
    required bool selected,
    required ValueChanged<bool>? onSelected,
  }) {
    final radius = BorderRadius.circular(9);
    if (onSelected == null) {
      return Semantics(
        button: true,
        enabled: false,
        selected: selected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _colors.subtle,
            border: Border.all(color: _colors.line),
            borderRadius: radius,
          ),
          child: Padding(padding: const EdgeInsets.all(1), child: label),
        ),
      );
    }
    return ChoiceChip(
      label: SizedBox(width: double.infinity, child: label),
      labelPadding: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      showCheckmark: false,
      selected: selected,
      color: WidgetStatePropertyAll(selected ? _colors.mint : _colors.card),
      side: BorderSide(
        color: selected ? _colors.accent : _colors.line,
        width: selected ? 1.5 : 1,
      ),
      shape: RoundedRectangleBorder(borderRadius: radius),
      onSelected: onSelected,
    );
  }

  List<DateTime> _suggestions(List<DateTime> times) {
    if (times.length <= 2) return times;
    final first = times[((times.length - 1) * .2).floor()];
    final last = times.last;
    final selected = _choice;
    if (selected == null ||
        !times.contains(selected) ||
        selected == first ||
        selected == last) {
      return [first, last];
    }
    return selected.isBefore(first) ? [selected, last] : [first, selected];
  }

  Widget _slotGroups(List<DateTime> starts, DateTime day) {
    final groups = <String, List<DateTime>>{};
    for (final time in starts) {
      final label = time.hour < 12
          ? 'Morning'
          : time.hour < 18
          ? 'Afternoon'
          : 'Evening';
      (groups[label] ??= []).add(time);
    }
    final suggested = groups.map(
      (group, times) => MapEntry(group, _suggestions(times)),
    );
    final suggestedCount = suggested.values.fold(
      0,
      (sum, group) => sum + group.length,
    );
    final showToggle = starts.length > suggestedCount;
    final visible = _showAll ? groups : suggested;

    Widget group(String title, List<DateTime> times, double minHeight) =>
        _column([
          Text(title, style: _type(12, 620, color: _colors.muted)),
          for (final time in times) ...[
            const SizedBox(height: 8),
            _option(
              label: Container(
                constraints: BoxConstraints(minHeight: minHeight - 2),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: Text(
                  _timeLabel(time),
                  textAlign: TextAlign.center,
                  style: _type(
                    13,
                    620,
                    tabular: true,
                    color: _choice == time ? _colors.accent : _colors.ink,
                  ),
                ),
              ),
              selected: _choice == time,
              onSelected: _blocked ? null : (_) => _selectStart(time),
            ),
          ],
        ]);

    return _column([
      Row(
        children: [
          Expanded(child: _label(_dateLabel(day))),
          const SizedBox(width: 8),
          Semantics(
            liveRegion: true,
            child: _body(
              _showAll || !showToggle
                  ? '${starts.length} available'
                  : '$suggestedCount suggested',
              color: _colors.muted,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      if (starts.isEmpty)
        _body('Try another date or enter a custom time.')
      else
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
            final gap = constraints.maxWidth < 300 ? 6.0 : 14.0;
            final maxColumns =
                ((constraints.maxWidth + gap) / (80 * scale + gap))
                    .floor()
                    .clamp(1, 3);
            final columns = maxColumns;
            final width =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            return Wrap(
              spacing: gap,
              runSpacing: 12,
              children: [
                for (final entry in visible.entries)
                  SizedBox(
                    width: width,
                    child: group(
                      entry.key,
                      entry.value,
                      constraints.maxWidth < 500 ? 46 : 44,
                    ),
                  ),
              ],
            );
          },
        ),
      if (showToggle) ...[
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: _linkStyle(),
            onPressed: _blocked ? null : _toggleSlotOptions,
            child: Text(_showAll ? 'Show suggested times' : 'Show all times'),
          ),
        ),
      ],
    ]);
  }

  Widget _offeredTimes(InterviewBooking booking, bool narrow) {
    final day = _day ?? _week;
    final now = DateTime.now();
    final futureStarts = _availabilityReady
        ? booking.starts
              .where(
                (time) =>
                    time.isAfter(now) && _withinBookingWindow(time, booking),
              )
              .map(_inZone)
              .toList()
        : const <DateTime>[];
    final starts = futureStarts
        .where((time) => DateUtils.isSameDay(time, day))
        .toList();
    final closingDay = _lastBookingDay(booking);
    final nextWeek = _plusDays(_week, 7);
    final dates = List.generate(7, (index) => _plusDays(_week, index))
        .takeWhile((date) => closingDay == null || !date.isAfter(closingDay))
        .toList();
    final availableDates = futureStarts.map(_dateOnly).toSet();

    Widget weekArrow(String tooltip, IconData icon, VoidCallback? action) =>
        IconButton.outlined(
          tooltip: tooltip,
          icon: Icon(icon, size: 18),
          style: IconButton.styleFrom(
            minimumSize: const Size(35, 35),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: _colors.ink,
            disabledForegroundColor: _colors.muted.withValues(alpha: .6),
            backgroundColor: _colors.card,
            side: BorderSide(color: _colors.line),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          onPressed: action,
        );

    Widget dateTile(DateTime date) {
      final selected = DateUtils.isSameDay(date, day);
      final available = availableDates.contains(date);
      final weekday = Localizations.localeOf(context).languageCode == 'en'
          ? const [
              'Mon',
              'Tue',
              'Wed',
              'Thu',
              'Fri',
              'Sat',
              'Sun',
            ][date.weekday - 1]
          : _locale.narrowWeekdays[date.weekday % 7];
      return Tooltip(
        message:
            '${_locale.formatFullDate(date)}${available ? '' : ', no suggested starts'}',
        child: _option(
          selected: selected,
          onSelected: _blocked || !available ? null : (_) => _selectDay(date),
          label: Container(
            constraints: BoxConstraints(minHeight: narrow ? 52 : 63),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  weekday,
                  textAlign: TextAlign.center,
                  style: _type(11, 400, color: _colors.muted),
                ),
                const SizedBox(height: 1),
                Text(
                  '${date.day}',
                  style:
                      _type(
                        18,
                        700,
                        color: selected && available
                            ? _colors.accent
                            : available
                            ? _colors.ink
                            : _colors.muted,
                      ).copyWith(
                        decoration: !available && _availabilityReady
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return _column([
      Row(
        children: [
          Expanded(child: _label(_locale.formatMonthYear(_week), size: 15)),
          weekArrow(
            'Previous week',
            Icons.chevron_left,
            _blocked || !_week.isAfter(_today)
                ? null
                : () {
                    final previous = _plusDays(_week, -7);
                    _loadWeek(previous.isBefore(_today) ? _today : previous);
                  },
          ),
          const SizedBox(width: 6),
          weekArrow(
            'Next week',
            Icons.chevron_right,
            _blocked || (closingDay != null && nextWeek.isAfter(closingDay))
                ? null
                : () => _loadWeek(nextWeek),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          final gap = narrow ? 4.0 : 6.0;
          final width = (constraints.maxWidth - 6 * gap) / 7;
          final minWidth = MediaQuery.textScalerOf(context).scale(36);
          if (width < minWidth) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var index = 0; index < dates.length; index++) ...[
                    if (index > 0) SizedBox(width: gap),
                    SizedBox(width: minWidth, child: dateTile(dates[index])),
                  ],
                ],
              ),
            );
          }
          return Row(
            children: [
              for (var index = 0; index < dates.length; index++) ...[
                if (index > 0) SizedBox(width: gap),
                Flexible(
                  child: SizedBox(width: width, child: dateTile(dates[index])),
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 21),
      if (_loading)
        LinearProgressIndicator(
          color: _colors.accent,
          backgroundColor: _colors.mint,
        )
      else if (_availabilityReady)
        _slotGroups(starts, day),
    ]);
  }

  Widget _customPicker() {
    Widget field(
      String label,
      String value,
      IconData icon, {
      required bool date,
    }) => _column([
      _label(label),
      const SizedBox(height: 6),
      OutlinedButton(
        onPressed: _blocked ? null : () => _pickCustom(date: date),
        style: _outlineStyle(size: 13).copyWith(
          foregroundColor: WidgetStatePropertyAll(_colors.ink),
          alignment: AlignmentDirectional.centerStart,
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
        ),
        child: Row(
          children: [
            Expanded(child: Text(value)),
            const SizedBox(width: 5),
            Icon(icon, size: 16, color: _colors.muted),
          ],
        ),
      ),
    ]);

    final dateField = field(
      'Date',
      _customDate == null ? 'Choose date' : _dateLabel(_customDate!),
      Icons.calendar_today_outlined,
      date: true,
    );
    final timeField = field(
      'Start time',
      _customTime?.format(context) ?? 'Choose start time',
      Icons.schedule,
      date: false,
    );
    return _column([
      _label('Enter your preferred date and time', size: 15),
      const SizedBox(height: 12),
      _body(
        'You can choose any future minute. We’ll check availability when you confirm.',
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(240)) {
            return _column([dateField, const SizedBox(height: 12), timeField]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: dateField),
              const SizedBox(width: 12),
              Expanded(child: timeField),
            ],
          );
        },
      ),
    ]);
  }
}
