import 'dart:io';
import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../data/models/ayah.dart';
import 'ayah_card.dart';
import 'ayah_card_renderer.dart';
import 'ayah_story_card.dart';

/// Ayet paylaşımı: düz metin ve görsel kart.
///
/// Metin paylaşımı her zaman çalışır. Kart ise çizilmeyi gerektiriyor ve
/// bu, kullandığı raster hattının bulunmadığı ortamlarda başarısız
/// olabiliyor; o durumda sessizce metin paylaşımına düşülür. Kullanıcıya
/// "kart oluşturulamadı" demek yerine istediği şeyin bir biçimini vermek
/// daha iyi — paylaşmak isteyen kullanıcı ayeti paylaşmış olur.
/// Paylaşılan kartın biçimi.
enum AyahCardFormat {
  /// 1080×1080 kare: sohbetler (WhatsApp, Mesajlar) ve gönderiler.
  square,

  /// 1080×1920 dikey: Instagram hikâyesi, WhatsApp Durum.
  story,
}

abstract final class AyahShare {
  /// Kartta logonun yanında yazan uygulama adı.
  static const appName = "Kur'an Meal";

  /// Kartı PNG'ye çeviren işlev.
  ///
  /// Testler gerçek çizimi atlayabilsin diye değiştirilebilir: `toImage`
  /// `flutter test` ortamında hiç tamamlanmıyor, bu yüzden paylaşım akışının
  /// geri kalanı (dosya yazma, paylaşım parametreleri) ancak çizim sahte bir
  /// PNG ile değiştirilerek sınanabiliyor. Gerçek çizim
  /// integration_test/ayah_card_render_test.dart'ta sınanır.
  @visibleForTesting
  static Future<Uint8List?> Function({
    required Widget card,
    required double size,
    required BuildContext context,
    double? height,
  })
  renderCard = AyahCardRenderer.toPng;

  /// Ayeti düz metin olarak paylaşır.
  static Future<void> text({
    required Ayah ayah,
    required String surahName,
    required String languageCode,
  }) {
    return SharePlus.instance.share(
      ShareParams(text: _format(ayah, surahName, languageCode)),
    );
  }

  /// Ayeti görsel kart olarak paylaşır.
  ///
  /// [origin] paylaşım yaprağının iPad'de nereden açılacağını belirler;
  /// verilmezse iPad'de yaprak ekranın ortasında beliriyor ve sistem uyarı
  /// veriyor.
  ///
  /// Kart çizilemezse metin paylaşımına düşülür ve `false` döner; çağıran
  /// taraf isterse kullanıcıyı bilgilendirebilir.
  static Future<bool> card({
    required BuildContext context,
    required Ayah ayah,
    required String surahName,
    required String languageCode,
    required bool isDark,
    bool includeArabic = false,
    Rect? origin,
    AyahCardFormat format = AyahCardFormat.square,
  }) async {
    // Logo çizimden önce çözülür; kart tek karede yakalandığı için
    // yüklenmemiş bir görsel boş kalırdı. Başarısız olsa da paylaşım sürer.
    try {
      await precacheImage(AyahCard.logo, context);
    } catch (_) {}
    if (!context.mounted) return false;

    final meal = ayah.translationFor(languageCode);
    final arabic = includeArabic ? ayah.arabic : null;
    final isStory = format == AyahCardFormat.story;

    final bytes = await renderCard(
      context: context,
      size: isStory ? AyahStoryCard.width : AyahCard.size,
      height: isStory ? AyahStoryCard.height : null,
      card: isStory
          ? AyahStoryCard(
              text: meal,
              surahName: surahName,
              verseLabel: ayah.numberLabel,
              appName: appName,
              arabic: arabic,
              isDark: isDark,
            )
          : AyahCard(
              text: meal,
              surahName: surahName,
              verseLabel: ayah.numberLabel,
              // Mağazadaki adı; iki dilde de aynı. 'app.title' sekme
              // başlığı için kısa tutulmuş ("Kur'an") ve kartta marka olarak
              // eksik kalıyor.
              appName: appName,
              arabic: arabic,
              isDark: isDark,
            ),
    );

    if (bytes == null) {
      await text(ayah: ayah, surahName: surahName, languageCode: languageCode);
      return false;
    }

    // Görsel geçici dizine yazılır. Paylaşım yaprağı dosya yolu ister;
    // baytları doğrudan veremiyoruz. Geçici dizin seçildi çünkü dosya
    // paylaşımdan sonra tutulmaz — sistem kendi zamanında temizler.
    //
    // Dosya adına zaman damgası eklenir. Sabit adla yazıldığında iOS'un
    // paylaşım yaprağı aynı yolu daha önce gördüyse önbellekteki eski
    // görseli gösterebiliyor; kullanıcı temayı değiştirip yeniden
    // paylaştığında ya da Arapça metni açıp kapattığında eski kartı
    // görürdü.
    final directory = await getTemporaryDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File(
      p.join(
        directory.path,
        // Hikâye kartı adından da ayırt edilsin; galeride iki biçim yan
        // yana durduğunda hangisinin hangisi olduğu anlaşılır.
        'ayet-${ayah.surahNumber}-${ayah.ayahNumber}'
        '${isStory ? '-hikaye' : ''}-$stamp.png',
      ),
    );
    await file.writeAsBytes(bytes);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        // Yalnızca görsel gönderilir; metin bilinçli olarak eklenmez.
        //
        // Görsel ve metin birlikte verildiğinde iOS'ta pek çok hedef
        // uygulama (WhatsApp, Signal, Mesajlar) ikisinden birini seçip
        // diğerini düşürüyor ve düşen genellikle görsel oluyor — kullanıcı
        // "kart paylaş" dediği hâlde karşı tarafa düz metin gidiyordu.
        // Bilinen bir eşleşme sorunu, share_plus tarafında değil hedef
        // uygulamaların paylaşım eklentilerinde:
        // https://github.com/fluttercommunity/plus_plugins/issues/261
        //
        // Metni isteyen kullanıcı için eylem yaprağında ayrı bir "Paylaş"
        // satırı zaten var; kart paylaşımının işi görseli teslim etmek.
        //
        // Konu satırı e-posta gibi hedeflerde başlık olur; görselin ne
        // olduğunu orada da söylüyor.
        subject: _format(ayah, surahName, languageCode),
        sharePositionOrigin: origin,
      ),
    );

    return true;
  }

  /// Paylaşım ve kopyalama için biçimlenmiş metin.
  @visibleForTesting
  static String format(Ayah ayah, String surahName, String languageCode) =>
      _format(ayah, surahName, languageCode);

  static String _format(Ayah ayah, String surahName, String languageCode) {
    return 'actions.shareFormat'.tr(
      namedArgs: {
        'text': ayah.translationFor(languageCode),
        'surah': surahName,
        'verse': ayah.numberLabel,
      },
    );
  }
}
