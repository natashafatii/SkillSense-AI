import 'package:flutter/material.dart';
import '../services/voice/interview_lifecycle_controller.dart';

const liveMonitorSupported = false;

class LiveMonitor extends StatelessWidget {
  const LiveMonitor({
    super.key,
    required this.sessionId,
    this.lifecycle,
    this.expanded = false,
    this.onExpand,
  });
  final bool expanded;
  final VoidCallback? onExpand;
  final String sessionId;
  final InterviewLifecycleController? lifecycle;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
