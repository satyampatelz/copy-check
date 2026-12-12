import 'package:copy_check/reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('flattenLogits guards', () {
    test('normal output flattens', () {
      final rows = flattenLogits([
        [
          [0.1, 2],
          [3, 0.5],
        ]
      ]);
      expect(rows, [
        [0.1, 2.0],
        [3.0, 0.5],
      ]);
    });

    test('bad shapes throw FormatException, not a crash', () {
      expect(() => flattenLogits(null), throwsFormatException);
      expect(() => flattenLogits([]), throwsFormatException);
      expect(() => flattenLogits([[]]), throwsFormatException);
      expect(
          () => flattenLogits([
                [[]]
              ]),
          throwsFormatException);
      expect(
          () => flattenLogits([
                [
                  ['x']
                ]
              ]),
          throwsFormatException);
      expect(
          () => flattenLogits([
                [
                  [double.nan]
                ]
              ]),
          throwsFormatException);
    });
  });

  group('decodeCtc guards', () {
    test('empty rows and out-of-range winners do not crash', () {
      final reading = decodeCtc([
        [],
        List<double>.filled(80, 0)..[79] = 99,
      ], contentFraction: 0);
      expect(reading.text, '');
    });

    test('bad contentFraction falls back to 1', () {
      final row = List<double>.filled(70, 0)..[1] = 9; // 'a'
      final reading = decodeCtc([row], contentFraction: double.nan);
      expect(reading.text, 'a');
      expect(reading.letters.single.xFraction, inInclusiveRange(0, 1));
    });
  });
}
