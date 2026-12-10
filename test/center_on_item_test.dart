import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/features/reader/widgets/center_on_item.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

void main() {
  Future<(ItemScrollController, ItemPositionsListener)> pumpList(
    WidgetTester tester, {
    double Function(int index)? heightOf,
  }) async {
    final controller = ItemScrollController();
    final positions = ItemPositionsListener.create();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 600,
          child: ScrollablePositionedList.builder(
            itemScrollController: controller,
            itemPositionsListener: positions,
            itemCount: 50,
            itemBuilder: (_, i) => SizedBox(height: heightOf?.call(i) ?? 120),
          ),
        ),
      ),
    );
    return (controller, positions);
  }

  ItemPosition positionOf(ItemPositionsListener positions, int index) =>
      positions.itemPositions.value.firstWhere((p) => p.index == index);

  double centerOf(ItemPositionsListener positions, int index) {
    final p = positionOf(positions, index);
    return (p.itemLeadingEdge + p.itemTrailingEdge) / 2;
  }

  testWidgets('ekranda görünen ayet de ortaya alınır', (tester) async {
    final (controller, positions) = await pumpList(tester);
    // 2. öğe zaten ekranda, ama üst tarafta.
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 2,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    expect(centerOf(positions, 2), closeTo(0.5, 0.02));
  });

  testWidgets('ekran dışındaki ayet getirilip ortalanır', (tester) async {
    final (controller, positions) = await pumpList(tester);
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 30,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    expect(centerOf(positions, 30), closeTo(0.5, 0.02));
  });

  testWidgets('ekrandan uzun ayetin başı üstte durur', (tester) async {
    final (controller, positions) = await pumpList(
      tester,
      heightOf: (i) => i == 20 ? 900 : 120,
    );
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 20,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    expect(positionOf(positions, 20).itemLeadingEdge, closeTo(0.05, 0.02));
  });

  testWidgets('listenin başındaki ayet için liste esnemez', (tester) async {
    // 1. ayeti dinlemeye başlarken liste en baştadır; ayet ortaya
    // gelemez. Liste aşağı itilip geri sekmemeli.
    final (controller, positions) = await pumpList(tester);
    final before = positionOf(positions, 1).itemLeadingEdge;
    final edges = <double>[];
    void record() {
      final p = positions.itemPositions.value.where((p) => p.index == 1);
      if (p.isNotEmpty) edges.add(p.first.itemLeadingEdge);
    }

    positions.itemPositions.addListener(record);
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 1,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    positions.itemPositions.removeListener(record);
    expect(positionOf(positions, 1).itemLeadingEdge, before);
    expect(edges.every((e) => e == before), isTrue);
  });

  testWidgets('listenin sonundaki ayet kenarı aşmaz', (tester) async {
    final (controller, positions) = await pumpList(tester);
    controller.jumpTo(index: 49, alignment: 0.8);
    await tester.pumpAndSettle();
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 48,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    final last = positionOf(positions, 49);
    expect(last.itemTrailingEdge, greaterThanOrEqualTo(1 - 0.001));
  });

  testWidgets('kısmen görünen uzunca ayet de tamamıyla ortalanır', (
    tester,
  ) async {
    // Yâsîn 11 gibi: kart (Arapça + meal) ekranın %85'i kadar ve alttan
    // taşıyor. Kartın tamamı ortaya gelmeli, meal kesilmemeli.
    final (controller, positions) = await pumpList(
      tester,
      heightOf: (i) => i == 5 ? 510 : 120,
    );
    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 5,
      itemCount: 50,
    );
    await tester.pumpAndSettle();
    await future;
    final p = positionOf(positions, 5);
    expect(centerOf(positions, 5), closeTo(0.5, 0.02));
    expect(p.itemTrailingEdge, lessThanOrEqualTo(1));
  });

  testWidgets('ekranın hemen altındaki ayete tek hamlede, durmadan kayar', (
    tester,
  ) async {
    final controller = ItemScrollController();
    final positions = ItemPositionsListener.create();
    final extents = ItemExtents();
    await tester.pumpWidget(
      MaterialApp(
        home: SizedBox(
          height: 600,
          child: ScrollablePositionedList.builder(
            itemScrollController: controller,
            itemPositionsListener: positions,
            itemCount: 50,
            itemBuilder: extents.wrap(
              (_, i) => SizedBox(height: i.isEven ? 120 : 200),
            ),
          ),
        ),
      ),
    );
    // 0–4 ekranda; 6 ekranın altında (henüz konumlar listesinde yok).
    expect(positions.itemPositions.value.any((p) => p.index == 6), isFalse);

    final future = centerOnItem(
      controller: controller,
      positions: positions,
      index: 6,
      itemCount: 50,
      extents: extents,
    );
    // Kayma boyunca 6'nın üst kenarı hep yukarı gitmeli; ara bir durakta
    // durup sonra ters yöne düzeltme yapılmamalı.
    final edges = <double>[];
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final p = positions.itemPositions.value.where((p) => p.index == 6);
      if (p.isNotEmpty) edges.add(p.first.itemLeadingEdge);
    }
    await tester.pumpAndSettle();
    await future;

    for (var i = 1; i < edges.length; i++) {
      expect(edges[i], lessThanOrEqualTo(edges[i - 1] + 1e-6));
    }
    expect(centerOf(positions, 6), closeTo(0.5, 0.02));
  });
}
