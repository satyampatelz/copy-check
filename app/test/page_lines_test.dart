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

  loop2Tests();
}

// Colour page with word-like blocks, for margin / pencil /
// shadow / tilt variants. Blocks start at x=110, like writing
// after a printed margin.
img.Image colourPage({
  List<int> rows = const [0, 1, 2, 4],
  img.Color? ink,
  bool margin = false,
  bool shadow = false,
  int spacing = 70,
  int blockHeight = 30,
  int height = 520,
}) {
  final page = img.Image(width: 600, height: height);
  if (shadow) {
    // Paper dark on the left (grey 140), white on the right.
    for (var x = 0; x < 600; x++) {
      final v = 140 + (115 * x ~/ 600);
      img.fillRect(page,
          x1: x, y1: 0, x2: x, y2: height - 1, color: img.ColorRgb8(v, v, v));
    }
  } else {
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
  }
  if (margin) {
    // Dark printed red margin, full page height.
    img.fillRect(page,
        x1: 70,
        y1: 0,
        x2: 73,
        y2: height - 1,
        color: img.ColorRgb8(190, 60, 60));
  }
  for (final row in rows) {
    final base = 60 + row * spacing;
    for (var word = 0; word < 3; word++) {
      final x = 110 + word * 150;
      img.fillRect(page,
          x1: x,
          y1: base - blockHeight,
          x2: x + 90,
          y2: base - 4,
          color: ink ?? img.ColorRgb8(20, 20, 100));
    }
  }
  return page;
}

