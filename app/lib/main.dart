import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'checker.dart';
import 'reader.dart';

// Copy Check - real offline handwriting checking.
// Photo a whole notebook page, the app finds every line,
// reads each line with the model inside the app, and puts
// a red box on wrong letters. No internet needed.

const ink = Color(0xFF17263B);
const deepTeal = Color(0xFF0B4F45);
const teal = Color(0xFF117A68);
const brightTeal = Color(0xFF1FA08A);
const paper = Color(0xFFF6EFE0);
const cream = Color(0xFFFFFBF1);
const gold = Color(0xFFD9A441);
const red = Color(0xFFC0392B);
const amber = Color(0xFFB7791F);
const green = Color(0xFF1E7A34);

void main() => runApp(const CopyCheckApp());

class CopyCheckApp extends StatelessWidget {
  const CopyCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Copy Check',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: paper,
        colorScheme: ColorScheme.fromSeed(seedColor: teal),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}


// One line found on the page, with its own correct-text box.
class LineState {
  final PageReading pageReading;
  final controller = TextEditingController();
  List<LetterResult> results = [];
  MathsResult? maths;
  LineState(this.pageReading);
  Reading get reading => pageReading.reading;
  // No correct text typed for this line yet.
  bool get hasReference => controller.text.trim().isNotEmpty;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final reader = HandwritingReader();
  final pasteController = TextEditingController();
  Uint8List? photoBytes;
  List<LineState> lines = [];
  bool busy = false;
  String? errorText;
  String? warningText;

  @override
  void dispose() {
    pasteController.dispose();
    for (final line in lines) {
      line.controller.dispose();
    }
    super.dispose();
  }

  Future<void> pickPhoto(ImageSource source) async {
    final photo = await ImagePicker().pickImage(source: source, maxWidth: 2400);
    if (photo == null) return;
    final bytes = await photo.readAsBytes();
    setState(() {
      photoBytes = bytes;
      lines = [];
      errorText = null;
      warningText = null;
    });
  }

  // Reading runs only when the big Check button is tapped.
  Future<void> checkPhoto() async {
    final bytes = photoBytes;
    if (bytes == null || busy) return;
    setState(() {
      busy = true;
      errorText = null;
      lines = [];
    });
    try {
      final page = await reader.readPage(bytes);
      final newLines = [for (final p in page) LineState(p)];
      setState(() {
        lines = newLines;
        busy = false;
        if (lines.isEmpty) {
          errorText = 'No writing lines found. Please take a straight, '
              'clear photo of the full page in good light.';
        }
      });
      applyPastedText();
    } catch (e, stack) {
      debugPrint('CopyCheck reading error: $e\n$stack');
      setState(() {
        busy = false;
        errorText = 'Reading failed. Please try a clear, straight photo.\n'
            'Detail: $e';
      });
    }
  }

  // Teacher pastes all correct lines at once, one per row.
  void applyPastedText() {
    final rows = pasteController.text
        .split('\n')
        .map((r) => r.trim())
        .toList();
    // Empty rows at the end do not count as typed lines.
    while (rows.isNotEmpty && rows.last.isEmpty) {
      rows.removeLast();
    }
    for (var i = 0; i < lines.length; i++) {
      lines[i].controller.text = i < rows.length ? rows[i] : '';
    }
    if (lines.isNotEmpty && rows.isEmpty) {
      warningText = 'Write correct lines first, then the app will '
          'mark right and wrong. Right now it only shows what it read.';
    } else if (lines.isNotEmpty && rows.length != lines.length) {
      warningText = 'You wrote ${rows.length} correct line(s), but '
          '${lines.length} lines were found on the page. '
          'Write one correct line for every page line, in order.';
    } else {
      warningText = null;
    }
    runCheck();
  }

