import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_card.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_card_renderer.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_story_card.dart';

/// Ayet kartının görsele çevrilmesi.
///
/// Bu doğrulama widget testinde yapılamıyor: `toImage` gerçek bir raster
/// hattı istiyor ve `flutter test` ortamında öyle bir hat yok. Bu yüzden
/// kartın gerçekten çizilip çizilmediği ancak cihazda/öykünücüde koşan bir
/// bütünleşme testiyle görülebilir.
///
/// Testin biçimi de buna göre kuruldu: çizim başlatılır ama `await`
/// edilmeden önce `pump` ile kareler sürülür. Test ortamında kareleri
/// yalnızca `pump` üretir; çizimi bekleyip sonra pompalamak, hiç gelmeyecek
/// bir kareyi beklemek olurdu. Uygulamanın kendisinde böyle bir kısıt yok,
/// kareler kendiliğinden akıyor.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('kart gerçek PNG üretir', (tester) async {
    final png = await _render(
      tester,
      const AyahCard(
        text:
            'Rabbimiz! Bize dünyada da iyilik ver, ahirette de iyilik '
            've bizi ateşin azabından koru.',
        surahName: 'Bakara',
        verseLabel: '201',
        appName: "Kur'an",
      ),
    );

    expect(png, isNotNull, reason: 'kart çizilemedi');

    // PNG imzası: dosyanın gerçekten bir görsel olduğunu doğrular.
    final bytes = png!;
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

    // Boş bir kart da PNG imzası taşır; bayt sayısı içeriğin gerçekten
    // çizildiğini gösterir. Tek renk 1080×1080 zemin bile sıkıştırma
    // sonrası birkaç kilobayt; metin ve çizgiler bunu belirgin büyütür.
    expect(bytes.length, greaterThan(10000), reason: 'kart boş görünüyor');
  });

  testWidgets('kök Navigator bağlamından da çizilir', (tester) async {
    // Eylem yaprağındaki "Kart olarak paylaş" tam olarak bu bağlamı veriyor.
    final png = await _render(
      tester,
      const AyahCard(
        text: 'Allah, kendisinden başka ilah olmayandır.',
        surahName: 'Bakara',
        verseLabel: '255',
        appName: "Kur'an",
      ),
      fromRootNavigator: true,
    );

    expect(png, isNotNull, reason: 'kök bağlamdan kart çizilemedi');
    expect(png!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    expect(png.length, greaterThan(10000));
  });

  testWidgets('hikâye kartı 1080x1920 PNG üretir', (tester) async {
    final png = await _render(
      tester,
      const AyahStoryCard(
        text: 'Demek ki, zorlukla beraber bir kolaylık vardır',
        surahName: 'İnşirah',
        verseLabel: '5',
        appName: "Kur'an Meal",
        arabic: 'فَإِنَّ مَعَ ٱلۡعُسۡرِ يُسۡرًا',
        isDark: true,
      ),
      width: AyahStoryCard.width,
      height: AyahStoryCard.height,
      fromRootNavigator: true,
    );

    expect(png, isNotNull, reason: 'hikâye kartı çizilemedi');
    final bytes = png!;
    expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    // PNG başlığındaki boyut (IHDR): genişlik 16-19, yükseklik 20-23.
    int read(int at) =>
        (bytes[at] << 24) |
        (bytes[at + 1] << 16) |
        (bytes[at + 2] << 8) |
        bytes[at + 3];
    expect(read(16), 1080);
    expect(read(20), 1920);
  });

  testWidgets('Arapça metinli kart da çizilir', (tester) async {
    final png = await _render(
      tester,
      const AyahCard(
        text: 'Rahman ve Rahim olan Allah\'ın adıyla.',
        surahName: 'Fâtiha',
        verseLabel: '1',
        appName: "Kur'an",
        arabic: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
        isDark: true,
      ),
    );

    expect(png, isNotNull);
    expect(png!.length, greaterThan(10000));
  });
}

/// Kartı çizer ve baytları döndürür.
///
/// Çizim `await` edilmeden başlatılır, sonra kareler pompalanır: test
/// ortamında kareleri yalnızca `pump` üretiyor, dolayısıyla önce beklemek
/// hiç gelmeyecek bir kareyi beklemek olurdu.
///
/// Barındırıcı uygulama da burada kurulur; `BuildContext`'i test gövdesine
/// taşımak, onu asenkron bir boşluğun ötesinde kullanmak olurdu.
Future<Uint8List?> _render(
  WidgetTester tester,
  Widget card, {
  bool fromRootNavigator = false,
  double width = AyahCard.size,
  double? height,
}) async {
  late BuildContext pageContext;

  // Uygulama go_router kullanıyor; kök Navigator yönlendiricinin içinde.
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Builder(
          builder: (builderContext) {
            pageContext = builderContext;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    ],
  );
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));

  // Eylem yaprağı kartı kök Navigator'ın bağlamıyla çizdiriyor; bu bağlam
  // katmanın üstünde kalıyor ve önceden kart hiç çizilmiyordu.
  final context = fromRootNavigator
      ? Navigator.of(pageContext, rootNavigator: true).context
      : pageContext;

  Uint8List? result;
  var done = false;

  // `pumpWidget` asenkron ama ağacı kurup döner; context o an geçerli ve
  // bu çağrı senkron olarak onu kullanır. Uyarı burada geçerli değil —
  // arada widget'ı ağaçtan kaldıran bir bekleme yok.
  final future =
      AyahCardRenderer.toPng(
        // ignore: use_build_context_synchronously
        context: context,
        size: width,
        height: height,
        card: card,
      ).then((bytes) {
        result = bytes;
        done = true;
      });

  // Çizim bitene kadar kare sür. Üst sınır, hata durumunda testin sonsuza
  // kadar dönmesini engeller.
  for (var i = 0; i < 120 && !done; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }

  await future;
  return result;
}
