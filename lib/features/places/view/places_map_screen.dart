import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/quran_place.dart';
import '../../../data/repositories/place_repository.dart';
import '../../../shared/tour/coach_mark.dart';
import '../../../shared/tour/tour_host.dart';
import '../../../shared/tour/tour_provider.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../reader/view/reader_screen.dart' show CupertinoStyleLoader;
import '../widgets/place_panel.dart';

/// Kur'an'da anılan yerlerin haritası.
///
/// Harita çevrimdışıdır: altlık (kara, göller, nehirler) uygulamaya gömülü
/// GeoJSON'dan çizilir, internetten karo çekilmez. Hem bağlantısız çalışır hem
/// de kullanıcının baktığı bölge hiçbir sunucuya gitmez.
///
/// Bir yere dokununca alttan panel açılır: yerde kutsal mekân varsa önce
/// onlar, ardından yerin ayetleri listelenir (bkz. [PlacePanel]).
class PlacesMapScreen extends ConsumerWidget {
  const PlacesMapScreen({super.key, this.initialPlaceId});

  /// Açılışta seçili gelecek yer ya da mekân (`/mekanlar?yer=kabe`).
  final String? initialPlaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncData = ref.watch(placeDataProvider);

    return Scaffold(
      body: PopScope(
        canPop: canPopRoute(context),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) popOrHome(context);
        },
        child: asyncData.when(
          loading: () => const Center(child: CupertinoStyleLoader()),
          error: (error, _) => SafeArea(
            child: EmptyState(
              icon: Icons.map_outlined,
              title: 'places.loadFailed'.tr(),
              message: '$error',
            ),
          ),
          // Tek adımlık tanıtım: haritanın neye yaradığı dokununca belli
          // oluyor, ama ilk açan kullanıcı bunu bilmeden yalnızca
          // gezinebilir. Hedef verilmez; kart haritanın tamamını anlatır.
          data: (repo) => TourHost(
            tour: TourId.places,
            steps: () => [
              TourStep(
                icon: Icons.touch_app_rounded,
                title: 'tour.places.tapTitle'.tr(),
                body: 'tour.places.tapBody'.tr(),
              ),
            ],
            child: _MapView(repo: repo, initialPlaceId: initialPlaceId),
          ),
        ),
      ),
    );
  }
}

class _MapView extends StatefulWidget {
  const _MapView({required this.repo, this.initialPlaceId});

  final PlaceRepository repo;
  final String? initialPlaceId;

  @override
  State<_MapView> createState() => _MapViewState();
}

