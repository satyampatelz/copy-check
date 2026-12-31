// Full page -> separate notebook lines.
// Simple classical method: find ink pixels (darker than the
// paper around them, so light pencil and shadow both work),
// count ink in each row, rows with writing form bands, each
// band is one line. Printed red margin, ruled lines and a
// small photo tilt are removed first. No model here, only
// image maths. Runs in a background isolate (see reader.dart).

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

// Result of splitting a page. If the page has more lines than
// the cap, totalFound says how many there really were, so the
// app can tell the teacher instead of silently dropping lines.
class PageSplit {
  final List<PageLine> lines;
  final int totalFound;
  final int maxLines;
  const PageSplit(this.lines, this.totalFound, this.maxLines);
  bool get truncated => totalFound > lines.length;
}

// Split a whole page photo into line strips, top to bottom.
PageSplit splitPage(Uint8List photoBytes, {int maxLines = 30}) {
  var image = img.decodeImage(photoBytes);
  if (image == null) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  image = img.bakeOrientation(image);
  // Keep it fast on a normal phone: very big photos shrink first.
  if (image.width > 1400) {
    image = img.copyResize(image, width: 1400);
  }
  final processed = _processPage(image);
  final bands = processed.bands;
  final page = processed.image;
  return PageSplit(
    [
      for (final band in bands.take(maxLines))
        PageLine(
          Uint8List.fromList(
            img.encodePng(
              img.copyCrop(
                page,
                x: band.left,
                y: band.top,
                width: band.right - band.left + 1,
                height: band.height,
              ),
            ),
          ),
          band,
        ),
    ],
    bands.length,
    maxLines,
  );
}

// Top-level entry so reader.dart can run this with compute().
PageSplit splitPageBytes(Uint8List photoBytes) => splitPage(photoBytes);

List<PageLine> splitPageIntoLines(Uint8List photoBytes, {int maxLines = 30}) =>
    splitPage(photoBytes, maxLines: maxLines).lines;

// Find writing bands in a page image. Exported for tests.
// Bands are in the straightened page's coordinates.
List<LineBand> findLineBands(img.Image image) => _processPage(image).bands;

// ---- page cleaning + band finding ----

class _Processed {
  final img.Image image; // cleaned grey page, strips are cut from this
  final List<LineBand> bands;
  const _Processed(this.image, this.bands);
}

_Processed _processPage(img.Image image) {
  final w = image.width;
  final h = image.height;
  if (w == 0 || h == 0) return _Processed(image, const []);

  // Grey values, with the printed red margin whitened first
  // while colour is still available. Light pink/red print has
  // red much higher than green/blue; red pen is dark (low
  // green), so it is kept.
  var grey = _greyValues(image);
  var mask = _inkMask(grey, w, h);
  _removeMarginColumns(grey, mask, w, h);

  // Straighten a tilted photo (up to about 10 degrees; a
  // phone photo is often more than 6 degrees off). Only
  // when the tilt is clear, so straight pages stay untouched.
  // Without this, one written line slopes across several
  // ruled rows and every band holds 2-3 lines.
  final tilt = _estimateTilt(mask, w, h);
  if (tilt != 0) {
    grey = _rotateGrey(grey, w, h, -tilt);
    mask = _inkMask(grey, w, h);
    _removeMarginColumns(grey, mask, w, h);
    }

  final bands = _bandsFromMask(mask, w, h);

  // Fade printed ruled lines inside the strips. The model
  // learned with faint rules; a dark blue/grey rule joins the
  // words together and spaces disappear ("applemang").
  _fadeRuledRows(grey, mask, w, h);

  // Flatten uneven light: paper becomes white everywhere, so
  // a shadowed corner reads like the rest of the page. The
  // strip the teacher sees is this cleaned line.
  final flat = _flatten(grey, w, h);
  final cleaned = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: flat.buffer,
    numChannels: 1,
  );
  return _Processed(cleaned, bands);
}

// Luminance per pixel; printed red margin becomes white.
Uint8List _greyValues(img.Image image) {
  final w = image.width;
  final h = image.height;
  final grey = Uint8List(w * h);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      final p = image.getPixel(x, y);
      final r = p.r.toInt();
      final g = p.g.toInt();
      final b = p.b.toInt();
      if (r > 120 && r - g > 35 && r - b > 35 && g > 65) {
        grey[i] = 255; // printed red margin / pink rule
      } else {
        grey[i] = (r * 299 + g * 587 + b * 114) ~/ 1000;
      }
    }
  }
  return grey;
}

