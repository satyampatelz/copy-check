// Real handwriting reader for Copy Check.
// The trained model lives inside the app as assets/copycheck.onnx,
// so reading works fully offline on the phone.

import 'dart:math';
import 'dart:typed_data';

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

  // Read one notebook line from photo bytes.
  Future<Reading> readLine(Uint8List photoBytes) async {
    await load();
    final prepared = prepareImage(photoBytes);
    final input = prepared.input;
    final tensor = OrtValueTensor.createTensorWithDataList(input, [
      1,
      1,
      48,
      512,
    ]);
    final runOptions = OrtRunOptions();
    final outputs = _session!.run(runOptions, {'image': tensor});
    tensor.release();
    runOptions.release();
    final logits = flattenLogits(outputs.first?.value);
    for (final o in outputs) {
      o?.release();
    }
    return decodeCtc(logits, contentFraction: prepared.contentFraction);
  }

  // Read a whole notebook page: split into lines first,
  // then read every line with the same model.
  Future<List<PageReading>> readPage(Uint8List photoBytes) async {
    final lines = splitPageIntoLines(photoBytes);
    final out = <PageReading>[];
    for (final line in lines) {
      out.add(PageReading(line, await readLine(line.stripBytes)));
    }
    return out;
  }
}

class PageReading {
  final PageLine line;
  final Reading reading;
  const PageReading(this.line, this.reading);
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
({Float32List input, double contentFraction}) prepareImage(
  Uint8List photoBytes,
) {
  var image = img.decodeImage(photoBytes);
  if (image == null) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  image = img.bakeOrientation(image);
  image = img.grayscale(image);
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
      final grey = resized.getPixel(x, y).r.toDouble() / 255.0;
      out[y * 512 + x] = 1.0 - grey; // ink becomes 1, paper becomes 0
    }
  }
  return (input: out, contentFraction: newWidth / 512);
}

// Model output comes as nested lists [1][64][70]. Flatten to 64 rows.
List<List<double>> flattenLogits(dynamic value) {
  final batch = value as List;
  final rows = batch.first as List;
  return [
    for (final row in rows)
      [for (final v in row as List) (v as num).toDouble()],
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
  final letters = <ReadLetter>[];
  var previous = 0;
  for (var t = 0; t < logits.length; t++) {
    final row = logits[t];
    var best = 0;
    for (var i = 1; i < row.length; i++) {
      if (row[i] > row[best]) best = i;
    }
    if (best != 0 && best != previous) {
      // confidence = softmax probability of the best letter
      final top = row.reduce(max);
      var sum = 0.0;
      for (final v in row) {
        sum += exp(v - top);
      }
      final confidence = exp(row[best] - top) / sum;
      final xInStrip = ((t + 0.5) / logits.length) / contentFraction;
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
