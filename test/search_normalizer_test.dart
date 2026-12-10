import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/data/db/search_normalizer.dart';

void main() {
  group('normalize', () {
    test('Türkçe büyük I harfini ı yapar', () {
      // Dart'ın toLowerCase() metodu burada 'i' üretir ve arama bozulur.
      expect(SearchNormalizer.normalize('IŞIK'), 'ışık');
      expect(SearchNormalizer.normalize('İMAN'), 'iman');
    });

    test('şapkalı harfleri sadeleştirir', () {
      expect(SearchNormalizer.normalize('adâlet'), 'adalet');
      expect(SearchNormalizer.normalize('îmân'), 'iman');
      expect(SearchNormalizer.normalize('Kur’ân'), 'kuran');
    });

    test('diğer Türkçe harfleri korur', () {
      expect(SearchNormalizer.normalize('ÖĞÜŞÇ'), 'öğüşç');
    });
  });

  group('toFtsQuery', () {
    test('kelimeleri önek eşleşmesi ve AND ile bağlar', () {
      expect(SearchNormalizer.toFtsQuery('rahmet melek'), '"rahmet"* AND "melek"*');
    });

    test('FTS özel karakterlerini temizler', () {
      expect(SearchNormalizer.toFtsQuery('"rahmet" -melek*'), '"rahmet"* AND "melek"*');
    });

    test('boş ve tek harflik sorguyu reddeder', () {
      expect(SearchNormalizer.toFtsQuery('   '), isNull);
      expect(SearchNormalizer.toFtsQuery('a'), isNull);
      expect(SearchNormalizer.toFtsQuery('!!'), isNull);
    });
  });

  group('matchRanges', () {
    test('şapkalı metinde sade sorguyu bulur', () {
      final ranges = SearchNormalizer.matchRanges('Allah âdil olandır', 'adil');
      expect(ranges, hasLength(1));
      expect(ranges.first.$1, 6);
    });

    test('çakışan aralıkları birleştirir', () {
      final ranges = SearchNormalizer.matchRanges('rahmetli', 'rahmet rahmetli');
      expect(ranges, hasLength(1));
      expect(ranges.first, (0, 8));
    });

    // Normalleştirme kesme işaretlerini düşürür; aralıklar yine de ham
    // metindeki kelimenin tam üstüne düşmeli (aramada "para" vurgusu "aç p"
    // ya da "par" gibi kayıyordu).
    List<String> highlighted(String text, String query) => [
          for (final (s, e) in SearchNormalizer.matchRanges(text, query))
            text.substring(s, e),
        ];

    test('kesme işaretleri vurguyu kaydırmaz', () {
      expect(
        highlighted(
          "O'nu inkâr edenlerin ilki olmayın; âyetlerimi birkaç paraya satmayın.",
          'para',
        ),
        ['para'],
      );
      expect(
        highlighted("Allah'a verdikleri sözü az bir paraya değişenler", 'para'),
        ['para'],
      );
    });

    test('birden çok kesme işaretinden sonra da doğru yeri bulur', () {
      expect(
        highlighted("Allah'ın, O'nun ve Rabb'in ʿadâleti", 'adalet'),
        ['adâlet'],
      );
    });

    test('şapkalı harfle biten eşleşmede harfi tamamen kapsar', () {
      expect(highlighted("O'na îmân edin", 'iman'), ['îmân']);
    });

    test('Türkçe büyük harfler ham metinle hizalı kalır', () {
      expect(highlighted("İSRAİL'in IŞIĞI", 'ışığı'), ['IŞIĞI']);
    });

    test('eşleşme yoksa boş döner', () {
      expect(SearchNormalizer.matchRanges('selam', 'melek'), isEmpty);
    });
  });
}
