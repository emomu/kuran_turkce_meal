import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/core/providers/app_providers.dart';
import 'package:kuran_turkce_meal/core/theme/app_theme.dart';
import 'package:kuran_turkce_meal/data/models/ayah.dart';
import 'package:kuran_turkce_meal/data/models/quran_place.dart';
import 'package:kuran_turkce_meal/data/models/verse_reference.dart';
import 'package:kuran_turkce_meal/data/models/surah.dart';
import 'package:kuran_turkce_meal/data/repositories/place_repository.dart';
import 'package:kuran_turkce_meal/features/places/providers/place_providers.dart';
import 'package:kuran_turkce_meal/features/places/view/places_map_screen.dart';
import 'package:kuran_turkce_meal/features/search/widgets/search_suggestion_marquee.dart';
import 'package:kuran_turkce_meal/shared/tour/coach_mark.dart';
import 'package:kuran_turkce_meal/shared/tour/tour_provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/localized_app.dart';

const _surah = Surah(
  number: 3,
  name: 'Âl-i İmrân',
  meaning: 'İmrân Ailesi',
  revelationOrder: 89,
  revelationPlace: RevelationPlace.medine,
  ayahCount: 200,
);

const _ayah = Ayah(
  id: 415,
  surahNumber: 3,
  ayahNumber: 123,
  translation: "Andolsun, Allah size Bedir'de yardım etmişti.",
);

