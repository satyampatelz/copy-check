import 'package:copy_check/main.dart';
import 'package:copy_check/reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home shows real model header and photo buttons', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const CopyCheckApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Copy Check'), findsOneWidget);
    expect(find.text('NOTEBOOK PAGE CHECKING'), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Gallery'), findsOneWidget);
    expect(find.textContaining('Correct'), findsWidgets);
    expect(find.textContaining('Not sure'), findsWidgets);
    expect(find.textContaining('Wrong'), findsWidgets);
    expect(find.text('Words'), findsNothing);
  });

  test('CTC decode reads letters and confidence', () {
    // Fake logits: blank, a, a, blank, b  ->  "ab"
    List<double> row(int best) =>
        List.generate(70, (i) => i == best ? 10.0 : 0.0);
    final a = modelChars.indexOf('a') + 1;
    final b = modelChars.indexOf('b') + 1;
    final reading = decodeCtc([row(0), row(a), row(a), row(0), row(b)]);
    expect(reading.text, 'ab');
    expect(reading.letters.first.confidence, greaterThan(0.9));
  });
}
