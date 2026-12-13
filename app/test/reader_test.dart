import 'dart:typed_data';

import 'package:copy_check/reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  group('prepareImage pixel values (phone "M" bug lock)', () {
    // White paper with a black block, as a 1-channel grey PNG
    // (exactly what page_lines.dart hands to prepareImage) and
    // as a colour PNG. Paper must become 0 and ink 1. The old
    // img.grayscale() call turned 1-channel white paper into
    // grey 76, so paper read 0.70 and the model read only "M".
    Uint8List pagePng(int channels) {
      final image = img.Image(width: 200, height: 50, numChannels: channels);
      img.fill(image,
          color: channels == 1
              ? img.ColorRgb8(255, 255, 255)
              : img.ColorRgb8(255, 255, 255));
      img.fillRect(image,
          x1: 20,
          y1: 15,
          x2: 60,
          y2: 35,
          color: img.ColorRgb8(0, 0, 0));
      return Uint8List.fromList(img.encodePng(image));
    }

    for (final channels in [1, 3]) {
      test('$channels-channel: paper is 0, ink is 1', () {
        final prepared = prepareImage(pagePng(channels));
        // Top-left corner is paper.
        expect(prepared.input[0], closeTo(0.0, 0.02));
        // Middle of the black block (x ~40/200 of content width).
        final contentWidth = (prepared.contentFraction * 512).round();
        final inkX = (contentWidth * 40 / 200).round();
        expect(prepared.input[24 * 512 + inkX], closeTo(1.0, 0.02));
        // Whole input is mostly paper, so the mean stays low.
        // The bug made the mean about 0.31 on the test page.
        final mean =
            prepared.input.reduce((a, b) => a + b) / prepared.input.length;
        expect(mean, lessThan(0.10));
      });
    }
  });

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
