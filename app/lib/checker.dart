// Simple checking logic for Copy Check.
// No model here. This file only compares two texts letter by letter
// and checks small maths like 12+5=17.

enum LetterState { correct, wrong, uncertain, missing, extra }

class LetterResult {
  final String referenceChar; // what the teacher typed as correct
  final String readChar; // what the reading says the child wrote
  final LetterState state;
  // Position of this letter inside the reading, so the red box
  // lands on the right letter. -1 when the letter is missing
  // (in the correct text but not in the reading).
  final int readIndex;

  const LetterResult(
    this.referenceChar,
    this.readChar,
    this.state, {
    this.readIndex = -1,
  });
}

// Compare reference text with the reading.
//
// This uses edit-distance alignment, not position-by-position:
// if the reading has one letter missing or one extra letter,
// the rest of the line still lines up and stays correct.
// Only the truly different letters are marked wrong.
//
// uncertainIndexes / confidences are indexed by position in
// the reading. A '?' in the reading also means uncertain.
List<LetterResult> compareLetters(
  String reference,
  String reading, {
  Set<int> uncertainIndexes = const {},
  List<double> confidences = const [],
}) {
  // Tidy spaces first: "apple  mango" and "apple mango" are the
  // same line. For the reading, remember where each kept letter
  // sat originally, so confidences and red boxes still line up.
  final ref = reference.trim().replaceAll(RegExp(r'\s+'), ' ');
  final readChars = <String>[];
  final readOrigIndex = <int>[];
  for (var k = 0; k < reading.length; k++) {
    final ch = reading[k];
    if (ch.trim().isEmpty) {
      // Keep one space between words, drop the rest.
      if (readChars.isEmpty || readChars.last == ' ') continue;
      readChars.add(' ');
      readOrigIndex.add(k);
    } else {
      readChars.add(ch);
      readOrigIndex.add(k);
    }
  }
  while (readChars.isNotEmpty && readChars.last == ' ') {
    readChars.removeLast();
    readOrigIndex.removeLast();
  }
  final read = readChars.join();

  final n = ref.length;
  final m = read.length;

  bool sameLetter(int i, int j) =>
      ref[i].toLowerCase() == read[j].toLowerCase();

  bool unsure(int origIndex, String readChar) =>
      uncertainIndexes.contains(origIndex) ||
      (origIndex < confidences.length && confidences[origIndex] < 0.55);

  // cost[i][j] = cheapest way to align reference[0..i) with
  // reading[0..j). Match costs 0, wrong/missing/extra cost 1.
  final cost = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = 1; i <= n; i++) {
    cost[i][0] = i; // all missing
  }
  for (var j = 1; j <= m; j++) {
    cost[0][j] = j; // all extra
  }
  for (var i = 1; i <= n; i++) {
    for (var j = 1; j <= m; j++) {
      final diagonal = cost[i - 1][j - 1] + (sameLetter(i - 1, j - 1) ? 0 : 1);
      final missing = cost[i - 1][j] + 1;
      final extra = cost[i][j - 1] + 1;
      var best = diagonal;
      if (missing < best) best = missing;
      if (extra < best) best = extra;
      cost[i][j] = best;
    }
  }

  // Walk back from the end to recover the alignment.
  // On a tie prefer pairing letters (diagonal), then missing,
  // then extra - that keeps the most letters paired up.
  final reversed = <LetterResult>[];
  var i = n;
  var j = m;
  while (i > 0 || j > 0) {
    if (i > 0 &&
        j > 0 &&
        cost[i][j] == cost[i - 1][j - 1] + (sameLetter(i - 1, j - 1) ? 0 : 1)) {
      final refChar = ref[i - 1];
      final readChar = read[j - 1];
      final readIndex = readOrigIndex[j - 1];
      LetterState state;
      if (unsure(readIndex, readChar) || (readChar == '?' && refChar != '?')) {
        state = LetterState.uncertain;
      } else if (sameLetter(i - 1, j - 1)) {
        // Small/capital letter difference is not a mistake here:
        // the model often reads l as L. Do not put a red box for it.
        state = LetterState.correct;
      } else {
        state = LetterState.wrong;
      }
      reversed.add(
        LetterResult(refChar, readChar, state, readIndex: readIndex),
      );
      i--;
      j--;
    } else if (i > 0 && cost[i][j] == cost[i - 1][j] + 1) {
      // In the correct text, not in the reading.
      reversed.add(LetterResult(ref[i - 1], '', LetterState.missing));
      i--;
    } else {
      // In the reading, not in the correct text. If the model
      // was not sure about this letter, yellow - not red.
      final readChar = read[j - 1];
      final readIndex = readOrigIndex[j - 1];
      final state = (unsure(readIndex, readChar) || readChar == '?')
          ? LetterState.uncertain
          : LetterState.extra;
      reversed.add(
        LetterResult('', readChar, state, readIndex: readIndex),
      );
      j--;
    }
  }
  return reversed.reversed.toList();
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

  // Very long numbers are not nursery maths; also this stops
  // int.parse overflow on a silly long reading.
  for (final g in [1, 3, 4]) {
    if (match.group(g)!.replaceAll('-', '').length > 9) return null;
  }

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
