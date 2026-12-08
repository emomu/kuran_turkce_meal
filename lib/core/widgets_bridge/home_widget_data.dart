import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../data/repositories/quran_repository.dart';
import 'home_widget_keys.dart';

/// Ana ekran araçlarına yazılacak verinin tamamı.
///
/// Araçların okuduğu depo düz bir anahtar-değer haritası; bu sınıf o haritayı
/// tek yerde kurar. Ara katman olmadan çağrı yerinde harita elle yazılsaydı,
/// bir anahtarın unutulması araçta sessizce boş alan olarak görünürdü —
/// derleyicinin yakalayamayacağı bir hata.
///
/// Alanların hepsi isteğe bağlı: kullanıcı hiç okumamış olabilir, planı
/// olmayabilir, veri henüz yüklenmemiş olabilir. Boş alan native tarafta
/// aracın kendi boş durumunu göstermesine yol açar.
class HomeWidgetPayload {
  const HomeWidgetPayload({
    required this.languageCode,
    this.dailyAyah,
    this.dailyAyahPool = const [],
    this.continueReading,
    this.streak,
  });

  /// Android tarafındaki paket adı. Araç sağlayıcılarının tam nitelikli
  /// adı bundan türetilir.
  static const androidPackage = 'com.emirhansoylu.kuranmeal';

  final String languageCode;
  final DailyAyahWidgetData? dailyAyah;

  /// Bugünden başlayarak art arda günlerin ayetleri; her öğe kendi gün
  /// numarasını taşır. Araç gün dönünce kendi gününü burada bulur, "yenile"
  /// düğmesi de bu listede ileri doğru dolaşır. İlk öğe günün ayetidir.
  final List<DailyAyahWidgetData> dailyAyahPool;

  final ContinueReadingWidgetData? continueReading;
  final StreakWidgetData? streak;

  /// Ortak depoya yazılacak harita.
  ///
  /// Boş alanlar `null` olarak yazılır, atlanmaz: kullanıcı son okumasını
  /// silerse ya da planı bırakırsa eski değerin depoda kalıp araçta
  /// gösterilmeye devam etmesi gerekirdi. `null` yazmak eski veriyi temizler.
  Map<String, Object?> toMap() => {
    HomeWidgetKeys.languageCode: languageCode,
    HomeWidgetKeys.updatedAt: DateTime.now().millisecondsSinceEpoch,

    HomeWidgetKeys.dailyAyahText: dailyAyah?.text,
    HomeWidgetKeys.dailyAyahReference: dailyAyah?.reference,
    HomeWidgetKeys.dailyAyahRoute: dailyAyah?.route,
    HomeWidgetKeys.dailyAyahArabic: dailyAyah?.arabic,
    HomeWidgetKeys.dailyAyahDayNumber: dailyAyah?.dayNumber,

    HomeWidgetKeys.continueSurahName: continueReading?.surahName,
    HomeWidgetKeys.continueAyahLabel: continueReading?.ayahLabel,
    HomeWidgetKeys.continueRoute: continueReading?.route,
    HomeWidgetKeys.continuePercent: continueReading?.percent,

    HomeWidgetKeys.streakPlanName: streak?.planName,
    HomeWidgetKeys.streakCurrent: streak?.current,
    HomeWidgetKeys.streakLongest: streak?.longest,
    HomeWidgetKeys.streakRoute: streak?.route,
    HomeWidgetKeys.streakTodayDone: streak?.todayDone,

    ..._poolEntries(),
  };

  /// Yenile havuzunun kayıtları.
  ///
  /// Havuz kısaldığında artan yuvalara `null` yazılır; aksi halde araç
  /// önceki eşitlemeden kalmış bir ayete ulaşabilirdi. Bu yüzden döngü
  /// havuzun boyu kadar değil, sabit üst sınır kadar döner.
  Map<String, Object?> _poolEntries() {
    final entries = <String, Object?>{
      HomeWidgetKeys.dailyAyahPoolCount: dailyAyahPool.length,
    };

    for (var i = 0; i < HomeWidgetKeys.dailyAyahPoolSize; i++) {
      final item = i < dailyAyahPool.length ? dailyAyahPool[i] : null;
      entries[HomeWidgetKeys.dailyAyahPoolText(i)] = item?.text;
      entries[HomeWidgetKeys.dailyAyahPoolReference(i)] = item?.reference;
      entries[HomeWidgetKeys.dailyAyahPoolRoute(i)] = item?.route;
      entries[HomeWidgetKeys.dailyAyahPoolDay(i)] = item?.dayNumber;
      entries[HomeWidgetKeys.dailyAyahPoolArabic(i)] = item?.arabic;
    }

    return entries;
  }
}

/// Günün ayeti aracının içeriği.
class DailyAyahWidgetData {
  const DailyAyahWidgetData({
    required this.text,
    required this.reference,
    required this.route,
    required this.dayNumber,
    this.arabic,
  });