void main() async {
  await TestApp.ensureInitialized();

  late PlaceRepository repo;
  late Set<int> ayahIds;
  late Set<String> prophetIds;
  late Map<String, int> idOf;

  setUpAll(() async {
    repo = PlaceRepository();
    await repo.ensureLoaded();
    final ayahs =
        (jsonDecode(await rootBundle.loadString('assets/data/ayahs.json'))
                as List)
            .cast<Map<String, Object?>>();
    ayahIds = {for (final a in ayahs) a['id']! as int};
    idOf = {
      for (final a in ayahs)
        for (
          var n = a['ayah_number']! as int;
          n <= (a['end_ayah_number']! as int);
          n++
        )
          '${a['surah_number']}:$n': a['id']! as int,
    };
    final prophets =
        (jsonDecode(await rootBundle.loadString('assets/data/prophets.json'))
                as List)
            .cast<Map<String, Object?>>();
    prophetIds = {for (final p in prophets) p['id']! as String};
  });

  setUp(TestApp.reset);

  group('veri bütünlüğü', () {
    test('yerler ve kutsal mekânlar yüklenir', () {
      expect(repo.places.length, greaterThanOrEqualTo(10));
      expect(repo.sites.length, greaterThanOrEqualTo(5));
    });

    test('kimlikler benzersiz', () {
      final ids = repo.all.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('her kutsal mekân var olan bir yere bağlı', () {
      for (final site in repo.sites) {
        final parent = repo.byId(site.parentId!);
        expect(parent, isNotNull, reason: site.id);
        expect(parent!.isSite, isFalse, reason: site.id);
      }
    });

    test('ayet kimlikleri meal verisinde var, mushaf sırasında', () {
      for (final p in repo.all) {
        expect(p.ayahIds, isNotEmpty, reason: p.id);
        for (final id in p.ayahIds) {
          expect(ayahIds, contains(id), reason: '${p.id}: $id');
        }
        expect(p.ayahIds, [...p.ayahIds]..sort(), reason: p.id);
      }
    });

    test('peygamber kimlikleri geçerli', () {
      for (final p in repo.all) {
        for (final id in p.prophetIds) {
          expect(prophetIds, contains(id), reason: '${p.id}: $id');
        }
      }
    });

    test('her nokta altlığın kapsadığı bölgede', () {
      final map = repo.basemap!;
      for (final p in repo.all) {
        expect(p.point.latitude, inInclusiveRange(map.south, map.north));
        expect(p.point.longitude, inInclusiveRange(map.west, map.east));
      }
    });

    test('kara küçük parçalara bölünmüş (yakında kasmasın)', () {
      // Harita ekran dışındaki parçaları atlar ama öğenin bütününe bakarak;
      // tek dev bir kara (eskiden ~6000 köşe) her yakınlıkta çizilir ve
      // Mekke'ye inerken harita kasıyordu. Bkz. tool/build_basemap.py CELL.
      final map = repo.basemap!;
      for (final p in map.land) {
        expect(p.outer.length, lessThan(500));
      }
      expect(map.coast, isNotEmpty);
    });

    test('altlıkta kara, göl ve nehir var', () {
      final map = repo.basemap!;
      expect(map.land, isNotEmpty);
      expect(map.lakes, isNotEmpty);
      expect(map.rivers, isNotEmpty);
    });

    test('notu olan her kaydın İngilizcesi de var', () {
      for (final p in repo.all) {
        expect(p.note == null, p.noteEn == null, reason: p.id);
      }
    });
  });

  group('eşleştirme', () {
    test('Kâbe ayeti önce kutsal mekânı verir', () {
      // 2:125 hem Kâbe'yi hem Makâm-ı İbrâhim'i anar.
      final places = repo.forAyah(132);
      expect(places.first.isSite, isTrue);
      expect(places.map((p) => p.id), contains('kabe'));
    });

    test('adı geçmeyen olay ayeti de yerini bulur', () {
      // Enfâl 42: "vadinin yakın yamacında idiniz" — Bedir'i adıyla anmaz.
      expect(repo.forAyah(idOf['8:42']!).map((p) => p.id), contains('bedir'));
      // Adının geçtiği yer, ilgili olduğu yerden önce gelir.
      expect(repo.forAyah(idOf['3:123']!).first.id, 'bedir');
    });

    test('ilgili gruplar adın geçtiği ayetleri tekrarlamaz', () {
      for (final p in repo.all) {
        for (final g in p.related) {
          expect(g.ayahIds, isNotEmpty, reason: '${p.id}: ${g.about}');
          expect(
            g.ayahIds.toSet().intersection(p.ayahIds.toSet()),
            isEmpty,
            reason: '${p.id}: ${g.about}',
          );
          expect(
            g.source == 'vikipedi' ||
                g.source == 'baglam' ||
                g.source.startsWith('kissa:'),
            isTrue,
            reason: '${p.id}: ${g.source}',
          );
        }
      }
    });

    test('toplam sayı ilgili ayetleri de sayar', () {
      final kabe = repo.byId('kabe')!;
      expect(
        kabe.totalAyahCount,
        kabe.ayahIds.length +
            kabe.related.fold<int>(0, (n, g) => n + g.ayahIds.length),
      );
      expect(kabe.totalAyahCount, greaterThan(kabe.ayahIds.length));
    });

    test('ayet bir yer anmıyorsa boş', () {
      expect(repo.forAyah(1), isEmpty);
    });

    test('kıssa yerleri peygambere göre bulunur', () {
      final ids = repo.forProphet('musa').map((p) => p.id);
      expect(ids, containsAll(['misir', 'medyen', 'tur']));
    });

    test('bir yerin kutsal mekânları', () {
      final ids = repo.sitesOf('mekke').map((p) => p.id);
      expect(ids, containsAll(['kabe', 'mescid-i-haram']));
      expect(repo.sitesOf('bedir'), isEmpty);
    });
  });

  group('arama', () {
    List<String> ids(String q) =>
        repo.search(q, fold: foldSurahName).map((p) => p.id).toList();

    test('ad, kısa ad ve diğer adlarla bulunur', () {
      expect(ids('mekke').first, 'mekke');
      expect(ids('bekke').first, 'mekke');
      expect(ids('yesrib').first, 'medine');
      expect(ids('kabe').first, 'kabe');
      expect(ids('belkis').first, 'sebe');
      expect(ids('sodom').first, 'lut-sehirleri');
      expect(ids('medain-i salih').first, 'hicr');
      expect(ids('Jerusalem').first, 'kudus');
    });

    test('arama önerilerindeki her yer adı bir yer bulur', () {
      for (final lang in ['tr', 'en']) {
        for (final name in SearchSuggestionMarquee.placeSuggestions(lang)) {
          expect(ids(name), isNotEmpty, reason: '$lang: $name');
        }
      }
    });

    test('kısa sorgu yalnızca tam eşleşmeyle bulur', () {
      expect(ids('âd'), ['ahkaf']);
      expect(ids('me'), isEmpty);
    });

    test('tam eşleşme kısmi eşleşmeden önce gelir', () {
      // "tur" hem Tûr Dağı'nın adı hem başka adların parçası olabilir.
      expect(ids('tur').first, 'tur');
    });
  });

  group('ad yerleşimi', () {
    QuranPlace place(String id, int ayahs, double lon) => QuranPlace(
      id: id,
      kind: PlaceKind.place,
      name: id,
      nameEn: id,
      point: LatLng(0, lon),
      ayahIds: List.generate(ayahs, (i) => i),
    );

    // Boylam doğrudan piksel sayılır.
    Offset project(LatLng p) => Offset(p.longitude, p.latitude);

    test('çakışan adlardan çok anılan gösterilir', () {
      final shown = labelledPlaces(
        places: [place('az', 1, 0), place('cok', 9, 10)],
        project: project,
        labelFor: (p) => p.name,
      );
      expect(shown, {'cok'});
    });

    test('seçili yerin adı her zaman gösterilir', () {
      final shown = labelledPlaces(
        places: [place('az', 1, 0), place('cok', 9, 10)],
        project: project,
        labelFor: (p) => p.name,
        selectedId: 'az',
      );
      expect(shown, {'az'});
    });

    test('üst üste düşen noktalardan yalnızca önemlisi çizilir', () {
      final shown = visiblePlaces(
        places: [place('huneyn', 1, 4), place('mekke', 9, 0)],
        project: project,
      );
      expect(shown.map((p) => p.id), ['mekke']);
    });

    test('ayrışmış noktaların ikisi de çizilir', () {
      final shown = visiblePlaces(
        places: [place('huneyn', 1, 100), place('mekke', 9, 0)],
        project: project,
      );
      expect(shown.map((p) => p.id), ['mekke', 'huneyn']);
    });

    test('uzak yerlerin ikisi de gösterilir', () {
      final shown = labelledPlaces(
        places: [place('a', 1, 0), place('b', 9, 500)],
        project: project,
        labelFor: (p) => p.name,
      );
      expect(shown, {'a', 'b'});
    });
  });

  group('mekân gruplama', () {
    QuranPlace site(String id, double lon) => QuranPlace(
      id: id,
      kind: PlaceKind.site,
      parentId: 'x',
      name: id,
      nameEn: id,
      point: LatLng(0, lon),
      ayahIds: const [1],
    );
    Offset project(LatLng p) => Offset(p.longitude, p.latitude);

    test('yakın mekânlar tek grupta, uzak olan ayrı', () {
      final groups = clusterSites([
        site('a', 0),
        site('b', 10),
        site('c', 100),
      ], project);
      expect(groups.map((g) => g.map((s) => s.id).toList()), [
        ['a', 'b'],
        ['c'],
      ]);
    });

    test(
      'grup, iç içe olanlar dışında ayrışacak kadar açılır, fazlası değil',
      () {
        const crs = Epsg3857();
        Offset project(LatLng p, double zoom) => crs.latLngToOffset(p, zoom);
        final haram = [
          for (final id in [
            'kabe',
            'makam-i-ibrahim',
            'mescid-i-haram',
            'safa-merve',
          ])
            repo.byId(id)!,
        ];
        final zoom = zoomToSplit(haram, project);
        // En yakın ayrı çift Kâbe ile Safâ–Merve (~130 m): ~15,5'te ayrışırlar.
        // Kâbe ile Makâm (15 m) için 19'a inilmez; ikisi grup olarak kalır.
        expect(zoom, inInclusiveRange(15, 16.5));

        // Yalnızca iç içe mekânlardan oluşan grup ise ayrışacak kadar açılır.
        final tight = zoomToSplit([haram[0], haram[1]], project);
        expect(tight, greaterThan(18));
      },
    );

    test('ayrıştırma yakınlığında komşular yeterince uzak düşer', () {
      final kabe = repo.byId('kabe')!;
      final others = repo
          .sitesOf('mekke')
          .where((s) => s.id != 'kabe')
          .toList();
      const crs = Epsg3857();
      Offset project(LatLng p, double zoom) => crs.latLngToOffset(p, zoom);
      final zoom = zoomToSeparate(kabe, others, project);
      for (final o in others) {
        final d = (project(o.point, zoom) - project(kabe.point, zoom)).distance;
        expect(d, greaterThanOrEqualTo(43.9), reason: o.id);
      }
      // Kâbe ile Makâm-ı İbrâhim ancak en yakın seviyede ayrışır.
      expect(zoom, lessThanOrEqualTo(19.5));
    });
  });

  group('alanlar', () {
    test('her yerin bugünkü sınırı var', () {
      for (final id in ['mekke', 'medine', 'kudus', 'misir', 'sina']) {
        expect(repo.byId(id)!.area, isNotEmpty, reason: id);
      }
      // Cûdî: Şırnak il sınırı, nokta zirvede.
      expect(repo.byId('cudi')!.area, isNotEmpty);
      expect(repo.byId('cudi')!.point.latitude, closeTo(37.3775, 0.001));
      // Her yerin bugünkü bir sınırı çizilir; tek bir ören yeri olanlar da
      // (Bâbil, Hicr) genel görünümde görünür olsun diye il ölçeğinde.
      for (final p in repo.places) {
        expect(p.area, isNotEmpty, reason: p.id);
      }
    });
  });

  group('kamera uçuşu', () {
    test('uçuş başlangıçtan başlar, hedefte biter', () {
      final path = FlightPath(
        from: const Offset(100, 100),
        to: const Offset(140, 90),
        fromZoom: 4.5,
        toZoom: 16,
        viewport: 844,
      );
      final (start, z0) = path.at(0);
      final (end, z1) = path.at(1);
      expect(start.dx, closeTo(100, 1e-6));
      expect(z0, closeTo(4.5, 1e-6));
      expect(end.dx, closeTo(140, 1e-3));
      expect(end.dy, closeTo(90, 1e-3));
      expect(z1, closeTo(16, 1e-3));
    });

    test('uzak hedefe giderken önce uzaklaşılır', () {
      final path = FlightPath(
        from: const Offset(100, 100),
        to: const Offset(160, 100),
        fromZoom: 9,
        toZoom: 9,
        viewport: 844,
      );
      final (_, middle) = path.at(0.5);
      expect(middle, lessThan(9));
    });

    test('yerinde yakınlaşma düz bir yakınlaşmadır', () {
      final path = FlightPath(
        from: const Offset(100, 100),
        to: const Offset(100, 100),
        fromZoom: 5,
        toZoom: 12,
        viewport: 844,
      );
      var last = 5.0;
      for (var t = 0.1; t <= 1.0001; t += 0.1) {
        final (point, zoom) = path.at(t);
        expect(point, const Offset(100, 100));
        expect(zoom, greaterThan(last));
        last = zoom;
      }
      expect(last, closeTo(12, 1e-6));
    });

    test('süre makul aralıkta', () {
      final long = FlightPath(
        from: Offset.zero,
        to: const Offset(200, 0),
        fromZoom: 4,
        toZoom: 19,
        viewport: 844,
      );
      expect(long.duration.inMilliseconds, inInclusiveRange(300, 1400));
    });
  });

  test('büyük alanlar şehirlerden hafif boyanır', () {
    expect(areaFillAlpha(50), lessThan(areaFillAlpha(1)));
    expect(areaFillAlpha(1), lessThan(areaFillAlpha(0.01)));
  });

  group('en uzak yakınlık', () {
    double worldPixels(double zoom) => 256 * math.pow(2, zoom).toDouble();
    double mercatorY(double lat) =>
        math.log(math.tan(math.pi / 4 + lat * math.pi / 360));

    for (final size in const [
      Size(390, 844),
      Size(1366, 1024),
      Size(800, 600),
    ]) {
      test(
        'altlık ${size.width.toInt()}×${size.height.toInt()} ekranı doldurur',
        () {
          final map = repo.basemap!;
          final zoom = minZoomToFill(size, map);
          final width = worldPixels(zoom) * (map.east - map.west) / 360;
          final height =
              worldPixels(zoom) *
              (mercatorY(map.north) - mercatorY(map.south)) /
              (2 * math.pi);
          expect(width, greaterThanOrEqualTo(size.width));
          expect(height, greaterThanOrEqualTo(size.height));
        },
      );
    }
  });

  group('harita ekranı', () {
    Future<void> pump(
      WidgetTester tester, {
      String? initialPlaceId,
      List<RelatedEntries>? related,
      bool tourSeen = true,
    }) async {
      // Tanıtım kartı haritanın üstünü kaplar; ayrı testi var.
      SharedPreferences.setMockInitialValues({
        if (tourSeen) TourId.places.storageKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.runAsync(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              placeDataProvider.overrideWith((ref) async => repo),
              placeAyahsProvider.overrideWith(
                (ref, id) async => (
                  named: [(ayah: _ayah, surah: _surah)],
                  related:
                      related ??
                      (id == 'bedir'
                          ? [
                              (
                                about: 'Bedir Savaşı',
                                aboutEn: 'Battle of Badr',
                                entries: [(ayah: _ayah, surah: _surah)],
                              ),
                            ]
                          : <RelatedEntries>[]),
                ),
              ),
            ],
            child: TestApp.wrap(
              PlacesMapScreen(initialPlaceId: initialPlaceId),
              theme: AppTheme.light,
            ),
          ),
        );
        await tester.pump();
      });
      await tester.pumpAndSettle();
    }

    testWidgets('ilk açılışta tek adımlık tanıtım gösterilir', (tester) async {
      await pump(tester, tourSeen: false);
      expect(find.byType(CoachMarkOverlay), findsOneWidget);
      expect(find.text('Bir yere dokunun'), findsOneWidget);
      expect(
        find.textContaining('ilgili ayetler alttan açılır'),
        findsOneWidget,
      );
    });

    testWidgets('açılışta ipucu görünür, panel kapalı', (tester) async {
      await pump(tester);
      expect(find.text('Mekânlar'), findsOneWidget);
      // Alttaki kartta yalnızca işaretlerin açıklaması kalır; "dokunun"
      // ipucu tanıtım kartında.
      expect(find.textContaining('yeri tartışmalı'), findsOneWidget);
      expect(find.text('Bir yere dokunun'), findsNothing);
      expect(find.text('Kutsal mekânlar'), findsNothing);
    });

    testWidgets('bir yere dokununca paneli açılır', (tester) async {
      await pump(tester);
      // En çok anılan yer olarak Medyen'in adı her yakınlıkta görünür.
      await tester.tap(find.text('Medyen'));
      await tester.pumpAndSettle();
      expect(find.text('Adının geçtiği ayetler'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.textContaining('Bedir'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('kutsal mekânı olan yerde önce mekânlar listelenir', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'mekke');
      expect(find.text('Kutsal mekânlar'), findsOneWidget);
      // Yerin kendi ayetleri mekânların altında durur; panel kaydırılınca
      // görünür.
      final kabeY = tester.getTopLeft(find.text('Kâbe')).dy;
      final list = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        ),
      );
      list.position.jumpTo(400);
      await tester.pumpAndSettle();
      final heading = find.text('Adının geçtiği ayetler');
      expect(heading, findsOneWidget);
      expect(tester.getTopLeft(heading).dy + 400, greaterThan(kabeY));
      list.position.jumpTo(0);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Kâbe'));
      await tester.pumpAndSettle();

      // Panel mekâna geçer; bağlı olduğu yere dönüş bağlantısı çıkar.
      expect(find.text('Kutsal mekânlar'), findsNothing);
      expect(find.text('Adının geçtiği ayetler'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Mekke'), findsOneWidget);
    });

    testWidgets('seçili açılan yer panelin üstünde, görünür alanda', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'mekke');

      final mapContext = tester.element(find.byType(FlutterMap));
      final camera = MapCamera.of(
        tester.element(
          find.descendant(
            of: find.byWidget(mapContext.widget),
            matching: find.byType(MarkerLayer),
          ),
        ),
      );
      final mekke = repo.byId('mekke')!.point;
      final y = camera.latLngToScreenOffset(mekke).dy;
      // Panel ekranın alt %45'ini kaplıyor; nokta üst yarıda olmalı.
      expect(y, lessThan(camera.size.height * 0.5));
      expect(y, greaterThan(0));
    });

    testWidgets('şehir alanına dokununca o yer seçilir', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester);

      // Nil vadisinde, Mısır'ın noktasından uzak bir yer (Asyut).
      final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
      final at = camera.latLngToScreenOffset(const LatLng(27.18, 31.18));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(find.text('Mısır'), findsWidgets);
      expect(find.text('Adının geçtiği ayetler'), findsOneWidget);
    });

    testWidgets('şehre yakınlaşınca mekânlar belirir, gruplar açılır', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'mekke');

      Finder onMap(String text) => find.descendant(
        of: find.byType(FlutterMap),
        matching: find.text(text),
      );

      // Şehir sınırı sığacak yakınlıkta: Mescid-i Haram'daki dört mekân bir
      // grup, Arafat ile Müzdelife ayrı bir grup.
      expect(onMap('4'), findsOneWidget);
      expect(onMap('2'), findsOneWidget);
      expect(onMap('Kâbe'), findsNothing);

      await tester.tap(onMap('4'));
      await tester.pumpAndSettle();
      // Yakınlaşınca Safâ-Merve ve Mescid-i Haram ayrılır; Kâbe ile Makâm
      // (15 metre) hâlâ tek grup.
      expect(onMap('Safâ ve Merve'), findsOneWidget);
      expect(onMap('Mescid-i Haram'), findsOneWidget);
      expect(onMap('Kâbe'), findsNothing);

      final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
      await tester.tapAt(camera.latLngToScreenOffset(repo.byId('kabe')!.point));
      await tester.pumpAndSettle();
      expect(onMap('Kâbe'), findsOneWidget);
      expect(onMap('Makâm'), findsOneWidget);
    });

    testWidgets('haritada kısa ad, panelde tam ad', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'lut-sehirleri');
      expect(
        find.descendant(
          of: find.byType(FlutterMap),
          matching: find.text('Lût kavmi'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.text('Lût kavminin şehirleri'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('panel kapanınca harita olduğu yerde kalır', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester);
      MapCamera camera() =>
          MapCamera.of(tester.element(find.byType(MarkerLayer)));
      final before = camera().zoom;

      await tester.tap(find.text('Medyen'));
      await tester.pumpAndSettle();
      expect(camera().zoom, greaterThan(before + 1));

      final opened = camera();
      await tester.tap(find.byTooltip('Kapat'));
      await tester.pumpAndSettle();
      // Kullanıcı o çevrede gezmeye devam edebilsin: kamera kıpırdamaz.
      expect(camera().zoom, closeTo(opened.zoom, 1e-9));
      expect(camera().center, opened.center);
      expect(find.text('Adının geçtiği ayetler'), findsNothing);
    });

    testWidgets('"tümünü göster" seçimi bırakıp genel görünüme döner', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'kabe');
      MapCamera camera() =>
          MapCamera.of(tester.element(find.byType(MarkerLayer)));
      expect(camera().zoom, greaterThan(15));

      await tester.tap(find.byTooltip('Tümünü göster'));
      await tester.pumpAndSettle();
      expect(camera().zoom, lessThan(7));
      expect(find.text('Adının geçtiği ayetler'), findsNothing);
    });

    testWidgets("genel görünümde Mekke'ye dokunan Mekke'yi açar", (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester);
      final camera = MapCamera.of(tester.element(find.byType(MarkerLayer)));
      await tester.tapAt(
        camera.latLngToScreenOffset(repo.byId('mekke')!.point),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.text('Mekke'),
        ),
        findsOneWidget,
      );
      expect(find.text('Kutsal mekânlar'), findsOneWidget);
    });

    testWidgets('panel kapansa da yakındaki mekânlar haritada kalır', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'mekke');
      Finder onMap(String text) => find.descendant(
        of: find.byType(FlutterMap),
        matching: find.text(text),
      );

      await tester.tap(onMap('4'));
      await tester.pumpAndSettle();
      expect(onMap('Safâ ve Merve'), findsOneWidget);

      await tester.tap(find.byTooltip('Kapat'));
      await tester.pumpAndSettle();
      // Panel kapandı ama Mescid-i Haram çevresi boş kalmıyor.
      expect(find.text('Kutsal mekânlar'), findsNothing);
      expect(onMap('Safâ ve Merve'), findsOneWidget);
      expect(onMap('Mescid-i Haram'), findsOneWidget);
    });

    testWidgets('panel kayınca başlık yerinde kalır', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'mekke');
      Finder inSheet(Finder f) => find.descendant(
        of: find.byType(DraggableScrollableSheet),
        matching: f,
      );
      final titleY = tester.getTopLeft(inSheet(find.text('Mekke'))).dy;
      final noteY = tester.getTopLeft(inSheet(find.textContaining('Bekke'))).dy;

      final list = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        ),
      );
      list.position.jumpTo(120);
      await tester.pumpAndSettle();

      // Başlık ve kapatma düğmesi yerinde; not altından kaydı.
      expect(tester.getTopLeft(inSheet(find.text('Mekke'))).dy, titleY);
      expect(find.byTooltip('Kapat'), findsOneWidget);
      final noteAfter = find.textContaining('Bekke');
      if (noteAfter.evaluate().isNotEmpty) {
        expect(tester.getTopLeft(noteAfter).dy, lessThan(noteY));
      }
    });

    testWidgets('uzun ad iki satıra iner, başlık taşmaz', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'meshar-i-haram');
      expect(tester.takeException(), isNull);
      expect(find.text("Meş'ar-i Haram (Müzdelife)"), findsOneWidget);
    });

    testWidgets('ilgili grup kapalı gelir, dokununca açılır', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      const long = Ayah(
        id: 9001,
        surahNumber: 12,
        ayahNumber: 21,
        translation: 'Uzun grubun ayeti',
      );
      await pump(
        tester,
        initialPlaceId: 'misir',
        related: [
          (
            about: 'Hz. Yûsuf Mısır\'da',
            aboutEn: 'Joseph in Egypt',
            entries: List.filled(3, (ayah: long, surah: _surah)),
          ),
        ],
      );
      final list = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        ),
      );
      list.position.jumpTo(list.position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(find.text("Hz. Yûsuf Mısır'da"), findsOneWidget);
      expect(find.text('Uzun grubun ayeti'), findsNothing);

      await tester.tap(find.text("Hz. Yûsuf Mısır'da"));
      await tester.pumpAndSettle();
      expect(find.text('Uzun grubun ayeti'), findsWidgets);
    });

    testWidgets('ilgili ayetler ayrı başlık altında, konusuyla', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, initialPlaceId: 'bedir');
      final list = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Scrollable),
        ),
      );
      list.position.jumpTo(list.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('İlgili ayetler'), findsOneWidget);
      expect(find.text('Bedir Savaşı'), findsOneWidget);
    });

    testWidgets('kutsal mekânı olmayan yerde doğrudan ayetler', (tester) async {
      await pump(tester, initialPlaceId: 'bedir');
      expect(find.text('Kutsal mekânlar'), findsNothing);
      expect(find.text('Adının geçtiği ayetler'), findsOneWidget);
    });

    testWidgets('yeri tartışmalı olan işaretlenir', (tester) async {
      await pump(tester, initialPlaceId: 'cudi');
      expect(find.text('Yeri tartışmalı'), findsOneWidget);
    });
  });
}
