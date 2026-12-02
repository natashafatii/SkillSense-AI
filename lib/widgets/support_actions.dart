import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/session_scope.dart';
import '../services/session_file_picker.dart';
import '../services/support_service.dart';

class ProfileSupportActions extends StatelessWidget {
  const ProfileSupportActions({
    super.key,
    required this.signOutKey,
    required this.onSignOut,
  });

  final Key signOutKey;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final support = _action(
      onPressed: () => _showSupport(context),
      icon: Icons.help_outline,
      label: 'Help & Support',
      background: dark ? const Color(0xFF363052) : const Color(0xFFE8E3FC),
      foreground: dark ? const Color(0xFFE9E2FF) : const Color(0xFF151638),
    );
    final signOut = _action(
      key: signOutKey,
      onPressed: onSignOut,
      icon: Icons.logout,
      label: 'Sign out',
      background: dark ? const Color(0xFF4B252C) : const Color(0xFFFDE5E5),
      foreground: dark ? const Color(0xFFFFB8B8) : const Color(0xFFC80000),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxWidth < 268 * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [support, const SizedBox(height: 8), signOut],
              );
            }
            return Row(
              children: [
                Expanded(flex: 10, child: support),
                const SizedBox(width: 12),
                Expanded(flex: 9, child: signOut),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _action({
    Key? key,
    required VoidCallback? onPressed,
    required IconData icon,
    required String label,
    required Color background,
    required Color foreground,
  }) => FilledButton(
    key: key,
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class ReportProblemButton extends StatelessWidget {
  const ReportProblemButton({super.key, required this.screen});

  final String screen;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => _showSupport(context, screen: screen),
    child: const Text('Report a problem'),
  );
}

class SupportEmailButton extends StatelessWidget {
  const SupportEmailButton({super.key, this.label = 'Need help?'});

  final String label;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => const _SupportEmailDialog(),
    ),
    child: Text(label),
  );
}

class _SupportEmailDialog extends StatefulWidget {
  const _SupportEmailDialog();

  @override
  State<_SupportEmailDialog> createState() => _SupportEmailDialogState();
}

class _SupportEmailDialogState extends State<_SupportEmailDialog> {
  bool _copied = false;
  bool _noEmailApp = false;

  Future<void> _openEmail() async {
    try {
      if (await launchUrl(Uri(scheme: 'mailto', path: supportEmail))) return;
    } catch (_) {
      // The address remains available to copy if there is no email handler.
    }
    if (mounted) setState(() => _noEmailApp = true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Contact support'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SelectableText(supportEmail),
        if (_noEmailApp)
          const Text('Copy the address and send it from your email app.'),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Close'),
      ),
      TextButton(
        onPressed: () async {
          try {
            await Clipboard.setData(ClipboardData(text: supportEmail));
            if (mounted) setState(() => _copied = true);
          } catch (_) {
            if (mounted) setState(() => _noEmailApp = true);
          }
        },
        child: Text(_copied ? 'Copied' : 'Copy email'),
      ),
      FilledButton(onPressed: _openEmail, child: const Text('Open email')),
    ],
  );
}

Future<void> _showSupport(BuildContext context, {String? screen}) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SupportDialog(screen: screen),
    );

class _SupportDialog extends StatefulWidget {
  const _SupportDialog({this.screen});

  final String? screen;

  @override
  State<_SupportDialog> createState() => _SupportDialogState();
}