  void runCheck() {
    setState(() {
      for (final line in lines) {
        final reference = line.controller.text.trim();
        final text = line.reading.text.trim();
        if (reference.isEmpty) {
          // No correct text: show reading only.
          // No red boxes, no wrong count.
          line.results = [];
        } else {
          line.results = compareLetters(
            reference,
            text,
            confidences: [for (final l in line.reading.letters) l.confidence],
          );
        }
        line.maths = checkMaths(text) ?? checkMaths(reference);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Header(),
              const SizedBox(height: 14),
              const ColourLegend(),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: BigButton(
                      icon: Icons.photo_camera_rounded,
                      label: 'Camera',
                      colors: const [brightTeal, deepTeal],
                      onPressed: busy
                          ? null
                          : () => pickPhoto(ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: BigButton(
                      icon: Icons.photo_library_rounded,
                      label: 'Gallery',
                      colors: const [Color(0xFFE8B558), Color(0xFFB97E1E)],
                      onPressed: busy
                          ? null
                          : () => pickPhoto(ImageSource.gallery),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              PaperCard(
                child: photoBytes == null
                    ? const EmptyPaper()
                    : Image.memory(photoBytes!, fit: BoxFit.contain),
              ),
              if (photoBytes != null) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: pasteController,
                  onChanged: (_) {
                    if (lines.isNotEmpty) applyPastedText();
                  },
                  maxLines: 5,
                  style: const TextStyle(fontSize: 16, color: ink),
                  decoration: correctTextDecoration(
                    'Type the correct lines',
                    'apple mango\ncat\n12+5=17',
                  ),
                ),
                const SizedBox(height: 14),
                CheckButton(
                  busy: busy,
                  onPressed: busy ? null : checkPhoto,
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 14),
                const Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: teal,
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'Finding lines and reading the page...',
                      style: TextStyle(fontSize: 15, color: ink),
                    ),
                  ],
                ),
              ],
              if (errorText != null) ...[
                const SizedBox(height: 14),
                Text(
                  errorText!,
                  style: const TextStyle(fontSize: 14.5, color: red),
                ),
              ],
              if (warningText != null && lines.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF3D6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: gold, width: 1.5),
                  ),
                  child: Text(
                    warningText!,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: ink,
                    ),
                  ),
                ),
              ],
              if (lines.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  lines.length == 1
                      ? '1 line found on this page'
                      : '${lines.length} lines found on this page',
                  style: const TextStyle(
                    fontFamily: 'serif',
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 12),
                const SizedBox(height: 4),
                const StepTitle(number: '2', text: 'Page result'),
                const SizedBox(height: 10),
                PageSummary(lines: lines),
                const SizedBox(height: 14),
                for (var i = 0; i < lines.length; i++) ...[
                  LineCard(
                    number: i + 1,
                    line: lines[i],
                    onChanged: runCheck,
                  ),
                  const SizedBox(height: 14),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

InputDecoration correctTextDecoration(String label, String hint) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: cream,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFD8C9A3)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFD8C9A3)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: teal, width: 2),
    ),
  );
}

// Whole-page totals across every line.
class PageSummary extends StatelessWidget {
  final List<LineState> lines;
  const PageSummary({super.key, required this.lines});

  @override
  Widget build(BuildContext context) {
    if (!lines.any((l) => l.hasReference)) {
      return const PaperCard(
        child: Text(
          'Write correct lines first. Then right and wrong will '
          'be marked here.',
          style: TextStyle(fontSize: 15.5, color: ink),
        ),
      );
    }
    var correct = 0, wrong = 0, uncertain = 0;
    for (final line in lines) {
      for (final r in line.results) {
        if (r.state == LetterState.correct) correct++;
        if (r.state == LetterState.uncertain) uncertain++;
        if (r.state == LetterState.wrong ||
            r.state == LetterState.missing ||
            r.state == LetterState.extra) {
          wrong++;
        }
      }
    }
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'WHOLE PAGE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
              color: amber,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              ScorePill(label: 'Correct', count: correct, color: green),
              const SizedBox(width: 8),
              ScorePill(label: 'Wrong', count: wrong, color: red),
              const SizedBox(width: 8),
              ScorePill(label: 'Not sure', count: uncertain, color: amber),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Green is correct. Red box is wrong. Amber means the app '
            'is not sure - teacher, please see this letter.',
            style: TextStyle(fontSize: 13.5, height: 1.4, color: ink),
          ),
        ],
      ),
    );
  }
}

