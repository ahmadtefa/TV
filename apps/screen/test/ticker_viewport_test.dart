import 'package:flutter_test/flutter_test.dart';
import 'package:kayan_screen/src/ui/v2/design.dart';

void main() {
  const label = 83.226;

  test('the viewport is the bar less padding, label and gap', () {
    expect(KayanDesign.tickerViewport(1710, label), closeTo(1542.774, 0.001));
  });

  test('a narrow opaque bar has no viewport and never goes negative', () {
    expect(KayanDesign.tickerViewport(85.5, label), 0);
    expect(KayanDesign.tickerLabelFits(85.5, label), isFalse);
    expect(KayanDesign.tickerLabelFits(167.226, label), isFalse);
    expect(KayanDesign.tickerLabelFits(168, label), isTrue);
  });
}
