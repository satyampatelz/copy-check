// Full page -> separate notebook lines.
// Simple classical method: count dark pixels in each row
// (horizontal projection), rows with writing form bands,
// each band is one line. No model here, only image maths.

import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class LineBand {
  final int top;
  final int bottom; // inclusive
  final int left;
  final int right; // inclusive
  const LineBand(this.top, this.bottom, this.left, this.right);
  int get height => bottom - top + 1;
}

class PageLine {
  final Uint8List stripBytes; // PNG of just this line
  final LineBand band;
  const PageLine(this.stripBytes, this.band);
}

// Split a whole page photo into line strips, top to bottom.
List<PageLine> splitPageIntoLines(Uint8List photoBytes, {int maxLines = 20}) {
  var image = img.decodeImage(photoBytes);
  if (image == null) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  image = img.bakeOrientation(image);
  // Keep it fast on a normal phone: very big photos shrink first.
  if (image.width > 1400) {
    image = img.copyResize(image, width: 1400);
  }
  image = img.grayscale(image);
  final bands = findLineBands(image);
  return [
    for (final band in bands.take(maxLines))
      PageLine(
        Uint8List.fromList(
          img.encodePng(
            img.copyCrop(
              image,
              x: band.left,
              y: band.top,
              width: band.right - band.left + 1,
              height: band.height,
            ),
          ),
        ),
        band,
      ),
  ];
}

// Find writing bands in a grey image. Exported for tests.
List<LineBand> findLineBands(img.Image image) {
  final w = image.width;
  final h = image.height;
  if (w == 0 || h == 0) return [];

  // Dark pixels per row. Ink is dark, paper is light.
  final rowInk = List<int>.filled(h, 0);
  final rowLeft = List<int>.filled(h, w);
  final rowRight = List<int>.filled(h, -1);
  for (var y = 0; y < h; y++) {
    var count = 0;
    for (var x = 0; x < w; x++) {
      if (image.getPixel(x, y).r < 165) {
        count++;
        if (x < rowLeft[y]) rowLeft[y] = x;
        if (x > rowRight[y]) rowRight[y] = x;
      }
    }
    rowInk[y] = count;
  }

  // Ruled notebook lines: a thin row that is dark across almost
  // the whole page is a printed rule, not writing. Ignore such
  // rows so rules do not join every line into one big band.
  var y = 0;
  while (y < h) {
    if (rowInk[y] > w * 0.72) {
      var end = y;
      while (end + 1 < h && rowInk[end + 1] > w * 0.72) {
        end++;
      }
      if (end - y + 1 <= 4) {
        for (var r = y; r <= end; r++) {
          rowInk[r] = 0;
        }
      }
      y = end + 1;
    } else {
      y++;
    }
  }

  // A row has writing if it holds more than a few dark pixels.
  final minRowInk = max(3, (w * 0.004).round());
  final bands = <List<int>>[]; // [top, bottom, inkPixels]
  y = 0;
  while (y < h) {
    if (rowInk[y] >= minRowInk) {
      final top = y;
      var ink = 0;
      while (y < h && rowInk[y] >= minRowInk) {
        ink += rowInk[y];
        y++;
      }
      bands.add([top, y - 1, ink]);
    } else {
      y++;
    }
  }
  if (bands.isEmpty) return [];

  // Drop tiny noise specks: very short bands with almost no ink.
  bands.removeWhere((b) => b[1] - b[0] + 1 < 4 || b[2] < w * 0.02);
  if (bands.isEmpty) return [];

  // Join bands that are close together: dots of i, matras and
  // descenders can split one written line into two bands.
  // The join gap grows with normal line height, but stays small
  // compared with the gap between two notebook lines.
  final heights = [for (final b in bands) b[1] - b[0] + 1]..sort();
  final medianHeight = heights[heights.length ~/ 2];
  final joinGap = max(5, min(26, (medianHeight * 0.55).round()));
  final merged = <List<int>>[bands.first];
  for (final band in bands.skip(1)) {
    final last = merged.last;
    if (band[0] - last[1] - 1 <= joinGap) {
      last[1] = band[1];
      last[2] += band[2];
    } else {
      merged.add(List.of(band));
    }
  }

  // Final filter + padding so letters are not cut at the edge.
  final result = <LineBand>[];
  for (final band in merged) {
    final height = band[1] - band[0] + 1;
    if (height < 8 || band[2] < w * 0.03) continue;
    var left = w, right = -1;
    for (var r = band[0]; r <= band[1]; r++) {
      if (rowRight[r] >= 0 && rowInk[r] > 0) {
        if (rowLeft[r] < left) left = rowLeft[r];
        if (rowRight[r] > right) right = rowRight[r];
      }
    }
    if (right < 0) continue;
    final padY = max(4, (height * 0.28).round());
    final padX = max(8, ((right - left) * 0.03).round());
    result.add(
      LineBand(
        max(0, band[0] - padY),
        min(h - 1, band[1] + padY),
        max(0, left - padX),
        min(w - 1, right + padX),
      ),
    );
  }
  return result;
}
