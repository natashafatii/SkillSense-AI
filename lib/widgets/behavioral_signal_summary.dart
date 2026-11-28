import 'package:flutter/material.dart';

import '../models/interview_analysis_contract.dart';
import '../constants/adaptive_colors.dart';
import '../theme/app_typography.dart';

class BehavioralSignalSummary extends StatelessWidget {
  const BehavioralSignalSummary({
    super.key,
    required this.report,
    this.processing = false,
    this.compact = false,
  });

  final BehavioralReport? report;
  final bool processing;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final current = report;
    final usable = current?.counts.usable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!compact)
          Text(
            current == null
                ? (processing
                      ? 'Behavioral report processing'
                      : 'Behavioral report unavailable')
                : (current.isFinal ? 'Final report' : 'Interim report'),
          ),
        if (!compact && current?.snapshot.status == AnalysisState.partial)
          const Text('Partial evidence'),
        if (!compact && current?.snapshot.status == AnalysisState.finalizing)
          const Text('Finalization in progress'),
        if (!compact && current?.snapshot.status == AnalysisState.failed)
          const Text('Analysis failed'),
        if (!compact)
          Text(
            usable == null
                ? 'Usable frame coverage unknown'
                : 'Usable frames $usable of ${current!.counts.processed} processed',
          ),
        for (final (kind, key, label) in const [
          ('phone_visible', 'objects', 'Phone visible'),
          ('multiple_people_observed', 'objects', 'Multiple people'),
          ('no_face_observed', 'face', 'No face observed'),
          ('gaze_away', 'gaze', 'Gaze away'),
        ])
          _signal(
            context,
            label,
            switch (kind) {
              'phone_visible' => Icons.phone_iphone_outlined,
              'multiple_people_observed' => Icons.people_outline,
              'no_face_observed' => Icons.face_outlined,
              _ => Icons.visibility_outlined,
            },
            current?.signal(kind, key),
            disabled:
                current?.signalReview[kind] == false ||
                (key == 'gaze' &&
                    current?.gazeMeasurement?.calibrationStatus == 'disabled'),
            uncalibrated:
                key == 'gaze' &&
                (current?.gazeUncalibrated == true ||
                    current?.gazeMeasurement?.calibrationStatus ==
                        'uncalibrated'),
            diagnostics: current?.signalDiagnostics[kind],
          ),
        if (!compact)
          if (current?.gazeMeasurement case final gaze?)
            if (gaze.centeredSeconds != null && gaze.awaySeconds != null)
              Text(
                'Centered ${_seconds(gaze.centeredSeconds)} · '
                'Away ${_seconds(gaze.awaySeconds)}',
              ),
        if (!compact)
          if (current?.centeredPercentage case final percentage?)
            Text(
              '${percentage.toStringAsFixed(1)}% centered during measured gaze',
            ),
        if (!compact &&
            current != null &&
            (current.signalReview['no_face_observed'] != false ||
                current.signalReview['multiple_people_observed'] != false))
          const Text(
            'Face observations describe visible faces. Identity is unverified.',
          ),
      ],
    );
  }

  Widget _signal(
    BuildContext context,
    String label,
    IconData icon,
    BehavioralSignal? signal, {
    required bool disabled,
    required bool uncalibrated,
    required Object? diagnostics,
  }) {
    final state =
        signal?.state ??
        (processing
            ? BehavioralSignalState.processing
            : BehavioralSignalState.unavailable);
    final status = switch (state) {
      _ when disabled => 'Review disabled',
      BehavioralSignalState.processing => 'Processing',
      BehavioralSignalState.unavailable =>
        uncalibrated ? 'Unavailable (uncalibrated)' : 'Unavailable',
      BehavioralSignalState.insufficientCoverage => 'Insufficient coverage',
      BehavioralSignalState.measuredZero => 'Measured, no event observed',
      BehavioralSignalState.eventsObserved =>
        'Episodes observed (${signal!.events})',
    };
    if (compact) {
      final coverage = disabled || signal?.knownSeconds == null
          ? null
          : '${_seconds(signal!.knownSeconds)} measured'
                '${signal.unknownSeconds == null ? '' : ' · ${_seconds(signal.unknownSeconds)} unmeasured'}';
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: context.themeOutline(const Color(0xFFE9EEF3)),
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: context.themeSurface(const Color(0xFFEDF2F8)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 17, color: context.secondaryTextColor),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text(label, style: AppType.h4.style(context)),
                        Text(
                          !disabled &&
                                  state == BehavioralSignalState.measuredZero
                              ? 'No event observed'
                              : status,
                          style: AppType.caption.style(
                            context,
                            color: context.secondaryTextColor,
                          ),
                        ),
                      ],
                    ),
                    if (coverage != null)
                      Text(
                        coverage,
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
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label · $status'),
          if (!disabled && signal?.knownSeconds != null)
            Text(
              'Supported ${_seconds(signal!.knownSeconds)}'
              '${signal.unknownSeconds == null ? '' : ' · Unmeasured ${_seconds(signal.unknownSeconds)}'}',
            ),
          if (diagnostics case final Map<String, dynamic> counts)
            Text(
              '${counts['frame_detections']} frame detections · '
              '${counts['entry_qualified_frames']} at entry threshold · '
              'Below-duration runs ${counts['below_onset_runs']}',
            ),
        ],
      ),
    );
  }

  static String _seconds(double? value) =>
      value == null ? 'unknown' : '${value.toStringAsFixed(1)} s';
}
