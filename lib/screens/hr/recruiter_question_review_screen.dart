import 'package:flutter/material.dart';

import '../../models/application.dart';
import '../../models/job.dart';
import '../../services/application_service.dart';
import '../../services/job_service.dart';
import '../../services/session_scope.dart';
import '../../theme/app_typography.dart';
import '../../widgets/question_preparation_panel.dart';
import '../../widgets/recruiter_picker.dart';
import '../../widgets/recruiter_top_bar.dart';

class RecruiterQuestionReviewScreen extends StatefulWidget {
  const RecruiterQuestionReviewScreen({
    super.key,
    this.jobId,
    this.applicationId,
  });

  static const route = '/recruiter/question-review';
  final String? jobId, applicationId;

  @override
  State<RecruiterQuestionReviewScreen> createState() =>
      _RecruiterQuestionReviewScreenState();
}

class _RecruiterQuestionReviewScreenState
    extends State<RecruiterQuestionReviewScreen> {
  final _session = SessionScope.generation;
  List<Job> _jobs = [];
  List<Application> _applications = [];
  String? _job, _application, _error;
  bool _loading = true;
  int _read = 0;

  bool get _current => mounted && SessionScope.generation == _session;

  @override
  void initState() {
    super.initState();
    SessionScope.invalidations.addListener(_clear);
    _load();
  }

  @override
  void dispose() {
    SessionScope.invalidations.removeListener(_clear);
    super.dispose();
  }

  void _clear() {
    if (!mounted) return;
    setState(() {
      _jobs = [];
      _applications = [];
      _job = _application = null;
      _loading = false;
      _error = 'Your account session changed. Reopen question review.';
    });
  }

  Future<void> _load() async {
    if (!_current) return;
    final read = ++_read;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final jobs = await JobService.listAllJobs();
      final appId = widget.applicationId;
      final app = appId == null
          ? null
          : await ApplicationService.getApplication(appId);
      if (!_current || read != _read) return;
      final requestedJob = app?.job ?? widget.jobId;
      final job =
          jobs.where((item) => item.id == requestedJob).firstOrNull ??
          (jobs.length == 1 ? jobs.single : null);
      setState(() {
        _jobs = jobs;
        _loading = false;
      });
      if (job != null) await _loadApplications(job.id, initial: app);
    } catch (_) {
      if (!_current || read != _read) return;
      setState(() {
        _error = 'Could not load interview question review.';
        _loading = false;
      });
    }
  }

  Future<void> _loadApplications(String job, {Application? initial}) async {
    final read = ++_read;
    setState(() {
      _job = job;
      _application = null;
      _applications = [];
      _loading = true;
      _error = null;
    });
    try {
      final rows = await ApplicationService.listAllForJob(
        job,
        eligibleForInterview: true,
      );
      if (!_current || read != _read) return;
      final chosen = initial?.job == job ? initial : null;
      setState(() {
        _applications = [
          for (final item in rows)
            if (item.id != chosen?.id) item,
          if (chosen != null) chosen,
        ];
        _application = chosen?.id;
        _loading = false;
      });
    } catch (_) {
      if (!_current || read != _read) return;
      setState(() {
        _error = 'Could not load applications for this job.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = _applications
        .where((item) => item.id == _application)
        .firstOrNull;
    final compact = MediaQuery.sizeOf(context).width < 900;
    return Column(
      children: [
        const RecruiterTopBar(pageTitle: 'Review questions'),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              compact ? 16 : 32,
              32,
              compact ? 16 : 32,
              compact ? 104 : 32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Review interview questions',
                  style: context.text.headlineLarge,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Approve the question set to invite the candidate to book their own interview.',
                ),
                const SizedBox(height: 24),
                if (_error case final error?) ...[
                  Text(error),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: !_current || _loading ? null : _load,
                      child: const Text('Retry'),
                    ),
                  ),
                ],
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 360,
                      child: RecruiterPicker.job(
                        openCount: _jobs
                            .where((job) => job.status == JobStatus.active)
                            .length,
                        footer: 'Choose a job to view its eligible candidates.',
                        options: [
                          for (final job in _jobs)
                            RecruiterPickerOption.job(job),
                        ],
                        selected: _job,
                        onSelected: _loading || !_current
                            ? null
                            : _loadApplications,
                      ),
                    ),
                    SizedBox(
                      width: 360,
                      child: RecruiterPicker(
                        label: 'Candidate, ${_applications.length} eligible',
                        icon: Icons.person_outline,
                        placeholder: 'Choose a candidate',
                        searchHint: 'Search names or emails',
                        noResults: 'No candidates match',
                        searchHelp: 'Try another name or email.',
                        footer: 'Choose a candidate to review their questions.',
                        options: [
                          for (final candidate in _applications)
                            RecruiterPickerOption(
                              id: candidate.id,
                              title:
                                  candidate.candidateName ??
                                  candidate.candidateEmail,
                              subtitle: candidate.candidateName == null
                                  ? ''
                                  : candidate.candidateEmail,
                              searchText:
                                  '${candidate.candidateName ?? ''} ${candidate.candidateEmail}',
                            ),
                        ],
                        selected: _application,
                        onSelected: _loading || !_current
                            ? null
                            : (id) => setState(() => _application = id),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                if (_loading)
                  const LinearProgressIndicator()
                else if (app != null)
                  QuestionPreparationPanel(
                    key: ValueKey(app.id),
                    applicationId: app.id,
                    application: app,
                    onApprovalChanged: (_, _) {},
                  )
                else if (_job != null && _applications.isEmpty)
                  const Text(
                    'No shortlisted candidates are ready for question review for this job.',
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
