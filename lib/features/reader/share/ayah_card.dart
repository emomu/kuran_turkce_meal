import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';

/// Paylaşılabilir ayet kartı.
///
/// Uygulamanın metin paylaşımı zaten var; kart bunun yerine değil yanına
/// eklendi. Metin paylaşımı okunmak için, kart görülmek için: sohbette ve
/// hikâyede bir görsel, düz metinden çok daha fazla duruyor.
///
/// Kart ekranda gösterilmez — `AyahCardRenderer` tarafından görünmez bir
/// katmanda çizilip PNG'ye çevrilir. Bu yüzden burada duyarlı düzen yok:
/// boyut sabit ve tasarım o sabit boyuta göre kurulu.
class AyahCard extends StatelessWidget {
  const AyahCard({
    super.key,
    required this.text,
    required this.surahName,
    required this.verseLabel,
    required this.appName,
    this.arabic,
    this.isDark = false,
  });

  /// Meal metni.
  final String text;

  final String surahName;

  /// "255" ya da "255-257" gibi ayet numarası etiketi.
  final String verseLabel;

  /// Kartın altındaki uygulama adı. Görselin nereden geldiğini gösterir;
  /// paylaşılan kartın kaynağı belirsiz kalmamalı.
  final String appName;

  /// Arapça orijinal metin. Kullanıcı ayarlardan açtıysa karta da girer.
  final String? arabic;

  final bool isDark;

  /// Kartın kenar uzunluğu.
  ///
  /// Kare seçildi: Instagram, WhatsApp durumu ve X önizlemeleri kareyi
  /// kırpmadan gösteriyor. Dikey bir kart hikâyede iyi durur ama sohbette
  /// kırpılır; kare her ikisinde de bütün kalır.
  static const double size = 1080;

  /// Kartın altındaki logo: uygulama ikonunun küçültülmüş kopyası.
  ///
  /// Kart görünmez bir katmanda tek seferde çizildiği için görsel çizimden
  /// önce önbelleğe alınmalı (bkz. `AyahShare.card`); yoksa logo henüz
  /// çözülmeden görüntü alınır ve kartta boş bir kare kalırdı.
  static const logo = AssetImage('assets/images/app_logo.png');

  Color get _background =>
      isDark ? AppColors.darkSurface : AppColors.lightSurfaceSunken;
  Color get _ink => isDark ? AppColors.darkInk : AppColors.lightInk;
  Color get _inkMuted =>
      isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;
  Color get _accent => isDark ? AppColors.accentDark : AppColors.accentLight;
  Color get _divider => isDark ? AppColors.darkDivider : AppColors.lightDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      color: _background,
      padding: const EdgeInsets.all(96),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Üstte ince bir vurgu çizgisi. Kartı bir "sayfa" gibi çerçeveler
          // ve boş üst boşluğun amaçsız görünmesini engeller.
          Container(width: 72, height: 3, color: _accent),

          // İçerik (Arapça, meal, ayraç, künye) kalan alanın ortasında.
          // Blok yalnızca gerçekten sığmadığında küçülür.
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Arapça ve meal tek blok. Eşikler, hiçbir ayette küçülme
                // gerekmeyecek şekilde seçildi; FittedBox yalnızca birkaç
                // piksellik taşmaya karşı emniyet. Kesilen alt satırlar yerine
                // fark edilmeyecek kadar küçülme tercih edilir; punto alt sınırı
                // testle korunur (test/ayah_card_font_floor_test.dart).
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: size - 192,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_showArabic) ...[
                            // Arapça metin sağdan sola akar ve mealden görsel olarak
                            // ayrılsın diye biraz daha soluk verilir.
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: Text(
                                arabic!,
                                textAlign: TextAlign.right,
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.arabic(
                                  fontSize: _arabicFontSize,
                                  color: _inkMuted,
                                ),
                              ),
                            ),
                            const SizedBox(height: 36),
                          ],

                          Text(
                            text,
                            // Uzun ayetler karta sığmaz. Kırpmak yerine punto küçültülür
                            // (bkz. _fontSize); yine de sığmayan çok uzun metinler sonda
                            // üç noktayla kesilir. Kesmek, kartı okunmaz bir punto ile
                            // doldurmaktan iyidir.
                            maxLines: _maxLines,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.reading(
                              fontSize: _fontSize,
                              color: _ink,
                              height: 1.55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                Container(width: double.infinity, height: 1, color: _divider),

                const SizedBox(height: 28),

                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$surahName $verseLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.ui(
                          fontSize: 32,
                          color: _accent,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 24),
                    // Logo ve ad: paylaşılan görselin nereden geldiği bir bakışta
                    // anlaşılsın. İkon köşeleri ana ekrandaki gibi yuvarlatılır.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: const Image(
                        image: logo,
                        width: 60,
                        height: 60,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Text(
                      appName,
                      style: AppTypography.ui(
                        fontSize: 32,
                        color: _ink,
                        weight: FontWeight.w600,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Punto alt sınırı (kart pikseli). Kart tam ekranda açıldığında 1080 px
  /// ~393 pt'ye iner (1 px ≈ 0,36 pt): 31 px ekranda ~11,3 pt eder. Hiçbir
  /// metin 11 pt'nin altına düşmemeli; sığmayan meal küçülmez, sonda "…"
  /// ile kesilir.
  static const double minFontSize = 31;

  /// Arapçanın gösterileceği en uzun içerik (meal + Arapça/2 karakter).
  /// Daha uzun ayetlerde Arapça kartın yarısını kaplıyor ve meal birkaç
  /// satırda kesiliyordu; yer meale bırakılır.
  static const int arabicLengthLimit = 330;

  int get _length => text.length + (arabic?.length ?? 0) ~/ 2;

  bool get _showArabic => arabic != null && _length <= arabicLengthLimit;

  /// Meal metninin puntosu: uzunluğa göre kademeli; kısa ayet ortada
  /// küçücük durmasın, uzun ayet [minFontSize]'ın altına inmesin.
  double get _fontSize {
    final length = _showArabic ? _length : text.length;
    if (length < 120) return 54;
    if (length < 240) return 46;
    if (length < 400) return 38;
    if (length < 600) return 34;
    return minFontSize;
  }

  /// Arapça metnin puntosu. Arap hattı aynı puntoda Latin harflerden küçük
  /// göründüğü için büyütülür — okuma ekranındaki oranın aynısı.
  double get _arabicFontSize => _fontSize * 0.9;

  /// Metnin sığabileceği satır sayısı.
  int get _maxLines => _showArabic ? 7 : 11;
}
