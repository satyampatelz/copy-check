import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'checker.dart';
import 'reader.dart';

// Copy Check - real offline handwriting checking.
// Photo a notebook line, the model inside the app reads it,
// wrong letters get a red box. No internet needed.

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

class Sample {
  final String name;
  final String asset;
  final String reference;
  const Sample(this.name, this.asset, this.reference);
}

const samples = <Sample>[
  Sample('Words', 'assets/sample1.png', 'apple bear'),
  Sample('Long line', 'assets/sample2.png', 'earth pen bread'),
  Sample('Maths', 'assets/sample3.png', '4x5=20'),
  Sample('Wrong maths', 'assets/sample4.png', '8x7=56'),
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final reader = HandwritingReader();
  final referenceController = TextEditingController();
  Uint8List? photoBytes;
  Reading? reading;
  List<LetterResult> results = [];
  MathsResult? maths;
  bool busy = false;
  String? errorText;

  Future<void> useSample(Sample sample) async {
    final data = await rootBundle.load(sample.asset);
    referenceController.text = sample.reference;
    await readPhoto(data.buffer.asUint8List());
  }

  Future<void> pickPhoto(ImageSource source) async {
    final photo = await ImagePicker().pickImage(source: source, maxWidth: 2000);
    if (photo == null) return;
    await readPhoto(await photo.readAsBytes());
  }

  Future<void> readPhoto(Uint8List bytes) async {
    setState(() {
      busy = true;
      errorText = null;
      photoBytes = bytes;
    });
    try {
      final result = await reader.readLine(bytes);
      setState(() {
        reading = result;
        busy = false;
      });
      runCheck();
    } catch (e) {
      setState(() {
        busy = false;
        errorText = 'Reading failed. Please try a clear, straight photo.';
      });
    }
  }

  void runCheck() {
    final reference = referenceController.text.trim();
    final text = reading?.text.trim() ?? '';
    setState(() {
      results = compareLetters(
        reference,
        text,
        confidences: [
          for (final l in reading?.letters ?? <ReadLetter>[]) l.confidence,
        ],
      );
      maths = checkMaths(text) ?? checkMaths(reference);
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
              const SizedBox(height: 20),
              const StepTitle(number: '1', text: 'Photo the notebook line'),
              const SizedBox(height: 6),
              const Text(
                'One straight line, good light. The app reads it on '
                'the phone itself - no internet.',
                style: TextStyle(fontSize: 14.5, height: 1.4, color: ink),
              ),
              const SizedBox(height: 14),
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
              const SizedBox(height: 14),
              const Text(
                'Or try a sample line:',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in samples)
                    SampleChip(
                      label: s.name,
                      onPressed: busy ? null : () => useSample(s),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              PaperCard(
                child: photoBytes == null
                    ? const EmptyPaper()
                    : Stack(
                        children: [
                          Image.memory(photoBytes!, fit: BoxFit.contain),
                          if (reading != null)
                            Positioned.fill(
                              child: CustomPaint(
                                painter: BoxPainter(
                                  reading: reading!,
                                  results: results,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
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
                      'Reading the handwriting...',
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
              if (reading != null) ...[
                const SizedBox(height: 16),
                ReadingCard(reading: reading!),
                const SizedBox(height: 22),
                const StepTitle(number: '2', text: 'Type the correct text'),
                const SizedBox(height: 10),
                TextField(
                  controller: referenceController,
                  onChanged: (_) => runCheck(),
                  style: const TextStyle(fontSize: 17, color: ink),
                  decoration: InputDecoration(
                    labelText: 'Correct text',
                    hintText: 'For example: apple mango  or  12+5=17',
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
                  ),
                ),
                const SizedBox(height: 22),
                const StepTitle(number: '3', text: 'Result'),
                const SizedBox(height: 10),
                ResultCard(results: results, maths: maths),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// Deep teal header with layered depth, like a school board nameplate.
class Header extends StatelessWidget {
  const Header({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF12836F), deepTeal, Color(0xFF06332C)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF2AA58D), width: 1),
        boxShadow: const [
          BoxShadow(
            color: Color(0x660B4F45),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFF3D488), gold],
                  ),
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x55000000),
                      blurRadius: 6,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  color: Color(0xFF5A3D08),
                  size: 27,
                ),
              ),
              const SizedBox(width: 14),
              const Text(
                'Copy Check',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                  shadows: [
                    Shadow(color: Color(0x66000000), offset: Offset(0, 2)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Photograph a notebook line. The app reads the handwriting, '
            'puts a red box on wrong letters, and checks maths itself.',
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: Color(0xFFD9F2EA),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0A3D34),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF2AA58D)),
            ),
            child: const Text(
              'REAL MODEL  -  WORKS OFFLINE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
                color: Color(0xFFF3D488),
              ),
            ),
          ),
        ],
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
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.55),
            blurRadius: 10,
            offset: const Offset(0, 6),
          ),
        ],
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
                  shadows: [
                    Shadow(color: Color(0x44000000), offset: Offset(0, 1)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SampleChip extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const SampleChip({super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xFFF1E6CC)],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFD8C9A3)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E8A6D2F),
            blurRadius: 5,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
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
          const Center(
            child: Padding(
              padding: EdgeInsets.only(left: 26),
              child: Text(
                'Your notebook line will appear here',
                style: TextStyle(
                  fontFamily: 'serif',
                  fontSize: 16,
                  fontStyle: FontStyle.italic,
                  color: Color(0xFF7A6A45),
                ),
              ),
            ),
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
  const ResultCard({super.key, required this.results, required this.maths});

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

    return PaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
            color.withValues(alpha: 0.16),
            color.withValues(alpha: 0.28),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.55)),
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
              colors: [Colors.white, color.withValues(alpha: 0.16)],
            ),
            border: Border.all(color: color, width: 2),
            borderRadius: BorderRadius.circular(9),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.35),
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
