import 'package:copy_check/page_lines.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

// Draw a fake notebook page: ruled lines plus word-like
// black blocks on some rows, like a child wrote there.
img.Image fakePage(List<int> writtenRows) {
  final page = img.Image(width: 600, height: 520);
  img.fill(page, color: img.ColorRgb8(255, 255, 255));
  // Printed ruled lines across the whole page.
  for (var y = 60; y < 520; y += 70) {
    img.fillRect(page,
        x1: 0, y1: y, x2: 599, y2: y + 1, color: img.ColorRgb8(90, 90, 90));
  }
  // Writing: a few dark blocks sitting on the rule.
  for (final row in writtenRows) {
    final base = 60 + row * 70;
    for (var word = 0; word < 3; word++) {
      final x = 60 + word * 150;
      img.fillRect(page,
          x1: x,
          y1: base - 34,
          x2: x + 90,
          y2: base - 4,
          color: img.ColorRgb8(20, 20, 20));
    }
  }
  return img.grayscale(page);
}

void main() {
  test('full page splits into one band per written line', () {
    final bands = findLineBands(fakePage([0, 1, 2, 4]));
    expect(bands.length, 4);
    // Top to bottom order.
    for (var i = 1; i < bands.length; i++) {
      expect(bands[i].top, greaterThan(bands[i - 1].top));
    }
  });

  test('single written line gives one band', () {
    final bands = findLineBands(fakePage([2]));
    expect(bands.length, 1);
  });

  test('blank ruled page gives no bands', () {
    final bands = findLineBands(fakePage([]));
    expect(bands.length, 0);
  });
}