class _SupportDialogState extends State<_SupportDialog> {
  final _session = SessionScope.generation;
  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _message = TextEditingController();
  final _cancelToken = CancelToken();
  late SupportKind? _kind = widget.screen == null ? null : SupportKind.bug;
  (SupportKind, String, String, SupportScreenshot?)? _previousSubmission;
  SupportScreenshot? _screenshot;
  String? _screenshotError;
  String? _submissionId;
  String? _reference;
  String? _error;
  bool _sending = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    SessionScope.invalidations.addListener(_sessionChanged);
  }

  @override
  void dispose() {
    SessionScope.invalidations.removeListener(_sessionChanged);
    _cancelToken.cancel();
    _subject.dispose();
    _message.dispose();
    super.dispose();
  }

  void _sessionChanged() {
    _cancelToken.cancel();
    _subject.clear();
    _message.clear();
    setState(() {
      _sending = false;
      _previousSubmission = null;
      _submissionId = null;
      _reference = null;
      _error = null;
      _screenshot = null;
      _screenshotError = null;
    });
  }

  Future<void> _pickScreenshot() async {
    if (_picking || _sending || _session != SessionScope.generation) return;
    setState(() {
      _picking = true;
      _screenshotError = null;
    });
    try {
      final result = await pickSessionFiles(
        allowedExtensions: ['png', 'jpg', 'jpeg'],
        withData: kIsWeb,
      );
      if (result == null || !mounted || _session != SessionScope.generation) {
        return;
      }
      final file = result.files.single;
      if (file.size > supportScreenshotMaxBytes) {
        setState(() => _screenshotError = 'Choose an image of 5 MB or less.');
        return;
      }
      final bytes = file.bytes ?? await result.xFiles.single.readAsBytes();
      if (!mounted || _session != SessionScope.generation) return;
      setState(() {
        if (bytes.isEmpty || bytes.length > supportScreenshotMaxBytes) {
          _screenshotError = 'Choose a PNG or JPEG image of 5 MB or less.';
        } else {
          _screenshot = (name: file.name, bytes: bytes);
          _error = null;
        }
      });
    } catch (_) {
      if (mounted && _session == SessionScope.generation) {
        setState(
          () => _screenshotError = 'Couldn’t open the image. Try another file.',
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    if (_sending || _picking || _session != SessionScope.generation) return;
    final kind = _kind;
    if (kind == null || !_form.currentState!.validate()) return;
    final subject = _subject.text.trim();
    final message = _message.text.trim();
    final screenshot = kind == SupportKind.bug ? _screenshot : null;
    final submission = (kind, subject, message, screenshot);
    if (_previousSubmission != submission) {
      final random = Random.secure();
      _submissionId = List.generate(
        32,
        (_) => random.nextInt(16).toRadixString(16),
      ).join();
      _previousSubmission = submission;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final reference = await SupportService.submit(
        session: _session,
        submissionId: _submissionId!,
        kind: kind,
        subject: subject,
        message: message,
        screen: widget.screen,
        screenshot: screenshot,
        cancelToken: _cancelToken,
      );
      if (mounted && _session == SessionScope.generation) {
        setState(() => _reference = reference);
      }
    } on DioException catch (error) {
      if (!mounted || _session != SessionScope.generation) return;
      final data = error.response?.data;
      final attachmentErrors = data is Map ? data['screenshot'] : null;
      setState(() {
        if (attachmentErrors is List && attachmentErrors.isNotEmpty) {
          _screenshotError = attachmentErrors.first.toString();
          return;
        }
        _error = switch (error.response?.statusCode) {
          401 || 403 => 'Sign in again to send a request, or email us.',
          413 => 'The image is too large. Choose a smaller file.',
          429 => 'You’ve sent several requests. Try again later or email us.',
          _ => 'We couldn’t confirm your request. Try again or email us.',
        };
      });
    } catch (_) {
      if (!mounted || _session != SessionScope.generation) return;
      setState(() {
        _error = 'We couldn’t confirm your request. Try again or email us.';
      });
    } finally {
      if (mounted && _session == SessionScope.generation) {
        setState(() => _sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedOut = _session != SessionScope.generation;
    final reference = _reference;
    final content = <Widget>[
      if (signedOut)
        const Text('Your account session ended. Sign in again or email us.')
      else if (reference != null) ...[
        const Text('Your request was received. We’ll reply by email.'),
        const SizedBox(height: 12),
        SelectableText(
          reference,
          style: Theme.of(context).textTheme.labelLarge,
        ),
      ] else if (_kind == null) ...[
        _option(
          SupportKind.bug,
          Icons.bug_report_outlined,
          'Tell us what went wrong in the app.',
        ),
        const SizedBox(height: 8),
        _option(
          SupportKind.contact,
          Icons.mail_outline,
          'Ask a question or get help with your account.',
        ),
      ] else
        _buildForm(context, _kind!),
      const SizedBox(height: 8),
      const SupportEmailButton(label: supportEmail),
    ];
    return PopScope(
      canPop: !_sending,
      child: AlertDialog(
        constraints: const BoxConstraints(maxWidth: 540),
        scrollable: true,
        title: Text(
          signedOut || _kind == null
              ? 'Help & Support'
              : reference == null
              ? _kind!.label
              : 'Request received',
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: content,
          ),
        ),
        actions: [
          if (!signedOut && reference == null && _kind != null)
            TextButton(
              onPressed: _sending || _picking
                  ? null
                  : () => setState(() {
                      _kind = null;
                      _error = null;
                    }),
              child: const Text('Back'),
            ),
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: Text(reference == null ? 'Close' : 'Done'),
          ),
          if (!signedOut && reference == null && _kind != null)
            FilledButton(
              onPressed: _sending || _picking ? null : _submit,
              child: Text(_sending ? 'Sending…' : 'Send request'),
            ),
        ],
      ),
    );
  }

  Widget _option(SupportKind kind, IconData icon, String description) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: Icon(icon),
      title: Text(kind.label),
      subtitle: Text(description),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => setState(() => _kind = kind),
    ),
  );

  Widget _buildForm(BuildContext context, SupportKind kind) {
    final bug = kind == SupportKind.bug;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bug && widget.screen != null) ...[
            Text('Screen: ${widget.screen}'),
            const SizedBox(height: 8),
          ],
          TextFormField(
            controller: _subject,
            enabled: !_sending,
            maxLength: 120,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: bug ? 'Bug summary' : 'Topic',
              border: const OutlineInputBorder(),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Enter a short summary.' : null,
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _message,
            enabled: !_sending,
            minLines: 3,
            maxLines: 6,
            maxLength: 4000,
            keyboardType: TextInputType.multiline,
            decoration: InputDecoration(
              labelText: bug ? 'What happened?' : 'Message',
              hintText: bug ? 'What were you trying to do?' : null,
              border: const OutlineInputBorder(),
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? 'Enter a message.' : null,
          ),
          if (bug) ...[_screenshotField(context), const SizedBox(height: 12)],
          Text(
            bug
                ? 'We’ll include your platform and app version and reply to your account email.'
                : 'We’ll reply to your account email.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _screenshotField(BuildContext context) {
    final screenshot = _screenshot;
    final disabled = _picking || _sending;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: disabled ? null : _pickScreenshot,
          icon: const Icon(Icons.attach_file, size: 20),
          label: Text(screenshot == null ? 'Attach image' : 'Replace image'),
        ),
        if (screenshot == null)
          Text(
            'Optional. PNG or JPEG, up to 5 MB.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Row(
            children: [
              Expanded(
                child: Text(screenshot.name, overflow: TextOverflow.ellipsis),
              ),
              IconButton(
                tooltip: 'Remove image',
                onPressed: disabled
                    ? null
                    : () => setState(() {
                        _screenshot = null;
                        _screenshotError = null;
                      }),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        if (_screenshotError case final error?)
          Semantics(
            liveRegion: true,
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}
