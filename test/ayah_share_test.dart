import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kuran_turkce_meal/data/models/ayah.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_card.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_card_renderer.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_share.dart';
import 'package:kuran_turkce_meal/features/reader/share/ayah_story_card.dart';
import 'package:kuran_turkce_meal/features/reader/widgets/ayah_actions_sheet.dart';

import 'helpers/localized_app.dart';

/// Resimli ayet paylaşımı.
///
/// Hata: "Kart olarak paylaş" görsel yerine düz metin gönderiyordu. Eylem
/// yaprağı kapanmadan önce kök Navigator'ın bağlamı alınıyor, kart o
/// bağlamdan yukarı doğru aranan `Overlay`'e çiziliyordu. Ancak o bağlam
/// Navigator'ın kendisi; katmanı onun ALTINDA. Arama hep `null` döndü, kart
/// hiç çizilmedi ve paylaşım sessizce metne düştü.
///
/// Gerçek çizim (`toImage`) `flutter test` ortamında tamamlanmıyor; o kısım
/// integration_test/ayah_card_render_test.dart'ta sınanır. Burada çizim
/// sahte bir PNG ile değiştirilir ve akışın geri kalanı sınanır: katmanın
/// bulunması, dosyanın yazılması ve paylaşım yaprağına giden parametreler.
void main() async {
  await TestApp.ensureInitialized();

  const ayah = Ayah(
    id: 262,
    surahNumber: 2,
    ayahNumber: 255,
    translation: 'Allah, kendisinden başka ilah olmayandır.',
    translationEn: 'Allah - there is no deity except Him.',
    arabic: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ',
  );

  // Sahte PNG: imza + birkaç bayt. Dosyaya olduğu gibi yazılmalı.
  final fakePng = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3, 4]);

  late Directory tempDir;
  late List<Map<String, Object?>> shareCalls;

  setUp(() async {
    await TestApp.reset();
    tempDir = Directory.systemTemp.createTempSync('ayah_share_test');
    shareCalls = [];

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shareCalls.add(Map<String, Object?>.from(call.arguments as Map));
        return 'dev.fluttercommunity.plus/share/unavailable';
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tempDir.path,
    );
  });

  tearDown(() {
    AyahShare.renderCard = AyahCardRenderer.toPng;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('kartın çizileceği katman', () {
    testWidgets('kök Navigator bağlamından katman bulunur (asıl hata)', (
      tester,
    ) async {
      late BuildContext inner;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Builder(
              builder: (context) {
                inner = context;
                return const Scaffold();
              },
            ),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final rootContext = Navigator.of(inner, rootNavigator: true).context;

      // Eski arama yöntemi bu bağlamda boş dönüyordu — hatanın kendisi.
      expect(Overlay.maybeOf(rootContext, rootOverlay: true), isNull);

      expect(AyahCardRenderer.overlayFor(rootContext), isNotNull);
      expect(
        AyahCardRenderer.overlayFor(rootContext),
        Navigator.of(inner, rootNavigator: true).overlay,
      );
    });

    testWidgets('sayfa içinden en dıştaki katman seçilir', (tester) async {
      late BuildContext inner;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              inner = context;
              return const Scaffold();
            },
          ),
        ),
      );

      expect(
        AyahCardRenderer.overlayFor(inner),
        Overlay.of(inner, rootOverlay: true),
      );
    });

    testWidgets('karttaki metinler alt çizgisiz çizilir', (tester) async {
      // Kök katmanda Material yok; sarmalanmazsa Flutter metinleri hata
      // stiliyle (sarı çift alt çizgi) çiziyor ve çizgiler paylaşılan
      // görsele giriyordu.
      late BuildContext inner;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Builder(
              builder: (context) {
                inner = context;
                return const Scaffold();
              },
            ),
          ),
        ],
      );
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      final rootContext = Navigator.of(inner, rootNavigator: true).context;
      final pending = AyahCardRenderer.toPng(
        context: rootContext,
        size: AyahCard.size,
        card: const AyahCard(
          text: "Rahmân ve Rahîm olan Allah'ın ismiyle",
          surahName: 'Fâtiha',
          verseLabel: '1',
          appName: "Kur'an",
        ),
      );

      // Katman eklenip düzenlensin.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final texts = find.descendant(
        of: find.byType(AyahCard),
        matching: find.byType(RichText),
      );
      expect(texts, findsWidgets);
      for (final element in texts.evaluate()) {
        final style = (element.widget as RichText).text.style;
        expect(
          style?.decoration,
          isNot(TextDecoration.underline),
          reason: 'kart metni hata stiliyle çiziliyor',
        );
      }

      // `toImage` test ortamında tamamlanmaz; zaman aşımıyla null döner.
      await tester.pump(const Duration(seconds: 6));
      expect(await pending, isNull);
    });

    testWidgets('katman yoksa çizim null döner, çökmez', (tester) async {
      late BuildContext bare;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              bare = context;
              return const SizedBox();
            },
          ),
        ),
      );

      expect(AyahCardRenderer.overlayFor(bare), isNull);
      final bytes = await AyahCardRenderer.toPng(
        card: const SizedBox(),
        size: 10,
        context: bare,
      );
      expect(bytes, isNull);
    });
  });

  group('eylem yaprağından uçtan uca', () {
    /// Okuma ekranındaki gibi: go_router altında bir sayfa, üstünde modal
    /// eylem yaprağı. Yaprak "Kart olarak paylaş" ile kapanır ve kart kök
    /// katmana çizilir.
    Future<void> openSheet(WidgetTester tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => AyahActionsSheet(
                      ayah: ayah,
                      surahName: 'Bakara',
                      mark: null,
                      onToggleBookmark: () {},
                      onSetHighlight: (_) {},
                      onEditNote: () {},
                      onAnalyseRoots: () {},
                      onListenFromHere: () {},
                    ),
                  ),
                  child: const Text('aç'),
                ),
              ),
            ),
          ),
        ],
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(TestApp.wrapRouter(router));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
    }

    testWidgets('kart çizilir ve görsel olarak paylaşılır', (tester) async {
      OverlayState? usedOverlay;
      AyahCard? renderedCard;
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async {
            // Gerçek çizicinin bulacağı katman; asıl hata burada null'dı.
            usedOverlay = AyahCardRenderer.overlayFor(context);
            renderedCard = card as AyahCard;
            return usedOverlay == null ? null : fakePng;
          };

      await openSheet(tester);

      await tester.runAsync(() async {
        await tester.tap(find.text('Kart olarak paylaş'));
        // Dosya yazma gerçek G/Ç; gerçek olay döngüsünde beklenir.
        for (var i = 0; i < 20 && shareCalls.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(usedOverlay, isNotNull, reason: 'kart çizilecek katman yok');
      expect(shareCalls, hasLength(1));

      final call = shareCalls.single;
      expect(call['mimeTypes'], ['image/png']);
      expect(
        call.containsKey('text'),
        isFalse,
        reason: 'metin eklenirse hedef uygulamalar görseli düşürüyor',
      );

      final path = (call['paths']! as List).single as String;
      expect(path, endsWith('.png'));
      expect(path, contains('ayet-2-255-'));
      expect(File(path).readAsBytesSync(), fakePng);

      // Yaprak kapandıktan sonra metne düşüldüğünü söyleyen uyarı çıkmamalı.
      expect(
        find.text('Kart oluşturulamadı, ayet metin olarak paylaşıldı'),
        findsNothing,
      );

      // Kart doğru içerikle kuruldu.
      expect(renderedCard!.text, ayah.translation);
      expect(renderedCard!.surahName, 'Bakara');
      expect(renderedCard!.verseLabel, '255');
      expect(renderedCard!.arabic, ayah.arabic);
    });

    testWidgets('hikâye kartı dikey çizilir ve paylaşılır', (tester) async {
      Widget? renderedCard;
      double? renderedWidth;
      double? renderedHeight;
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async {
            renderedCard = card;
            renderedWidth = size;
            renderedHeight = height;
            return AyahCardRenderer.overlayFor(context) == null
                ? null
                : fakePng;
          };

      await openSheet(tester);

      await tester.runAsync(() async {
        await tester.tap(find.text('Hikâye olarak paylaş'));
        for (var i = 0; i < 20 && shareCalls.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      // 9:16 — Instagram hikâyesinin yerel çözünürlüğü.
      expect(renderedWidth, 1080);
      expect(renderedHeight, 1920);
      expect(renderedCard, isA<AyahStoryCard>());
      final story = renderedCard! as AyahStoryCard;
      expect(story.surahName, 'Bakara');
      expect(story.verseLabel, '255');
      expect(story.arabic, ayah.arabic);
      expect(story.appName, "Kur'an Meal");

      final call = shareCalls.single;
      expect(call['mimeTypes'], ['image/png']);
      expect(call.containsKey('text'), isFalse);
      final path = (call['paths']! as List).single as String;
      expect(path, contains('-hikaye-'));
      expect(
        find.text('Kart oluşturulamadı, ayet metin olarak paylaşıldı'),
        findsNothing,
      );
    });

    testWidgets('kare kart varsayılan biçim olarak kalır', (tester) async {
      double? renderedHeight;
      Widget? renderedCard;
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async {
            renderedCard = card;
            renderedHeight = height;
            return fakePng;
          };

      await openSheet(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Kart olarak paylaş'));
        for (var i = 0; i < 20 && shareCalls.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(renderedCard, isA<AyahCard>());
      expect(renderedHeight, isNull, reason: 'kare kart yükseklik istemez');
      final path = (shareCalls.single['paths']! as List).single as String;
      expect(path, isNot(contains('-hikaye-')));
    });

    testWidgets('kart çizilemezse metin paylaşılır ve kullanıcı uyarılır', (
      tester,
    ) async {
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async => null;

      await openSheet(tester);

      await tester.runAsync(() async {
        await tester.tap(find.text('Kart olarak paylaş'));
        for (var i = 0; i < 20 && shareCalls.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pump();

      expect(shareCalls, hasLength(1));
      expect(shareCalls.single.containsKey('paths'), isFalse);
      expect(shareCalls.single['text'], contains(ayah.translation));
      expect(
        find.text('Kart oluşturulamadı, ayet metin olarak paylaşıldı'),
        findsOneWidget,
      );
    });
  });

  group('paylaşım parametreleri', () {
    /// [AyahShare.card]'ı çeviri bağlamında doğrudan çağırır.
    Future<bool> shareCard(
      WidgetTester tester, {
      Locale locale = const Locale('tr'),
      bool includeArabic = false,
      Rect? origin,
    }) async {
      late BuildContext context;
      await TestApp.pump(
        tester,
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
        locale: locale,
      );

      late bool result;
      await tester.runAsync(() async {
        result = await AyahShare.card(
          context: context,
          ayah: ayah,
          surahName: locale.languageCode == 'en' ? 'Al-Baqarah' : 'Bakara',
          languageCode: locale.languageCode,
          isDark: false,
          includeArabic: includeArabic,
          origin: origin,
        );
      });
      return result;
    }

    testWidgets('iPad için paylaşım konumu iletilir', (tester) async {
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async => fakePng;

      final ok = await shareCard(
        tester,
        origin: const Rect.fromLTWH(10, 20, 300, 400),
      );

      expect(ok, isTrue);
      final call = shareCalls.single;
      expect(call['originX'], 10);
      expect(call['originY'], 20);
      expect(call['originWidth'], 300);
      expect(call['originHeight'], 400);
    });

    testWidgets('konu satırı ayetin biçimli metnidir', (tester) async {
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async => fakePng;

      await shareCard(tester);

      expect(
        shareCalls.single['subject'],
        '"${ayah.translation}"\n\nBakara suresi, 255. ayet',
      );
    });

    testWidgets('İngilizcede kart ve konu İngilizce', (tester) async {
      AyahCard? captured;
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async {
            captured = card as AyahCard;
            return fakePng;
          };

      await shareCard(tester, locale: const Locale('en'));

      expect(captured!.text, ayah.translationEn);
      expect(captured!.arabic, isNull, reason: 'Arapça istenmedi');
      expect(
        shareCalls.single['subject'],
        '"${ayah.translationEn}"\n\nSurah Al-Baqarah, verse 255',
      );
    });

    testWidgets('her paylaşım ayrı dosyaya yazılır', (tester) async {
      // Sabit adla yazıldığında iOS eski görseli önbellekten gösterebiliyor.
      AyahShare.renderCard =
          ({
            required Widget card,
            required double size,
            required BuildContext context,
            double? height,
          }) async => fakePng;

      await shareCard(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await shareCard(tester);

      final paths = [
        for (final call in shareCalls) (call['paths']! as List).single,
      ];
      expect(paths, hasLength(2));
      expect(paths.toSet(), hasLength(2));
    });
  });

  group('düz metin paylaşımı', () {
    testWidgets('Türkçe biçim', (tester) async {
      await TestApp.pump(tester, const SizedBox());
      await tester.runAsync(
        () =>
            AyahShare.text(ayah: ayah, surahName: 'Bakara', languageCode: 'tr'),
      );

      expect(
        shareCalls.single['text'],
        '"${ayah.translation}"\n\nBakara suresi, 255. ayet',
      );
      expect(shareCalls.single.containsKey('paths'), isFalse);
    });

    testWidgets('aralıklı ayette numara aralık olarak yazılır', (tester) async {
      await TestApp.pump(tester, const SizedBox());
      const range = Ayah(
        id: 6130,
        surahNumber: 96,
        ayahNumber: 9,
        endAyahNumber: 10,
        translation: 'Gördün mü o engelleyeni,',
      );

      expect(
        AyahShare.format(range, 'Alak', 'tr'),
        '"Gördün mü o engelleyeni,"\n\nAlak suresi, 9-10. ayet',
      );
    });
  });
}
