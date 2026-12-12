import 'package:latlong2/latlong.dart';

/// Haritadaki bir kaydın türü.
enum PlaceKind {
  /// Kur'an'da anılan bir yer: şehir, bölge, dağ (Mekke, Mısır, Cûdî).
  place,

  /// Bir yere bağlı kutsal mekân (Kâbe, Mescid-i Aksâ, Tûr Dağı).
  site,
}

/// Kur'an'da anılan bir yer ya da kutsal mekân.
///
/// Veri `assets/data/places.geojson` dosyasından gelir; dosya
/// `tool/build_places.py` ile `tool/places_source.json`'dan üretilir.
class QuranPlace {
  const QuranPlace({
    required this.id,
    required this.kind,
    required this.name,
    required this.nameEn,
    required this.point,
    required this.ayahIds,
    this.parentId,
    this.area = const [],
    this.prophetIds = const [],
    this.isDisputed = false,
    this.note,
    this.noteEn,
    this.label,
    this.labelEn,
    this.related = const [],
    this.aliases = const [],
  });

  /// Kalıcı kimlik; rota ve bağlantılar buna dayanır (`/mekanlar?yer=kabe`).
  final String id;

  final PlaceKind kind;

  /// Kutsal mekânın bağlı olduğu yerin kimliği. Yerlerde null.
  final String? parentId;

  final String name;
  final String nameEn;

  /// Adın ve noktanın durduğu yer. Alanı olan kayıtlarda alanın içindedir.
  final LatLng point;

  /// Şehrin, bölgenin ya da mescidin yaklaşık alanı. Yeri tek bir noktayla
  /// bile tartışmalı olanlarda (Cûdî, Eyke) boştur: alan çizmek onu
  /// olduğundan kesin gösterirdi.
  final List<PolygonRings> area;

  /// Bu yerin anıldığı ayetlerin kimlikleri, mushaf sırasıyla.
  final List<int> ayahIds;

  /// Bu yerle anılan peygamberler (kıssa ekranından bağlantı için).
  final List<String> prophetIds;

  /// Yeri kesin bilinmiyor (Cûdî, Ahkâf, Eyke…).
  ///
  /// Haritada farklı çizilir ve panelde not düşülür: dini bir uygulamada
  /// tartışmalı bir konumu kesinmiş gibi göstermek güveni sarsar.
  final bool isDisputed;

  final String? note;
  final String? noteEn;

  bool get isSite => kind == PlaceKind.site;

  /// Bu yerle ilgili bütün ayetler: adının geçtiği ve ilgili olanlar.
  /// Listelerde gösterilen sayı budur (Kâbe: 10 + 8 = 18).
  int get totalAyahCount =>
      {...ayahIds, for (final g in related) ...g.ayahIds}.length;

  /// Adı geçmese de bu yerde geçen olayları anlatan ayet grupları (Bedir
  /// Savaşı, Hz. Şuayb ve Medyen halkı…). [ayahIds]'te olanlar burada
  /// tekrarlanmaz.
  final List<RelatedAyahs> related;

  /// Aramada yeri bulduran diğer adlar ("Bekke", "Yesrib", "Belkıs").
  final List<String> aliases;

  /// Haritadaki kısa ad ("Kudüs"); panelde tam ad ([name]) kullanılır.
  final String? label;
  final String? labelEn;

  String nameFor(String languageCode) => languageCode == 'en' ? nameEn : name;

  /// Haritada gösterilecek ad: kısa ad varsa o, yoksa tam ad.
  String labelFor(String languageCode) =>
      (languageCode == 'en' ? labelEn : label) ?? nameFor(languageCode);

  String? noteFor(String languageCode) =>
      languageCode == 'en' ? (noteEn ?? note) : note;

  /// GeoJSON "Feature" nesnesinden okur.
  factory QuranPlace.fromFeature(Map<String, Object?> feature) {
    final props = feature['properties']! as Map<String, Object?>;
    final geometry = feature['geometry']! as Map<String, Object?>;
    final type = geometry['type']! as String;
    final coordinates = geometry['coordinates']! as List;
    // Alanı olan kayıtta geometri çokgendir; ad noktası özelliklerde durur.
    final coords = type == 'Point'
        ? coordinates.cast<num>()
        : (props['anchor']! as List).cast<num>();
    return QuranPlace(
      id: props['id']! as String,
      kind: props['kind'] == 'site' ? PlaceKind.site : PlaceKind.place,
      parentId: props['place'] as String?,
      name: props['name']! as String,
      nameEn: props['name_en']! as String,
      // GeoJSON sırası [boylam, enlem].
      point: LatLng(coords[1].toDouble(), coords[0].toDouble()),
      area: type == 'Point'
          ? const []
          : Basemap._polygons(type, coordinates).toList(),
      ayahIds: (props['ayah_ids']! as List).cast<int>(),
      prophetIds: (props['prophet_ids'] as List?)?.cast<String>() ?? const [],
      isDisputed: props['certainty'] == 'disputed',
      note: props['note'] as String?,
      noteEn: props['note_en'] as String?,
      label: props['label'] as String?,
      labelEn: props['label_en'] as String?,
      aliases: (props['aliases'] as List?)?.cast<String>() ?? const [],
      related: [
        for (final g
            in (props['related'] as List? ?? const [])
                .cast<Map<String, Object?>>())
          RelatedAyahs.fromMap(g),
      ],
    );
  }
}

