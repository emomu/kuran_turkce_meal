import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/theme/app_typography.dart';

/// Listeyi, [index]. öğe ekranın tam ortasına gelecek şekilde kaydırır.
///
/// Tilavet takibinde ve tilavet çubuğuna dokunulunca kullanılır: okunan ayet
/// zaten görünüyor olsa bile ortaya alınır. Göz hep aynı yere bakar, metin
/// ona gelir.
///
/// `scrollTo` öğenin üst kenarını hizalar, ortasını değil. Ortalamak için
/// öğenin yüksekliği bilinmeli. Ekrandaki öğenin boyu konumlardan okunur;
/// ekranın hemen dışındakilerin boyunu [extents] verir (liste onları
/// önceden çizer, bkz. [ItemExtents]). Böylece sıradaki ayete tek hamlede
/// kayılır. Boy hiç bilinmiyorsa (ayet çok uzakta) önce yaklaşık bir yere
/// kaydırılır, sonra ölçülüp ortaya ince ayar yapılır; bu iki adımlı yol
/// gözle görülür bir duraklama yaptığı için yalnızca son çaredir.
///
/// Ekrandan uzun bir ayet ortalanamaz; onun başı ekranın üstüne yakın durur
/// ki okunacak kısım görünsün.
///
/// Listenin başındaki ve sonundaki ayetler ortaya gelemez (1. ayeti ortaya
/// almak için listenin başının aşağı itilmesi gerekir). Hedef, listenin
/// gerçekten gidebileceği yere kırpılır; kırpılmasaydı liste kenarı aşar,
/// esneyip geri dönerdi. [itemCount] listenin son öğesini tanımak içindir.
Future<void> centerOnItem({
  required ItemScrollController controller,
  required ItemPositionsListener positions,
  required int index,
  required int itemCount,
  ItemExtents? extents,
}) async {
  if (!controller.isAttached) return;

  final centered = _centeredAlignment(positions, index);
  if (centered == null && extents != null) {
    final target = extents.centeredAlignment(positions, index, itemCount);
    if (target != null) {
      await controller.scrollTo(
        index: index,
        alignment: target,
        duration: Motion.slow,
        curve: Motion.standard,
      );
      return;
    }
  }
  final target = centered == null
      ? null
      : _reachable(positions, index, centered, itemCount);
  if (target != null) {
    final current = _leadingEdge(positions, index)!;
    // Zaten ortadaysa kımıldamaz; birleşik blokta ayet değişip blok
    // aynı kaldığında metin boşuna oynamasın.
    if ((current - target).abs() < 0.02) return;
    await controller.scrollTo(
      index: index,
      alignment: target,
      duration: Motion.slow,
      curve: Motion.standard,
    );
    return;
  }

  await controller.scrollTo(
    index: index,
    alignment: 0.3,
    duration: Motion.slow,
    curve: Motion.standard,
  );
  // Konumlar kaydırmanın son karesinden sonra güncellenir; beklenmeden
  // ölçülürse öğe hâlâ ekran dışında görünür.
  await WidgetsBinding.instance.endOfFrame;
  if (!controller.isAttached) return;
  final centeredAfter = _centeredAlignment(positions, index);
  if (centeredAfter == null) return;
  final refined = _reachable(positions, index, centeredAfter, itemCount);
  final current = _leadingEdge(positions, index)!;
  if ((current - refined).abs() < 0.02) return;
  await controller.scrollTo(
    index: index,
    alignment: refined,
    duration: Motion.fast,
    curve: Motion.standard,
  );
}

/// [target] hizalamasını listenin kenarlarını aşmayacak şekilde kırpar.
///
/// Öğeyi aşağı indirmek (hizalamayı büyütmek) için listenin başının ekranın
/// üstünde saklı bir kısmı olmalı; yukarı kaldırmak için de sonunun altta.
/// Kenar öğesi ekranda değilse o yönde yeterince yer vardır. Liste
/// dolgusu hesaba katılmaz; hedef biraz eksik kalabilir ama hiç aşmaz.
double _reachable(
  ItemPositionsListener positions,
  int index,
  double target,
  int itemCount,
) {
  final current = _leadingEdge(positions, index)!;
  var result = target;
  for (final p in positions.itemPositions.value) {
    if (p.index == 0 && result > current) {
      final room = p.itemLeadingEdge < 0 ? -p.itemLeadingEdge : 0.0;
      if (result > current + room) result = current + room;
    }
    if (p.index == itemCount - 1 && result < current) {
      final room = p.itemTrailingEdge > 1 ? p.itemTrailingEdge - 1 : 0.0;
      if (result < current - room) result = current - room;
    }
  }
  return result;
}

