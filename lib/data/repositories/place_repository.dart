import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/quran_place.dart';

/// Kur'an'da anılan yerler ve harita altlığı. Salt okunur.
///
/// İki dosya da asset'ten belleğe alınır: yerler ~75 KB, altlık ~200 KB.
/// Ayetlerin kendisi yine veritabanından çekilir; burada tutulan yalnızca
/// hangi ayetin hangi yere ait olduğu.
class PlaceRepository {
  PlaceRepository();

  static const _placesPath = 'assets/data/places.geojson';
  static const _basemapPath = 'assets/data/basemap.geojson';

  List<QuranPlace>? _all;
  Basemap? _basemap;
  Future<void>? _loading;

  /// Veriyi belleğe alır. Birden çok kez çağrılsa da tek kez çalışır.
  Future<void> ensureLoaded() {
    if (_all != null) return Future.value();
    return _loading ??= _load();
  }

  Future<void> _load() async {
    final places =
        jsonDecode(await rootBundle.loadString(_placesPath))
            as Map<String, Object?>;
    final basemap =
        jsonDecode(await rootBundle.loadString(_basemapPath))
            as Map<String, Object?>;
    _all = [
      for (final f
          in (places['features']! as List).cast<Map<String, Object?>>())
        QuranPlace.fromFeature(f),
    ];
    _basemap = Basemap.fromGeoJson(basemap);
  }

  /// Yerler ve kutsal mekânlar, veri dosyasındaki sırayla.
  List<QuranPlace> get all => _all ?? const [];

  /// Yalnızca yerler (kutsal mekânlar hariç).
  List<QuranPlace> get places => [
    for (final p in all)
      if (!p.isSite) p,
  ];

  /// Yalnızca kutsal mekânlar.
  List<QuranPlace> get sites => [
    for (final p in all)
      if (p.isSite) p,
  ];

  Basemap? get basemap => _basemap;

  QuranPlace? byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Bir yere bağlı kutsal mekânlar.
  List<QuranPlace> sitesOf(String placeId) => [
    for (final p in all)
      if (p.parentId == placeId) p,
  ];

  /// Bir peygamberle anılan yerler ve mekânlar.
  List<QuranPlace> forProphet(String prophetId) => [
    for (final p in all)
      if (p.prophetIds.contains(prophetId)) p,
  ];

  /// Yazılan sorguya karşılık gelen yerler ve mekânlar, en iyi eşleşme önce.
  ///
  /// Ad, kısa ad ve diğer adlar ("Bekke", "Yesrib", "Belkıs") aranır.
  /// [fold] karşılaştırma biçimi; Keşfet'teki sure ve peygamber aramasıyla
  /// aynı katlama kullanılsın diye dışarıdan verilir — "kabe" de "Kâbe"yi
  /// bulmalı.
  ///
  /// Tam eşleşme her uzunlukta sayılır ("âd" → Ahkâf); başlangıç ve içerme
  /// eşleşmesi en az üç harf ister, yoksa "me" yazan kullanıcıya yarım
  /// haritayı döküverirdi.
  List<QuranPlace> search(
    String query, {
    required String Function(String) fold,
    int limit = 4,
  }) {
    final needle = fold(query);
    if (needle.length < 2) return const [];
    final scored = <(int, QuranPlace)>[];
    for (final p in all) {
      final names = [
        p.name,
        p.nameEn,
        ?p.label,
        ?p.labelEn,
        ...p.aliases,
      ].map(fold);
      var best = 99;
      for (final n in names) {
        if (n == needle) {
          best = 0;
        } else if (needle.length >= 3 && n.startsWith(needle)) {
          best = best < 1 ? best : 1;
        } else if (needle.length >= 3 && n.contains(needle)) {
          best = best < 2 ? best : 2;
        }
      }
      if (best < 99) scored.add((best, p));
    }
    scored.sort((a, b) {
      final byScore = a.$1.compareTo(b.$1);
      if (byScore != 0) return byScore;
      return b.$2.totalAyahCount.compareTo(a.$2.totalAyahCount);
    });
    return [for (final s in scored.take(limit)) s.$2];
  }

  /// Bir ayetin andığı yerler.
  ///
  /// Önce adının geçtiği yerler, sonra ayetin ilgili olduğu yerler (Bedir'i
  /// anlatan ama adını anmayan Enfâl ayetleri gibi). Her grupta kutsal
  /// mekânlar öne alınır: Kâbe'yi anan bir ayette kullanıcının görmek
  /// istediği Mekke değil, Kâbe'dir.
  List<QuranPlace> forAyah(int ayahId) {
    int siteFirst(QuranPlace a, QuranPlace b) =>
        (b.isSite ? 1 : 0) - (a.isSite ? 1 : 0);
    final named = [
      for (final p in all)
        if (p.ayahIds.contains(ayahId)) p,
    ]..sort(siteFirst);
    final related = [
      for (final p in all)
        if (!named.contains(p) &&
            p.related.any((g) => g.ayahIds.contains(ayahId)))
          p,
    ]..sort(siteFirst);
    return [...named, ...related];
  }
}
