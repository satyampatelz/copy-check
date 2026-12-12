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
  });
}
