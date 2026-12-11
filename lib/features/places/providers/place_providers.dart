import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/app_providers.dart';
import '../../../data/models/ayah.dart';
import '../../../data/models/surah.dart';

/// Bir yerin ayetlerinden biri, sure künyesiyle.
typedef PlaceAyahEntry = ({Ayah ayah, Surah surah});

/// Bir yerle ilgili ayet grubu, metinleriyle.
typedef RelatedEntries = ({
  String about,
  String aboutEn,
  List<PlaceAyahEntry> entries,
});

/// Bir yerin paneli için ayetler: adının geçtiği ayetler ve ilgili gruplar.
typedef PlaceAyahs = ({
  List<PlaceAyahEntry> named,
  List<RelatedEntries> related,
});

/// Bir yerin ya da kutsal mekânın ayetleri, mushaf sırasıyla.
///
/// Bütün kimlikler tek sorguda çekilir. Veritabanı `WHERE id IN (...)`
/// sorgusunu kendi sırasıyla döndürdüğü için sıra kimlik listelerinden
/// yeniden kurulur.
final placeAyahsProvider = FutureProvider.family<PlaceAyahs, String>((
  ref,
  placeId,
) async {
  final repo = await ref.watch(placeDataProvider.future);
  final place = repo.byId(placeId);
  if (place == null) {
    return (named: <PlaceAyahEntry>[], related: <RelatedEntries>[]);
  }

  final quran = ref.watch(quranRepositoryProvider);
  final allIds = {
    ...place.ayahIds,
    for (final g in place.related) ...g.ayahIds,
  }.toList();
  final ayahs = await quran.ayahsByIds(allIds);
  final byId = {for (final a in ayahs) a.id: a};

  final surahs = <int, Surah>{};
  for (final n in ayahs.map((a) => a.surahNumber).toSet()) {
    final s = await quran.surah(n);
    if (s != null) surahs[n] = s;
  }

  List<PlaceAyahEntry> entries(List<int> ids) => [
    for (final id in ids)
      if (byId[id] case final ayah?)
        if (surahs[ayah.surahNumber] case final surah?)
          (ayah: ayah, surah: surah),
  ];

  return (
    named: entries(place.ayahIds),
    related: [
      for (final g in place.related)
        (about: g.about, aboutEn: g.aboutEn, entries: entries(g.ayahIds)),
    ],
  );
});
