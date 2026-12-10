import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/features/audio/providers/audio_provider.dart';

void main() {
  const total = Duration(seconds: 5);
  double at(int ms, [Duration? duration = total]) =>
      AudioNotifier.transitionVolume(Duration(milliseconds: ms), duration);

  test('ayetin ortasında ses tam açık', () {
    expect(at(2500), 1);
  });

  test('ayet başında ses kısa sürede açılır', () {
    expect(at(0), 0);
    expect(at(50), closeTo(0.5, 0.01));
    expect(at(100), 1);
  });

  test('ayet sonunda ses söner', () {
    expect(at(4800), 1);
    expect(at(4900), closeTo(0.5, 0.01));
    expect(at(5000), 0);
  });

  test('süre bilinmiyorsa yalnızca baştaki açılma uygulanır', () {
    expect(at(4950, null), 1);
  });

  test('çok kısa dosyada iki pencere üst üste binse de 0–1 aralığında', () {
    const short = Duration(milliseconds: 150);
    for (var ms = 0; ms <= 150; ms += 10) {
      final v = at(ms, short);
      expect(v, inInclusiveRange(0, 1));
    }
  });
}
