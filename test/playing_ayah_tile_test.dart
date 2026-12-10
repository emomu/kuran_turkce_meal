import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/core/theme/app_theme.dart';
import 'package:kuran_turkce_meal/data/models/ayah.dart';
import 'package:kuran_turkce_meal/data/models/reader_preferences.dart';
import 'package:kuran_turkce_meal/features/audio/providers/audio_provider.dart';
import 'package:kuran_turkce_meal/features/reader/widgets/arabic_verse_text.dart';
import 'package:kuran_turkce_meal/features/reader/widgets/playing_ayah_tile.dart';

import 'helpers/localized_app.dart';

// Plan günü birden çok sureye yayılır; Bakara 1 ile Âl-i İmrân 1 aynı
// ekranda durabilir.
const _ayah = Ayah(
  id: 294,
  surahNumber: 3,
  ayahNumber: 1,
  translation: 'Elif Lâm Mîm.',
  arabic: 'الٓمّٓ',
);

Future<void> _pump(WidgetTester tester, PlayingWord word) => TestApp.pump(
  tester,
  ProviderScope(
    overrides: [playingWordProvider.overrideWith((ref) => Stream.value(word))],
    child: SingleChildScrollView(
      child: PlayingAyahTile(
        ayah: _ayah,
        prefs: const ReaderPreferences(),
        mark: null,
        isPlaying: true,
        onLongPress: () {},
      ),
    ),
  ),
  theme: AppTheme.light,
);

void main() {
  testWidgets('okunan kelime bu ayetteyse vurgulanır', (tester) async {
    await _pump(
      tester,
      const PlayingWord(
        surahNumber: 3,
        ayahNumber: 1,
        firstWord: 0,
        lastWord: 0,
      ),
    );
    await tester.pump();
    final text = tester.widget<ArabicVerseText>(find.byType(ArabicVerseText));
    expect(text.highlightedWords, (first: 0, last: 0));
  });

  testWidgets('başka surenin aynı numaralı ayeti vurgulanmaz', (tester) async {
    await _pump(
      tester,
      const PlayingWord(
        surahNumber: 2,
        ayahNumber: 1,
        firstWord: 0,
        lastWord: 0,
      ),
    );
    await tester.pump();
    final text = tester.widget<ArabicVerseText>(find.byType(ArabicVerseText));
    expect(text.highlightedWords, isNull);
  });
}
