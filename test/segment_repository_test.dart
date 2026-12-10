import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/data/models/reciter.dart';
import 'package:kuran_turkce_meal/data/repositories/segment_repository.dart';

/// Zamanlama paketi Python tarafında üretilir, Dart tarafında okunur. İki
/// uç arasındaki tek sözleşme `tool/build_segments.py` başındaki biçim
/// tarifi; bu testler o sözleşmenin tutup tutmadığını gerçek asset üzerinde
/// denetler. Paket bozulursa tilavet vurgusu sessizce yanlış yere düşerdi —
/// gözle fark edilmesi zor, testle kolay.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Gerçek asset dosyasını okur. Test ortamında `rootBundle` proje
  /// asset'lerini görmediği için dosya doğrudan diskten verilir.
  final bundle = _FileBundle();

  late SegmentRepository repo;

  setUp(() async {
    repo = SegmentRepository(bundle: bundle);
    await repo.load();
  });

  test('paket okunur', () {
    expect(repo.isAvailable, isTrue);
  });

  test('uygulamanın tanıdığı her kari pakette var', () {
    // Kari listesi değişip pakete eklenmezse o kari sessizce vurgusuz
    // kalırdı; bu test ikisini birbirine bağlar.
    for (final reciter in Reciter.all) {
      final segments = repo.segmentsFor(
        reciterId: reciter.id,
        surahNumber: 1,
        ayahNumber: 1,
      );
      expect(segments, isNotNull, reason: '${reciter.id} için zamanlama yok');
    }
  });

  test('Fatiha 1:1 dört kelimedir ve süreler artar', () {
    final segments = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
    )!;

    // "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ" — dört kelime.
    expect(segments.wordCount, 4);

    var previous = -1;
    for (var i = 0; i < segments.wordCount; i++) {
      final at = segments.wordAt(_startOf(segments, i));
      expect(at, i, reason: '$i. kelimenin başı kendi indeksini vermeli');
      expect(_startOf(segments, i), greaterThan(previous));
      previous = _startOf(segments, i);
    }
  });

  test('ayetin ilk anından itibaren ilk kelime vurgulanır', () {
    final segments = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
    )!;
    expect(segments.wordAt(0), 0);
    expect(segments.startOf(0), 0);
  });

  test('uzatmayla açılan ayette ilk kelime baştan vurgulanır', () {
    // Saffât 1: hizalama "وَالصَّٓافَّاتِ"i ~3.9 sn'den başlatıyor, oysa
    // kari ilk andan okumaya başlıyor (ses dosyasında baş sessizliği yok).
    final segments = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 37,
      ayahNumber: 1,
    )!;
    expect(segments.wordAt(500), 0);
    expect(segments.startOf(0), 0);
    expect(segments.startOf(1), greaterThan(3000));
  });

  test('ayet bittikten sonra vurgu kalkar', () {
    final segments = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
    )!;
    // Son kelimenin bitişinden çok sonrası.
    expect(segments.wordAt(600000), isNull);
  });

  test('kelimeler arası sessizlikte son kelime yanık kalır', () {
    final segments = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 1,
      ayahNumber: 1,
    )!;

    // İlk kelimenin bitişi ile ikincinin başı arasında boşluk varsa, o
    // aralıkta hâlâ ilk kelime vurgulu olmalı. Aksi halde vurgu her
    // kelimeden sonra sönüp yanardı.
    final gap = _startOf(segments, 1) - 1;
    expect(segments.wordAt(gap), 0);
  });

  test('hizalayıcıyla kelime bölmesi farklı ayetler de vurgulanır', () {
    // Yûnus 1: hurûf-ı mukattaa (الٓر) hizalayıcıda birden çok parça.
    // Bakara 181: hizalayıcı "بَعۡدَ مَا"yı tek kelime sayıyor.
    // Yâsîn 22: hizalayıcı "وَمَالِيَ"yi iki kelime sayıyor.
    // Kelime sayıları ekrandaki metinle (Medine kelime sırası) birebir.
    const expected = {(10, 1): 5, (2, 181): 14, (36, 22): 7, (15, 7): 7};
    for (final reciter in ['alafasy', 'husary', 'sudais']) {
      for (final MapEntry(key: (surah, ayah), value: words)
          in expected.entries) {
        final segments = repo.segmentsFor(
          reciterId: reciter,
          surahNumber: surah,
          ayahNumber: ayah,
        );
        expect(segments, isNotNull, reason: '$reciter $surah:$ayah');
        expect(segments!.wordCount, words, reason: '$reciter $surah:$ayah');
      }
    }
  });

  test('bilinmeyen kari ve ayet null döner', () {
    expect(
      repo.segmentsFor(
        reciterId: 'yok_boyle_bir_kari',
        surahNumber: 1,
        ayahNumber: 1,
      ),
      isNull,
    );
    expect(
      repo.segmentsFor(reciterId: 'alafasy', surahNumber: 1, ayahNumber: 999),
      isNull,
    );
  });

  test('kari değişince önbellek karışmaz', () {
    // Aynı ayet iki kari için sorulur; ikisi farklı kayıtlar olduğu için
    // süreleri de farklı olmalı. Önbellek kari kimliğini gözetmeseydi
    // ikincisi birincinin değerini döndürürdü.
    final first = repo.segmentsFor(
      reciterId: 'alafasy',
      surahNumber: 2,
      ayahNumber: 255,
    )!;
    final second = repo.segmentsFor(
      reciterId: 'sudais',
      surahNumber: 2,
      ayahNumber: 255,
    )!;

    expect(first.wordCount, second.wordCount);
    expect(
      _startOf(first, first.wordCount - 1),
      isNot(_startOf(second, second.wordCount - 1)),
      reason: 'iki kari aynı ayeti aynı anda bitiremez',
    );
  });

  group('ekrandaki metne eşleme', () {
    // Zamanlama Medine metninin kelime sırasıyla tutulur, ekrandaki metin
    // Diyanet imlasındadır (bkz. tool/import_diyanet_arabic.py).
    test('kelime sırası aynı olan ayette eşleme birebirdir', () {
      expect(repo.displayWords(surahNumber: 36, ayahNumber: 6, wordIndex: 3), (
        first: 3,
        last: 3,
      ));
    });

    test('ayrı yazılan nida edatı iki ekran kelimesini birlikte vurgular', () {
      // Bakara 21: "يَٰٓأَيُّهَا" (Medine, tek kelime) = "یَٓا اَیُّهَا".
      expect(repo.displayWords(surahNumber: 2, ayahNumber: 21, wordIndex: 0), (
        first: 0,
        last: 1,
      ));
      // Sonraki kelimeler bir kayar: Medine'nin 1. kelimesi ekranda 2.
      expect(repo.displayWords(surahNumber: 2, ayahNumber: 21, wordIndex: 1), (
        first: 2,
        last: 2,
      ));
    });

    test('birleşik yazılan kelimede iki zamanlama kelimesi aynı yere düşer', () {
      // Enfâl 29'un sonu: "ذُو ٱلۡفَضۡلِ" (Medine, iki kelime) = "ذُوالْفَضْلِ".
      final a = repo.displayWords(
        surahNumber: 8,
        ayahNumber: 29,
        wordIndex: 15,
      );
      final b = repo.displayWords(
        surahNumber: 8,
        ayahNumber: 29,
        wordIndex: 16,
      );
      expect(a, b);
    });

    test('dokunulan ekran kelimesi doğru zamanlama kelimesine döner', () {
      // Ekranda iki kelime olan nida edatının ikisi de aynı tilavet kelimesi.
      expect(
        repo.timingWordFor(surahNumber: 2, ayahNumber: 21, displayWord: 0),
        0,
      );
      expect(
        repo.timingWordFor(surahNumber: 2, ayahNumber: 21, displayWord: 1),
        0,
      );
      expect(
        repo.timingWordFor(surahNumber: 2, ayahNumber: 21, displayWord: 2),
        1,
      );
      // Birleşik kelime: ilk zamanlama kelimesinden başlar.
      final merged = repo.displayWords(
        surahNumber: 8,
        ayahNumber: 29,
        wordIndex: 15,
      );
      expect(
        repo.timingWordFor(
          surahNumber: 8,
          ayahNumber: 29,
          displayWord: merged.first,
        ),
        15,
      );
      // Tabloda olmayan ayette birebir.
      expect(
        repo.timingWordFor(surahNumber: 36, ayahNumber: 6, displayWord: 3),
        3,
      );
    });

    test('kelimenin başlangıç zamanı ayet içinde artar', () {
      final ayah = repo.segmentsFor(
        reciterId: 'alafasy',
        surahNumber: 1,
        ayahNumber: 1,
      )!;
      final starts = [for (var w = 0; w < 4; w++) ayah.startOf(w)!];
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i], greaterThan(starts[i - 1]));
      }
      expect(ayah.startOf(99), isNull);
    });

    test('her eşleme ekrandaki metnin sınırları içinde ve sıralı', () {
      final display = _displayWordCounts();
      final medina = _medinaWordCounts();
      final map =
          (jsonDecode(File('assets/data/word_map.json').readAsStringSync())
              as Map<String, dynamic>);
      expect(map, isNotEmpty);

      for (final MapEntry(:key, :value) in map.entries) {
        final rows = (value as List).cast<List<dynamic>>();
        expect(
          rows,
          hasLength(medina[key]),
          reason: '$key Medine kelime sayısı',
        );
        var previous = 0;
        for (final row in rows) {
          final words = row.cast<int>();
          expect(
            words.first,
            greaterThanOrEqualTo(previous),
            reason: '$key sırası geri gidiyor',
          );
          expect(
            words.last,
            lessThan(display[key]!),
            reason: '$key sınır dışı',
          );
          previous = words.first;
        }
      }

      // Tabloda olmayan ayetlerde iki metin aynı sayıda kelime taşımalı;
      // yoksa birebir eşleme varsayımı yanlış olurdu.
      for (final key in display.keys) {
        if (map.containsKey(key)) continue;
        expect(display[key], medina[key], reason: '$key kelime sayısı ayrıştı');
      }
    });
  });

  test('paket yoksa vurgu kapanır, istisna atılmaz', () async {
    final missing = SegmentRepository(bundle: _FileBundle('yok/'));
    await missing.load();

    expect(missing.isAvailable, isFalse);
    expect(
      missing.segmentsFor(reciterId: 'alafasy', surahNumber: 1, ayahNumber: 1),
      isNull,
    );
  });

  test('geniş örneklemde zaman ekseni geri sarmaz', () {
    // Bozuk bir segment vurguyu geri sıçratır. Kaynak veride birkaç tane
    // vardı; üretim aracı bunları düzeltiyor. Bu test düzeltmenin
    // pakette gerçekten durduğunu doğrular.
    for (final reciter in Reciter.all) {
      for (var surah = 1; surah <= 114; surah += 7) {
        for (var ayah = 1; ayah <= 5; ayah++) {
          final segments = repo.segmentsFor(
            reciterId: reciter.id,
            surahNumber: surah,
            ayahNumber: ayah,
          );
          if (segments == null) continue;

          var previous = -1;
          for (var i = 0; i < segments.wordCount; i++) {
            final start = _startOf(segments, i);
            expect(
              start,
              greaterThanOrEqualTo(previous),
              reason: '${reciter.id} $surah:$ayah kelime $i geri sardı',
            );
            previous = start;
          }
        }
      }
    }
  });
}