class _MapViewState extends State<_MapView>
    with SingleTickerProviderStateMixin {
  final _controller = MapController();
  final LayerHitNotifier<String> _areaHits = ValueNotifier(null);

  /// Kamera uçuşunu süren animasyon (bkz. [_flyTo]).
  late final _flight = AnimationController(vsync: this);
  VoidCallback? _flightTick;

  /// Paneldeki yer ya da mekân. Null ise panel kapalı.
  QuranPlace? _selected;

  /// Panelin ekranı kapladığı oran (bkz. [PlacePanel.initialSize]). Kamera
  /// seçilen yeri bu payın üstüne yerleştirir.
  static const _panelFraction = PlacePanel.initialSize;

  /// En yakın yakınlaştırma. Kâbe ile Makâm-ı İbrâhim arası ~15 metre; ancak
  /// bu seviyede iki ayrı işaret olarak görünürler.
  static const _maxZoom = 19.0;

  @override
  void initState() {
    super.initState();
    final id = widget.initialPlaceId;
    if (id != null) _selected = widget.repo.byId(id);
  }

  @override
  void dispose() {
    _flight.dispose();
    _controller.dispose();
    _areaHits.dispose();
    super.dispose();
  }

  /// Paneli kapatır. Harita olduğu yerde kalır: kullanıcı panelden sonra
  /// o çevrede gezmeye devam etmek ister. (Önceden seçimden önceki görünüme
  /// dönülüyordu; gezdiği yeri elinden alıyordu.) Genel görünüme dönmek
  /// için "tümünü göster" düğmesi var.
  void _close() => setState(() => _selected = null);

  /// Seçimi bırakır ve bütün yerleri sığdıran görünüme döner.
  void _showAll() {
    setState(() => _selected = null);
    _flyToFit(_overviewFit);
  }

  /// Açılıştaki genel görünüm: bütün yerler.
  CameraFit get _overviewFit => CameraFit.coordinates(
    coordinates: [for (final p in widget.repo.places) p.point],
    padding: const EdgeInsets.fromLTRB(40, 90, 40, 60),
  );

  /// Mekânları haritada gösterilen yer: seçili yer ya da seçili mekânın
  /// bağlı olduğu yer.
  String? get _focusId => _selected?.parentId ?? _selected?.id;

  /// Kameranın seçilen şeyi göstereceği kenar boşlukları: üstte çubuk, altta
  /// panel.
  EdgeInsets get _fitPadding {
    final media = MediaQuery.of(context);
    return EdgeInsets.fromLTRB(
      36,
      media.padding.top + 72,
      36,
      media.size.height * _panelFraction + 24,
    );
  }

  /// Bir yeri ya da mekânı seçer ve haritayı ona getirir.
  ///
  /// - Yer: alanı ve kutsal mekânları birlikte sığacak şekilde yakınlaşılır;
  ///   mekânlar o anda haritada belirir.
  /// - Mekân: komşu mekânlardan ayrı görünecek kadar yakınlaşılır.
  void _select(QuranPlace place) {
    setState(() => _selected = place);
    final repo = widget.repo;

    if (place.isSite) {
      final siblings = repo
          .sitesOf(place.parentId!)
          .where((s) => s.id != place.id)
          .toList();
      final camera = _controller.camera;
      final zoom = math
          .max(
            camera.zoom,
            zoomToSeparate(place, siblings, camera.projectAtZoom),
          )
          .clamp(10.0, _maxZoom);
      if (place.area.isNotEmpty) {
        _fit([for (final r in place.area) ...r.outer], maxZoom: zoom);
      } else {
        _moveAbovePanel(place.point, zoom);
      }
      return;
    }

    final points = [
      for (final r in place.area) ...r.outer,
      for (final s in repo.sitesOf(place.id)) s.point,
    ];
    if (points.length >= 2) {
      _fit(points, maxZoom: 16);
    } else {
      // Alanı ve mekânı olmayan yer (Cûdî, Eyke): bölge ölçeğinde gösterilir.
      _moveAbovePanel(place.point, math.max(_controller.camera.zoom, 7));
    }
  }

  void _fit(List<LatLng> points, {required double maxZoom}) {
    _flyToFit(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: _fitPadding,
        maxZoom: maxZoom,
      ),
    );
  }

  /// [point]'i panelin üstünde kalan alanın ortasına getirir.
  void _moveAbovePanel(LatLng point, double zoom) {
    final camera = _controller.camera;
    final target = camera.clampZoom(zoom);
    // Nokta merkezin üstünde dursun: merkez, noktanın panel payının yarısı
    // kadar altına konur.
    final shift = Offset(0, camera.size.height * _panelFraction / 2);
    final center = camera.unprojectAtZoom(
      camera.projectAtZoom(point, target) + shift,
      target,
    );
    _flyTo(center, target);
  }

  void _flyToFit(CameraFit fit) {
    final target = fit.fit(_controller.camera);
    _flyTo(target.center, target.zoom);
  }

  void _stopFlight() {
    _flight.stop();
    if (_flightTick case final tick?) _flight.removeListener(tick);
    _flightTick = null;
  }

  /// Kamerayı [center]/[zoom]'a uçurur.
  ///
  /// Düz bir geçiş (merkez ve yakınlık birlikte doğrusal) büyük
  /// yakınlaşmalarda hedefi ekrandan kaçırır: genel görünümden Kâbe'ye
  /// inerken yakınlık katlanarak artar, merkez ise sabit hızla kayar ve yol
  /// boyunca bambaşka yerler ekrandan hızla geçer. Bunun yerine van Wijk ve
  /// Nuij'in "en kısa algılanan yol" eğrisi kullanılır (Mapbox ve Google
  /// Haritalar'daki uçuş): uzak hedefe önce biraz uzaklaşılır, sonra
  /// süzülerek inilir; yakın hedefte düz bir yakınlaşmaya dönüşür.
  ///
  /// Kullanıcı haritaya dokununca uçuş durur (bkz. `onPointerDown`).
  void _flyTo(LatLng center, double zoom) {
    _stopFlight();
    final camera = _controller.camera;
    final path = FlightPath(
      from: camera.projectAtZoom(camera.center, 0),
      to: camera.projectAtZoom(center, 0),
      fromZoom: camera.zoom,
      toZoom: zoom,
      viewport: camera.size.longestSide,
    );
    if (path.length == 0) return;

    _flight.duration = path.duration;
    void tick() {
      // Son karede tam hedefe oturulur; eğrinin ucu kayan nokta hatasıyla
      // birkaç santim sapabilir.
      if (_flight.value >= 1) {
        _controller.move(center, camera.clampZoom(zoom));
        return;
      }
      final (point, z) = path.at(Curves.easeInOut.transform(_flight.value));
      _controller.move(camera.unprojectAtZoom(point, 0), camera.clampZoom(z));
    }

    _flightTick = tick;
    _flight
      ..addListener(tick)
      ..forward(from: 0);
  }

  /// Bir grup işaretine dokunuldu: grubu ayrışacak kadar yakınlaşılır. En
  /// yakın seviyede bile ayrışmıyorsa bağlı olduğu yerin paneli açılır —
  /// mekânlar orada listelenir.
  void _openCluster(List<QuranPlace> sites) {
    if (_controller.camera.zoom >= _maxZoom - 0.05) {
      final parent = widget.repo.byId(sites.first.parentId!);
      if (parent != null) setState(() => _selected = parent);
      return;
    }
    // Grubu ekrana sığdıracak en yakın seviyeye inilmez (Mescid-i Haram'da
    // bu 17,5'ti; çevre kayboluyordu). Grubun ayrışmaya başladığı yakınlığa
    // inilir: en uzak iki üyesi ayrı görünür, birbirine çok yakın olanlar
    // (Kâbe ile Makâm) küçük bir grup olarak kalır ve istenirse o açılır.
    final camera = _controller.camera;
    final zoom = math.max(
      camera.zoom + 1,
      zoomToSplit(sites, camera.projectAtZoom),
    );
    final center = LatLngBounds.fromPoints([
      for (final s in sites) s.point,
    ]).center;
    _moveAbovePanel(center, zoom.clamp(camera.zoom, _maxZoom));
  }

  /// Bir alana dokunuldu. Üst üste binen alanlardan en küçüğü seçilir:
  /// Mekke'nin içindeki Mescid-i Haram'a dokunan kullanıcı Mescid'i
  /// kastediyordur.
  ///
  /// Ekranda parmakla seçilemeyecek kadar küçük kalan alanlar sayılmaz:
  /// genel görünümde Huneyn'in alanı bir pikselden küçük ve Mekke'nin
  /// içinde; "en küçüğü kazanır" kuralı Mekke'ye dokunanı Huneyn'e
  /// götürüyordu. O ölçekte küçük yerler noktalarıyla seçilir.
  void _onAreaTap() {
    final ids = _areaHits.value?.hitValues;
    if (ids == null || ids.isEmpty) return;
    final camera = _controller.camera;
    final hits = [
      for (final id in ids)
        if (widget.repo.byId(id) case final place?)
          if (_screenSize(place, camera) >= _minTapArea) place,
    ]..sort((a, b) => _boundsArea(a).compareTo(_boundsArea(b)));
    if (hits.isEmpty) return;
    _select(hits.first);
  }

  /// Bir alanın dokunuşla seçilebilmesi için ekranda kaplaması gereken en
  /// küçük boyut (piksel; geniş kenarı).
  static const _minTapArea = 28.0;

  static double _screenSize(QuranPlace p, MapCamera camera) {
    final b = LatLngBounds.fromPoints([for (final r in p.area) ...r.outer]);
    final size =
        camera.projectAtZoom(b.southEast) - camera.projectAtZoom(b.northWest);
    return math.max(size.dx.abs(), size.dy.abs());
  }

  static double _boundsArea(QuranPlace p) {
    final b = LatLngBounds.fromPoints([for (final r in p.area) ...r.outer]);
    return (b.north - b.south) * (b.east - b.west);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final basemap = widget.repo.basemap;
    final colors = _MapColors.of(theme);
    final lang = context.locale.languageCode;
    final repo = widget.repo;

    final bounds = basemap == null
        ? null
        : LatLngBounds(
            LatLng(basemap.south, basemap.west),
            LatLng(basemap.north, basemap.east),
          );

    final selected = _selected;
    final focusId = _focusId;
    final focusSites = focusId == null
        ? const <QuranPlace>[]
        : repo.sitesOf(focusId);

    // Çizilecek alanlar: bütün yerler ve bütün mekânlar. Mekân alanları
    // (Mescid-i Haram, Kâbe) uzaktan bir pikselden küçüktür, yakınlaşınca
    // belirir; seçime bağlı değildir — panel kapansa da yerinde kalır.
    final areas = [
      for (final p in repo.places)
        if (p.area.isNotEmpty) p,
      for (final s in repo.sites)
        if (s.area.isNotEmpty) s,
    ];

    return Stack(
      children: [
        LayoutBuilder(
          builder: (context, constraints) => FlutterMap(
            mapController: _controller,
            options: MapOptions(
              backgroundColor: colors.sea,
              backgroundGridOptions: null,
              initialCameraFit: _overviewFit,
              // Altlık ekranı her zaman doldurur; daha uzaklaşmak boş deniz ve
              // kesik kıyılar gösterirdi.
              minZoom: basemap == null
                  ? 3.5
                  : minZoomToFill(constraints.biggest, basemap),
              maxZoom: _maxZoom,
              cameraConstraint: bounds == null
                  ? const CameraConstraint.unconstrained()
                  : CameraConstraint.contain(bounds: bounds),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (_, _) => setState(() => _selected = null),
              // Kullanıcı haritayı tutunca süren uçuş bırakılır; yoksa
              // parmağın altından kayıp giderdi.
              onPointerDown: (_, _) => _stopFlight(),
              // Seçili açılışta (`?yer=`) harita o yere getirilir. Bir kare
              // beklenir: başlangıçtaki "bütün yerleri sığdır" ayarı ilk
              // yerleşimde uygulanıyor ve daha önce yapılan kaydırmayı ezerdi.
              onMapReady: () {
                WidgetsBinding.instance
                  ..addPostFrameCallback((_) {
                    if (!mounted) return;
                    if (_selected case final place?) _select(place);
                  })
                  ..scheduleFrame();
              },
            ),
            children: [
              if (basemap != null) ...[
                PolygonLayer(
                  polygons: [
                    // Kara karelere bölünmüş parçalardır; kenarlıksız
                    // çizilir, kıyı aşağıda ayrı çizgi olarak gelir.
                    for (final p in basemap.land)
                      Polygon(
                        points: p.outer,
                        holePointsList: p.holes,
                        color: colors.land,
                      ),
                    for (final p in basemap.lakes)
                      Polygon(
                        points: p.outer,
                        holePointsList: p.holes,
                        color: colors.sea,
                        borderColor: colors.coast,
                        borderStrokeWidth: 0.6,
                      ),
                  ],
                ),
                PolylineLayer(
                  polylines: [
                    for (final c in basemap.coast)
                      Polyline(
                        points: c,
                        color: colors.coast,
                        strokeWidth: 0.8,
                      ),
                    for (final r in basemap.rivers)
                      Polyline(
                        points: r,
                        color: colors.river,
                        strokeWidth: 1.4,
                      ),
                  ],
                ),
              ],
              // Şehir ve bölge alanları. Dokunulabilir: dokunulan alan seçilir.
              // Yalnızca bir alana isabet eden dokunuş burada yakalanır; boş
              // yere dokunuş haritaya geçer ve paneli kapatır.
              GestureDetector(
                behavior: HitTestBehavior.deferToChild,
                onTap: _onAreaTap,
                child: PolygonLayer<String>(
                  hitNotifier: _areaHits,
                  polygons: [
                    for (final p in areas)
                      for (final r in p.area)
                        _areaPolygon(
                          p,
                          r,
                          colors,
                          selected:
                              p.id == selected?.id ||
                              (!p.isSite && p.id == focusId),
                        ),
                  ],
                ),
              ),
              _PlaceMarkers(
                places: [
                  for (final p in repo.places)
                    // Odaktaki yerin kendi noktası gizlenir: alanı ve
                    // mekânları zaten görünüyor, adı panelin başlığında.
                    if (p.id != focusId || focusSites.isEmpty) p,
                ],
                focusSites: focusSites,
                allSites: repo.sites,
                selectedId: selected?.id,
                colors: colors,
                lang: lang,
                onTap: _select,
                onCluster: _openCluster,
              ),
            ],
          ),
        ),
        _TopBar(onShowAll: _showAll),
        if (selected == null)
          Positioned(
            left: mapOverlayInset,
            right: mapOverlayInset,
            bottom: MediaQuery.paddingOf(context).bottom + Insets.md,
            child: _Hint(),
          ),
        if (selected != null)
          PlacePanel(
            key: ValueKey(selected.id),
            place: selected,
            onSelect: _select,
            onClose: _close,
          ),
      ],
    );
  }

  Polygon<String> _areaPolygon(
    QuranPlace p,
    PolygonRings rings,
    _MapColors colors, {
    required bool selected,
  }) {
    final color = p.isSite ? colors.site : colors.marker;
    return Polygon<String>(
      points: rings.outer,
      holePointsList: rings.holes,
      hitValue: p.id,
      color: color.withValues(
        alpha: areaFillAlpha(_boundsArea(p)) + (selected ? 0.08 : 0),
      ),
      borderColor: color.withValues(alpha: selected ? 0.9 : 0.55),
      borderStrokeWidth: selected ? 2.2 : 1.4,
      // Yeri tartışmalı olan alanlar kesik çizgiyle çizilir.
      pattern: p.isDisputed
          ? StrokePattern.dashed(segments: const [7, 5])
          : const StrokePattern.solid(),
    );
  }
}

