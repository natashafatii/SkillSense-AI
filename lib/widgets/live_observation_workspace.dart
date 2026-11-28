import 'package:flutter/material.dart';

import '../constants/adaptive_colors.dart';
import '../models/interview_analysis_contract.dart';
import '../services/recruiter_observation_controller.dart';
import '../theme/app_typography.dart';
import 'behavioral_signal_summary.dart';
import 'live_monitor_cards.dart';

class LiveObservationWorkspace extends StatefulWidget {
  const LiveObservationWorkspace({
    super.key,
    required this.controller,
    required this.media,
    required this.expanded,
  });

  final RecruiterObservationController controller;
  final Widget media;
  final bool expanded;

  @override
  State<LiveObservationWorkspace> createState() =>
      _LiveObservationWorkspaceState();
}

enum _View { recent, coverage, diagnostics }

class _LiveObservationWorkspaceState extends State<LiveObservationWorkspace> {
  _View _view = _View.recent;
  String? _filter;
  bool _showAll = false;

  RecruiterObservationController get controller => widget.controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final allowed =
          controller.authorized && controller.state != ObserverState.denied;
      final snapshot = allowed ? controller.snapshot : null;
      final report = allowed ? controller.report : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final sideBySide = width >= 700 && !widget.expanded;
              final observationWidth = sideBySide
                  ? ((width - 16) / 2.47).clamp(325.0, width - 16)
                  : width;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  SizedBox(
                    width: sideBySide ? width - observationWidth - 16 : width,
                    child: widget.media,
                  ),
                  SizedBox(
                    width: observationWidth,
                    child: _overview(context, snapshot, report, allowed),
                  ),
                ],
              );
            },
          ),
          if (allowed) ...[
            const SizedBox(height: 16),
            _details(context, snapshot, report),
          ],
        ],
      );
    },
  );

  Widget _overview(
    BuildContext context,
    AnalysisSnapshot? snapshot,
    BehavioralReport? report,
    bool allowed,
  ) {
    final status = controller.state;
    final live = status == ObserverState.live;
    final paused = status == ObserverState.paused;
    final label = switch (status) {
      ObserverState.live => 'Updates live',
      ObserverState.connecting => 'Connecting',
      ObserverState.recovering => 'Reconnecting',
      ObserverState.paused => 'Updates paused',
      ObserverState.denied => 'Access unavailable',
      ObserverState.unavailable => 'Updates unavailable',
      ObserverState.idle => 'Updates idle',
    };
    final counts = report?.counts ?? snapshot?.frameCounts;
    final processed = counts?.processed;
    final usable = counts?.usable;
    final analysisLabel = switch (snapshot?.status) {
      AnalysisState.processing => 'Interim',
      AnalysisState.complete => report?.isFinal == true ? 'Final' : 'Complete',
      AnalysisState.partial => 'Partial',
      AnalysisState.finalizing => 'Finalizing',
      AnalysisState.failed => 'Failed',
      AnalysisState.pending => 'Pending',
      AnalysisState.disabled => 'Disabled',
      AnalysisState.unknown || null => 'Unavailable',
    };
    return LiveMonitorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Observations', style: AppType.h3.style(context)),
                  if (snapshot != null)
                    Text(
                      '${live ? 'Updated' : 'Last snapshot'} at ${_time(context, snapshot.serverTs)}',
                      style: AppType.caption.style(
                        context,
                        color: context.secondaryTextColor,
                      ),
                    ),
                ],
              ),
              Semantics(
                liveRegion: true,
                child: LiveMonitorStatus(
                  label,
                  live: live,
                  warning: paused || status == ObserverState.recovering,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (snapshot == null || !live)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                controller.notice,
                style: AppType.bodySm.style(
                  context,
                  color: context.secondaryTextColor,
                ),
              ),
            ),
          if (snapshot != null || controller.reportPending) ...[
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                color: context.themeSurface(const Color(0xFFF0F4FD)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Usable frames',
                              style: AppType.caption.style(
                                context,
                                color: context.secondaryTextColor,
                              ),
                            ),
                            if (usable == null)
                              Text(
                                'Unavailable',
                                style: AppType.h4.style(context),
                              )
                            else
                              Text.rich(
                                TextSpan(
                                  text: '$usable',
                                  style: AppType.metric.style(context),
                                  children: [
                                    TextSpan(
                                      text: ' / $processed processed',
                                      style: AppType.caption.style(
                                        context,
                                        color: context.secondaryTextColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        LiveMonitorStatus(
                          snapshot == null && controller.reportPending
                              ? 'Pending'
                              : analysisLabel,
                          live: analysisLabel == 'Final',
                          warning: analysisLabel != 'Final',
                        ),
                      ],
                    ),
                    if (usable != null &&
                        processed != null &&
                        processed > 0) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          minHeight: 5,
                          value: usable / processed,
                          color: context.themeForeground(
                            TypographyColors.recruiterAccent,
                          ),
                          backgroundColor: context.themeOutline(
                            const Color(0xFFDCE6F8),
                          ),
                          semanticsLabel:
                              '$usable usable of $processed processed frames',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            BehavioralSignalSummary(
              report: report,
              processing: controller.reportPending,
              compact: true,
            ),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.themeSurface(const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: context.secondaryTextColor,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '“No event observed” applies only to measured intervals. Camera observations cannot verify identity or intent.',
                        style: AppType.caption.style(
                          context,
                          color: context.secondaryTextColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (allowed) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                OutlinedButton.icon(
                  onPressed: paused
                      ? null
                      : () {
                          controller.start();
                          controller.refresh();
                        },
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('Refresh snapshot'),
                ),
                if (controller.connector.supported &&
                    status != ObserverState.unavailable)
                  TextButton.icon(
                    onPressed: paused || status == ObserverState.idle
                        ? controller.start
                        : controller.pause,
                    icon: Icon(
                      paused
                          ? Icons.play_arrow
                          : status == ObserverState.idle
                          ? Icons.sync
                          : Icons.pause,
                      size: 17,
                    ),
                    label: Text(
                      paused
                          ? 'Resume updates'
                          : status == ObserverState.idle
                          ? 'Connect updates'
                          : 'Pause updates',
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _details(
    BuildContext context,
    AnalysisSnapshot? snapshot,
    BehavioralReport? report,
  ) => LiveMonitorCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Observation details', style: AppType.h3.style(context)),
        Text(
          'Recent activity and coverage for this session',
          style: AppType.caption.style(
            context,
            color: context.secondaryTextColor,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          children: [
            for (final (view, label) in const [
              (_View.recent, 'Recent activity'),
              (_View.coverage, 'Evidence coverage'),
              (_View.diagnostics, 'Diagnostics'),
            ])
              Semantics(
                selected: _view == view,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 10,
                    ),
                    shape: const RoundedRectangleBorder(),
                    foregroundColor: _view == view
                        ? context.themeForeground(
                            TypographyColors.recruiterAccent,
                          )
                        : context.secondaryTextColor,
                  ),
                  onPressed: () => setState(() => _view = view),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: _view == view
                              ? context.themeForeground(
                                  TypographyColors.recruiterAccent,
                                )
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(label),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const Divider(height: 1),
        const SizedBox(height: 12),
        if (snapshot == null)
          const Text('No observation snapshot is available yet.')
        else
          switch (_view) {
            _View.recent => _recent(context, snapshot),
            _View.coverage => _coverage(context, snapshot, report),
            _View.diagnostics => _diagnostics(context, snapshot, report),
          },
      ],
    ),
  );

  Widget _recent(BuildContext context, AnalysisSnapshot snapshot) {
    final kinds = <String>{
      for (final observation in snapshot.observations)
        observation.type.split(':').first,
    };
    final filter = kinds.contains(_filter) ? _filter : null;
    final items = snapshot.observations.reversed
        .where((item) => filter == null || item.type.split(':').first == filter)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              controller.timelineTruncated
                  ? 'Latest ${controller.maxTimelineEntries} supplied entries. Times are local.'
                  : 'Recent snapshot only. Times are local.',
              style: AppType.caption.style(
                context,
                color: context.secondaryTextColor,
              ),
            ),
            if (kinds.isNotEmpty)
              DropdownButton<String>(
                value: filter ?? '',
                isDense: true,
                items: [
                  const DropdownMenuItem(value: '', child: Text('All signals')),
                  for (final kind in kinds)
                    DropdownMenuItem(value: kind, child: Text(_label(kind))),
                ],
                onChanged: (value) => setState(() {
                  _filter = value;
                  _showAll = false;
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty) const Text('No recent observations were supplied.'),
        for (final item in _showAll ? items : items.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Wrap(
              spacing: 14,
              runSpacing: 3,
              children: [
                Text(
                  _time(context, item.startedAt),
                  style: AppType.caption.style(
                    context,
                    color: context.secondaryTextColor,
                  ),
                ),
                Text(_label(item.type), style: AppType.bodySm.style(context)),
                Text(
                  item.durationSeconds == null
                      ? 'Duration unknown'
                      : '${item.durationSeconds!.toStringAsFixed(2)} s',
                  style: AppType.caption.style(
                    context,
                    color: context.secondaryTextColor,
                  ),
                ),
              ],
            ),
          ),
        if (items.length > 8)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(
                _showAll
                    ? 'Show fewer observations'
                    : 'Show all ${items.length} recent observations',
              ),
            ),
          ),
      ],
    );
  }

  Widget _coverage(
    BuildContext context,
    AnalysisSnapshot snapshot,
    BehavioralReport? report,
  ) {
    final gaze = report?.gazeMeasurement;
    final browser = controller.browserObservations.values.whereType<Map>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Frame counts describe sampled images. Durations describe measured intervals only.',
        ),
        const SizedBox(height: 8),
        _metrics(context, {
          'Processed frames': snapshot.coverage.processed,
          'Usable frames': (report?.counts ?? snapshot.frameCounts)?.usable,
          'Valid gaze frames': snapshot.coverage.validGaze,
          'Unknown gaze frames': snapshot.coverage.unknown,
        }),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Gaze measurement'),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                gaze?.centeredSeconds == null || gaze?.awaySeconds == null
                    ? 'Measured gaze durations are unavailable.'
                    : '${gaze!.centeredSeconds!.toStringAsFixed(1)} s centered · ${gaze.awaySeconds!.toStringAsFixed(1)} s away',
              ),
              subtitle: report?.centeredPercentage == null
                  ? null
                  : Text(
                      '${report!.centeredPercentage!.toStringAsFixed(1)}% centered during measured gaze',
                    ),
            ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Browser observations'),
          children: [
            if (browser.isEmpty)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('No browser observations were supplied.'),
              ),
            for (final entry in browser)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${entry['label'] ?? 'Browser observation'} · Coverage incomplete',
                ),
                subtitle: Text(
                  [
                    'Coverage last confirmed ${entry['coverage_ended_at'] ?? 'unknown'}',
                    for (final event
                        in (entry['events'] as List? ?? []).whereType<Map>())
                      '${event['state']} · ${event['received_at']}',
                  ].join('\n'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _diagnostics(
    BuildContext context,
    AnalysisSnapshot snapshot,
    BehavioralReport? report,
  ) {
    final counts = snapshot.frameCounts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Revision ${snapshot.revision} · Analysis ${snapshot.status.name} · ${_time(context, snapshot.serverTs)}',
        ),
        const SizedBox(height: 8),
        if (counts == null)
          const Text('Frame accounting is unavailable for this revision.')
        else
          _metrics(context, {
            'Received': counts.received,
            'Admitted': counts.admitted,
            'Processed': counts.processed,
            'Dropped': counts.dropped,
            'Superseded': counts.superseded,
            'Failed': counts.failed,
            'Expired': counts.expired,
          }),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Signal diagnostics'),
          children: [
            for (final entry
                in report?.signalDiagnostics.entries ??
                    const <MapEntry<String, dynamic>>[])
              if (entry.value case final Map values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_label(entry.key)),
                  subtitle: Text(
                    '${values['frame_detections'] ?? '—'} detections · ${values['entry_qualified_frames'] ?? '—'} at threshold · ${values['below_onset_runs'] ?? '—'} below duration',
                  ),
                ),
            if (report?.signalDiagnostics.isNotEmpty != true)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('No signal diagnostics were supplied.'),
              ),
          ],
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Report metadata and limitations'),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                report?.finalizedAt == null
                    ? 'Finalization time unavailable'
                    : 'Finalized ${report!.finalizedAt!.toLocal()}',
              ),
              subtitle: Text(
                [
                  if (report?.finalizationReason case final reason?)
                    _label(reason),
                  for (final entry
                      in report?.versions.entries ??
                          const <MapEntry<String, String>>[])
                    '${_label(entry.key)} · ${entry.value}',
                  ...snapshot.limitations,
                  'Unknown or unusable observations are not evidence of absence.',
                ].join('\n'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _metrics(BuildContext context, Map<String, int?> values) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final entry in values.entries)
        Container(
          width: 128,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: context.themeSurface(const Color(0xFFF8FAFE)),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: context.themeOutline(const Color(0xFFE1E6F0)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.key,
                style: AppType.caption.style(
                  context,
                  color: context.secondaryTextColor,
                ),
              ),
              Text(
                entry.value?.toString() ?? 'Unavailable',
                style: AppType.h4.style(context),
              ),
            ],
          ),
        ),
    ],
  );

  static String _time(BuildContext context, DateTime value) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(value.toLocal()),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  static String _label(String value) {
    if (value.isEmpty) return value;
    return '${value[0].toUpperCase()}${value.substring(1).replaceAll('_', ' ')}';
  }
}
