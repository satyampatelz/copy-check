// Real handwriting reader for Copy Check.
// The trained model lives inside the app as assets/copycheck.onnx,
// so reading works fully offline on the phone.

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:onnxruntime/onnxruntime.dart';

import 'page_lines.dart';

const modelChars =
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-x= .,!?'-";

class ReadLetter {
  final String char;
  final double confidence; // 0 to 1, how sure the model is
  final double xFraction; // where the letter sits in the line, 0 to 1
  const ReadLetter(this.char, this.confidence, this.xFraction);
}

class Reading {
  final String text;
  final List<ReadLetter> letters;
  const Reading(this.text, this.letters);
}

class HandwritingReader {
  OrtSession? _session;

  Future<void> load() async {
    if (_session != null) return;
    OrtEnv.instance.init();
    final raw = await rootBundle.load('assets/copycheck.onnx');
    final options = OrtSessionOptions();
    _session = OrtSession.fromBuffer(raw.buffer.asUint8List(), options);
  }

  // Run the model on one prepared line. Every native tensor is
  // released even when the run fails, so a bad line cannot
  // leak memory or poison the next line.
  Reading _runModel(Float32List input, double contentFraction) {
    final tensor = OrtValueTensor.createTensorWithDataList(input, [
      1,
      1,
      48,
      512,
    ]);
    final runOptions = OrtRunOptions();
    List<OrtValue?> outputs = const [];
    try {
      // Input name differs between model exports (v5: 'image',
      // v6: 'input'), so always use the session's own name.
      final inputName = _session!.inputNames.first;
      outputs = _session!.run(runOptions, {inputName: tensor});
      if (outputs.isEmpty) {
        throw Exception('The reading model gave no answer.');
      }
      final logits = flattenLogits(outputs.first?.value);
      return decodeCtc(logits, contentFraction: contentFraction);
    } finally {
      for (final o in outputs) {
        o?.release();
      }
      tensor.release();
      runOptions.release();
    }
  }

  // Read one notebook line from photo bytes.
  Future<Reading> readLine(Uint8List photoBytes) async {
    await load();
    // Image work runs off the UI isolate so the app stays smooth.
    final prepared = await compute(prepareImage, photoBytes);
    return _runModel(prepared.input, prepared.contentFraction);
  }

  // Read a whole notebook page: split into lines first,
  // then read every line with the same model. One bad line
  // never fails the whole page: it comes back empty with its
  // error noted, and the other lines still read.
  Future<PageResult> readPage(Uint8List photoBytes) async {
    await load();
    final split = await compute(splitPageBytes, photoBytes);
    // Prepare every strip in one background pass.
    final prepared = await compute(
      prepareAll,
      [for (final line in split.lines) line.stripBytes],
    );
    final out = <PageReading>[];
    for (var i = 0; i < split.lines.length; i++) {
      try {
        final p = prepared[i];
        if (p == null) throw Exception('This line could not be opened.');
        out.add(PageReading(
          split.lines[i],
          _runModel(p.input, p.contentFraction),
        ));
      } catch (e) {
        out.add(PageReading(
          split.lines[i],
          const Reading('', []),
          error: '$e',
        ));
      }
      // Let the UI breathe between model runs.
      await Future<void>.delayed(Duration.zero);
    }
    return PageResult(out,
        totalFound: split.totalFound, maxLines: split.maxLines);
  }
}

class PageReading {
  final PageLine line;
  final Reading reading;
  final String? error; // set when this one line could not be read
  const PageReading(this.line, this.reading, {this.error});
}

class PageResult {
  final List<PageReading> readings;
  final int totalFound; // lines on the page, before the cap
  final int maxLines;
  const PageResult(this.readings,
      {required this.totalFound, required this.maxLines});
  bool get truncated => totalFound > readings.length;
}

// Photo -> model input, exactly like training (build_v6.py prep):
// height becomes 48, width keeps the same shape (no stretching),
// the line sits on the left of a white 512x48 page, ink = 1.
// Stretching a short line to full 512 width made letters fat
// and the model misread them (test page: 0/6 lines exact when
// stretched, 6/6 exact with this shape-keeping resize).
//
// contentFraction = how much of the 512 width the line fills.
// Letter positions from the model are mapped back with it, so
// boxes land on the right place in the line strip photo.
class PreparedLine {
  final Float32List input;
  final double contentFraction;
  const PreparedLine(this.input, this.contentFraction);
}