void loop2Tests() {
  test('dark red margin does not join lines or enter strips', () {
    final bands = findLineBands(colourPage(margin: true));
    expect(bands.length, 4);
    for (final b in bands) {
      expect(b.left, greaterThan(85));
    }
  });

  test('light pencil writing is found', () {
    final bands = findLineBands(colourPage(ink: img.ColorRgb8(198, 198, 198)));
    expect(bands.length, 4);
  });

  test('shadow gradient page still splits into lines', () {
    final bands = findLineBands(colourPage(shadow: true, margin: true));
    expect(bands.length, 4);
  });

  test('tilted page is straightened and splits', () {
    for (final angle in [3, -4, 9, -10]) {
      final page = colourPage(margin: true)
        ..backgroundColor = img.ColorRgb8(255, 255, 255);
      final tilted = img.copyRotate(page, angle: angle);
      final bands = findLineBands(tilted);
      expect(bands.length, 4, reason: 'angle $angle');
      for (final b in bands) {
        expect(b.height, lessThan(95), reason: 'angle $angle band $b');
      }
    }
  });

  test('short line among normal lines is kept', () {
    final page = colourPage(rows: [0, 2, 3]);
    // One small "7"-like block on row 1.
    img.fillRect(page,
        x1: 110,
        y1: 60 + 70 - 24,
        x2: 126,
        y2: 60 + 70 - 4,
        color: img.ColorRgb8(20, 20, 100));
    expect(findLineBands(page).length, 4);
  });

  test('single small line alone is kept', () {
    final page = img.Image(width: 600, height: 300);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    img.fillRect(page,
        x1: 110, y1: 80, x2: 126, y2: 102, color: img.ColorRgb8(20, 20, 100));
    expect(findLineBands(page).length, 1);
  });

  test('tightly spaced full lines stay separate', () {
    final bands = findLineBands(
        colourPage(rows: [0, 1, 2, 3, 4, 5], spacing: 48, blockHeight: 36));
    expect(bands.length, 6);
  });

  test('touching lines split at the valley', () {
    final page = colourPage(rows: [0, 1, 2, 3], spacing: 46, blockHeight: 38);
    // Thin descender strokes joining each line to the next.
    for (var row = 0; row < 3; row++) {
      final base = 60 + row * 46;
      img.fillRect(page,
          x1: 200,
          y1: base - 4,
          x2: 202,
          y2: base + 46 - 38,
          color: img.ColorRgb8(20, 20, 100));
    }
    expect(findLineBands(page).length, 4);
  });

  test('blank lines between written lines are skipped', () {
    expect(
        findLineBands(colourPage(rows: [0, 2, 4, 6], height: 620)).length, 4);
  });

  test('dark ruled line is faded inside strips, ink crossing stays', () {
    final page = colourPage(rows: [0, 1, 2, 4]);
    // Dark blue printed rules across the whole page, like a
    // real notebook. Unfaded, they join words and the model
    // drops the spaces between them.
    for (var y = 60; y < 520; y += 70) {
      img.fillRect(page,
          x1: 0, y1: y, x2: 599, y2: y + 2, color: img.ColorRgb8(90, 110, 180));
    }
    final split = splitPage(img.encodePng(page));
    expect(split.lines.length, 4);
    for (final line in split.lines) {
      final strip = img.decodeImage(line.stripBytes)!;
      for (var y = 0; y < strip.height; y++) {
        var dark = 0;
        for (var x = 0; x < strip.width; x++) {
          if (strip.getPixel(x, y).r < 150) dark++;
        }
        // No row is a dark line across the whole strip.
        expect(dark, lessThan(strip.width * 0.72),
            reason: 'strip row $y still has a dark rule');
      }
      // The writing itself is still dark somewhere in the strip.
      var darkTotal = 0;
      for (var y = 0; y < strip.height; y++) {
        for (var x = 0; x < strip.width; x++) {
          if (strip.getPixel(x, y).r < 150) darkTotal++;
        }
      }
      expect(darkTotal, greaterThan(500));
    }
  });

  test('full tilted ruled page with margin gives every line', () {
    // Regression: real phone photo of a full notebook page
    // gave 1-2 giant bands. Tilted rules + vertical margin
    // put ink in every row and joined the whole page.
    final page = img.Image(width: 900, height: 1500);
    img.fill(page, color: img.ColorRgb8(60, 60, 60)); // dark table
    img.fillRect(page,
        x1: 40, y1: 40, x2: 860, y2: 1400, color: img.ColorRgb8(255, 255, 255));
    // Vertical margin lines.
    for (final x in [130, 136]) {
      img.fillRect(page,
          x1: x, y1: 40, x2: x + 2, y2: 1400, color: img.ColorRgb8(90, 90, 90));
    }
    // Ruled lines + writing blocks, 14 written lines.
    for (var row = 0; row < 20; row++) {
      final base = 140 + row * 62;
      img.fillRect(page,
          x1: 40, y1: base, x2: 860, y2: base + 2,
          color: img.ColorRgb8(90, 110, 180));
      if (row < 14) {
        for (var word = 0; word < 4; word++) {
          final x = 170 + word * 160;
          img.fillRect(page,
              x1: x, y1: base - 34, x2: x + 100, y2: base - 5,
              color: img.ColorRgb8(20, 20, 100));
        }
      }
    }
    page.backgroundColor = img.ColorRgb8(60, 60, 60);
    final tilted = img.copyRotate(page, angle: 2.5);
    final bands = findLineBands(tilted);
    expect(bands.length, greaterThanOrEqualTo(12),
        reason: 'bands: ${bands.map((b) => b.height).toList()}');
    for (final b in bands) {
      expect(b.height, lessThan(400), reason: 'giant band $b');
    }
  });


  test('tilted tight lines are one band each, not 2-3 lines', () {
    // Regression 31 Dec: Sat phone screenshots showed bands
    // holding 2-3 handwritten lines on a tilted page.
    for (final angle in [5, -6, 8]) {
      final page = colourPage(
          rows: [0, 1, 2, 3, 4, 5], spacing: 56, blockHeight: 34, height: 560)
        ..backgroundColor = img.ColorRgb8(255, 255, 255);
      final tilted = img.copyRotate(page, angle: angle.toDouble());
      final bands = findLineBands(tilted);
      expect(bands.length, 6,
          reason: 'angle $angle heights ${bands.map((b) => b.height).toList()}');
      for (final b in bands) {
        expect(b.height, lessThan(84), reason: 'angle $angle');
      }
    }
  });

  test('more than 30 lines reports the true total', () {
    final page = colourPage(
        rows: [for (var i = 0; i < 35; i++) i], spacing: 70, height: 2600);
    final split = splitPage(img.encodePng(page));
    expect(split.lines.length, 30);
    expect(split.totalFound, 35);
    expect(split.truncated, isTrue);
  });
}
