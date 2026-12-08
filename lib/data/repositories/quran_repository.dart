import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../db/search_normalizer.dart';
import '../models/ayah.dart';
import '../models/surah.dart';

/// Sure ve ayet metnine erişim. Salt okunur — bu veriler kullanıcı tarafından
/// değiştirilmez.
class QuranRepository {
  QuranRepository(this._db);
  final AppDatabase _db;

  /// Tüm sureleri künyeleriyle döndürür.
  ///
  /// [byRevelation] true ise iniş sırasına, değilse mushaf sırasına göre
  /// sıralanır. Uygulamanın varsayılanı iniş sırasıdır.
  Future<List<Surah>> surahs({required bool byRevelation}) async {
    final db = await _db.database;
    final rows = await db.query(
      'surahs',
      orderBy: byRevelation ? 'revelation_order ASC' : 'number ASC',
    );
    return rows.map(Surah.fromMap).toList();
  }

  Future<Surah?> surah(int number) async {
    final db = await _db.database;
    final rows = await db.query(
      'surahs',
      where: 'number = ?',
      whereArgs: [number],
      limit: 1,
    );
    return rows.isEmpty ? null : Surah.fromMap(rows.first);
  }

  /// Okuma akışında bir sonraki sureyi döndürür.
  ///
  /// Sıralama kullanıcının aktif tercihini izler: iniş sırası açıkken
  /// kronolojik olarak sonraki sure, mushaf sırasındayken bir sonraki mushaf
  /// numarası gelir. Son surede null döner.
  Future<Surah?> nextSurah(
    int currentNumber, {
    required bool byRevelation,
  }) async {
    final db = await _db.database;
    final orderColumn = byRevelation ? 'revelation_order' : 'number';

    // Mevcut surenin sıra değerini bul, ondan büyük ilk sureyi getir.
    final rows = await db.rawQuery(
      '''
      SELECT * FROM surahs
      WHERE $orderColumn > (
        SELECT $orderColumn FROM surahs WHERE number = ?
      )
      ORDER BY $orderColumn ASC
      LIMIT 1
      ''',
      [currentNumber],
    );

    return rows.isEmpty ? null : Surah.fromMap(rows.first);
  }

  /// Okuma akışında bir önceki sureyi döndürür.
  ///
  /// [nextSurah] ile aynı mantığın ters yönü: sıralama yine kullanıcının
  /// aktif tercihini izler. İlk surede null döner.
  Future<Surah?> previousSurah(
    int currentNumber, {
    required bool byRevelation,
  }) async {
    final db = await _db.database;
    final orderColumn = byRevelation ? 'revelation_order' : 'number';

    // Mevcut surenin sıra değerinden küçük olanların en büyüğü: sıralamada
    // hemen öncesi.
    final rows = await db.rawQuery(
      '''
      SELECT * FROM surahs
      WHERE $orderColumn < (
        SELECT $orderColumn FROM surahs WHERE number = ?
      )
      ORDER BY $orderColumn DESC
      LIMIT 1
      ''',
      [currentNumber],
    );

    return rows.isEmpty ? null : Surah.fromMap(rows.first);
  }

  /// Bir surenin tüm ayetlerini sırayla döndürür.
  Future<List<Ayah>> ayahsOfSurah(int surahNumber) async {
    final db = await _db.database;
    final rows = await db.query(
      'ayahs',
      where: 'surah_number = ?',
      whereArgs: [surahNumber],
      orderBy: 'ayah_number ASC',
    );
    return rows.map(Ayah.fromMap).toList();
  }

