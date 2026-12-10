import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// Mushaf fontunun ayet metnini eksiksiz kapsadığını denetler.
///
/// Font bir karakteri taşımıyorsa Flutter hata vermez; o karakteri boş
/// kutu (tofu) olarak çizer. Gözle ancak o karakterin geçtiği ayete
/// denk gelirsen fark edilir — 6000 ayet içinde kolayca gözden kaçar.
///
/// Bu kontrol gerçekten gerekliydi: önceki mushaf fontu (KFGQPC Uthmanic
/// Hafs) metindeki yuvarlak tenvinleri içermediği için ayetlerin yarısından
/// fazlasında kutu çiziyordu.
///
/// Metin Diyanet mushafı imlasındadır (bkz. `tool/import_diyanet_arabic.py`);
/// aşağıdaki testler metnin Medine imlasına geri dönmediğini de denetler.
void main() {
  List<Map<String, dynamic>> loadAyahs() =>
      (jsonDecode(File('assets/data/ayahs.json').readAsStringSync())
              as List<dynamic>)
          .cast<Map<String, dynamic>>();

  String verse(List<Map<String, dynamic>> ayahs, int surah, int ayah) {
    final block = ayahs.firstWhere(
      (a) =>
          a['surah_number'] == surah &&
          (a['ayah_number'] as int) <= ayah &&
          ayah <= (a['end_ayah_number'] as int),
    );
    return (block['arabic'] as String).split('\n')[ayah -
        (block['ayah_number'] as int)];
  }

  test('metin Türkiye mushafı (Diyanet) imlasındadır', () {
    final ayahs = loadAyahs();

    // Kullanıcının elindeki mushafla aynı: Medine imlası burada tenvini
    // kaydırıp sonraki harfe şedde koyar ("قَوۡمٗا مَّآ"); Türk mushafında
    // şedde yoktur. Medine yazımı "gereksiz şedde" diye hata sanılıyordu.
    expect(verse(ayahs, 36, 6), startsWith('لِتُنْذِرَ قَوْمًا مَٓا '));
    expect(verse(ayahs, 1, 2), startsWith('اَلْحَمْدُ'));

    // Medine imlasına özgü işaretler hiç geçmez: vasıl elifi (ٱ) ve yuvarlak
    // sükûn (ۡ). Türk mushafı düz elif ve standart sükûn kullanır.
    final text = ayahs.map((a) => a['arabic'] as String? ?? '').join();
    expect(text.contains('\u0671'), isFalse, reason: 'vasıl elifi (Medine)');
    expect(text.contains('\u06E1'), isFalse, reason: 'yuvarlak sükûn (Medine)');
  });

  test('besmele ayet metnine karışmaz', () {
    // Sure başlarındaki besmele metinden ayıklanırken Kadir 1'in başında
    // "الرَّحِيمِ" kalmış, ilk kelimeye yapışmıştı. Besmele yalnızca Fâtiha
    // 1'in ve Neml 30'un kendi metnidir. Karşılaştırma harf iskeletiyle
    // yapılır ki imladan bağımsız olsun.
    // Diyanet metni yâyı Farsça yâ (U+06CC) ile yazar; Arapça yâya çevrilir.
    String letters(String word) => String.fromCharCodes(
      word.runes
          .map((r) => r == 0x06CC ? 0x064A : r)
          .where((r) => r >= 0x0621 && r <= 0x064A),
    );
    for (final a in loadAyahs()) {
      final key = (a['surah_number'], a['ayah_number']);
      if (key == (1, 1)) continue;
      final first = letters((a['arabic'] as String? ?? '').split(' ').first);
      expect(
        first.startsWith('بسم'),
        isFalse,
        reason: '$key besmeleyle başlıyor',
      );
      expect(
        first.startsWith('الرحيم'),
        isFalse,
        reason: '$key besmele kalıntısıyla başlıyor',
      );
    }
  });

  test('mushaf fontu ayet metnindeki her karakteri kapsar', () {
    final covered = _fontCharacters(
      File('assets/fonts/KuranNaskh-Regular.ttf'),
    );
    expect(covered, isNotEmpty, reason: 'font cmap tablosu okunamadı');

    final used = <int>{};
    final ayahs =
        jsonDecode(File('assets/data/ayahs.json').readAsStringSync())
            as List<dynamic>;
    for (final row in ayahs) {
      final arabic = (row as Map<String, dynamic>)['arabic'] as String?;
      if (arabic != null) used.addAll(arabic.runes);
    }

    // Boşluk ve satır sonu her fontta yoktur ve çizilecek bir şekilleri
    // de yoktur; kapsama dışı tutulur.
    used.removeAll(const {0x20, 0x0A});

    final missing = used.difference(covered).toList()..sort();
    expect(
      missing,
      isEmpty,
      reason:
          'fontta olmayan karakterler kutu çizer: '
          '${missing.map((c) => 'U+${c.toRadixString(16).toUpperCase().padLeft(4, '0')}').join(', ')}',
    );
  });
}

/// TrueType `cmap` tablosundan fontun kapsadığı kod noktalarını çıkarır.
///
/// Yalnızca format 4 (BMP) ve format 12 (tam Unicode) alt tabloları okunur;
/// Arapça metin için gereken ikisi budur.
Set<int> _fontCharacters(File file) {
  final data = ByteData.sublistView(file.readAsBytesSync());
  final tableCount = data.getUint16(4);

  var cmapOffset = -1;
  for (var i = 0; i < tableCount; i++) {
    final entry = 12 + i * 16;
    final tag = String.fromCharCodes(
      Uint8List.sublistView(data, entry, entry + 4),
    );
    if (tag == 'cmap') {
      cmapOffset = data.getUint32(entry + 8);
      break;
    }
  }
  if (cmapOffset < 0) return const {};

  final chars = <int>{};
  final subtableCount = data.getUint16(cmapOffset + 2);
  for (var i = 0; i < subtableCount; i++) {
    final record = cmapOffset + 4 + i * 8;
    final table = cmapOffset + data.getUint32(record + 4);
    switch (data.getUint16(table)) {
      case 4:
        final segCount = data.getUint16(table + 6) ~/ 2;
        final endBase = table + 14;
        final startBase = endBase + segCount * 2 + 2;
        for (var s = 0; s < segCount; s++) {
          final end = data.getUint16(endBase + s * 2);
          final start = data.getUint16(startBase + s * 2);
          // 0xFFFF kapanış işaretçisidir, gerçek bir karakter değil.
          if (end == 0xFFFF) continue;
          for (var c = start; c <= end; c++) {
            chars.add(c);
          }
        }
      case 12:
        final groupCount = data.getUint32(table + 12);
        for (var g = 0; g < groupCount; g++) {
          final group = table + 16 + g * 12;
          final start = data.getUint32(group);
          final end = data.getUint32(group + 4);
          for (var c = start; c <= end; c++) {
            chars.add(c);
          }
        }
    }
  }
  return chars;
}