/// İki kamera arasındaki uçuş yolu (van Wijk & Nuij, 2003).
///
/// Konumlar yakınlık 0'daki dünya pikselleriyle verilir. [at] 0–1 arasındaki
/// ilerleme için konumu ve yakınlığı döndürür.
class FlightPath {
  FlightPath({
    required Offset from,
    required Offset to,
    required double fromZoom,
    required double toZoom,
    required double viewport,
  }) : _from = from,
       _delta = to - from,
       _fromZoom = fromZoom {
    // Görünen genişlik (yakınlık 0 biriminde): w = ekran / 2^z.
    _w0 = viewport / math.pow(2, fromZoom);
    final w1 = viewport / math.pow(2, toZoom);
    _u1 = _delta.distance;
    if (_u1 < 1e-9) {
      // Yalnızca yakınlık değişiyor.
      _pureZoom = true;
      _k = w1 < _w0 ? -1 : 1;
      _s = (math.log(w1 / _w0)).abs() / _rho;
    } else {
      double b(int i) {
        final w = i == 0 ? _w0 : w1;
        final sign = i == 0 ? 1 : -1;
        return (w1 * w1 - _w0 * _w0 + sign * _rho4 * _u1 * _u1) /
            (2 * w * _rho2 * _u1);
      }

      double r(int i) => math.log(math.sqrt(b(i) * b(i) + 1) - b(i));
      _r0 = r(0);
      _s = (r(1) - _r0) / _rho;
    }
  }

