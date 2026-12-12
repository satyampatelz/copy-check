import 'package:copy_check/checker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('compareLetters', () {
    test('all correct', () {
      final r = compareLetters('apple', 'apple');
      expect(r.every((e) => e.state == LetterState.correct), isTrue);
    });

    test('one wrong letter is marked wrong, rest correct', () {
      final r = compareLetters('black duck', 'black duok');
      expect(r[8].state, LetterState.wrong);
      expect(r[8].referenceChar, 'c');
      expect(r[8].readChar, 'o');
      expect(r.where((e) => e.state == LetterState.wrong).length, 1);
    });

    test('uncertain index is marked uncertain', () {
      final r = compareLetters('night', 'niqht', uncertainIndexes: {2});
      expect(r[2].state, LetterState.uncertain);
    });

    test('question mark in reading is uncertain', () {
      final r = compareLetters('cat', 'c?t');
      expect(r[1].state, LetterState.uncertain);
    });

    test('capital/small difference is not wrong', () {
      final r = compareLetters('apple mango', 'appLe mango');
      expect(r.every((e) => e.state == LetterState.correct), isTrue);
    });

    test('missing and extra letters', () {
      final missing = compareLetters('school', 'schoo');
      expect(missing.last.state, LetterState.missing);
      final extra = compareLetters('cat', 'cats');
      expect(extra.last.state, LetterState.extra);
    });

    test('one missing letter in middle does not redden the line', () {
      // Child/reading dropped the second o of school.
      final r = compareLetters('school bag', 'schol bag');
      expect(
        r.where((e) => e.state == LetterState.missing).length,
        1,
      );
      expect(r.where((e) => e.state == LetterState.wrong).length, 0);
      expect(
        r.where((e) => e.state == LetterState.correct).length,
        9,
      );
      // Letters after the gap still point at the right
      // reading letters for their boxes.
      final g = r.last;
      expect(g.readChar, 'g');
      expect(g.readIndex, 8);
    });

    test('one extra letter in middle does not redden the line', () {
      final r = compareLetters('school bag', 'schoool bag');
      expect(r.where((e) => e.state == LetterState.extra).length, 1);
      expect(r.where((e) => e.state == LetterState.wrong).length, 0);
      expect(
        r.where((e) => e.state == LetterState.correct).length,
        10,
      );
    });

    test('school bag read as schroohbae is mostly correct', () {
      // Real misreading from Sat phone screenshot, 12 Dec.
      final r = compareLetters('school bag', 'schroohbae');
      final correct = r.where((e) => e.state == LetterState.correct).length;
      final bad = r
          .where(
            (e) =>
                e.state == LetterState.wrong ||
                e.state == LetterState.missing ||
                e.state == LetterState.extra,
          )
          .length;
      expect(correct, greaterThanOrEqualTo(6));
      expect(bad, lessThanOrEqualTo(4));
      expect(bad, lessThan(correct));
    });

    test('double spaces do not make letters wrong', () {
      final r = compareLetters('apple  mango', 'apple mango');
      expect(r.every((e) => e.state == LetterState.correct), isTrue);
      final r2 = compareLetters('apple mango', 'apple  mango');
      expect(r2.every((e) => e.state == LetterState.correct), isTrue);
    });

    test('confidence index follows original reading position', () {
      // Double space in reading: m sits at original index 7.
      final confidences = List<double>.filled(12, 0.99);
      confidences[7] = 0.30; // model unsure about m
      final r = compareLetters(
        'apple mango',
        'apple  mango',
        confidences: confidences,
      );
      final m = r.firstWhere((e) => e.readChar == 'm');
      expect(m.readIndex, 7);
      expect(m.state, LetterState.uncertain);
      expect(
        r.where((e) => e.state == LetterState.uncertain).length,
        1,
      );
    });

    test('extra letter with low confidence is yellow, not red', () {
      final r = compareLetters(
        'cat',
        'cats',
        confidences: const [0.99, 0.99, 0.99, 0.30],
      );
      expect(r.last.state, LetterState.uncertain);
    });

    test('question mark is correct when correct text has one', () {
      final r = compareLetters('what?', 'what?');
      expect(r.every((e) => e.state == LetterState.correct), isTrue);
    });
  });

  group('checkMaths', () {
    test('addition correct', () {
      final m = checkMaths('12+5=17');
      expect(m, isNotNull);
      expect(m!.isCorrect, isTrue);
      expect(m.correctAnswer, 17);
    });

    test('multiplication wrong gives correct answer', () {
      final m = checkMaths('6x8=47');
      expect(m!.isCorrect, isFalse);
      expect(m.correctAnswer, 48);
    });

    test('subtraction with spaces', () {
      final m = checkMaths(' 20 - 7 = 13 ');
      expect(m!.isCorrect, isTrue);
    });

    test('normal words are not maths', () {
      expect(checkMaths('apple mango'), isNull);
      expect(checkMaths(''), isNull);
    });

    test('silly long numbers are not maths, no overflow crash', () {
      expect(
        checkMaths('99999999999999999999999+1=100000000000000000000000'),
        isNull,
      );
    });
  });
}
