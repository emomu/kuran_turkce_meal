import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/features/reader/widgets/arabic_verse_text.dart';

/// Kelime vurgusu iki ayrı yerde bölünen metne dayanır: zamanlama verisi
/// `tool/build_segments.py` içindeki kurala göre üretilir, ekrandaki metin
/// ise [ArabicVerseText.splitWords] ile bölünür. İkisi ayrışırsa vurgu
/// sessizce yanlış kelimenin üstünde durur — ayetin ortasında bir kelime
/// kayması gözle kolay fark edilmez.
///
/// Bu test iki kuralı mushafın tamamı üzerinde karşılaştırır. Beklenen
/// değerler `tool/` tarafındaki bölücüyle üretilip dosyaya yazılır.
void main() {
  test('kelime bölme kuralı üretim aracıyla birebir aynı', () {
    final file = File('test/data/word_splits.json');
    expect(
      file.existsSync(),
      isTrue,
      reason: 'Beklenen değerler yok; tool/dump_word_splits.py çalıştırın',
    );

    final expected = json.decode(file.readAsStringSync()) as List<dynamic>;
    expect(expected, isNotEmpty);

    var mismatches = 0;
    final examples = <String>[];

    for (final entry in expected) {
      final row = entry as Map<String, dynamic>;
      final text = row['t'] as String;
      final count = row['n'] as int;

      final actual = ArabicVerseText.splitWords(text).length;
      if (actual != count) {
        mismatches++;
        if (examples.length < 5) {
          examples.add('beklenen $count, bulunan $actual: ${_head(text)}');
        }
      }
    }

    expect(
      mismatches,
      0,
      reason:
          'Bölme kuralı ayrıştı (${expected.length} satırda $mismatches):\n'
          '${examples.join('\n')}',
    );
  });

  test('tenvin kuyruğu önceki kelimeye yapışır', () {
    // "هُدࣰ ى" tek kelimedir: tenvinden sonraki boşluk yazım kaynaklıdır,
    // kelime sınırı değil. Bakara 2'nin bu parçası kuralın tipik örneği.
    const text = 'ذَٰلِكَ ٱلۡكِتَٰبُ لَا رَيۡبَۛ فِيهِۛ هُدࣰ ى لِّلۡمُتَّقِينَ';
    expect(ArabicVerseText.splitWords(text).length, 7);
  });

  group('birleşik bloklar', () {
    // Yâsîn 5-6: meal iki ayeti tek cümlede karşılar, Arapça metinde her
    // ayet ayrı satırdır. Zamanlama verisi ayet başınadır.
    const block =
        'تَنزِيلَ ٱلۡعَزِيزِ ٱلرَّحِيمِ\n'
        'لِتُنذِرَ قَوۡمًا مَّآ أُنذِرَ ءَابَآؤُهُمۡ فَهُمۡ غَٰفِلُونَ';

    test('satırlar ayetlere göre bölünür', () {
      final lines = ArabicVerseText.splitLines(block);
      expect(lines.map((l) => l.length), [3, 7]);
    });

    test('ikinci ayetin kelimeleri ilk ayetin kelime sayısı kadar kayar', () {
      expect(ArabicVerseText.wordOffsetOfLine(block, 0), 0);
      expect(ArabicVerseText.wordOffsetOfLine(block, 1), 3);
      // Tekil ayette kaydırma yoktur.
      expect(ArabicVerseText.wordOffsetOfLine('بِسۡمِ ٱللَّهِ', 0), 0);
    });

    testWidgets('6. ayetin ilk kelimesi ikinci satırda vurgulanır', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ArabicVerseText(
            text: block,
            fontSize: 24,
            highlightedWords: (
              first: ArabicVerseText.wordOffsetOfLine(block, 1),
              last: ArabicVerseText.wordOffsetOfLine(block, 1),
            ),
          ),
        ),
      );

      final rich = tester.widget<RichText>(find.byType(RichText)).text;
      final highlighted = <String>[];
      rich.visitChildren((span) {
        if (span is TextSpan &&
            span.style?.fontWeight == FontWeight.w600 &&
            span.text != null) {
          highlighted.add(span.text!);
        }
        return true;
      });
      expect(highlighted, ['لِتُنذِرَ']);
      // Ayetler arasındaki satır sonu vurgu varken de korunur; yoksa vurgu
      // açılıp kapandıkça satırlar yer değiştirir.
      expect(rich.toPlainText(), contains('\n'));
    });
  });

  testWidgets('kelimeye dokununca satır ve satır içi sıra bildirilir', (
    tester,
  ) async {
    const block = 'تَنزِيلَ ٱلۡعَزِيزِ ٱلرَّحِيمِ\nلِتُنذِرَ قَوۡمًا مَّآ';
    final taps = <(int, int)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ArabicVerseText(
          text: block,
          fontSize: 24,
          onWordTap: (line, word) => taps.add((line, word)),
        ),
      ),
    );

    final rich = tester.widget<RichText>(find.byType(RichText)).text;
    final words = <TextSpan>[];
    rich.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null) words.add(span);
      return true;
    });
    expect(words, hasLength(6));
    for (final span in words) {
      (span.recognizer! as TapGestureRecognizer).onTap!();
    }
    expect(taps, [(0, 0), (0, 1), (0, 2), (1, 0), (1, 1), (1, 2)]);
  });

  testWidgets('dokunma kapalıyken kelimeler tıklanamaz', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ArabicVerseText(text: 'بِسۡمِ ٱللَّهِ', fontSize: 24),
      ),
    );
    final rich = tester.widget<RichText>(find.byType(RichText)).text;
    var withRecognizer = 0;
    rich.visitChildren((span) {
      if (span is TextSpan && span.recognizer != null) withRecognizer++;
      return true;
    });
    expect(withRecognizer, 0);
  });

  testWidgets('ayrı yazılan nida edatı iki kelime birlikte vurgulanır', (
    tester,
  ) async {
    // Diyanet imlası "یَٓا اَیُّهَا" yazar; tilavette tek kelime okunur.
    const text = 'یَٓا اَیُّهَا النَّاسُ اعْبُدُوا رَبَّكُمُ';
    await tester.pumpWidget(
      const MaterialApp(
        home: ArabicVerseText(
          text: text,
          fontSize: 24,
          highlightedWords: (first: 0, last: 1),
        ),
      ),
    );

    final rich = tester.widget<RichText>(find.byType(RichText)).text;
    final highlighted = <String>[];
    rich.visitChildren((span) {
      if (span is TextSpan &&
          span.style?.fontWeight == FontWeight.w600 &&
          span.text != null) {
        highlighted.add(span.text!);
      }
      return true;
    });
    expect(highlighted, ['یَٓا', 'اَیُّهَا']);
  });

  test('boşluklar kelime üretmez', () {
    expect(ArabicVerseText.splitWords('  '), isEmpty);
    expect(ArabicVerseText.splitWords(''), isEmpty);
    expect(ArabicVerseText.splitWords('  بِسۡمِ   ٱللَّهِ '), hasLength(2));
  });
}

String _head(String text) =>
    text.length <= 40 ? text : '${text.substring(0, 40)}…';