// Local paper brightness around every pixel (box blur via an
// integral image). Window is odd and about 51px at page size.
Float64List _localMean(Uint8List grey, int w, int h, int win) {
  final integral = Float64List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var rowSum = 0.0;
    final srcRow = y * w;
    final dstRow = (y + 1) * (w + 1);
    final upRow = y * (w + 1);
    for (var x = 0; x < w; x++) {
      rowSum += grey[srcRow + x];
      integral[dstRow + x + 1] = integral[upRow + x + 1] + rowSum;
    }
  }
  final half = win ~/ 2;
  final mean = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    final y0 = max(0, y - half);
    final y1 = min(h, y + half + 1);
    for (var x = 0; x < w; x++) {
      final x0 = max(0, x - half);
      final x1 = min(w, x + half + 1);
      final sum = integral[y1 * (w + 1) + x1] -
          integral[y0 * (w + 1) + x1] -
          integral[y1 * (w + 1) + x0] +
          integral[y0 * (w + 1) + x0];
      mean[y * w + x] = sum / ((x1 - x0) * (y1 - y0));
    }
  }
  return mean;
}

// Ink = clearly darker than the paper around it. This catches
// light pencil (grey ~200 on white paper) and ignores shadow
// (dark paper, but evenly dark, so not ink).
Uint8List _inkMask(Uint8List grey, int w, int h) {
  final mean = _localMean(grey, w, h, 51);
  final mask = Uint8List(w * h);
  for (var i = 0; i < grey.length; i++) {
    if (grey[i] < mean[i] - 25) mask[i] = 1;
  }
  return mask;
}

// A printed margin is a narrow column of ink running almost
// the whole page height. Whiten such columns (and their
// neighbours) so the margin never joins lines together or
// appears inside a line strip. Wide dark areas are shadow or
// photo edge, not a margin, and are left alone.
void _removeMarginColumns(Uint8List grey, Uint8List mask, int w, int h) {
  final colInk = List<int>.filled(w, 0);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      colInk[x] += mask[row + x];
    }
  }
  var x = 0;
  while (x < w) {
    if (colInk[x] <= h * 0.6) {
      x++;
      continue;
    }
    var end = x;
    while (end + 1 < w && colInk[end + 1] > h * 0.6) {
      end++;
    }
    if (end - x + 1 <= 10) {
      for (var c = max(0, x - 1); c <= min(w - 1, end + 1); c++) {
        for (var y = 0; y < h; y++) {
          grey[y * w + c] = 255;
          mask[y * w + c] = 0;
        }
      }
    }
    x = end + 1;
  }
}

// Tilt of the writing in degrees (positive = lines slope down
// to the right), or 0 when the page is straight enough. Tries
// angles and keeps the one where ink rows line up sharpest.
double _estimateTilt(Uint8List mask, int w, int h) {
  final xs = <int>[];
  final ys = <int>[];
  // Ignore a border frame: the dark table / page edge around
  // the notebook is straight in the photo even when the page
  // itself is tilted, and it used to fool this estimate.
  final bx = (w * 0.03).round();
  final by = (h * 0.03).round();
  var total = 0;
  for (var y = by; y < h - by; y++) {
    final row = y * w;
    for (var x = bx; x < w - bx; x++) {
      if (mask[row + x] == 1) total++;
    }
  }
  if (total < 2000) return 0;
  final stride = max(1, total ~/ 30000);
  var seen = 0;
  for (var y = by; y < h - by; y++) {
    final row = y * w;
    for (var x = bx; x < w - bx; x++) {
      if (mask[row + x] == 1 && seen++ % stride == 0) {
        xs.add(x);
        ys.add(y);
      }
    }
  }
  final cx = xs.reduce((a, b) => a + b) / xs.length;
  final cy = ys.reduce((a, b) => a + b) / ys.length;

  double score(double deg) {
    final t = deg * pi / 180;
    final s = sin(t);
    final c = cos(t);
    final counts = <int, int>{};
    for (var i = 0; i < xs.length; i++) {
      final yr = (-(xs[i] - cx) * s + (ys[i] - cy) * c).round();
      counts[yr] = (counts[yr] ?? 0) + 1;
    }
    var sum = 0.0;
    for (final n in counts.values) {
      sum += n * n;
    }
    return sum;
  }

  var bestDeg = 0.0;
  var bestScore = -1.0;
  for (var deg = -10.0; deg <= 10.01; deg += 0.5) {
    final sc = score(deg);
    if (sc > bestScore) {
      bestScore = sc;
      bestDeg = deg;
    }
  }
  // Refine around the winner: half a degree of leftover tilt
  // still moves a line by ~8px across a 900px page.
  final coarse = bestDeg;
  for (var deg = coarse - 0.5; deg <= coarse + 0.51; deg += 0.1) {
    if (deg < -10 || deg > 10) continue;
    final sc = score(deg);
    if (sc > bestScore) {
      bestScore = sc;
      bestDeg = deg;
    }
  }
  // Only straighten a clear tilt. The old bar (15% sharper)
  // rejected real 2-5 degree tilts on ruled pages, and then
  // every band held 2-3 lines. 3% sharper at >=0.7 degree
  // was the measured sweet spot on real pages.
  if (bestDeg.abs() < 0.7 || bestScore < score(0) * 1.03) return 0;
  return bestDeg;
}