  /// Uçuşun eğriliği. 1.42, van Wijk'in kullanıcı deneyleriyle bulduğu ve
  /// Mapbox'ın da kullandığı değer.
  static const _rho = 1.42;
  static const _rho2 = _rho * _rho;
  static const _rho4 = _rho2 * _rho2;

  final Offset _from;
  final Offset _delta;
  final double _fromZoom;
  late final double _w0;
  late final double _u1;
  late final double _s;
  double _r0 = 0;
  bool _pureZoom = false;
  double _k = 1;

  /// Yolun "algılanan" uzunluğu; süre buna göre seçilir.
  double get length => _s.isFinite ? _s : 0;

  /// Kısa yollar hızlı, uzun uçuşlar ağır; ama hiçbiri kullanıcıyı
  /// bekletecek kadar uzun değil.
  Duration get duration =>
      Duration(milliseconds: (length * 420).clamp(300, 1400).round());

  (Offset, double) at(double t) {
    final s = t * _s;
    final double w;
    final double u;
    if (_pureZoom) {
      w = _w0 * math.exp(_k * _rho * s);
      u = 0;
    } else {
      final coshR0 = _cosh(_r0);
      w = _w0 * coshR0 / _cosh(_rho * s + _r0);
      u = _w0 / _rho2 * (coshR0 * _tanh(_rho * s + _r0) - _sinh(_r0));
    }
    final point = _pureZoom ? _from : _from + _delta * (u / _u1);
    final zoom = _fromZoom + math.log(_w0 / w) / math.ln2;
    return (point, zoom);
  }

