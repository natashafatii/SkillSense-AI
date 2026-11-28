import 'package:flutter/material.dart';

import '../constants/adaptive_colors.dart';
import '../theme/app_typography.dart';
import 'recruiter_button_style.dart';

class LiveMonitorCard extends StatelessWidget {
  const LiveMonitorCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: context.themeSurface(Colors.white),
    surfaceTintColor: Colors.transparent,
    elevation: 1,
    shadowColor: const Color(0x240F172A),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: context.themeOutline(const Color(0xFFE1E6F0))),
    ),
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

class LiveMonitorStatus extends StatelessWidget {
  const LiveMonitorStatus(
    this.label, {
    super.key,
    this.live = false,
    this.warning = false,
  });
  final String label;
  final bool live, warning;

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = live
        ? (const Color(0xFF095E53), const Color(0xFFE3F5EE))
        : warning
        ? (const Color(0xFF795218), const Color(0xFFFFF0D9))
        : (TypographyColors.secondary, const Color(0xFFEDF1F5));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.themeSurface(background),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live) ...[
              Icon(
                Icons.circle,
                size: 6,
                color: context.themeForeground(foreground),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Text(
                label,
                style: AppType.caption.style(
                  context,
                  color: context.themeForeground(foreground),
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LiveMonitorViewerCard extends StatelessWidget {
  const LiveMonitorViewerCard({
    super.key,
    required this.status,
    required this.message,
    this.video,
    this.joined = false,
    this.sound = false,
    this.expanded = false,
    this.onJoinOrLeave,
    this.onSound,
    this.onExpand,
  });

  final String status, message;
  final Widget? video;
  final bool joined, sound, expanded;
  final VoidCallback? onJoinOrLeave, onSound, onExpand;

  @override
  Widget build(BuildContext context) {
    final live = status == 'live' || status == 'enableSound';
    final connecting = const {
      'waiting',
      'connecting',
      'reconnecting',
    }.contains(status);
    final label = switch (status) {
      'live' || 'enableSound' => 'Camera live',
      'waiting' => 'Waiting for camera',
      'connecting' => 'Connecting',
      'reconnecting' => 'Reconnecting',
      'busy' => 'Viewer limit',
      'ended' => 'Session ended',
      'relayUnavailable' || 'unavailable' => 'Playback unavailable',
      _ => 'Viewer disconnected',
    };
    return LiveMonitorCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.start,
            spacing: 8,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Live interview', style: AppType.h3.style(context)),
                  Text(
                    'Candidate camera and interview audio',
                    style: AppType.caption.style(
                      context,
                      color: context.secondaryTextColor,
                    ),
                  ),
                ],
              ),
              LiveMonitorStatus(
                label,
                live: live,
                warning: connecting || status == 'busy',
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height * (expanded ? .68 : .54),
              ),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(
                  color: const Color(0xFF192A39),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (video != null)
                        Opacity(
                          opacity: live ? 1 : 0,
                          child: IgnorePointer(child: video),
                        ),
                      if (!live)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.videocam_off_outlined,
                                  color: Colors.white70,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  textAlign: TextAlign.center,
                                  style: AppType.bodySm.style(
                                    context,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        const Positioned(
                          bottom: 10,
                          left: 10,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xE8152333),
                              borderRadius: BorderRadius.all(
                                Radius.circular(6),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                'Candidate camera',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onJoinOrLeave != null || onSound != null || onExpand != null) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (onSound != null || onExpand != null)
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (onSound != null)
                        FilledButton.icon(
                          onPressed: onSound,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                          ),
                          icon: Icon(
                            sound
                                ? Icons.volume_up_outlined
                                : Icons.volume_off_outlined,
                            size: 17,
                          ),
                          label: Text(sound ? 'Mute sound' : 'Enable sound'),
                        ),
                      if (onExpand != null)
                        IconButton.outlined(
                          tooltip: expanded
                              ? 'Restore camera size'
                              : 'Expand camera',
                          onPressed: onExpand,
                          icon: Icon(
                            expanded ? Icons.fullscreen_exit : Icons.fullscreen,
                            size: 19,
                          ),
                        ),
                    ],
                  ),
                if (onJoinOrLeave != null)
                  if (joined)
                    OutlinedButton.icon(
                      onPressed: onJoinOrLeave,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.logout, size: 17),
                      label: const Text('Leave viewer'),
                    )
                  else
                    FilledButton.icon(
                      onPressed: onJoinOrLeave,
                      style: RecruiterButtonStyle.primary(
                        FilledButton.styleFrom(),
                      ),
                      icon: const Icon(Icons.videocam_outlined, size: 17),
                      label: Text(
                        status == 'idle' ? 'Join viewer' : 'Retry connection',
                      ),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: AppType.caption.style(
                context,
                color: context.secondaryTextColor,
              ),
            ),
          ),
          if (joined)
            Text(
              'Leaving the viewer keeps the interview running.',
              style: AppType.caption.style(
                context,
                color: context.secondaryTextColor,
              ),
            ),
        ],
      ),
    );
  }
}