// Rotate grey values by [deg] degrees clockwise on screen,
// same size, white outside the original page.
Uint8List _rotateGrey(Uint8List grey, int w, int h, double deg) {
  final t = deg * pi / 180;
  final c = cos(t);
  final s = sin(t);
  final cx = (w - 1) / 2;
  final cy = (h - 1) / 2;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final dy = y - cy;
    for (var x = 0; x < w; x++) {
      final dx = x - cx;
      // Inverse map: where this output pixel came from.
      final srcX = cx + dx * c + dy * s;
      final srcY = cy - dx * s + dy * c;
      final x0 = srcX.floor();
      final y0 = srcY.floor();
      if (x0 < 0 || y0 < 0 || x0 >= w - 1 || y0 >= h - 1) {
        out[y * w + x] = 255;
        continue;
      }
      final fx = srcX - x0;
      final fy = srcY - y0;
      final i = y0 * w + x0;
      final v = grey[i] * (1 - fx) * (1 - fy) +
          grey[i + 1] * fx * (1 - fy) +
          grey[i + w] * (1 - fx) * fy +
          grey[i + w + 1] * fx * fy;
      out[y * w + x] = v.round().clamp(0, 255);
    }
  }
  return out;
}

// A ruled line is a thin row that is ink across almost the
// whole page. Fade such rows to a faint line (just darker
// than the paper above/below, like the rules the model
// learned with), but keep real ink: where a letter stroke
// crosses the rule, the pixels above and below are dark too,
// so those pixels stay dark. Bands are already found, so
// this only changes what the strip looks like.
void _fadeRuledRows(Uint8List grey, Uint8List mask, int w, int h) {
  final rowInk = List<int>.filled(h, 0);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var count = 0;
    for (var x = 0; x < w; x++) {
      count += mask[row + x];
    }
    rowInk[y] = count;
  }
  final src = Uint8List.fromList(grey);
  var y = 0;
  while (y < h) {
    if (rowInk[y] <= w * 0.72) {
      y++;
      continue;
    }
    var end = y;
    while (end + 1 < h && rowInk[end + 1] > w * 0.72) {
      end++;
    }
    if (end - y + 1 <= 4) {
      final aboveRow = max(0, y - 1) * w;
      final belowRow = min(h - 1, end + 1) * w;
      for (var r = y; r <= end; r++) {
        final row = r * w;
        for (var x = 0; x < w; x++) {
          final paper = min(src[aboveRow + x], src[belowRow + x]);
          if (paper > src[row + x] + 25) {
            grey[row + x] = max(0, paper - 18);
          }
        }
      }
    }
    y = end + 1;
  }
}

// Paper becomes white everywhere; ink keeps its darkness
// relative to the paper around it.
Uint8List _flatten(Uint8List grey, int w, int h) {
  final mean = _localMean(grey, w, h, 81);
  final out = Uint8List(w * h);
  for (var i = 0; i < grey.length; i++) {
    out[i] = (grey[i] - mean[i] + 250).round().clamp(0, 255);
  }
  return out;
}