// One found line: strip photo with boxes, app reading,
// correct-text box, letter result and maths check.
class LineCard extends StatelessWidget {
  final int number;
  final LineState line;
  final VoidCallback onChanged;
  const LineCard({
    super.key,
    required this.number,
    required this.line,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'LINE $number',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
              color: amber,
            ),
          ),
          const SizedBox(height: 8),
          Stack(
            children: [
              Image.memory(
                line.pageReading.line.stripBytes,
                fit: BoxFit.contain,
                width: double.infinity,
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: BoxPainter(
                    reading: line.reading,
                    results: line.results,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ReadingCard(reading: line.reading),
          const SizedBox(height: 12),
          TextField(
            controller: line.controller,
            onChanged: (_) => onChanged(),
            style: const TextStyle(fontSize: 17, color: ink),
            decoration: correctTextDecoration(
              'Correct text for line $number',
              'For example: apple mango  or  12+5=17',
            ),
          ),
          const SizedBox(height: 12),
          ResultCard(
            results: line.results,
            maths: line.maths,
            hasReference: line.hasReference,
          ),
        ],
      ),
    );
  }
}

// Deep teal header with layered depth, like a school board nameplate.
class Header extends StatefulWidget {
  const Header({super.key});
  @override
  State<Header> createState() => _HeaderState();
}

class _HeaderState extends State<Header>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) {
        final t = _anim.value;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(-1 + t, -1),
              end: Alignment(1 - t, 1),
              colors: const [
                Color(0xFF0A0D11),
                Color(0xFF0A0D11),
                Color(0xFF090C10),
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF1E3A34), width: 1),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: HeaderPainter(t)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                  child: Column(
                    children: [
                      _ShineTitle(t: t),
                      const SizedBox(height: 8),
                      const Text(
                        'NOTEBOOK PAGE CHECKING',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, letterSpacing: 3, color: Color(0xFF9FE8D5)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}


class _ShineTitle extends StatelessWidget {
  final double t;
  const _ShineTitle({required this.t});

  @override
  Widget build(BuildContext context) {
    // Gentle shine sweep across the gold 3D title.
    final shift = -1.2 + 2.4 * t;
    return ShaderMask(
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: Alignment(shift - 0.6, 0),
          end: Alignment(shift + 0.6, 0),
          colors: const [
            Color(0xFFFFFFFF),
            Color(0xFFBFF5E6),
            Color(0xFFFFFFFF),
          ],
          stops: const [0.35, 0.5, 0.65],
        ).createShader(bounds);
      },
      child: const Text(
        'Copy Check',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 44,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          shadows: [
            Shadow(color: Color(0xFF0E6B5A), offset: Offset(0, 2)),
            Shadow(color: Color(0xFF083F35), offset: Offset(0, 4)),
            Shadow(color: Color(0x99000000), offset: Offset(0, 6), blurRadius: 8),
          ],
        ),
      ),
    );
  }
}

// Premium header background: drifting gold glow orbs + gentle waves.
// Plain canvas drawing, no blur, smooth on a normal phone.
class HeaderPainter extends CustomPainter {
  final double t;
  const HeaderPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    // Voice AI Care stat card: near-black card, small muted teal
    // dots breathing very softly, soft glow top-right only.
    final breath = 0.5 + 0.5 * math.sin(t * math.pi * 2);

