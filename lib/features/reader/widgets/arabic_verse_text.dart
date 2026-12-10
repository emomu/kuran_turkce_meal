import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_typography.dart';

/// Ayetin Arapça metni; tilavette okunan kelime vurgulanır.
///
/// Metin tek bir [Text] olarak da çizilebilirdi ama o zaman vurgulanacak
/// kelime seçilemezdi. Burada kelimelere bölünüp her biri ayrı bir
/// [TextSpan] olur; yalnızca okunan kelimenin rengi ve zemini değişir.
/// Bölme, satır kırılmasını bozmaz: parçalar tek bir paragraf içinde akar.
///
/// [onWordTap] verilirse her kelime dokunulabilir olur (tilavet açıkken o
/// kelimeye atlamak için).
class ArabicVerseText extends StatefulWidget {
  const ArabicVerseText({
    super.key,
    required this.text,
    required this.fontSize,
    this.highlightedWords,
    this.onWordTap,
  });

  final String text;
  final double fontSize;

  /// Vurgulanacak kelimeler: metnin tamamındaki ilk ve son sıra (0 tabanlı,
  /// ikisi dahil); vurgu yokken null. Okunan kelime çoğunlukla tek ekran
  /// kelimesidir, ama Diyanet imlasında ayrı yazılan nida edatıyla iki
  /// olabilir ("یَٓا اَیُّهَا"). Birleşik bloklarda satır kaydırması için bkz.
  /// [wordOffsetOfLine].
  final ({int first, int last})? highlightedWords;

  /// Bir kelimeye dokunulunca: satır (birleşik blokta kaçıncı ayet, 0
  /// tabanlı) ve kelimenin o satırdaki sırası. Null ise metin dokunuşa
  /// tepki vermez; dokunuş ayet kartına geçer.
  final void Function(int line, int word)? onWordTap;

  /// Ayet metnini kelimelere böler.
  ///
  /// Bölme kuralı zamanlama verisini üreten araçla aynı olmalı
  /// (`tool/build_segments.py` → `split_words`): tenvin işaretinden sonra
  /// gelen boşluk kelimeyi ikiye ayırıyor gibi görünür ama tek kelimedir.
  /// Kural ayrılsaydı vurgu metnin ilerisine kayardı.
  static List<String> splitWords(String text) {
    final out = <String>[];
    for (final token in text.split(RegExp(r'\s+'))) {
      if (token.isEmpty) continue;
      if (out.isNotEmpty &&
          _roundTanween.hasMatch(out.last) &&
          _tanweenTail.hasMatch(token)) {
        out[out.length - 1] = '${out.last}$token';
      } else {
        out.add(token);
      }
    }
    return out;
  }

  /// Kelimede kopuk kuyruk üreten yuvarlak tenvin var mı.
  ///
  /// Kural `tool/build_roots.py` içindeki ROUND_TANWEEN ile birebir aynı
  /// tutulur; orada kelime sonu değil kelimenin herhangi bir yeri aranır.
  static final _roundTanween = RegExp('[\u08F0\u08F1\u08F2]');

  /// Bir öncekinin tenvininden kopmuş kuyruk mu.
  ///
  /// `tool/build_roots.py` içindeki TANWEEN_TAIL'in karşılığı: elif ya da
  /// elif maksûre ile başlar, kalanı yalnızca harekedir.
  static final _tanweenTail = RegExp(
    '^[\u0627\u0649]'
    '[\u0610-\u061A\u06D6-\u06ED\u08F0-\u08FF]*\$',
  );

  /// Metni satırlara, satırları kelimelere böler.
  ///
  /// Birleşik meal bloklarında (örn. Yâsîn 5-6) her ayet ayrı bir satırdır
  /// ve zamanlama verisi ayet başına tutulur: 6. ayetin 0. kelimesi bloğun
  /// ikinci satırının ilk kelimesidir.
  static List<List<String>> splitLines(String text) => [
    for (final line in text.split('\n')) splitWords(line),
  ];

  /// Bloğun [line]. satırındaki (0 tabanlı) ilk kelimenin, bütün metindeki
  /// sırası. Tekil ayetlerde ve ilk satırda 0'dır.
  static int wordOffsetOfLine(String text, int line) {
    final lines = splitLines(text);
    var offset = 0;
    for (var i = 0; i < line && i < lines.length; i++) {
      offset += lines[i].length;
    }
    return offset;
  }

  @override
  State<ArabicVerseText> createState() => _ArabicVerseTextState();
}

class _ArabicVerseTextState extends State<ArabicVerseText> {
  /// Kelime başına bir dokunuş tanıyıcı. Vurgu kelime kelime ilerledikçe
  /// metin saniyede birkaç kez yeniden çizilir; tanıyıcılar her çizimde
  /// yeniden yaratılmaz, sıra numarasıyla yeniden kullanılır.
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _recognizer(int index) {
    while (_recognizers.length <= index) {
      _recognizers.add(TapGestureRecognizer());
    }
    return _recognizers[index];
  }

  bool _isHighlighted(int index) {
    final range = widget.highlightedWords;
    return range != null && index >= range.first && index <= range.last;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseStyle = AppTypography.arabic(
      fontSize: widget.fontSize,
      color: theme.colorScheme.onSurface,
      // Okuma ekranında satırlar varsayılandan (1.9) açık: Türk mushafı
      // imlasında harekeler yüksekte durur, uzatma ile med üst üste biner
      // ve sessiz harf halkası gibi işaretler harfin altına iner; dar
      // aralıkta satırlar birbirine yaklaşıyordu.
      height: 2.3,
    );
    final highlightStyle = baseStyle.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );

    // Metin vurgu olsun olmasın aynı biçimde, kelime kelime çizilir. Vurgu
    // yokken tek parça [Text] çizmek iki farklı sonuç veriyordu: kaynak
    // metindeki tenvin kuyrukları ("قَوۡمࣰ ا") orada kopuk görünüyor ve
    // tilavet başlayıp bitince satırlar yer değiştiriyordu.
    final lines = ArabicVerseText.splitLines(widget.text);
    final onWordTap = widget.onWordTap;
    final spans = <InlineSpan>[];
    var wordIndex = 0;

    for (var l = 0; l < lines.length; l++) {
      // Birleşik bloklarda her ayet kendi satırında başlar.
      if (l > 0) spans.add(TextSpan(text: '\n', style: baseStyle));
      final words = lines[l];
      for (var i = 0; i < words.length; i++) {
        final line = l;
        final word = i;
        spans.add(
          TextSpan(
            text: words[i],
            style: _isHighlighted(wordIndex) ? highlightStyle : baseStyle,
            recognizer: onWordTap == null
                ? null
                : (_recognizer(wordIndex)..onTap = () => onWordTap(line, word)),
          ),
        );
        wordIndex++;
        // Kelimeler arası boşluk ayrı bir span: vurgulanan kelimenin
        // zemini boşluğa taşmasın, vurgu kelimenin kendisinde dursun.
        if (i != words.length - 1) {
          spans.add(TextSpan(text: ' ', style: baseStyle));
        }
      }
    }

    return Align(
      alignment: Alignment.centerRight,
      child: Text.rich(
        TextSpan(children: spans),
        style: baseStyle,
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.right,
      ),
    );
  }
}