/// Bir yerle ilgili, adının geçmediği bir ayet grubu.
class RelatedAyahs {
  const RelatedAyahs({
    required this.about,
    required this.aboutEn,
    required this.source,
    required this.ayahIds,
  });

  /// Grubun konusu ("Bedir Savaşı").
  final String about;
  final String aboutEn;

  /// Nereden derlendiği: `vikipedi`, `kissa:<peygamber>` ya da `baglam`
  /// (adın geçtiği ayetin devamı). Bkz. tool/places_review.md.
  final String source;

  final List<int> ayahIds;

  String aboutFor(String languageCode) =>
      languageCode == 'en' ? aboutEn : about;

  factory RelatedAyahs.fromMap(Map<String, Object?> map) => RelatedAyahs(
    about: map['about']! as String,
    aboutEn: map['about_en']! as String,
    source: map['source']! as String,
    ayahIds: (map['ayah_ids']! as List).cast<int>(),
  );
}

/// Haritanın altlığı: kara, göller ve ana nehirler.
///
/// `tool/build_basemap.py` ile Natural Earth verisinden üretilir. Uygulamaya
/// gömülüdür; harita internet istemez.
class Basemap {
  const Basemap({
    required this.land,
    required this.lakes,
    required this.rivers,
    this.coast = const <List<LatLng>>[],
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  /// Kara parçaları. Her biri bir dış halka ve varsa iç halkalar (delikler).
  final List<PolygonRings> land;
  final List<PolygonRings> lakes;
  final List<List<LatLng>> rivers;

  /// Kıyı çizgisi, karelere bölünmüş parçalar hâlinde. Kara dolgusu da
  /// karelere bölünmüştür (bkz. tool/build_basemap.py, `CELL`): harita
  /// ekran dışındaki parçaları atlayabilsin diye. Bu yüzden kıyı dolgunun
  /// kenarlığı olarak değil ayrı çizgi olarak çizilir — yoksa kare sınırları
  /// haritada görünürdü.
  final List<List<LatLng>> coast;

  /// Verinin kapsadığı bölge; harita bunun dışına kaydırılamaz.
  final double south;
  final double west;
  final double north;
  final double east;

  factory Basemap.fromGeoJson(Map<String, Object?> json) {
    final bbox = (json['bbox']! as List).cast<num>();
    final land = <PolygonRings>[];
    final lakes = <PolygonRings>[];
    final rivers = <List<LatLng>>[];
    final coast = <List<LatLng>>[];

    for (final f in (json['features']! as List).cast<Map<String, Object?>>()) {
      final layer = (f['properties']! as Map<String, Object?>)['layer'];
      final geometry = f['geometry']! as Map<String, Object?>;
      final type = geometry['type']! as String;
      final coords = geometry['coordinates']! as List;
      switch (layer) {
        case 'land':
          land.addAll(_polygons(type, coords));
        case 'lake':
          lakes.addAll(_polygons(type, coords));
        case 'river':
          rivers.addAll(_lines(type, coords));
        case 'coast':
          coast.addAll(_lines(type, coords));
      }
    }

    return Basemap(
      land: land,
      lakes: lakes,
      rivers: rivers,
      coast: coast,
      west: bbox[0].toDouble(),
      south: bbox[1].toDouble(),
      east: bbox[2].toDouble(),
      north: bbox[3].toDouble(),
    );
  }

  static List<LatLng> _ring(List<Object?> ring) => [
    for (final p in ring.cast<List<Object?>>())
      LatLng((p[1]! as num).toDouble(), (p[0]! as num).toDouble()),
  ];

  static PolygonRings _polygon(List<Object?> rings) {
    final all = rings.cast<List<Object?>>();
    return (
      outer: _ring(all.first),
      holes: [for (final r in all.skip(1)) _ring(r)],
    );
  }

  static Iterable<PolygonRings> _polygons(String type, List<Object?> coords) =>
      switch (type) {
        'Polygon' => [_polygon(coords)],
        'MultiPolygon' => [
          for (final p in coords.cast<List<Object?>>()) _polygon(p),
        ],
        _ => const [],
      };

  static Iterable<List<LatLng>> _lines(String type, List<Object?> coords) =>
      switch (type) {
        'LineString' => [_ring(coords)],
        'MultiLineString' => [
          for (final l in coords.cast<List<Object?>>()) _ring(l),
        ],
        _ => const [],
      };
}

/// Bir çokgenin dış halkası ve delikleri.
typedef PolygonRings = ({List<LatLng> outer, List<List<LatLng>> holes});
