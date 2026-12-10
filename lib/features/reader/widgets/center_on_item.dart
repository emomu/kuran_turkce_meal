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
/// öğenin yüksekliği bilinmeli; bu da ancak öğe dizildikten sonra
/// ölçülebilir. Öğe henüz dizilmemişse (ekrandan uzaktaysa) önce yaklaşık
/// bir yere kaydırılır, sonra ölçülüp ortaya ince ayar yapılır.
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
}) async {
  if (!controller.isAttached) return;

  final centered = _centeredAlignment(positions, index);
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
