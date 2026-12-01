import '../../models/voice/voice_contract.dart';
import 'retell_voice_client.dart';

typedef LiveInterviewExchange = ({
  int? number,
  String? question,
  String answer,
});

/// Projects the provider's latest transcript into one room exchange. This
/// display state is independent of the backend's verified answer evidence.
LiveInterviewExchange liveInterviewExchange(
  VoiceSessionSnapshot? snapshot,
  List<LiveTranscriptTurn> turns,
) {
  final guarded = snapshot?.questionText;
  final bank = guarded == null
      ? snapshot?.approvedQuestions ?? const <String>[]
      : [guarded];
  if (bank.isEmpty) {
    return (
      number: snapshot?.questionNumber,
      question: null,
      answer: snapshot?.liveAnswer ?? '',
    );
  }

  final patterns = bank.map(_words).toList(growable: false);
  int? active;
  final candidate = <String>[];
  final number = snapshot?.questionNumber;
  var agentSpeech = '';
  for (final turn in turns) {
    final text = turn.text.trim();
    if (text.isEmpty) continue;
    if (turn.role == 'user') {
      agentSpeech = '';
      if (active != null) candidate.add(text);
      continue;
    }
    if (turn.role != 'agent') continue;

    // The interviewer can acknowledge or clarify while an answer is in
    // progress. Only a different numbered question closes the guarded answer.
    final spokenNumber = guarded == null ? null : _spokenQuestionNumber(text);
    if (number != null && spokenNumber != null && spokenNumber != number) {
      if (active != null) break;
      agentSpeech = '';
      continue;
    }
    // The provider can split the question into several adjacent utterances.
    final spoken = _words(text);
    agentSpeech = agentSpeech.isEmpty ? spoken : '$agentSpeech $spoken';
    int? match = number != null && spokenNumber == number ? 0 : null;
    for (var i = 0; i < patterns.length; i++) {
      final question = patterns[i].trim();
      if (question.isNotEmpty &&
          ' $agentSpeech '.contains(' $question ') &&
          (match == null || patterns[i].length > patterns[match].length)) {
        match = i;
      }
    }
    if (match != null) {
      active = match;
      if (guarded == null) candidate.clear();
      agentSpeech = '';
    }
  }
  final browserAnswer = candidate.join(' ');
  final serverAnswer = snapshot?.liveAnswer ?? '';
  final browserWords = _words(browserAnswer);
  final serverExtendsBrowser =
      browserWords.isNotEmpty &&
      _words(serverAnswer).startsWith('$browserWords ');
  return (
    number: guarded != null
        ? snapshot?.questionNumber
        : active == null
        ? null
        : active + 1,
    question: guarded ?? (active == null ? null : bank[active]),
    answer: browserAnswer.isEmpty || serverExtendsBrowser
        ? serverAnswer
        : browserAnswer,
  );
}

final _wordBreaks = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _numberedQuestion = RegExp(
  r'(?:^|[.!?]\s+)question\s+([\w-]+(?:[ -]\w+)?)[.:,]',
  caseSensitive: false,
);

int? _spokenQuestionNumber(String text) {
  final ordinal = _numberedQuestion.firstMatch(text)?.group(1)?.toLowerCase();
  if (ordinal == null) return null;
  final digits = int.tryParse(ordinal);
  if (digits != null) return digits;
  const units = [
    'zero',
    'one',
    'two',
    'three',
    'four',
    'five',
    'six',
    'seven',
    'eight',
    'nine',
    'ten',
    'eleven',
    'twelve',
    'thirteen',
    'fourteen',
    'fifteen',
    'sixteen',
    'seventeen',
    'eighteen',
    'nineteen',
  ];
  const tens = [
    'twenty',
    'thirty',
    'forty',
    'fifty',
    'sixty',
    'seventy',
    'eighty',
    'ninety',
  ];
  final words = ordinal.split(RegExp(r'[ -]'));
  final unit = units.indexOf(words.last);
  final ten = tens.indexOf(words.first);
  if (words.length == 1) {
    if (unit > 0) return unit;
    return ten < 0 ? null : (ten + 2) * 10;
  }
  if (ordinal == 'one hundred') return 100;
  return ten >= 0 && unit > 0 && unit < 10 ? (ten + 2) * 10 + unit : null;
}

String _words(String value) =>
    value.toLowerCase().replaceAll(_wordBreaks, ' ').trim();