    final glowCentre = Offset(size.width - 24, 4);
    for (var i = 4; i >= 1; i--) {
      canvas.drawCircle(
        glowCentre,
        30.0 * i,
        Paint()
          ..color = const Color(0xFF14B8A6)
              .withOpacity(0.020 + 0.010 * breath),
      );
    }

    const gap = 16.0;
    for (var x = gap; x < size.width; x += gap) {
      for (var y = gap; y < size.height; y += gap) {
        final nearGlow = 1 -
            (Offset(x, y) - glowCentre).distance / (size.width * 0.85);
        final alpha = (0.16 + 0.07 * breath + 0.22 * nearGlow.clamp(0, 1))
            .clamp(0.0, 0.55);
        canvas.drawCircle(
          Offset(x, y),
          1.25,
          Paint()..color = const Color(0xFF2A9D8F).withOpacity(alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(HeaderPainter old) => old.t != t;
}

class ColourLegend extends StatelessWidget {
  const ColourLegend({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFD9BE7A)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LegendItem(colour: Color(0xFF1E8A49), label: 'Green  =  Correct'),
          SizedBox(height: 9),
          LegendItem(colour: Color(0xFFF2B705), label: 'Yellow  =  Not sure'),
          SizedBox(height: 9),
          LegendItem(colour: Color(0xFFD93025), label: 'Red  =  Wrong'),
        ],
      ),
    );
  }
}

class LegendItem extends StatelessWidget {
  final Color colour;
  final String label;
  const LegendItem({super.key, required this.colour, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: colour,
            borderRadius: BorderRadius.circular(7),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
      ],
    );
  }
}


