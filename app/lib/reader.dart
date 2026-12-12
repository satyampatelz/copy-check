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
    final input = prepareImage(photoBytes);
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
    return decodeCtc(logits);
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

// Photo -> model input: crop to the writing, grey, 512x48, ink = 1.
Float32List prepareImage(Uint8List photoBytes) {
  var image = img.decodeImage(photoBytes);
  if (image == null) {
    throw Exception('This photo could not be opened. Try another photo.');
  }
  image = img.bakeOrientation(image);
  image = img.grayscale(image);
  image = cropToWriting(image);
  image = img.copyResize(image, width: 512, height: 48);
  final out = Float32List(512 * 48);
  var i = 0;
  for (var y = 0; y < 48; y++) {
    for (var x = 0; x < 512; x++) {
      final grey = image.getPixel(x, y).r.toDouble() / 255.0;
      out[i++] = 1.0 - grey; // ink becomes 1, paper becomes 0
    }
  }
  return out;
}

// Cut away empty paper around the writing so letters stay big.
img.Image cropToWriting(img.Image image) {
  var minX = image.width, minY = image.height, maxX = -1, maxY = -1;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      if (image.getPixel(x, y).r < 140) {
        // dark pixel = ink
        if (x < minX) minX = x;
        if (y < minY) minY = y;
        if (x > maxX) maxX = x;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return image; // blank photo, leave as it is
  final padX = max(8, (maxX - minX) ~/ 20);
  final padY = max(8, (maxY - minY) ~/ 4);
  final x0 = max(0, minX - padX);
  final y0 = max(0, minY - padY);
  final x1 = min(image.width - 1, maxX + padX);
  final y1 = min(image.height - 1, maxY + padY);
  return img.copyCrop(
    image,
    x: x0,
    y: y0,
    width: x1 - x0 + 1,
    height: y1 - y0 + 1,
  );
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
Reading decodeCtc(List<List<double>> logits) {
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
      letters.add(
        ReadLetter(modelChars[best - 1], confidence, t / logits.length),
      );
    }
    previous = best;
  }
  return Reading(letters.map((l) => l.char).join(), letters);
}
