/// Ana ekran araçlarının (widget) okuduğu anahtarlar.
///
/// Bu dosya Dart tarafındaki tek doğruluk kaynağıdır; Kotlin ve Swift
/// tarafındaki karşılıkları aynı dizeleri kullanır. Anahtar adı değişirse
/// üç yerde birden değişmeli — bu yüzden hepsi tek yerde toplandı.
///
/// Not: Bu adlar veri deposunda saklandığı için değiştirmek, güncelleme
/// alan kullanıcılarda araçların bir tur boş kalmasına yol açar. Eski
/// anahtarı silmek yerine yenisini eklemek daha güvenli.
abstract final class HomeWidgetKeys {
  /// Android'de araç sağlayıcı sınıflarının adı, iOS'ta widget türünün adı.
  /// `updateWidget` çağrısı bunlarla hangi aracın yenileneceğini söyler.
  static const androidDailyAyahProvider = 'DailyAyahWidgetProvider';
  static const androidContinueProvider = 'ContinueReadingWidgetProvider';
  static const androidStreakProvider = 'StreakWidgetProvider';

  static const iosDailyAyahKind = 'DailyAyahWidget';
  static const iosContinueKind = 'ContinueReadingWidget';
  static const iosStreakKind = 'StreakWidget';

  /// iOS'ta uygulama ile araçların ortak veri alanı. Xcode'da her iki
  /// hedefe de bu grup tanımlanmalı, yoksa araçlar veriyi göremez.
  static const iosAppGroupId = 'group.com.emirhansoylu.kuranmeal';

  // ------------------------------------------------------- Günün ayeti

  /// Ayetin meal metni.
  static const dailyAyahText = 'daily_ayah_text';

  /// "Bakara 255" gibi gösterilecek künye.
  static const dailyAyahReference = 'daily_ayah_reference';

  /// Dokunulduğunda gidilecek uygulama içi yol.
  static const dailyAyahRoute = 'daily_ayah_route';

  /// Ayetin Arapça metni. Araç üstte Arapça, altta meal gösterir.
  static const dailyAyahArabic = 'daily_ayah_arabic';

  /// Verinin hangi güne ait olduğu (gün numarası). Araç, kendi hesapladığı
  /// günle karşılaştırıp verinin bayatladığını anlar.
  static const dailyAyahDayNumber = 'daily_ayah_day';

  /// Önümüzdeki günlerin ayetleri (takvim).
  ///
  /// Araç veritabanına erişemez — kendi sürecinde çalışır ve Flutter motorunu
  /// başlatmaz. Bu yüzden göstereceği her ayetin önceden yazılmış olması
  /// gerekir. Uygulama her eşitlemede bugünden başlayarak bu kadar günün
  /// ayetini, her birini kendi gün numarasıyla yazar; araç gece yarısı
  /// kendi gününü bu listede bulup gösterir.
  ///
  /// Önceden yalnızca bugünün ayeti yazılıyordu: gün dönünce araç veriyi
  /// bayat sayıp "Uygulamayı açın" diyordu. 30 gün, uygulamayı bir ay
  /// açmayan kullanıcıya bile her gün yeni ayet gösterir; daha uzunu her
  /// eşitlemede gereksiz yazma demek.
  ///
  /// Aynı liste "yenile" düğmesinin de kaynağıdır: araç bugünden ileri
  /// doğru dolaşır, yani kullanıcının araçta gördüğü ayetler sonraki
  /// günlerin ayetleridir.
  static const dailyAyahPoolSize = 30;

  /// Takvimdeki [index]. ayetin Arapça metni. İçerikte Arapça yoksa boş;
  /// araç o durumda yalnızca meali gösterir.
  static String dailyAyahPoolArabic(int index) =>
      'daily_ayah_pool_${index}_arabic';

  /// Takvimdeki [index]. ayetin ait olduğu gün (epoch gün numarası).
  static String dailyAyahPoolDay(int index) => 'daily_ayah_pool_${index}_day';

  /// Havuzdaki [index]. ayetin metni.
  static String dailyAyahPoolText(int index) => 'daily_ayah_pool_${index}_text';

  /// Havuzdaki [index]. ayetin künyesi.
  static String dailyAyahPoolReference(int index) =>
      'daily_ayah_pool_${index}_ref';

  /// Havuzdaki [index]. ayetin yolu.
  static String dailyAyahPoolRoute(int index) =>
      'daily_ayah_pool_${index}_route';

  /// Havuzda kaç ayet yazıldığı. Araç bunun ötesine geçmez.
  static const dailyAyahPoolCount = 'daily_ayah_pool_count';

  // --------------------------------------------------------- Devam et

  static const continueSurahName = 'continue_surah_name';
  static const continueAyahLabel = 'continue_ayah_label';
  static const continueRoute = 'continue_route';

  /// Surenin okunmuş kesri, 0–100 arası tam sayı. Kesirli sayı yerine
  /// tam sayı yazılır; native taraf ilerleme çubuğunu doğrudan bu değerle
  /// çizer, ayrıca ondalık ayracı yerelleştirme sorunu çıkarmaz.
  static const continuePercent = 'continue_percent';

  // ------------------------------------------------------ Plan / seri

  static const streakPlanName = 'streak_plan_name';
  static const streakCurrent = 'streak_current';
  static const streakLongest = 'streak_longest';
  static const streakRoute = 'streak_route';

  /// Bugünün plan görevi tamamlandı mı — araç halkayı buna göre doldurur.
  static const streakTodayDone = 'streak_today_done';

  // ---------------------------------------------------------- Ortak

  /// Araçlarda gösterilecek etiketlerin dili. Uygulama iki dilli, araçlar
  /// ise Flutter çeviri katmanına erişemez; bu yüzden dil kodu yazılır ve
  /// native taraf kendi kaynaklarından karşılığı seçer.
  static const languageCode = 'language_code';

  /// Verinin en son ne zaman yazıldığı (epoch, ms). Araç bunu "veri hiç
  /// yazılmamış" durumunu ayırt etmek için kullanır.
  static const updatedAt = 'updated_at';
}
