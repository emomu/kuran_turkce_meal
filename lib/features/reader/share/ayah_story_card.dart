import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import 'ayah_card.dart';

/// Hikâye (Instagram, WhatsApp Durum) için dikey ayet kartı.
///
/// Kare kart hikâyeye atıldığında ekranın ortasında küçük bir kutu olarak
/// kalıyor, üstü ve altı boş görünüyordu. Bu kart 9:16 oranında, ekranı
/// kenardan kenara doldurur.
///
/// Tasarım ana ekran araçlarıyla aynı dilde: düz renk zemin, ortalı Arapça,
/// ince ayraç, ortalı serif meal ve az köşeli düz künye etiketi. Gölge ve
/// geçiş yok.
///
/// Güvenli alan: Instagram üstte ~250 px'i (profil, ilerleme çubuğu), altta
/// ~340 px'i (yanıt kutusu) kendi arayüzüyle örtüyor. İçerik bu yüzden
/// [_safeTop] ile [_safeBottom] arasına yerleşir; o bantlarda yalnızca zemin
/// rengi kalır.
class AyahStoryCard extends StatelessWidget {
  const AyahStoryCard({
    super.key,
    required this.text,
    required this.surahName,
    required this.verseLabel,
    required this.appName,
    this.arabic,
    this.isDark = false,
  });

  final String text;
  final String surahName;
  final String verseLabel;
  final String appName;
  final String? arabic;
  final bool isDark;

  /// Kartın piksel ölçüsü: Instagram hikâyesinin yerel çözünürlüğü.
  static const double width = 1080;
  static const double height = 1920;

  static const double _safeTop = 300;
  static const double _safeBottom = 400;

  // Zemin, araçlarla aynı kâğıt tonu: kartların beyazı tam ekranda parlak
  // ve yorucu duruyordu.
  Color get _background =>
      isDark ? AppColors.darkSurface : AppColors.lightSurfaceSunken;
  Color get _ink => isDark ? AppColors.darkInk : AppColors.lightInk;
  Color get _inkMuted =>
      isDark ? AppColors.darkInkMuted : AppColors.lightInkMuted;
  Color get _accent => isDark ? AppColors.accentDark : AppColors.accentLight;
  Color get _rule => isDark ? const Color(0xFF3A372F) : const Color(0xFFDCD8CF);
  Color get _chip =>
      isDark ? AppColors.darkSurfaceSunken : AppColors.lightDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: _background,
      padding: const EdgeInsets.fromLTRB(110, _safeTop, 110, _safeBottom),
      child: Column(
        children: [
          // Ayet bloğu ve künye kalan alanın ortasında; logo en altta sabit.
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Arapça, ayraç ve meal tek blok. Çok uzun ayetlerde (Ayetel
                // Kürsi gibi) blok kendi alanına sığacak kadar orantılı küçülür;
                // aksi halde künye ve logo Instagram'ın yanıt kutusunun altına
                // itiliyordu. Kısa ayetlerde ölçek değişmez.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: width - 220,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_showArabic) ...[
                            Directionality(
                              textDirection: TextDirection.rtl,
                              child: Text(
                                arabic!,
                                textAlign: TextAlign.center,
                                // Uzun ayette blok küçülür; satır sınırı yalnızca
                                // aşırı uzun ayetlerin okunmaz ölçeğe inmesini önler.
                                maxLines: 8,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.arabic(
                                  fontSize: _fontSize * 0.9,
                                  color: _ink,
                                ),
                              ),
                            ),
                            const SizedBox(height: 56),
                            Container(
                              width: double.infinity,
                              height: 1.5,
                              color: _rule,
                            ),
                            const SizedBox(height: 56),
                          ],

                          Text(
                            text,
                            textAlign: TextAlign.center,
                            maxLines: _maxLines,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.reading(
                              fontSize: _fontSize,
                              color: _showArabic ? _inkMuted : _ink,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 64),

                // Künye etiketi: araçlardaki gibi düz zemin, az yuvarlak köşe.
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 30,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: _chip,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$surahName $verseLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.ui(
                      fontSize: 34,
                      color: _accent,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 48),

          // Logo ve ad: görselin nereden geldiği. Güvenli alanın içinde,
          // yanıt kutusunun hemen üstünde kalır.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: const Image(
                  image: AyahCard.logo,
                  width: 68,
                  height: 68,
                  filterQuality: FilterQuality.high,
                ),
              ),
              const SizedBox(width: 20),
              Text(
                appName,
                style: AppTypography.ui(
                  fontSize: 34,
                  color: _ink,
                  weight: FontWeight.w600,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Punto alt sınırı (kart pikseli). Hikâye telefonda kenardan kenara
  /// gösterilir: 1080 px genişlik ~393 pt ekrana iner, yani 1 px ≈ 0,36 pt.
  /// 34 px ekranda ~12 pt eder; hiçbir metin 11 pt'nin altına düşmemeli.
  ///
  /// Önceden blok sığmadığında orantılı küçülüyordu ve uzun ayetlerde meal
  /// ekranda 7 pt'ye kadar iniyordu — okunmaz. Artık iki kural var:
  ///  1. Uzun ayetlerde Arapça gösterilmez; yer meale kalır ([_showArabic]).
  ///  2. Meal yine sığmazsa punto küçülmez, sonda "…" ile kesilir.
  /// Bloğu saran FittedBox yalnızca emniyet için duruyor; eşikler, hiçbir
  /// ayette devreye girmeyecek şekilde bütün ayetler ölçülerek seçildi
  /// (bkz. test/ayah_card_font_floor_test.dart).
  static const double minFontSize = 34;

  /// Arapçanın gösterileceği en uzun içerik (meal + Arapça/2 karakter).
  static const int arabicLengthLimit = 360;

  int get _length => text.length + (arabic?.length ?? 0) ~/ 2;

  bool get _showArabic => arabic != null && _length <= arabicLengthLimit;

  /// Meal puntosu: uzunluğa göre kademeli; kısa ayet ekranda küçücük
  /// kalmasın, uzun ayet de [minFontSize]'ın altına inmesin.
  double get _fontSize {
    final length = _showArabic ? _length : text.length;
    if (length < 120) return 64;
    if (length < 240) return 54;
    if (length < 400) return 46;
    if (length < 600) return 40;
    return minFontSize;
  }

  int get _maxLines => _showArabic ? 9 : 18;
}