  static double _cosh(double x) => (math.exp(x) + math.exp(-x)) / 2;
  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
  static double _tanh(double x) => _sinh(x) / _cosh(x);
}

/// Haritanın üstündeki öğelerin (üst çubuk, ipucu kartı) ekran kenarından
/// payı. Panelin içerik payıyla ([Insets.screenGutter]) aynı: üst çubuktaki
/// geri düğmesi, panelin başlığı ve ipucu kartı aynı dikey çizgide başlar.
const mapOverlayInset = Insets.screenGutter;

/// Bir alanın dolgu yoğunluğu, kapladığı yere göre (derece kare).
///
/// Ülke ve il ölçeğindeki alanlar (Mısır, Hadramut) hafif boyanır; aynı
/// yoğunlukta haritanın yarısını tek renge boğuyor, içindeki şehirleri ve
/// üstlerine binen alanları (Mısır'ın içindeki Sînâ) okunmaz kılıyordu.
/// Şehir ve mescit ölçeğindekiler belirgin kalır.
double areaFillAlpha(double squareDegrees) {
  if (squareDegrees > 4) return 0.05;
  if (squareDegrees > 0.5) return 0.09;
  return 0.16;
}

/// Altlığın [viewport]'u tamamen kapladığı en küçük yakınlaştırma.
///
/// Kamera altlığın sınırları içinde tutulur ([CameraConstraint.contain]); ama
/// ekran altlıktan genişse bu kural sağlanamaz ve kamera hiç kurulamaz.
/// Web Mercator'da yakınlık z'de dünyanın genişliği 256·2^z pikseldir; altlığın
/// hem enine hem boyuna ekranı doldurduğu z bulunur.
double minZoomToFill(Size viewport, Basemap basemap) {
  double mercatorY(double lat) =>
      math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
  final xFraction = (basemap.east - basemap.west) / 360;
  final yFraction =
      (mercatorY(basemap.north) - mercatorY(basemap.south)) / (2 * math.pi);
  double zoomFor(double pixels, double fraction) =>
      math.log(pixels / (256 * fraction)) / math.ln2;
  // Küçük pay: yuvarlama yüzünden kenarda bir piksellik boşluk kalmasın.
  return math.max(
        zoomFor(viewport.width, xFraction),
        zoomFor(viewport.height, yFraction),
      ) +
      0.05;
}

/// Harita renkleri temadan türetilir; koyu temada da okunur kalır.
class _MapColors {
  const _MapColors({
    required this.sea,
    required this.land,
    required this.coast,
    required this.river,
    required this.marker,
    required this.site,
    required this.label,
    required this.halo,
  });

  final Color sea;
  final Color land;
  final Color coast;
  final Color river;
  final Color marker;
  final Color site;
  final Color label;
  final Color halo;

  factory _MapColors.of(ThemeData theme) {
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final sea = Color.lerp(
      scheme.surface,
      const Color(0xFF4A7FA7),
      // Koyu temada kara ile deniz arasındaki fark büyük tutulur; yoksa
      // kıyılar seçilmiyordu.
      dark ? 0.32 : 0.16,
    )!;
    // Kara yüzey renginden biraz yazı rengine kaydırılır: koyu temada
    // simsiyah, açık temada bembeyaz duruyordu; harita bir kâğıt değil bir
    // yüzey gibi okunsun, alanların dolgusu da üstünde seçilsin.
    final land = Color.lerp(
      scheme.surface,
      scheme.onSurface,
      dark ? 0.09 : 0.05,
    )!;
    return _MapColors(
      sea: sea,
      land: land,
      coast: scheme.onSurface.withValues(alpha: 0.18),
      river: Color.lerp(sea, const Color(0xFF4A7FA7), 0.5)!,
      marker: scheme.primary,
      // Kutsal mekânlar altın: yerlerin yeşilinden ayrışır. (Temada
      // `tertiary` tanımlı değil; yeşile düşüyor ve iki katman karışıyordu.)
      site: dark ? AppColors.goldDark : AppColors.goldLight,
      label: scheme.onSurface,
      // Ad halesi kara rengiyle aynı: ad, üstünde durduğu zeminden kesilmiş
      // gibi okunur.
      halo: land,
    );
  }
}

