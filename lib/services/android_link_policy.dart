/// Only the selected HTTPS API origin may open native application routes.
/// Callback query values are consumed by auth and never become route names.
class AndroidLinkPolicy {
  AndroidLinkPolicy(String apiBaseUrl) : origin = Uri.parse(apiBaseUrl);
  final Uri origin;

  bool trusts(Uri uri) =>
      origin.scheme == 'https' &&
      uri.scheme == 'https' &&
      uri.host == origin.host &&
      uri.port == origin.port &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment;

  bool isCallback(Uri uri) =>
      trusts(uri) && uri.path == '/oauth/android/callback';

  String? route(Uri uri) {
    if (!trusts(uri) || uri.hasQuery) return null;
    final path = uri.path;
    if (const {
      '/candidate/home',
      '/candidate/jobs',
      '/candidate/applications',
      '/candidate/interviews',
      '/candidate/resumes',
      '/candidate/profile',
      '/candidate/notifications',
      '/recruiter/command-deck',
      '/recruiter/job-listings',
      '/recruiter/profile',
      '/recruiter/notifications',
      '/admin/login',
      '/admin/overview',
      '/admin/users',
      '/admin/scoring',
      '/admin/models',
      '/admin/retention',
      '/admin/first-launch',
      '/admin/analytics',
      '/admin/audit',
    }.contains(path)) {
      return path;
    }
    const id =
        r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';
    if (RegExp('^/candidate/jobs/$id\$').hasMatch(path) ||
        RegExp('^/recruiter/jobs/$id(/pipeline)?\$').hasMatch(path)) {
      return path;
    }
    // Interview links enter the existing lobby, never the media session.
    final interview = RegExp('^/interviews/($id)\$').firstMatch(path);
    if (interview != null) return '/candidate/interview-lobby';
    return null;
  }
}
