import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/ayah.dart';
import '../../../data/models/reader_preferences.dart';
import '../../../data/models/user_marks.dart';
import '../../audio/providers/audio_provider.dart';
import 'arabic_verse_text.dart';
import 'ayah_tile.dart';

/// Okuma listelerindeki bir ayet: [AyahTile] artı tilavetteki kelime vurgusu.
///
/// Tek işi kelime vurgusunu yalnızca çalan ayette dinlemek. Vurgu bilgisi
/// okunan kelimeyle birlikte saniyede onlarca kez değişir ve bunu liste
/// öğelerinin tamamı dinleseydi tilavet boyunca ekrandaki her ayet o
/// sıklıkta yeniden çizilirdi.
///
/// Çalan ve çalmayan ayet için ayrı widget tipleri kullanılmaz: liste
/// öğesinin tipi ses ilerledikçe değişseydi, tanıtım turu anahtarını taşıyan
/// ilk ayet yeniden kurulur ve aynı [GlobalKey] bir kare boyunca iki ağaçta
/// birden görünürdü.
class PlayingAyahTile extends ConsumerWidget {
  const PlayingAyahTile({
    super.key,
    required this.ayah,
    required this.prefs,
    required this.mark,
    required this.isPlaying,
    required this.onLongPress,
    this.isFocused = false,
    this.onWordTap,
  });

  final Ayah ayah;
  final ReaderPreferences prefs;
  final AyahMark? mark;
  final bool isFocused;

  /// Bu ayetin bloğu şu an çalıyor mu (bkz. [AudioState.isBlockActive]).
  final bool isPlaying;
  final VoidCallback onLongPress;

  /// Tilavet açıkken dokunulan kelimeye atlamak için; ses kapalıyken null.
  final void Function(int ayahNumber, int word)? onWordTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Çalmayan ayetler sağlayıcıyı hiç izlemez: `watch` koşullu çağrılamaz
    // ama bu widget çalan ayet dışında sağlayıcıya hiç dokunmadığı için
    // yeniden çizim de istemez.
    ({int first, int last})? highlightedWords;
    if (isPlaying) {
      final playing = ref.watch(playingWordProvider).valueOrNull;
      // Birleşik bloklarda (örn. Yâsîn 5-6) bir öğe birden çok ayeti kapsar
      // ve blok çalarken okunan ayet değişir. Kelime sırası o an okunan
      // ayete göredir; bloğun metninde o ayet kendi satırındadır, önceki
      // satırların kelimeleri kadar kaydırılır.
      final line = playing == null ? -1 : playing.ayahNumber - ayah.ayahNumber;
      if (playing != null &&
          playing.surahNumber == ayah.surahNumber &&
          line >= 0 &&
          playing.ayahNumber <= ayah.endAyahNumber) {
        final offset = ArabicVerseText.wordOffsetOfLine(
          ayah.arabic ?? '',
          line,
        );
        highlightedWords = (
          first: playing.firstWord + offset,
          last: playing.lastWord + offset,
        );
      }
    }

    return AyahTile(
      ayah: ayah,
      prefs: prefs,
      mark: mark,
      isFocused: isFocused,
      isPlaying: isPlaying,
      highlightedWords: highlightedWords,
      onWordTap: onWordTap,
      onTap: () {},
      onLongPress: onLongPress,
    );
  }
}