/// Yer noktaları, adları ve odaktaki yerin kutsal mekânları.
///
/// Adlar birbirine binmesin diye ekran üzerinde yerleştirilir: önce çok
/// ayette anılan yerler, sonra diğerleri; çakışan ad o yakınlıkta gösterilmez
/// (nokta yine durur, dokunulabilir). Yakınlaştırınca yer açılır ve adlar da
/// görünür.
///
/// Kutsal mekânlar birbirine çok yakın olabilir (Mescid-i Haram'daki üç mekân
/// yüz metre içinde); ekranda çakışanlar tek bir sayılı grup işaretine
/// toplanır. Kamera değiştikçe hepsi yeniden hesaplanır.
class _PlaceMarkers extends StatelessWidget {
  const _PlaceMarkers({
    required this.places,
    required this.focusSites,
    required this.allSites,
    required this.selectedId,
    required this.colors,
    required this.lang,
    required this.onTap,
    required this.onCluster,
  });

  final List<QuranPlace> places;

  /// Seçili yerin mekânları: her yakınlıkta gösterilir.
  final List<QuranPlace> focusSites;

  /// Bütün mekânlar: harita yeterince yakınken seçimden bağımsız gösterilir.
  /// Yoksa Mescid-i Haram'a yakınlaşıp paneli kapatan kullanıcının önünde
  /// yalnızca Mekke'nin dolgusu kalıyordu; elle yakınlaşan da mekânları hiç
  /// göremiyordu.
  final List<QuranPlace> allSites;

  /// Bu yakınlıktan itibaren bütün mekânlar görünür. Bir şehrin içi ancak
  /// bu ölçekte okunur; daha uzakta mekânlar şehrin noktasıyla çakışır.
  static const sitesZoom = 9.0;
  final String? selectedId;
  final _MapColors colors;
  final String lang;
  final ValueChanged<QuranPlace> onTap;
  final ValueChanged<List<QuranPlace>> onCluster;

  static const _labelWidth = 120.0;

  /// Ad yuvası + nokta yuvası + ad yuvası: nokta kutunun tam ortasında,
  /// yani coğrafi konumun üstünde durur.
  static const _markerHeight = _PlaceDot.slot * 2 + _PlaceDot.dotSlot;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: colors.label,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      shadows: [
        for (final o in const [
          Offset(1, 0),
          Offset(-1, 0),
          Offset(0, 1),
          Offset(0, -1),
        ])
          Shadow(color: colors.halo, offset: o, blurRadius: 2),
      ],
    );

    final sites = camera.zoom >= sitesZoom ? allSites : focusSites;
    final clusters = clusterSites(sites, camera.projectAtZoom);
    final singles = [
      for (final c in clusters)
        if (c.length == 1) c.first,
    ];

    // Üst üste düşen yer noktalarından yalnızca önemlisi çizilir; öbürü
    // yakınlaşınca ayrışır. Yoksa sonra çizilen nokta (Huneyn) öncekinin
    // (Mekke) üstüne biner ve ona yapılan dokunuşu yutardı.
    final shown = visiblePlaces(
      places: places,
      project: camera.projectAtZoom,
      selectedId: selectedId,
    );

    // Mekân adları yer adlarından önce yerleşir: odaktaki şey onlar.
    final labelled = labelledPlaces(
      places: [...singles, ...shown],
      project: camera.projectAtZoom,
      labelFor: (p) => p.labelFor(lang),
      selectedId: selectedId,
      priority: {for (final s in singles) s.id},
    );

    Marker dot(QuranPlace p) => Marker(
      point: p.point,
      width: _labelWidth,
      height: _markerHeight,
      child: _PlaceDot(
        label: labelled.contains(p.id) ? p.labelFor(lang) : null,
        selected: p.id == selectedId,
        disputed: p.isDisputed,
        color: p.isSite ? colors.site : colors.marker,
        halo: colors.halo,
        style: style,
        onTap: () => onTap(p),
      ),
    );

    return MarkerLayer(
      markers: [
        // Önemsizden önemliye: çakışmaya yakın komşularda önemli olan üstte
        // durur ve dokunuşu o alır.
        for (final p in shown.reversed) dot(p),
        for (final c in clusters)
          if (c.length == 1)
            dot(c.first)
          else
            Marker(
              point: _centroid(c),
              width: 36,
              height: 36,
              child: _ClusterDot(
                count: c.length,
                color: colors.site,
                halo: colors.halo,
                onTap: () => onCluster(c),
              ),
            ),
      ],
    );
  }

  static LatLng _centroid(List<QuranPlace> sites) => LatLng(
    sites.map((s) => s.point.latitude).reduce((a, b) => a + b) / sites.length,
    sites.map((s) => s.point.longitude).reduce((a, b) => a + b) / sites.length,
  );
}

/// Çizilecek yer noktaları, önemliden önemsize.
///
/// Seçili yer her zaman, ardından ayet sayısı çok olandan aza doğru
/// yerleştirilir; daha önce yerleşmiş bir noktaya [minDistance] pikselden
/// yakın düşen atlanır. Atlanan yer yakınlaşınca ayrışıp görünür.
List<QuranPlace> visiblePlaces({
  required List<QuranPlace> places,
  required Offset Function(LatLng) project,
  String? selectedId,
  double minDistance = 24,
}) {
  final ordered = [...places]
    ..sort((a, b) {
      if (a.id == selectedId) return -1;
      if (b.id == selectedId) return 1;
      return b.ayahIds.length.compareTo(a.ayahIds.length);
    });
  final kept = <({Offset at, QuranPlace place})>[];
  for (final p in ordered) {
    final at = project(p.point);
    if (kept.any((k) => (k.at - at).distance < minDistance)) continue;
    kept.add((at: at, place: p));
  }
  return [for (final k in kept) k.place];
}

