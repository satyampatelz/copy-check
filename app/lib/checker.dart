// Simple checking logic for Copy Check.
// No model here. This file only compares two texts letter by letter
// and checks small maths like 12+5=17.

enum LetterState { correct, wrong, uncertain, missing, extra }

class LetterResult {
  final String referenceChar; // what the teacher typed as correct
  final String readChar; // what the demo reading says the child wrote
  final LetterState state;

  const LetterResult(this.referenceChar, this.readChar, this.state);
}

// Compare reference text with the reading, one letter at a time.
// uncertainIndexes: letter positions where the reading is not sure.
// A '?' in the reading also means uncertain.
List<LetterResult> compareLetters(
  String reference,
  String reading, {
  Set<int> uncertainIndexes = const {},
  List<double> confidences = const [],
}) {
  final results = <LetterResult>[];
  final length = reference.length > reading.length
      ? reference.length
      : reading.length;

  for (var i = 0; i < length; i++) {
    final refChar = i < reference.length ? reference[i] : '';
    final readChar = i < reading.length ? reading[i] : '';

    LetterState state;
    if (refChar.isEmpty) {
      state = LetterState.extra;
    } else if (readChar.isEmpty) {
      state = LetterState.missing;
    } else if (uncertainIndexes.contains(i) ||
        readChar == '?' ||
        (i < confidences.length && confidences[i] < 0.55)) {
      state = LetterState.uncertain;
    } else if (refChar.toLowerCase() == readChar.toLowerCase()) {
      // Small/capital letter difference is not a mistake here:
      // the model often reads l as L. Do not put a red box for it.
      state = LetterState.correct;
    } else {
      state = LetterState.wrong;
    }

    results.add(LetterResult(refChar, readChar, state));
  }
  return results;
}

class MathsResult {
  final int first;
  final String sign;
  final int second;
  final int writtenAnswer;
  final int correctAnswer;

  const MathsResult(
    this.first,
    this.sign,
    this.second,
    this.writtenAnswer,
    this.correctAnswer,
  );

  bool get isCorrect => writtenAnswer == correctAnswer;
}

// Check maths written in one line, for example 12+5=17 or 6x8=48.
// Returns null when the text is not maths.
MathsResult? checkMaths(String text) {
  final match = RegExp(r'^\s*(-?\d+)\s*([+\-xX*])\s*(-?\d+)\s*=\s*(-?\d+)\s*$')
      .firstMatch(text);
  if (match == null) return null;

  final first = int.parse(match.group(1)!);
  var sign = match.group(2)!;
  final second = int.parse(match.group(3)!);
  final written = int.parse(match.group(4)!);

  int answer;
  if (sign == '+') {
    answer = first + second;
  } else if (sign == '-') {
    answer = first - second;
  } else {
    sign = 'x';
    answer = first * second;
  }

  return MathsResult(first, sign, second, written, answer);
}