PreparedLine prepareImage(
  Uint8List photoBytes,
) {
  var image = img.decodeImage(photoBytes);
  if (image == null) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  image = img.bakeOrientation(image);
  // A huge direct photo shrinks first; line strips are already
  // small, so this does not change page reading.
  if (image.width > 1600) {
    image = img.copyResize(image, width: 1600);
  }
  if (image.height <= 0 || image.width <= 0) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  // Do NOT call img.grayscale() here. Line strips are already
  // 1-channel grey PNGs, and grayscale() on a 1-channel image
  // treats green/blue as 0, so white paper (255) becomes
  // 0.299*255 = 76. The model then saw grey paper everywhere
  // (ink value 0.70 instead of 0) and read only "M" on the
  // phone. Grey is worked out by hand below instead.
  final newWidth = max(32, min(512, (image.width * 48) ~/ image.height));
  final resized = img.copyResize(
    image,
    width: newWidth,
    height: 48,
    interpolation: img.Interpolation.linear,
  );
  final out = Float32List(512 * 48); // paper = 0 everywhere first
  for (var y = 0; y < 48; y++) {
    for (var x = 0; x < newWidth; x++) {
      final p = resized.getPixel(x, y);
      // 1-channel strip: the channel itself is the grey value.
      // Colour photo: normal luminance from red/green/blue.
      final greyValue = resized.numChannels == 1
          ? p.r.toDouble()
          : (p.r * 299 + p.g * 587 + p.b * 114) / 1000.0;
      out[y * 512 + x] = 1.0 - greyValue / 255.0; // ink 1, paper 0
    }
  }
  return PreparedLine(out, newWidth / 512);
}

// Prepare many strips in one background-isolate pass. A strip
// that fails becomes null instead of failing the whole page.
List<PreparedLine?> prepareAll(
  List<Uint8List> strips,
) {
  return [
    for (final strip in strips)
      () {
        try {
          return prepareImage(strip);
        } catch (_) {
          return null;
        }
      }(),
  ];
}

// Model output comes as nested lists [1][64][74]. Flatten to
// 64 rows, checking the shape so a strange output gives a
// clear error for that line instead of a crash.
List<List<double>> flattenLogits(dynamic value) {
  if (value is! List || value.isEmpty) {
    throw const FormatException('Model output is empty.');
  }
  final rows = value.first;
  if (rows is! List || rows.isEmpty) {
    throw const FormatException('Model output has no steps.');
  }
  return [
    for (final row in rows)
      if (row is List && row.isNotEmpty)
        [
          for (final v in row)
            if (v is num && v.isFinite)
              v.toDouble()
            else
              throw const FormatException('Model output is not a number.'),
        ]
      else
        throw const FormatException('Model output row is empty.'),
  ];
}

// CTC greedy decode: pick best letter each step, drop blanks/repeats.
// contentFraction: the line fills only this much of the 512-wide
// model page (see prepareImage), so a model position is divided
// by it to get the position inside the line strip photo.
Reading decodeCtc(
  List<List<double>> logits, {
  double contentFraction = 1.0,
}) {
  final fraction =
      (contentFraction.isFinite && contentFraction > 0 && contentFraction <= 1)
          ? contentFraction
          : 1.0;
  final letters = <ReadLetter>[];
  var previous = 0;
  for (var t = 0; t < logits.length; t++) {
    final row = logits[t];
    if (row.isEmpty) continue;
    var best = 0;
    for (var i = 1; i < row.length; i++) {
      if (row[i] > row[best]) best = i;
    }
    if (best != 0 && best != previous && best - 1 < modelChars.length) {
      // confidence = softmax probability of the best letter
      final top = row.reduce(max);
      var sum = 0.0;
      for (final v in row) {
        sum += exp(v - top);
      }
      final confidence = sum > 0 ? exp(row[best] - top) / sum : 0.0;
      final xInStrip = ((t + 0.5) / logits.length) / fraction;
      letters.add(
        ReadLetter(
          modelChars[best - 1],
          confidence,
          xInStrip.clamp(0.0, 1.0),
        ),
      );
    }
    previous = best;
  }
  // Spaces at the start/end are not letters the child wrote.
  // Drop them so text, letters and confidences stay in step.
  while (letters.isNotEmpty && letters.first.char == ' ') {
    letters.removeAt(0);
  }
  while (letters.isNotEmpty && letters.last.char == ' ') {
    letters.removeLast();
  }
  return Reading(letters.map((l) => l.char).join(), letters);
}