/// Ekranda birbirine [threshold] pikselden yakın düşen mekânları gruplar.
///
/// Açgözlü: her mekân, merkezine yeterince yakın ilk gruba katılır; yoksa
/// yeni grup açar. Sonuç kamera yakınlığına bağlıdır, kaydırmaya bağlı
/// değildir ([project] yakınlıktaki mutlak piksel konumunu verir).
List<List<QuranPlace>> clusterSites(
  List<QuranPlace> sites,
  Offset Function(LatLng) project, {
  double threshold = 28,
}) {
  final groups = <({Offset at, List<QuranPlace> members})>[];
  for (final s in sites) {
    final at = project(s.point);
    final index = groups.indexWhere((g) => (g.at - at).distance < threshold);
    if (index < 0) {
      groups.add((at: at, members: [s]));
    } else {
      groups[index].members.add(s);
    }
  }
  return [for (final g in groups) g.members];
}

/// [site]'ı [others]'tan ayrı bir işaret olarak gösterecek en küçük
/// yakınlaştırma.
///
/// [project] (nokta, yakınlık) çiftini piksele çevirir. Yakınlık bir arttıkça
/// mesafe iki katına çıktığından, yakınlık 0'daki mesafeden gereken seviye
/// doğrudan hesaplanır. Komşu yoksa 0 döner.
double zoomToSeparate(
  QuranPlace site,
  List<QuranPlace> others,
  Offset Function(LatLng, double) project, {
  double gap = 44,
}) {
  var needed = 0.0;
  final at = project(site.point, 0);
  for (final o in others) {
    final d = (project(o.point, 0) - at).distance;
    if (d == 0) continue;
    needed = math.max(needed, math.log(gap / d) / math.ln2);
  }
  return needed;
}

/// Bir mekân grubunu açmak için inilecek yakınlık.
///
/// Gruptaki her iki mekân arası en az [gap] piksel olur — birbirine
/// [tightMeters]'tan yakın olanlar hariç: Kâbe ile Makâm-ı İbrâhim arası 15
/// metre, onları ayırmak için en yakın seviyeye inmek çevreyi kaybettirir;
/// küçük bir grup olarak kalırlar, istenirse o grup açılır. Grubun bütün
/// üyeleri iç içeyse onları ayıracak seviye döner.
///
/// [project] (nokta, yakınlık) çiftini piksele çevirir; yakınlık bir arttıkça
/// mesafe iki katına çıktığından gereken seviye yakınlık 0'daki mesafeden
/// hesaplanır.
double zoomToSplit(
  List<QuranPlace> sites,
  Offset Function(LatLng, double) project, {
  double gap = 44,
  double tightMeters = 50,
}) {
  const distance = Distance();
  double needed(QuranPlace a, QuranPlace b) {
    final d = (project(a.point, 0) - project(b.point, 0)).distance;
    return d == 0 ? 0 : math.log(gap / d) / math.ln2;
  }

  var loose = double.negativeInfinity;
  var tight = double.negativeInfinity;
  for (var i = 0; i < sites.length; i++) {
    for (var j = i + 1; j < sites.length; j++) {
      final a = sites[i];
      final b = sites[j];
      final z = needed(a, b);
      if (distance.as(LengthUnit.Meter, a.point, b.point) < tightMeters) {
        tight = math.max(tight, z);
      } else {
        loose = math.max(loose, z);
      }
    }
  }
  if (loose.isFinite) return loose;
  return tight.isFinite ? tight : 0;
}

/// Gruplanmış mekânların sayılı işareti. Dokununca grup açılır.
class _ClusterDot extends StatelessWidget {
  const _ClusterDot({
    required this.count,
    required this.color,
    required this.halo,
    required this.onTap,
  });

  final int count;
  final Color color;
  final Color halo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: halo, width: 2),
          boxShadow: [
            BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 8),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          '$count',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: halo,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Adı gösterilecek yerlerin kimlikleri.
///
/// Seçili yer her zaman, sonra [priority] (odaktaki mekânlar), ardından ayet
/// sayısı çok olandan aza doğru
/// yerleştirilir; daha önce yerleşmiş bir adın kutusuyla çakışan atlanır.
/// [project] noktayı piksel düzlemine çevirir; yalnızca göreli konum
/// kullanıldığından kaydırma sonucu değiştirmez, yakınlaştırma değiştirir.
Set<String> labelledPlaces({
  required List<QuranPlace> places,
  required Offset Function(LatLng) project,
  required String Function(QuranPlace) labelFor,
  String? selectedId,
  Set<String> priority = const {},
  double charWidth = 6.5,
  double height = 16,
}) {
  int rank(QuranPlace p) => p.id == selectedId
      ? 0
      : priority.contains(p.id)
      ? 1
      : 2;
  final ordered = [...places]
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      return b.ayahIds.length.compareTo(a.ayahIds.length);
    });

  final taken = <Rect>[];
  final result = <String>{};
  for (final p in ordered) {
    final c = project(p.point);
    final width = labelFor(p).length * charWidth + 8;
    // Ad noktanın altında, ortalı durur; noktanın kendisi de kutuya dahil
    // edilir ki başka bir ad noktanın üstüne düşmesin.
    final rect = Rect.fromLTWH(c.dx - width / 2, c.dy - 6, width, height + 12);
    if (taken.any(rect.overlaps)) continue;
    taken.add(rect);
    result.add(p.id);
  }
  return result;
}