  /// Plan bölmesi için hafif ayet dizini: kimlik, sure ve ayet numarası.
  ///
  /// Ayetlerin tam metnini çekmeden sıralama kurmak gerekir; plan ekranı
  /// yalnızca aralık etiketi ve gidilecek konumla ilgilenir. 6179 satırın
  /// metniyle birlikte yüklenmesi gereksiz bellek ve süre maliyeti olurdu.
  Future<List<({int id, int surahNumber, int ayahNumber})>> ayahIndex() async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT id, surah_number, ayah_number
      FROM ayahs
      ORDER BY id ASC
      ''');

    return [
      for (final r in rows)
        (
          id: r['id']! as int,
          surahNumber: r['surah_number']! as int,
          ayahNumber: r['ayah_number']! as int,
        ),
    ];
  }

  Future<Ayah?> ayahById(int id) async {
    final db = await _db.database;
    final rows = await db.query(
      'ayahs',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Ayah.fromMap(rows.first);
  }

  /// Verilen kimliklerdeki ayetleri tek sorguda çeker.
  ///
  /// Yer imi listesi ve okuma planı ekranları çok sayıda ayeti birden ister;
  /// tek tek sorgulamak N+1 problemine yol açardı.
  Future<List<Ayah>> ayahsByIds(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final db = await _db.database;
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT * FROM ayahs WHERE id IN ($placeholders) ORDER BY id ASC',
      ids,
    );
    return rows.map(Ayah.fromMap).toList();
  }

  /// Bir ayet aralığını döndürür — okuma planı günlerinde kullanılır.
  Future<List<Ayah>> ayahRange(int startId, int endId) async {
    final db = await _db.database;
    final rows = await db.query(
      'ayahs',
      where: 'id BETWEEN ? AND ?',
      whereArgs: [startId, endId],
      orderBy: 'id ASC',
    );
    return rows.map(Ayah.fromMap).toList();
  }

  /// Meal metninde tam metin araması yapar.
  ///
  /// FTS5 sanal tablosu kullanılır; 6236 ayet üzerinde sonuç anında döner.
  /// [limit] arayüzün bir seferde göstereceğinden fazlasını çekmemek için.
  /// [languageCode] hangi dilin dizininde aranacağını belirler; kullanıcı
  /// arayüzü İngilizceyken Türkçe metinde sonuç çıkması kafa karıştırırdı.
  Future<List<SearchHit>> search(
    String query, {
    String languageCode = 'tr',
    int limit = 60,
  }) async {
    final ftsQuery = SearchNormalizer.toFtsQuery(query);
    if (ftsQuery == null) return const [];

    final db = await _db.database;
    final isEnglish = languageCode == 'en';
    final ftsTable = isEnglish ? 'ayahs_fts_en' : 'ayahs_fts';
    final nameColumn = isEnglish ? 'COALESCE(s.name_en, s.name)' : 's.name';

    // FTS tablosunun rowid'si ayet kimliğiyle aynı; doğrudan JOIN edilir.
    // bm25() alaka sıralaması verir — daha küçük değer daha alakalı.
    final rows = await db.rawQuery(
      '''
      SELECT a.*, $nameColumn AS surah_name
      FROM $ftsTable f
      JOIN ayahs  a ON a.id = f.rowid
      JOIN surahs s ON s.number = a.surah_number
      WHERE $ftsTable MATCH ?
      ORDER BY bm25($ftsTable), a.id
      LIMIT ?
      ''',
      [ftsQuery, limit],
    );

    return rows
        .map(
          (r) => SearchHit(
            ayah: Ayah.fromMap(r),
            surahName: r['surah_name']! as String,
          ),
        )
        .toList();
  }

  /// Konu terimlerinden herhangi biri geçen ayetleri arar.
  ///
  /// [search] kullanıcının kelimelerini AND ile bağlar; burada terimler
  /// alternatiftir ve OR ile bağlanır. Asistanın konu sözlüğü böyle çalışır:
  /// "sabr", "sabred", "katlan" terimlerinden biri geçen ayet sabır
  /// konusundadır, üçü birden geçmesi beklenmez.
  Future<List<SearchHit>> searchAny(
    Iterable<String> terms, {
    String languageCode = 'tr',
    int limit = 60,
  }) async {
    final ftsQuery = SearchNormalizer.toFtsOrQuery(terms);
    if (ftsQuery == null) return const [];

    final db = await _db.database;
    final isEnglish = languageCode == 'en';
    final ftsTable = isEnglish ? 'ayahs_fts_en' : 'ayahs_fts';
    final nameColumn = isEnglish ? 'COALESCE(s.name_en, s.name)' : 's.name';

    final rows = await db.rawQuery(
      '''
      SELECT a.*, $nameColumn AS surah_name
      FROM $ftsTable f
      JOIN ayahs  a ON a.id = f.rowid
      JOIN surahs s ON s.number = a.surah_number
      WHERE $ftsTable MATCH ?
      ORDER BY bm25($ftsTable), a.id
      LIMIT ?
      ''',
      [ftsQuery, limit],
    );

    return rows
        .map(
          (r) => SearchHit(
            ayah: Ayah.fromMap(r),
            surahName: r['surah_name']! as String,
          ),
        )
        .toList();
  }

  /// Günün ayeti.
  ///
  /// Tarihten türetilen sabit bir tohumla seçilir: aynı gün içinde uygulama
  /// kaç kez açılırsa açılsın aynı ayet gösterilir, ertesi gün değişir.
  /// Rastgele seçim yerine bu yöntem tercih edildi çünkü kullanıcı gün içinde
  /// gördüğü ayete geri dönebilmeli.
  Future<Ayah?> ayahOfTheDay(DateTime date) async {
    final db = await _db.database;

    final total = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM ayahs'),
    );
    if (total == null || total == 0) return null;

    final offset = dailyAyahOffset(dayNumberOf(date), total);
    final rows = await db.query('ayahs', limit: 1, offset: offset);
    return rows.isEmpty ? null : Ayah.fromMap(rows.first);
  }

  /// [date] gününden başlayarak art arda [count] günün ayeti.
  ///
  /// Ana ekran aracı için: araç veritabanına erişemez, gösterebileceği her
  /// şeyin önceden yazılmış olması gerekir. Önceden yalnızca bugünün ayeti
  /// yazılıyordu ve gece yarısı geçince araç "Uygulamayı açın" durumuna
  /// düşüyordu; artık önümüzdeki günlerin ayetleri de kendi gün
  /// numaralarıyla yazılır, araç her gün kendi gününü bulup gösterir.
  ///
  /// Her öğe, o günün [ayahOfTheDay] sonucuyla birebir aynıdır: uygulama
  /// ile araç aynı gün farklı ayet göstermemeli.
  ///
  /// Günler takvimden ilerletilir (`DateTime(y, m, d + i)`), gün numarasına
  /// 1 eklenerek değil: yaz saatine geçilen yerlerde (ör. Londra) yerel gün
  /// başının epoch gün numarası bir atlayabiliyor; numaraya ekleme yapmak o
  /// günlerde uygulamadan farklı bir ayet seçtirirdi.
  Future<List<DailyAyah>> dailyAyahsFrom(
    DateTime date, {
    required int count,
  }) async {
    if (count <= 0) return const [];

    final db = await _db.database;

    final total = Sqflite.firstIntValue(
      await db.rawQuery('SELECT COUNT(*) FROM ayahs'),
    );
    if (total == null || total == 0) return const [];

    final result = <DailyAyah>[];
    for (var step = 0; step < count; step++) {
      final day = DateTime(date.year, date.month, date.day + step);
      final dayNumber = dayNumberOf(day);
      final offset = dailyAyahOffset(dayNumber, total);
      final rows = await db.query('ayahs', limit: 1, offset: offset);
      if (rows.isEmpty) continue;
      result.add(
        DailyAyah(dayNumber: dayNumber, ayah: Ayah.fromMap(rows.first)),
      );
    }
    return result;
  }

  /// Bir tarihin epoch gün sayısı: yerel gün başı, gün uzunluğuna bölünür.
  ///
  /// Araçlar (Kotlin/Swift) aynı hesabı yapıp kendi günlerini bulur; hesap
  /// değişirse native taraf da değişmeli.
  static int dayNumberOf(DateTime date) =>
      DateTime(date.year, date.month, date.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// Gün numarasından ayet sırasına.
  ///
  /// Gün sayısını doğrusal olmayan bir çarpanla dağıtır; ardışık günlerde
  /// komşu ayetlerin gelmesini engeller.
  @visibleForTesting
  static int dailyAyahOffset(int dayNumber, int total) =>
      (dayNumber * 2654435761) % total;

  /// Toplam ayet sayısı — ilerleme yüzdeleri için.
  Future<int> totalAyahCount() async {
    final db = await _db.database;
    return Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM ayahs'),
        ) ??
        0;
  }
}

/// Arama sonucu: ayet ve ait olduğu surenin adı.
class SearchHit {
  const SearchHit({required this.ayah, required this.surahName});
  final Ayah ayah;
  final String surahName;
}

/// Belirli bir günün ayeti ve o günün epoch gün numarası.
class DailyAyah {
  const DailyAyah({required this.dayNumber, required this.ayah});
  final int dayNumber;
  final Ayah ayah;
}