class CheckButton extends StatelessWidget {
  final bool busy;
  final VoidCallback? onPressed;
  const CheckButton({super.key, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 68,
      decoration: BoxDecoration(
        color: const Color(0xFFD93025),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(20),
          child: Center(
            child: Text(
              busy ? 'Checking...' : 'Check',
              style: const TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StepTitle extends StatelessWidget {
  final String number;
  final String text;
  const StepTitle({super.key, required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [brightTeal, deepTeal],
            ),
            shape: BoxShape.circle,
            boxShadow: const [
              BoxShadow(
                color: Color(0x550B4F45),
                blurRadius: 5,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            number,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          text,
          style: const TextStyle(
            fontFamily: 'serif',
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
      ],
    );
  }
}

// Chunky raised button with gradient and shadow - a real 3D feel.
class BigButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<Color> colors;
  final VoidCallback? onPressed;
  const BigButton({
    super.key,
    required this.icon,
    required this.label,
    required this.colors,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: colors.last,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 24),
              const SizedBox(width: 9),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Notebook paper card: cream sheet, ruled lines, red margin, soft depth.
class PaperCard extends StatelessWidget {
  final Widget child;
  const PaperCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 130),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, cream],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE0D2AC)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x338A6D2F),
            blurRadius: 14,
            offset: Offset(0, 8),
          ),
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: child,
    );
  }
}

class EmptyPaper extends StatelessWidget {
  const EmptyPaper({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 110,
      child: Stack(
        children: [
          for (var i = 1; i <= 3; i++)
            Positioned(
              left: 0,
              right: 0,
              top: i * 28.0,
              child: Container(height: 1, color: const Color(0xFFDCE6F2)),
            ),
          Positioned(
            left: 26,
            top: 0,
            bottom: 0,
            child: Container(width: 1.5, color: const Color(0xFFF0B8B0)),
          ),
        ],
      ),
    );
  }
}

// Red box on wrong letters, amber on uncertain, over the real photo.
class BoxPainter extends CustomPainter {
  final Reading reading;
  final List<LetterResult> results;
  BoxPainter({required this.reading, required this.results});

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < results.length && i < reading.letters.length; i++) {
      final state = results[i].state;
      if (state != LetterState.wrong &&
          state != LetterState.uncertain &&
          state != LetterState.extra) {
        continue;
      }
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = state == LetterState.uncertain ? amber : red;
      final cx = reading.letters[i].xFraction * size.width;
      final rect = Rect.fromCenter(
        center: Offset(cx, size.height / 2),
        width: size.width / 22,
        height: size.height * 0.82,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(BoxPainter old) =>
      old.reading != reading || old.results != results;
}

class ReadingCard extends StatelessWidget {
  final Reading reading;
  const ReadingCard({super.key, required this.reading});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF123B33), deepTeal],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x550B4F45),
            blurRadius: 12,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'APP READ THIS',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
              color: Color(0xFFF3D488),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            reading.text.isEmpty ? '(nothing could be read)' : reading.text,
            style: const TextStyle(
              fontFamily: 'serif',
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class ResultCard extends StatelessWidget {
  final List<LetterResult> results;
  final MathsResult? maths;
  final bool hasReference;
  const ResultCard({
    super.key,
    required this.results,
    required this.maths,
    this.hasReference = true,
  });

  @override
  Widget build(BuildContext context) {
    final correct = results.where((r) => r.state == LetterState.correct).length;
    final wrong = results
        .where(
          (r) =>
              r.state == LetterState.wrong ||
              r.state == LetterState.missing ||
              r.state == LetterState.extra,
        )
        .length;
    final uncertain = results
        .where((r) => r.state == LetterState.uncertain)
        .length;

    if (!hasReference && maths == null) {
      return const PaperCard(
        child: Text(
          'Write the correct text for this line above. '
          'Then right and wrong will be marked.',
          style: TextStyle(fontSize: 15, color: ink),
        ),
      );
    }

    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasReference) ...[
          Row(
            children: [
              ScorePill(label: 'Correct', count: correct, color: green),
              const SizedBox(width: 8),
              ScorePill(label: 'Wrong', count: wrong, color: red),
              const SizedBox(width: 8),
              ScorePill(label: 'Not sure', count: uncertain, color: amber),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Green is correct. Red box is wrong. Amber means the app '
            'is not sure - teacher, please see this letter.',
            style: TextStyle(fontSize: 13.5, height: 1.4, color: ink),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            children: [for (final r in results) LetterChip(result: r)],
          ),
          ],
          if (maths != null) ...[
            const SizedBox(height: 16),
            const Divider(color: Color(0xFFE0D2AC)),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  maths!.isCorrect
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  color: maths!.isCorrect ? green : red,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    maths!.isCorrect
                        ? 'Maths correct: ${maths!.first} ${maths!.sign} '
                              '${maths!.second} = ${maths!.writtenAnswer}'
                        : 'Maths wrong: ${maths!.first} ${maths!.sign} '
                              '${maths!.second} = ${maths!.correctAnswer}, '
                              'but ${maths!.writtenAnswer} is written.',
                    style: const TextStyle(fontSize: 15.5, color: ink),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class ScorePill extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const ScorePill({
    super.key,
    required this.label,
    required this.count,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withOpacity(0.16),
            color.withOpacity(0.28),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.55)),
      ),
      child: Text(
        '$label $count',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }
}

class LetterChip extends StatelessWidget {
  final LetterResult result;
  const LetterChip({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    Color color;
    String label;
    switch (result.state) {
      case LetterState.correct:
        color = green;
        label = result.readChar;
      case LetterState.wrong:
        color = red;
        label = result.readChar;
      case LetterState.uncertain:
        color = amber;
        label = result.readChar;
      case LetterState.missing:
        color = red;
        label = '_';
      case LetterState.extra:
        color = red;
        label = result.readChar;
    }
    final showCorrect =
        result.state == LetterState.wrong ||
        result.state == LetterState.missing;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, color.withOpacity(0.16)],
            ),
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(9),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.35),
                blurRadius: 4,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Text(
            label == ' ' ? '␣' : label,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          showCorrect ? result.referenceChar : '',
          style: const TextStyle(fontSize: 13, color: ink),
        ),
      ],
    );
  }
}