class _PlaceDot extends StatelessWidget {
  const _PlaceDot({
    required this.label,
    required this.selected,
    required this.disputed,
    required this.color,
    required this.halo,
    required this.style,
    required this.onTap,
  });

  final String? label;
  final bool selected;
  final bool disputed;
  final Color color;
  final Color halo;
  final TextStyle? style;
  final VoidCallback onTap;

  /// Adın yüksekliği; noktanın üstünde de aynı boşluk bırakılır.
  static const slot = 22.0;

  /// Noktanın en büyük hâli (seçili) bu yuvaya sığar.
  static const dotSlot = 18.0;

  /// Noktanın dokunma genişliği; parmak için 11 piksellik nokta küçük.
  static const tapWidth = 32.0;

  @override
  Widget build(BuildContext context) {
    final size = selected ? 16.0 : 11.0;
    // Nokta işaretçinin tam ortasında durur (Marker, noktayı kutunun
    // ortasına hizalar); ad onun altına düşer. Üstteki boşluk adın
    // yüksekliği kadar: böylece nokta coğrafi konumun tam üstündedir.
    final dot = AnimatedContainer(
      duration: Motion.fast,
      width: size,
      height: size,
      decoration: BoxDecoration(
        // Yeri tartışmalı olanlar içi boş halkayla çizilir.
        color: disputed ? halo : color,
        shape: BoxShape.circle,
        border: Border.all(
          color: disputed ? color : halo,
          width: disputed ? 2.2 : 1.6,
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.35),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ]
            : null,
      ),
    );

    // Dokunma alanı yalnızca nokta ve adı kapsar. İşaretçi kutusunun geri
    // kalanı (üstteki boşluk, adın yanları) dokunuşu geçirir: kutular yakın
    // yerlerde (Medyen, Eyke, Sînâ) üst üste biniyor ve birine dokunan
    // yanındakini açıyordu.
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: slot),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: tapWidth,
                height: dotSlot,
                child: Center(child: dot),
              ),
              SizedBox(
                height: slot,
                child: label == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          label!,
                          style: style,
                          maxLines: 1,
                          overflow: TextOverflow.visible,
                          softWrap: false,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onShowAll});

  /// Bütün yerleri sığdıran genel görünüme döner.
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top;

    // Haritanın üstündeki her şey kenardan aynı payla durur (bkz.
    // [mapOverlayInset]); düğmeler ve başlık aynı yükseklikte.
    return Positioned(
      top: top + Insets.xs,
      left: mapOverlayInset,
      right: mapOverlayInset,
      child: Row(
        children: [
          Material(
            color: theme.colorScheme.surface,
            shape: const CircleBorder(),
            elevation: 2,
            child: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
              onPressed: () => popOrHome(context),
              tooltip: 'common.back'.tr(),
            ),
          ),
          const SizedBox(width: Insets.xs),
          Material(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(Radii.pill),
            elevation: 2,
            child: Container(
              height: kMinInteractiveDimension,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: Insets.md),
              child: Text(
                'places.title'.tr(),
                style: theme.textTheme.titleSmall,
              ),
            ),
          ),
          const Spacer(),
          Material(
            color: theme.colorScheme.surface,
            shape: const CircleBorder(),
            elevation: 2,
            child: IconButton(
              icon: const Icon(Icons.zoom_out_map_rounded, size: 20),
              onPressed: onShowAll,
              tooltip: 'places.showAll'.tr(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Material(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(Radii.md),
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(Insets.sm),
            child: Column(
              children: [
                // Haritadaki kesik çizgi ve boş halkanın anlamı; yoksa
                // kullanıcı bunu ancak panele girince öğreniyordu. ("Bir
                // yere dokunun" ipucu tanıtım kartında; burada tekrarlanmaz.)
                _HintRow(
                  icon: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: theme.colorScheme.primary,
                        width: 2,
                      ),
                    ),
                  ),
                  text: 'places.legendDisputed'.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Insets.xxs),
        Text(
          'places.attribution'.tr(),
          textAlign: TextAlign.end,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.45),
            letterSpacing: 0,
          ),
        ),
      ],
    );
  }
}

/// İpucu kartının bir satırı. İkonlar sabit genişlikte bir sütunda durur:
/// el ikonu ile boş halka alt alta, metinler aynı çizgiden başlar.
class _HintRow extends StatelessWidget {
  const _HintRow({required this.icon, required this.text, this.style});

  final Widget icon;
  final String text;
  final TextStyle? style;

  static const _iconColumn = 20.0;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // İkon metnin ilk satırıyla ortalanır.
        SizedBox(
          width: _iconColumn,
          height: (style?.fontSize ?? 13) * (style?.height ?? 1.4),
          child: Center(child: icon),
        ),
        const SizedBox(width: Insets.xs),
        Expanded(child: Text(text, style: style)),
      ],
    );
  }
}