List<LineBand> _bandsFromMask(Uint8List maskIn, int w, int h) {
  // Work on a copy with printed rules / margin / background
  // edges removed (see _removeLongRuns). The caller's mask
  // stays whole for ruled-line fading in the strips.
  final mask = Uint8List.fromList(maskIn);
  _removeLongRuns(mask, w, h);
  // Ink pixels per row, and leftmost/rightmost ink per row.
  final rowInk = List<int>.filled(h, 0);
  final rowLeft = List<int>.filled(h, w);
  final rowRight = List<int>.filled(h, -1);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var count = 0;
    for (var x = 0; x < w; x++) {
      if (mask[row + x] == 1) {
        count++;
        if (x < rowLeft[y]) rowLeft[y] = x;
        if (x > rowRight[y]) rowRight[y] = x;
      }
    }
    rowInk[y] = count;
  }

  // Ruled notebook lines: a thin row that is ink across almost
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

  // A row has writing if it holds more than a few ink pixels.
  // The limit must stay above what printed vertical margin
  // lines alone put in a row (a few pixels in every row of
  // the page): at 2-3 px they join the whole page into one
  // giant band and only 1-2 "lines" are read.
  final minRowInk = max(8, (w * 0.012).round());
  // Distance between two ruled lines on this page. Almost
  // every decision below (join pieces? split a tall band?
  // how much padding?) is measured against this, not against
  // the bands themselves: when bands already hold 2-3 lines,
  // their median height lies and nothing ever splits.
  final pitch = _estimatePitch(rowInk, w);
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

  // Drop tiny noise specks. Limits stay low so a short line
  // like "a" or "7" is kept.
  bands.removeWhere((b) => b[1] - b[0] + 1 < 3 || b[2] < max(12, w * 0.006));
  if (bands.isEmpty) return [];

  // Join pieces of one written line: dots of i, matras and
  // descenders can split a line into two bands. Only a small
  // piece very close to a line joins it. The old rule joined
  // across gaps of half a line height, which glued the next
  // written line on as well (bands of 2-3 lines on the phone).
  final merged = <List<int>>[bands.first];
  for (final band in bands.skip(1)) {
    final last = merged.last;
    final gap = band[0] - last[1] - 1;
    final lastHeight = last[1] - last[0] + 1;
    final bandHeight = band[1] - band[0] + 1;
    if (gap <= max(4, pitch * 0.14) &&
        min(lastHeight, bandHeight) <= pitch * 0.5) {
      last[1] = band[1];
      last[2] += band[2];
    } else {
      merged.add(List.of(band));
    }
  }

  // Lines that touch each other form one tall band. Split a
  // band taller than about 1.35 ruled-line spacings at the
  // weakest row near where the line boundary should be,
  // again and again, until pieces are one line each.
  final pieces = <List<int>>[];
  for (final band in merged) {
    for (final piece in _splitTall(band[0], band[1], rowInk, pitch)) {
      var ink = 0;
      for (var r = piece[0]; r <= piece[1]; r++) {
        ink += rowInk[r];
      }
      pieces.add([piece[0], piece[1], ink]);
    }
  }

  // Final filter + padding so letters are not cut at the edge.
  final result = <LineBand>[];
  for (final band in pieces) {
    final height = band[1] - band[0] + 1;
    if (height < 6 || band[2] < max(20, w * 0.008)) continue;
    // A very thin, sparse band is a leftover ruled line or
    // page edge, not writing (real lines are ~pitch tall and
    // hold far more ink). Keep thin bands only when dense,
    // like an underline-heavy short line.
    if (height < pitch * 0.28 && band[2] < w * 0.05) continue;
    var left = w, right = -1;
    for (var r = band[0]; r <= band[1]; r++) {
      if (rowRight[r] >= 0 && rowInk[r] > 0) {
        if (rowLeft[r] < left) left = rowLeft[r];
        if (rowRight[r] > right) right = rowRight[r];
      }
    }
    if (right < 0) continue;
    // Trim stray specks / margin remnants at the edges: an
    // edge column with almost no ink in this band is not part
    // of the first or last letter.
    final colInk = List<int>.filled(w, 0);
    for (var r = band[0]; r <= band[1]; r++) {
      final row = r * w;
      for (var x = left; x <= right; x++) {
        colInk[x] += mask[row + x];
      }
    }
    final need = max(3, (height * 0.06).round());
    while (left < right && colInk[left] < need) {
      left++;
    }
    while (right > left && colInk[right] < need) {
      right--;
    }
    // Modest padding: 28% of band height on both sides
    // pulled the lines above and below into every strip, so
    // even a correctly cut line showed 3 lines in the photo.
    final padY = max(3, min((height * 0.22).round(), (pitch * 0.28).round()));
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

// Printed ruled lines, the vertical margin and dark
// background around the page are long straight runs of ink.
// On a tilted phone photo every single row crosses a ruled
// line somewhere, so without this the whole page joins into
// one giant band and only 1-2 "lines" are read. Letter
// strokes are short runs, so clearing runs longer than a
// word-width (across) or a few line-heights (down) keeps
// the writing and removes the print/background.
void _removeLongRuns(Uint8List mask, int w, int h) {
  final maxRunX = max(60, (w * 0.16).round());
  final maxRunY = max(90, (h * 0.10).round());
  // Horizontal runs.
  for (var y = 0; y < h; y++) {
    final row = y * w;
    var x = 0;
    while (x < w) {
      if (mask[row + x] == 0) {
        x++;
        continue;
      }
      var end = x;
      while (end + 1 < w && mask[row + end + 1] == 1) {
        end++;
      }
      if (end - x + 1 >= maxRunX) {
        for (var c = x; c <= end; c++) {
          mask[row + c] = 0;
        }
      }
      x = end + 1;
    }
  }
  // Vertical runs.
  for (var x = 0; x < w; x++) {
    var y = 0;
    while (y < h) {
      if (mask[y * w + x] == 0) {
        y++;
        continue;
      }
      var end = y;
      while (end + 1 < h && mask[(end + 1) * w + x] == 1) {
        end++;
      }
      if (end - y + 1 >= maxRunY) {
        for (var r = y; r <= end; r++) {
          mask[r * w + x] = 0;
        }
      }
      y = end + 1;
    }
  }
}

// Distance between ruled lines, from the row-ink profile:
// writing repeats every pitch rows, so the profile matches
// itself best when shifted by one pitch (autocorrelation).
// Falls back to a typical notebook spacing when the page has
// too little writing to measure.
int _estimatePitch(List<int> rowInk, int w) {
  final h = rowInk.length;
  final fallback = max(36, (w * 0.08).round());
  if (h < 200) return fallback;
  // Smooth a little so single dark rows do not dominate.
  final smooth = List<double>.filled(h, 0);
  for (var y = 0; y < h; y++) {
    var sum = 0.0;
    var n = 0;
    for (var k = -2; k <= 2; k++) {
      final yy = y + k;
      if (yy >= 0 && yy < h) {
        sum += rowInk[yy];
        n++;
      }
    }
    smooth[y] = sum / n;
  }
  final mean = smooth.reduce((a, b) => a + b) / h;
  for (var y = 0; y < h; y++) {
    smooth[y] -= mean;
  }
  final lo = max(28, (w * 0.05).round());
  final hi = min(h ~/ 3, (w * 0.15).round());
  if (hi <= lo) return fallback;
  final scores = <int, double>{};
  var best = -1e18;
  for (var lag = lo; lag <= hi; lag++) {
    var sum = 0.0;
    for (var y = 0; y + lag < h; y++) {
      sum += smooth[y] * smooth[y + lag];
    }
    scores[lag] = sum / (h - lag);
    if (scores[lag]! > best) best = scores[lag]!;
  }
  if (best <= 0) return fallback;
  // Smallest lag that is nearly as good as the best: twice
  // the pitch also matches well, and picking it would make
  // every band look one line tall again.
  for (var lag = lo; lag <= hi; lag++) {
    if (scores[lag]! >= best * 0.90) return lag;
  }
  return fallback;
}

// Split [top, bottom] into one piece per written line. A
// band up to ~1.35 pitches tall is one line (ascenders and
// descenders included). Taller bands hold 2+ lines: cut at
// the weakest row near the expected boundary, then repeat.
List<List<int>> _splitTall(
    int top, int bottom, List<int> rowInk, int pitch) {
  final height = bottom - top + 1;
  if (height <= pitch * 1.35) {
    return [
      [top, bottom]
    ];
  }
  final n = max(2, (height / pitch).round());
  final target = top + height / n;
  final lo = max(top + (pitch * 0.45).round(),
      (target - pitch * 0.4).round());
  final hi = min(bottom - (pitch * 0.45).round(),
      (target + pitch * 0.4).round());
  if (hi <= lo) {
    return [
      [top, bottom]
    ];
  }
  var valley = lo;
  for (var r = lo; r <= hi; r++) {
    if (rowInk[r] < rowInk[valley]) valley = r;
  }
  return [
    ..._splitTall(top, valley - 1, rowInk, pitch),
    ..._splitTall(valley + 1, bottom, rowInk, pitch),
  ];
}
