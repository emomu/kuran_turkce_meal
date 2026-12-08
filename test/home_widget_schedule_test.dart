@TestOn('mac-os')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/core/widgets_bridge/home_widget_data.dart';
import 'package:kuran_turkce_meal/core/widgets_bridge/home_widget_keys.dart';
import 'package:kuran_turkce_meal/core/widgets_bridge/home_widget_sync.dart';
import 'package:kuran_turkce_meal/data/db/app_database.dart';
import 'package:kuran_turkce_meal/data/models/ayah.dart';
import 'package:kuran_turkce_meal/data/repositories/quran_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Günün ayeti aracının gün dönümü davranışı.
///
/// Hata: uygulama araca yalnızca bugünün ayetini yazıyordu. Gece yarısı
/// geçince araç kendi gününü hesaplıyor, yazılı veriyi bayat buluyor ve
/// "Uygulamayı açın" diyordu — kullanıcı uygulamayı her gün açmadıkça araç
/// işe yaramıyordu.
///
/// Düzeltme: uygulama önümüzdeki günlerin ayetlerini, her birini kendi gün
/// numarasıyla yazar; araç (Kotlin/Swift) o günün kaydını bulur. Native
/// taraf burada çalıştırılamadığı için seçim kuralları
/// `DailyAyahWidgetData.resolveForDay` içinde Dart'ta da tutulur ve
/// sözleşme bu testlerle sabitlenir.
void main() {
  // Testlerde "bugün" sabit: saat dilimi ve test saatinden bağımsız olsun.
  final writtenOn = DateTime(2026, 12, 8, 21, 30);
  final today = DailyAyahWidgetData.dayNumberOf(writtenOn);

  /// Uygulamanın [writtenOn] gününde yazdığı 30 günlük takvim.
  List<DailyAyahWidgetData> schedule({int days = 30, int startOffset = 0}) => [
    for (var i = 0; i < days; i++)
      DailyAyahWidgetData(
        text: 'ayet ${i + startOffset}',
        reference: 'Sure ${i + startOffset}',
        route: '/sure/1?ayet=${i + startOffset + 1}',
        dayNumber: DailyAyahWidgetData.dayNumberOf(
          DateTime(
            writtenOn.year,
            writtenOn.month,
            writtenOn.day + i + startOffset,
          ),
        ),
      ),
  ];

  /// Ortak depoya yazılan harita — araçların okuduğu şey.
  Map<String, Object?> stored(List<DailyAyahWidgetData> pool) =>
      HomeWidgetPayload(
        languageCode: 'tr',
        dailyAyah: pool.isEmpty ? null : pool.first,
        dailyAyahPool: pool,
      ).toMap();

  group('gün dönümü — asıl hata', () {
    test('ertesi gün uygulama açılmadan yarının ayeti gösterilir', () {
      final map = stored(schedule());

      final tomorrow = DailyAyahWidgetData.resolveForDay(map, today + 1);

      expect(tomorrow, isNotNull, reason: 'araç "Uygulamayı açın" derdi');
      expect(tomorrow!.text, 'ayet 1');
      expect(tomorrow.route, '/sure/1?ayet=2');
    });

    test('takvimin her günü kendi ayetini gösterir', () {
      final map = stored(schedule());

      for (var k = 0; k < HomeWidgetKeys.dailyAyahPoolSize; k++) {
        final entry = DailyAyahWidgetData.resolveForDay(map, today + k);
        expect(entry?.text, 'ayet $k', reason: '$k. gün');
        expect(entry?.reference, 'Sure $k');
      }
    });

    test('takvim bittiğinde araç uygulamayı açmayı ister', () {
      final map = stored(schedule());

      expect(
        DailyAyahWidgetData.resolveForDay(
          map,
          today + HomeWidgetKeys.dailyAyahPoolSize,
        ),
        isNull,
      );
    });

    test('geçmiş bir gün için ayet uydurulmaz', () {
      // Saat geri alınırsa ya da saat dilimi değişirse araç dünün ayetini
      // "bugün" diye göstermemeli.
      final map = stored(schedule());

      expect(DailyAyahWidgetData.resolveForDay(map, today - 1), isNull);
    });

    test('takvim en az bir ay sürer', () {
      // Kullanıcı uygulamayı birkaç hafta açmasa da araç çalışmaya devam
      // etmeli. Bu sınır düşürülürse hata farklı bir biçimde geri gelir.
      expect(HomeWidgetKeys.dailyAyahPoolSize, greaterThanOrEqualTo(30));
    });

    test('ay ve yıl dönümünde gün numaraları ardışık ve tekil', () {
      final start = DateTime(2026, 12, 20);
      final numbers = [
        for (var i = 0; i < 45; i++)
          DailyAyahWidgetData.dayNumberOf(
            DateTime(start.year, start.month, start.day + i),
          ),
      ];

      expect(numbers.toSet().length, numbers.length, reason: 'tekrar eden gün');
      for (var i = 1; i < numbers.length; i++) {
        expect(numbers[i], greaterThan(numbers[i - 1]));
      }
    });

    test('artık yılda 29 Şubat da kendi gününü alır', () {
      final feb28 = DailyAyahWidgetData.dayNumberOf(DateTime(2028, 2, 28));
      final feb29 = DailyAyahWidgetData.dayNumberOf(DateTime(2028, 2, 29));
      final mar1 = DailyAyahWidgetData.dayNumberOf(DateTime(2028, 3, 1));

      expect([feb29 - feb28, mar1 - feb29], [1, 1]);
    });
  });

  group('yenile düğmesi', () {
    test('kayma sıfırken günün ayeti gösterilir', () {
      final map = stored(schedule());

      expect(DailyAyahWidgetData.resolveForDay(map, today + 3)?.text, 'ayet 3');
    });

    test('bugünden ileri doğru dolaşır', () {
      final map = stored(schedule());

      final seen = [
        for (var offset = 0; offset < 4; offset++)
          DailyAyahWidgetData.resolveForDay(
            map,
            today + 5,
            refreshOffset: offset,
          )!.text,
      ];

      expect(seen, ['ayet 5', 'ayet 6', 'ayet 7', 'ayet 8']);
    });

    test('takvimin sonunda bugüne sarar, geçmişe gitmez', () {
      final map = stored(schedule());
      final day = today + 27; // Kalan: 27, 28, 29.

      final seen = [
        for (var offset = 0; offset < 5; offset++)
          DailyAyahWidgetData.resolveForDay(
            map,
            day,
            refreshOffset: offset,
          )!.text,
      ];

      expect(seen, ['ayet 27', 'ayet 28', 'ayet 29', 'ayet 27', 'ayet 28']);
    });
  });

  group('depo sözleşmesi', () {
    test('her takvim yuvası kendi gün numarasıyla yazılır', () {
      final pool = schedule();
      final map = stored(pool);

      expect(map[HomeWidgetKeys.dailyAyahPoolCount], pool.length);
      for (var i = 0; i < pool.length; i++) {
        expect(map[HomeWidgetKeys.dailyAyahPoolDay(i)], today + i);
        expect(map[HomeWidgetKeys.dailyAyahPoolText(i)], 'ayet $i');
        expect(map[HomeWidgetKeys.dailyAyahPoolReference(i)], 'Sure $i');
        expect(
          map[HomeWidgetKeys.dailyAyahPoolRoute(i)],
          '/sure/1?ayet=${i + 1}',
        );
      }
    });

    test('takvim kısaldığında artan günler temizlenir', () {
      // Eski eşitlemeden kalan bir gün kaydı durursa araç o gün yanlış
      // (eski dilde ya da silinmiş içerikle) ayet gösterirdi.
      final map = stored(schedule(days: 3));

      for (var i = 3; i < HomeWidgetKeys.dailyAyahPoolSize; i++) {
        expect(map.containsKey(HomeWidgetKeys.dailyAyahPoolDay(i)), isTrue);
        expect(map[HomeWidgetKeys.dailyAyahPoolDay(i)], isNull, reason: '$i');
        expect(map[HomeWidgetKeys.dailyAyahPoolText(i)], isNull, reason: '$i');
      }
      expect(DailyAyahWidgetData.resolveForDay(map, today + 3), isNull);
    });

    test('anahtar adları native tarafla aynı', () {
      // Kotlin: WidgetKeys.poolDay, Swift: WidgetKeys.poolDay. Ad değişirse
      // native derlenmeye devam eder, araç yalnızca boş kalır.
      expect(HomeWidgetKeys.dailyAyahPoolDay(4), 'daily_ayah_pool_4_day');
      expect(HomeWidgetKeys.dailyAyahPoolText(4), 'daily_ayah_pool_4_text');
      expect(HomeWidgetKeys.dailyAyahPoolReference(4), 'daily_ayah_pool_4_ref');
      expect(HomeWidgetKeys.dailyAyahPoolRoute(4), 'daily_ayah_pool_4_route');
      expect(HomeWidgetKeys.dailyAyahPoolCount, 'daily_ayah_pool_count');
      expect(HomeWidgetKeys.dailyAyahDayNumber, 'daily_ayah_day');
    });

    test('içerik yokken araç boş durumdadır', () {
      final map = const HomeWidgetPayload(languageCode: 'tr').toMap();

      expect(DailyAyahWidgetData.resolveForDay(map, today), isNull);
      expect(map[HomeWidgetKeys.dailyAyahPoolCount], 0);
    });

    test('takvimi olmayan eski veri bugüne aitse gösterilir', () {
      // Eski sürümden güncelleyen kullanıcı uygulamayı açana kadar depoda
      // yalnızca tekil kayıt durur.
      final legacy = <String, Object?>{
        HomeWidgetKeys.dailyAyahText: 'eski',
        HomeWidgetKeys.dailyAyahReference: 'Bakara 1',
        HomeWidgetKeys.dailyAyahRoute: '/sure/2?ayet=1',
        HomeWidgetKeys.dailyAyahDayNumber: today,
      };

      expect(DailyAyahWidgetData.resolveForDay(legacy, today)?.text, 'eski');
      expect(DailyAyahWidgetData.resolveForDay(legacy, today + 1), isNull);
    });

    test("iOS'un boş değer için yazdığı boş metin ayet sayılmaz", () {
      // iOS'ta null yerine '' yazılıyor (bkz. HomeWidgetService._storable).
      final map = stored(schedule(days: 2))
        ..[HomeWidgetKeys.dailyAyahPoolText(1)] = '';

      expect(DailyAyahWidgetData.resolveForDay(map, today + 1), isNull);
    });
  });

  group('Arapça metin', () {
    test('takvimdeki her günün Arapçası yazılır ve okunur', () {
      final pool = [
        for (var i = 0; i < 3; i++)
          DailyAyahWidgetData(
            text: 'meal $i',
            reference: 'Sure $i',
            route: '/sure/1?ayet=${i + 1}',
            dayNumber: today + i,
            arabic: 'عربي $i',
          ),
      ];
      final map = stored(pool);

      expect(map[HomeWidgetKeys.dailyAyahArabic], 'عربي 0');
      expect(map[HomeWidgetKeys.dailyAyahPoolArabic(2)], 'عربي 2');
      expect(
        DailyAyahWidgetData.resolveForDay(map, today + 2)?.arabic,
        'عربي 2',
      );
    });

    test('Arapçası olmayan içerikte araç yalnızca meali gösterir', () {
      final map = stored(schedule(days: 2));

      final entry = DailyAyahWidgetData.resolveForDay(map, today + 1);
      expect(entry?.text, 'ayet 1');
      expect(entry?.arabic, isNull);
    });

    test("iOS'un boş değer için yazdığı '' Arapça sayılmaz", () {
      final map = stored(schedule(days: 1))
        ..[HomeWidgetKeys.dailyAyahPoolArabic(0)] = '';

      expect(DailyAyahWidgetData.resolveForDay(map, today)?.arabic, isNull);
    });

    test('takvim kısalınca eski Arapça yuvaları temizlenir', () {
      final map = stored(schedule(days: 1));
      for (var i = 1; i < HomeWidgetKeys.dailyAyahPoolSize; i++) {
        expect(map.containsKey(HomeWidgetKeys.dailyAyahPoolArabic(i)), isTrue);
        expect(map[HomeWidgetKeys.dailyAyahPoolArabic(i)], isNull);
      }
    });

    test('anahtar adı native tarafla aynı', () {
      expect(HomeWidgetKeys.dailyAyahPoolArabic(7), 'daily_ayah_pool_7_arabic');
      expect(HomeWidgetKeys.dailyAyahArabic, 'daily_ayah_arabic');
    });
  });

  group('takvimin kurulması', () {
    Ayah ayah(int surah, int number, {String? en}) => Ayah(
      id: surah * 1000 + number,
      surahNumber: surah,
      ayahNumber: number,
      translation: 'meal $surah:$number',
      translationEn: en,
      arabic: 'arabic $surah:$number',
    );

    test('gün numaraları ve künyeler korunur', () async {
      final pool = await buildDailyAyahPool(
        days: [
          DailyAyah(dayNumber: today, ayah: ayah(2, 255)),
          DailyAyah(dayNumber: today + 1, ayah: ayah(1, 1)),
        ],
        surahName: (n) async => n == 2 ? 'Bakara' : 'Fâtiha',
        languageCode: 'tr',
      );

      expect(pool.map((e) => e.dayNumber), [today, today + 1]);
      expect(pool.map((e) => e.reference), ['Bakara 255', 'Fâtiha 1']);
      expect(pool.first.route, '/sure/2?ayet=255');
      expect(pool.first.text, 'meal 2:255');
      expect(pool.first.arabic, 'arabic 2:255');
    });

    test('İngilizce seçiliyse İngilizce meal yazılır', () async {
      final pool = await buildDailyAyahPool(
        days: [
          DailyAyah(
            dayNumber: today,
            ayah: ayah(1, 1, en: 'In the name'),
          ),
        ],
        surahName: (_) async => 'Al-Fatiha',
        languageCode: 'en',
      );

      expect(pool.single.text, 'In the name');
      expect(pool.single.reference, 'Al-Fatiha 1');
    });

    test('sure adı bulunamayan gün atlanır, diğer günler kaymaz', () async {
      // Atlanan gün kendi numarasıyla birlikte düşmeli; sonraki günlerin
      // numarası bir öne kayarsa araç her gün dünün ayetini gösterirdi.
      final pool = await buildDailyAyahPool(
        days: [
          DailyAyah(dayNumber: today, ayah: ayah(1, 1)),
          DailyAyah(dayNumber: today + 1, ayah: ayah(99, 1)),
          DailyAyah(dayNumber: today + 2, ayah: ayah(1, 2)),
        ],
        surahName: (n) async => n == 99 ? null : 'Fâtiha',
        languageCode: 'tr',
      );

      expect(pool.map((e) => e.dayNumber), [today, today + 2]);
      final map = stored(pool);
      expect(DailyAyahWidgetData.resolveForDay(map, today + 1), isNull);
      expect(
        DailyAyahWidgetData.resolveForDay(map, today + 2)?.text,
        'meal 1:2',
      );
    });

    test('aynı surenin adı bir kez sorulur', () async {
      var calls = 0;
      await buildDailyAyahPool(
        days: [
          for (var i = 0; i < 5; i++)
            DailyAyah(dayNumber: today + i, ayah: ayah(2, i + 1)),
        ],
        surahName: (_) async {
          calls++;
          return 'Bakara';
        },
        languageCode: 'tr',
      );

      expect(calls, 1);
    });
  });

  group('veritabanı ile', () {
    sqfliteFfiInit();
    late Database db;
    late QuranRepository repo;

    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await db.execute('''
        CREATE TABLE ayahs (
          id INTEGER PRIMARY KEY,
          surah_number INTEGER NOT NULL,
          ayah_number INTEGER NOT NULL,
          translation TEXT NOT NULL
        )
      ''');
      final batch = db.batch();
      for (var id = 1; id <= 6236; id++) {
        batch.insert('ayahs', {
          'id': id,
          'surah_number': 1 + id ~/ 100,
          'ayah_number': 1 + id % 100,
          'translation': 'ayet $id',
        });
      }
      await batch.commit(noResult: true);
      repo = QuranRepository(_FakeAppDatabase(db));
    });

    tearDown(() => db.close());

    test('takvimin her günü o günün "günün ayeti" ile aynı', () async {
      // Uygulama ile araç aynı gün farklı ayet göstermemeli.
      final days = await repo.dailyAyahsFrom(writtenOn, count: 30);

      expect(days, hasLength(30));
      for (var i = 0; i < days.length; i++) {
        final date = DateTime(
          writtenOn.year,
          writtenOn.month,
          writtenOn.day + i,
        );
        final expected = await repo.ayahOfTheDay(date);
        expect(days[i].ayah.id, expected!.id, reason: '$i. gün');
        expect(days[i].dayNumber, DailyAyahWidgetData.dayNumberOf(date));
      }
    });

    test('ardışık günlerde ayet değişir', () async {
      final days = await repo.dailyAyahsFrom(writtenOn, count: 30);
      for (var i = 1; i < days.length; i++) {
        expect(days[i].ayah.id, isNot(days[i - 1].ayah.id));
      }
    });

    test('gün içinde saat fark etmez', () async {
      final morning = await repo.ayahOfTheDay(DateTime(2026, 12, 8, 0, 1));
      final night = await repo.ayahOfTheDay(DateTime(2026, 12, 8, 23, 59));
      expect(morning!.id, night!.id);
    });

    test('boş veritabanında takvim boş', () async {
      await db.delete('ayahs');
      expect(await repo.dailyAyahsFrom(writtenOn, count: 30), isEmpty);
      expect(await repo.ayahOfTheDay(writtenOn), isNull);
    });

    test('sıfır gün istenirse veritabanına gidilmez', () async {
      expect(await repo.dailyAyahsFrom(writtenOn, count: 0), isEmpty);
    });
  });

  group('gün hesabı', () {
    test('araç ve depo aynı gün numarasını kullanır', () {
      final date = DateTime(2026, 3, 30, 15);
      expect(
        DailyAyahWidgetData.dayNumberOf(date),
        QuranRepository.dayNumberOf(date),
      );
    });

    test('ayet sırası her zaman geçerli aralıkta', () {
      for (var day = 20000; day < 20400; day++) {
        final offset = QuranRepository.dailyAyahOffset(day, 6236);
        expect(offset, inInclusiveRange(0, 6235));
      }
    });
  });
}

/// Testte gerçek dosya yerine bellek içi veritabanı veren sahte.
class _FakeAppDatabase implements AppDatabase {
  _FakeAppDatabase(this._db);
  final Database _db;

  @override
  Future<Database> get database async => _db;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
