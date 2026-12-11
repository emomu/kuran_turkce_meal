import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/core/theme/app_theme.dart';
import 'package:kuran_turkce_meal/data/models/quran_place.dart';
import 'package:kuran_turkce_meal/features/search/widgets/search_result_parts.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/localized_app.dart';

const _kabe = QuranPlace(
  id: 'kabe',
  kind: PlaceKind.site,
  parentId: 'mekke',
  name: 'Kâbe',
  nameEn: 'Kaaba',
  point: LatLng(21.4225, 39.8262),
  ayahIds: [1, 2, 3],
  related: [
    RelatedAyahs(about: 'x', aboutEn: 'x', source: 'baglam', ayahIds: [4, 5]),
  ],
);

const _bedir = QuranPlace(
  id: 'bedir',
  kind: PlaceKind.place,
  name: 'Bedir',
  nameEn: 'Badr',
  point: LatLng(23.78, 38.78),
  ayahIds: [1],
);

void main() async {
  await TestApp.ensureInitialized();
  setUp(TestApp.reset);

  testWidgets('mekân kartı bağlı olduğu yeri ve toplam ayeti yazar', (
    tester,
  ) async {
    var tapped = false;
    await TestApp.pump(
      tester,
      PlaceCard(place: _kabe, parentName: 'Mekke', onTap: () => tapped = true),
      theme: AppTheme.light,
    );
    expect(find.text('Kâbe'), findsOneWidget);
    expect(find.text('Mekke · 5 ayet'), findsOneWidget);
    await tester.tap(find.text('Kâbe'));
    expect(tapped, isTrue);
  });

  testWidgets('yer kartı haritaya davet eder', (tester) async {
    await TestApp.pump(
      tester,
      PlaceCard(place: _bedir, parentName: null, onTap: () {}),
      theme: AppTheme.light,
    );
    expect(find.text('1 ayet · haritada göster'), findsOneWidget);
  });
}
