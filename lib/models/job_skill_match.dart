import '../services/session_scope.dart';

/// Required job skills split against the candidate's parsed resume skills.
class JobSkillMatch {
  final List<String> matched;
  final List<String> missing;

  const JobSkillMatch({required this.matched, required this.missing});

  static final Map<String, JobSkillMatch> _cache = {};
  static int _generation = -1;

  // Keep aliases consistent with interview_system.screening.skill_key.
  static const _skillAliases = {
    'py': 'python',
    'js': 'javascript',
    'postgres': 'postgresql',
    'nodejs': 'node.js',
    'csharp': 'c#',
    'restapis': 'restapi',
    'restfulapi': 'restapi',
    'restfulapis': 'restapi',
    'restfulapidesign': 'restapi',
    'restapidesign': 'restapi',
    'react.js': 'react',
    'reactjs': 'react',
    'tailwindcss': 'tailwind',
    'mui': 'materialui',
    'bootstraplibraries': 'bootstrap',
  };

  static String _skillKey(String skill) {
    final key = skill.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
    return _skillAliases[key] ?? key;
  }

  static JobSkillMatch cached({
    required String jobId,
    required String resumeId,
    required List<String> jobSkills,
    required List<String> resumeSkills,
  }) {
    if (_generation != SessionScope.generation) {
      _cache.clear();
      _generation = SessionScope.generation;
    }
    final resumeKeys = resumeSkills.map(_skillKey).toSet();
    if (resumeKeys.contains('git/github')) resumeKeys.add('git');
    final key = [
      jobId,
      resumeId,
      ...jobSkills,
      '\u0000',
      ...resumeKeys,
    ].join('\u0001');
    return _cache.putIfAbsent(key, () {
      final seen = <String>{};
      final matched = <String>[];
      final missing = <String>[];
      for (final skill in jobSkills) {
        final name = skill.trim();
        final normalized = _skillKey(name);
        if (normalized.isEmpty || !seen.add(normalized)) continue;
        (resumeKeys.contains(normalized) ? matched : missing).add(name);
      }
      return JobSkillMatch(matched: matched, missing: missing);
    });
  }
}