/// Öğeyi (Arapça metin ve meal, kartın tamamı) ortalayan hizalama; öğe
/// listede hiç dizilmemişse null.
///
/// Kenar değerleri öğenin tamamının konumudur, ekrandan taşan kısmı da
/// dahil; kısmen görünen öğenin boyu da bu yüzden doğru ölçülür.
double? _centeredAlignment(ItemPositionsListener positions, int index) {
  for (final p in positions.itemPositions.value) {
    if (p.index != index) continue;
    final height = p.itemTrailingEdge - p.itemLeadingEdge;
    if (height >= 0.9) return 0.05;
    return (1 - height) / 2;
  }
  return null;
}

double? _leadingEdge(ItemPositionsListener positions, int index) {
  for (final p in positions.itemPositions.value) {
    if (p.index == index) return p.itemLeadingEdge;
  }
  return null;
}

/// Liste öğelerinin piksel yükseklikleri.
///
/// Liste ekranın dışında kalan öğeleri de önceden çizer (ekranın birkaç
/// katı kadar); ama konum dinleyicisi yalnızca ekrandakileri bildirir.
/// Öğeler [measure] ile sarılınca her dizilişte boyları buraya yazılır ve
/// [centerOnItem] ekranın hemen altındaki ayetin nereye oturacağını
/// kaydırmadan önce hesaplayabilir.
class ItemExtents {
  final _heights = <int, double>{};

  /// [child]'ı, dizildikçe boyunu [index] için kaydeden bir katmanla sarar.
  Widget measure(int index, Widget child) => _SizeReporter(
    onLayout: (size) => _heights[index] = size.height,
    child: child,
  );

  /// Liste öğe kurucusunu, her öğeyi [measure] ile saracak şekilde sarar.
  IndexedWidgetBuilder wrap(IndexedWidgetBuilder builder) =>
      (context, index) => measure(index, builder(context, index));

  /// Liste baştan kurulduğunda (örn. sure değişti) eski boylar atılır.
  void clear() => _heights.clear();

  /// Ekranın piksel yüksekliği; ekranda boyu bilinen bir öğeden çıkarılır.
  double? _viewport(ItemPositionsListener positions) {
    for (final p in positions.itemPositions.value) {
      final px = _heights[p.index];
      final fraction = p.itemTrailingEdge - p.itemLeadingEdge;
      if (px != null && fraction > 0) return px / fraction;
    }
    return null;
  }

  /// Ekranda olmayan [index]. öğeyi ortalayan, listenin kenarlarını
  /// aşmayan hizalama. Hesap için gereken boylardan biri bilinmiyorsa null.
  double? centeredAlignment(
    ItemPositionsListener positions,
    int index,
    int itemCount,
  ) {
    final viewport = _viewport(positions);
    final height = _heights[index];
    if (viewport == null || height == null) return null;

    final fraction = height / viewport;
    var target = fraction >= 0.9 ? 0.05 : (1 - fraction) / 2;

    // Listenin sonuna yakın öğe: altında kalan içerik ekranın alt kısmını
    // dolduramıyorsa hedef yukarı çekilir; yoksa liste sonu aşılır ve geri
    // seker. Dolgu hesaba katılmaz; hedef biraz eksik kalabilir, aşmaz.
    var below = 0.0;
    for (var i = index; i < itemCount && below < viewport; i++) {
      final h = _heights[i];
      if (h == null) {
        below = viewport; // Bilinmeyen öğe ekran dışında: yer var demektir.
        break;
      }
      below += h;
    }
    if (below < viewport) target = target.clamp(1 - below / viewport, 1.0);

    // Listenin başına yakın öğe: üstündeki içerik yetmiyorsa aşağı itilemez.
    var above = 0.0;
    for (var i = index - 1; i >= 0 && above < viewport; i--) {
      final h = _heights[i];
      if (h == null) {
        above = viewport;
        break;
      }
      above += h;
    }
    if (above < viewport) target = target.clamp(0.0, above / viewport);

    return target;
  }
}

/// Çocuğunun boyunu her dizilişte bildirir. Bildirim yalnızca bir haritaya
/// yazar; çizimi tetiklemez.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onLayout, required super.child});

  final void Function(Size size) onLayout;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onLayout);

  void Function(Size size) onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout(size);
  }
}
