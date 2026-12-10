import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/surah.dart';
import 'app_providers.dart';
import 'preferences_provider.dart';

// Birden çok ekranın paylaştığı Kur'an verisi sağlayıcıları.
//
// Önceden ana sayfanın klasöründeydi; okuma ekranı, kökler, arama ve asistan
// bunlar için ana sayfaya bağımlı kalıyordu.

/// Sure listesi (ana sayfa, arama, kökler, asistan).
///
/// Sıralama tercihi değiştiğinde bu sağlayıcı kendini yeniler; ekran ayrıca
/// bir şey yapmak zorunda kalmaz.
final surahListProvider = FutureProvider<List<Surah>>((ref) {
  final sortByRevelation = ref.watch(
    preferencesProvider.select((p) => p.sortByRevelation),
  );
  return ref
      .watch(quranRepositoryProvider)
      .surahs(byRevelation: sortByRevelation);
});

/// Kullanıcının en son okuduğu yer — "Devam et" kartı için.
final lastReadProvider = FutureProvider<LastRead?>((ref) async {
  final progress = await ref.watch(progressRepositoryProvider).lastRead();
  if (progress == null) return null;

  final surah = await ref
      .watch(quranRepositoryProvider)
      .surah(progress.surahNumber);
  if (surah == null) return null;

  return LastRead(surah: surah, ayahNumber: progress.ayahNumber);
});

/// Okunmuş surelerin ilerleme haritası — liste satırlarındaki ince çubuk için.
final surahProgressProvider = FutureProvider<Map<int, int>>(
  (ref) => ref.watch(progressRepositoryProvider).allProgress(),
);

class LastRead {
  const LastRead({required this.surah, required this.ayahNumber});
  final Surah surah;
  final int ayahNumber;

  double get fraction => (ayahNumber / surah.ayahCount).clamp(0.0, 1.0);
}