/// Bir kelimenin başlangıç anını [AyahSegments.wordAt] üzerinden arar.
///
/// Başlangıçlar dışarıya açılmadı: dışarıdan yalnızca "şu anda hangi
/// kelime" sorusu sorulur. Test de aynı kapıdan geçsin diye başlangıç,
/// indeksin değiştiği ilk ana bakılarak bulunur.
int _startOf(AyahSegments segments, int index) {
  // İkili arama kullanılamaz: `wordAt` ayet bitiminden sonra da null döner,
  // yani null "henüz gelmedi" anlamına gelmez. Tarama, adımı veri
  // çözünürlüğüne (20 ms) eşit tutarak yapılır.
  for (var ms = 0; ms <= 600000; ms += 20) {
    if (segments.wordAt(ms) == index) return ms;
  }
  fail('$index. kelimenin başlangıcı bulunamadı');
}

/// Testte gerçek dosyayı okuyan basit bir bundle.
/// "sure:ayet" -> ekrandaki (Diyanet) metnin kelime sayısı.
Map<String, int> _displayWordCounts() => _wordCounts('assets/data/ayahs.json');

/// "sure:ayet" -> zamanlamanın dayandığı Medine metninin kelime sayısı.
Map<String, int> _medinaWordCounts() => _wordCounts('tool/arabic_medina.json');

Map<String, int> _wordCounts(String path) {
  final rows = (jsonDecode(File(path).readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  final counts = <String, int>{};
  for (final a in rows) {
    final lines = (a['arabic'] as String? ?? '').split('\n');
    for (var i = 0; i < lines.length; i++) {
      counts['${a['surah_number']}:${(a['ayah_number'] as int) + i}'] = lines[i]
          .split(' ')
          .where((w) => w.isNotEmpty)
          .length;
    }
  }
  return counts;
}

class _FileBundle extends CachingAssetBundle {
  /// [prefix] verilirse asset'ler o klasörde aranır (yok sayılan paket
  /// senaryosu için).
  _FileBundle([this.prefix = '']);

  final String prefix;

  /// Asset anahtarı proje köküne göre yoldur; dosya doğrudan okunur.
  @override
  Future<ByteData> load(String key) async {
    final file = File('$prefix$key');
    if (!file.existsSync()) {
      throw FlutterError('Asset bulunamadı: $key');
    }
    return ByteData.sublistView(await file.readAsBytes());
  }
}
