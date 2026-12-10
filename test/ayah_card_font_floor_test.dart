import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_card.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_story_card.dart';

/// Paylaşılan kartlarda yazı hiçbir ayette 11 pt'nin altına inmemeli.
///
/// Kart telefonda tam ekran açıldığında 1080 px ~393 pt'ye iner
/// (1 px ≈ 0,36 pt); 31 px ≈ 11,3 pt. Önceden hikâye kartında uzun ayetlerde
/// blok orantılı küçülüyor ve meal 7 pt'ye kadar iniyordu.
///
/// Bütün ayetler (6236) iki dilde, gerçek fontlarla düzenlenir. Test
/// ortamının varsayılan fontu her harfi kare çizdiği için uygulamanın
/// fontları elle yüklenir; aksi halde ölçüler gerçeği yansıtmaz.
const _minCanvasPx = 31.0;

Future<void> _font(String family, String file) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(File(file).readAsBytesSync())));
  await loader.load();
}

void main() {
  late List<Map<String, Object?>> ayahs;

  setUpAll(() async {
    await _font('Inter', 'assets/fonts/Inter.ttf');
    await _font('SourceSerif4', 'assets/fonts/SourceSerif4.ttf');
    await _font('KuranNaskh', 'assets/fonts/KuranNaskh-Regular.ttf');
    ayahs =
        (jsonDecode(File('assets/data/ayahs.json').readAsStringSync()) as List)
            .cast<Map<String, Object?>>();
  });

  /// Kartı çizer; mealin ekrandaki gerçek puntosunu (küçülme dahil) ve
  /// taşma olup olmadığını döndürür.
  Future<({double px, bool overflow})> measure(
    WidgetTester tester,
    Widget card,
    String meal,
    int index,
  ) async {
    // Her ayette yeni anahtar: Flutter taşma uyarısını aynı düzen nesnesi
    // için yalnızca bir kez verir; nesneler yeniden kullanılırsa sonraki
    // taşmalar görünmez kalırdı.
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: KeyedSubtree(key: ValueKey(index), child: card),
          ),
        ),
      ),
    );
    final overflow = tester.takeException() != null;

    final fitted = tester.renderObject<RenderFittedBox>(find.byType(FittedBox));
    final child = fitted.child!;
    final scale = [
      fitted.size.width / child.size.width,
      fitted.size.height / child.size.height,
      1.0,
    ].reduce((a, b) => a < b ? a : b);

    final paragraph = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere((p) => p.text.toPlainText() == meal);
    return (
      px: (paragraph.text.style?.fontSize ?? 0) * scale,
      overflow: overflow,
    );
  }

  for (final story in [false, true]) {
    for (final lang in ['tr', 'en']) {
      testWidgets(
        '${story ? 'hikâye' : 'kare'} kartı [$lang]: punto ≥ 11 pt, taşma yok',
        (tester) async {
          tester.view.physicalSize = story
              ? const Size(AyahStoryCard.width, AyahStoryCard.height)
              : const Size(AyahCard.size, AyahCard.size);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          final tooSmall = <String>[];
          final overflowing = <String>[];
          for (var i = 0; i < ayahs.length; i++) {
            final a = ayahs[i];
            final meal =
                (lang == 'en'
                        ? (a['translation_en'] ?? a['translation'])
                        : a['translation'])!
                    as String;
            final arabic = a['arabic'] as String?;
            final card = story
                ? AyahStoryCard(
                    text: meal,
                    surahName: 'Bakara',
                    verseLabel: '282',
                    appName: "Kur'an Meal",
                    arabic: arabic,
                  )
                : AyahCard(
                    text: meal,
                    surahName: 'Bakara',
                    verseLabel: '282',
                    appName: "Kur'an Meal",
                    arabic: arabic,
                  );

            final result = await measure(tester, card, meal, i);
            final id = '${a['surah_number']}:${a['ayah_number']}';
            if (result.px < _minCanvasPx) {
              tooSmall.add('$id (${result.px.toStringAsFixed(1)} px)');
            }
            if (result.overflow) overflowing.add(id);
          }

          expect(tooSmall, isEmpty, reason: '11 pt altına inen ayetler');
          expect(overflowing, isEmpty, reason: 'taşan ayetler');
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }
  }
}