  /// Arapça metin. Araç üstte ortalı gösterir; içerikte yoksa null.
  final String? arabic;

  /// Meal metni. Araçta kırpılır — kırpma native tarafta yapılır çünkü
  /// sığacak satır sayısı araç boyutuna göre değişir.
  final String text;

  /// "Bakara 255" gibi künye.
  final String reference;

  /// Dokunulduğunda gidilecek yol.
  final String route;

  /// Verinin ait olduğu gün. Epoch gün sayısı — araç kendi gününü hesaplayıp
  /// karşılaştırır ve bayat veriyi anlar.
  final int dayNumber;

  /// Bir tarihin epoch gün sayısı.
  ///
  /// `QuranRepository.dayNumberOf` ile aynı hesap (oraya yönlendirir):
  /// ikisi ayrışırsa araç ile uygulama farklı ayet gösterirdi.
  static int dayNumberOf(DateTime date) => QuranRepository.dayNumberOf(date);

  /// Araçların gün seçimi — Kotlin ve Swift tarafının başvuru uygulaması.
  ///
  /// Araç bu mantığı Dart'ta çalıştıramaz; aynı kurallar
  /// `DailyAyahWidgetProvider.kt` ve `DailyAyahWidget.swift` içinde
  /// tekrarlanır. Burada durmasının sebebi sözleşmenin testlerle
  /// sabitlenmesi: [stored] ortak depoya yazılan harita, [today] aracın
  /// hesapladığı gün, [refreshOffset] yenile düğmesine kaç kez basıldığı.
  ///
  /// Kurallar:
  ///  1. Takvimde bugünün gün numarasını taşıyan öğe aranır.
  ///  2. Bulunamazsa ve eski biçimdeki tekil kayıt bugüne aitse o kullanılır
  ///     (takvim yazılmamış eski sürümden güncelleyenler için).
  ///  3. Hiçbiri yoksa `null`: araç "Uygulamayı açın" der.
  ///  4. Yenile, bugünün öğesinden takvimin sonuna kadar döner; geçmiş
  ///     günlerin ayetlerine geri sarmaz.
  @visibleForTesting
  static DailyAyahWidgetData? resolveForDay(
    Map<String, Object?> stored,
    int today, {
    int refreshOffset = 0,
  }) {
    final count = (stored[HomeWidgetKeys.dailyAyahPoolCount] as int?) ?? 0;

    var todayIndex = -1;
    for (var i = 0; i < count; i++) {
      if (stored[HomeWidgetKeys.dailyAyahPoolDay(i)] == today) {
        todayIndex = i;
        break;
      }
    }

    if (todayIndex < 0) {
      final text = stored[HomeWidgetKeys.dailyAyahText] as String?;
      if (stored[HomeWidgetKeys.dailyAyahDayNumber] != today ||
          text == null ||
          text.isEmpty) {
        return null;
      }
      return DailyAyahWidgetData(
        text: text,
        reference: (stored[HomeWidgetKeys.dailyAyahReference] as String?) ?? '',
        route: (stored[HomeWidgetKeys.dailyAyahRoute] as String?) ?? '/',
        dayNumber: today,
        arabic: _nonEmpty(stored[HomeWidgetKeys.dailyAyahArabic]),
      );
    }

    final span = count - todayIndex;
    final index = todayIndex + (refreshOffset % span);
    final text = stored[HomeWidgetKeys.dailyAyahPoolText(index)] as String?;
    if (text == null || text.isEmpty) return null;

    return DailyAyahWidgetData(
      text: text,
      reference:
          (stored[HomeWidgetKeys.dailyAyahPoolReference(index)] as String?) ??
          '',
      route:
          (stored[HomeWidgetKeys.dailyAyahPoolRoute(index)] as String?) ?? '/',
      dayNumber: today,
      arabic: _nonEmpty(stored[HomeWidgetKeys.dailyAyahPoolArabic(index)]),
    );
  }

  /// iOS'ta boş değer '' olarak yazılıyor; araç onu "yok" sayar.
  static String? _nonEmpty(Object? value) =>
      value is String && value.isNotEmpty ? value : null;
}

/// "Devam et" aracının içeriği.
class ContinueReadingWidgetData {
  const ContinueReadingWidgetData({
    required this.surahName,
    required this.ayahLabel,
    required this.route,
    required this.percent,
  });

  final String surahName;

  /// "12. ayet" gibi, dile göre biçimlenmiş etiket.
  final String ayahLabel;

  final String route;

  /// Surenin okunmuş yüzdesi, 0–100.
  final int percent;
}

/// Plan serisi aracının içeriği.
class StreakWidgetData {
  const StreakWidgetData({
    required this.planName,
    required this.current,
    required this.longest,
    required this.route,
    required this.todayDone,
  });

  final String planName;

  /// Kesintisiz gün sayısı.
  final int current;

  final int longest;

  final String route;

  /// Bugünün görevi tamamlandı mı.
  final bool todayDone;
}
