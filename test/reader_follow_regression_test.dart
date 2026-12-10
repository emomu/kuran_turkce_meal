import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/core/providers/app_providers.dart';
import 'package:kuran_turkce_meal/core/providers/preferences_provider.dart';
import 'package:kuran_turkce_meal/core/theme/app_theme.dart';
import 'package:kuran_turkce_meal/data/db/app_database.dart';
import 'package:kuran_turkce_meal/data/models/ayah.dart';
import 'package:kuran_turkce_meal/data/models/surah.dart';
import 'package:kuran_turkce_meal/features/audio/providers/audio_provider.dart';
import 'package:kuran_turkce_meal/features/reader/providers/reader_provider.dart';
import 'package:kuran_turkce_meal/features/reader/view/reader_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/localized_app.dart';

class _FakeAudio extends StateNotifier<AudioState> implements AudioNotifier {
  _FakeAudio()
    : super(
        const AudioState(
          surahNumber: 96,
          currentAyahNumber: 1,
          isPlaying: true,
        ),
      );
  final pos = StreamController<Duration>.broadcast();
  @override
  Stream<Duration> get positionStream => pos.stream;
  void ayah(int n) => state = AudioState(
    surahNumber: 96,
    currentAyahNumber: n,
    isPlaying: true,
  );
  @override
  void dispose() {
    pos.close();
    super.dispose();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Ses çalarken okuma ekranına dönüp tilavet takibinin listeyi kaydırması.
///
/// Gerçek kullanıcı akışı: sure dinlenirken ekrandan çıkılır, ayarlardan
/// kelime vurgusu değiştirilir, sureye geri dönülür. Takip her yeni ayette
/// listeyi kaydırdığında ilk ayetin tur anahtarı iki listede birden
/// görünüyor, "Multiple widgets used the same GlobalKey" hatası ekranı
/// kırmızıya boyuyordu.
void main() async {
  await TestApp.ensureInitialized();
  setUp(TestApp.reset);
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  AppDatabase.factoryOverride = databaseFactoryFfi;
  AppDatabase.pathOverride = Directory.systemTemp
      .createTempSync('reader_follow_db_')
      .path;

  const surah = Surah(
    number: 96,
    name: 'Alak',
    meaning: 'x',
    revelationOrder: 1,
    revelationPlace: RevelationPlace.mekke,
    ayahCount: 19,
  );
  final ayahs = [
    for (var i = 1; i <= 19; i++)
      Ayah(
        id: i,
        surahNumber: 96,
        ayahNumber: i,
        translation: 'meal $i ' * 20,
        arabic: 'اقْرَاْ بِاسْمِ رَبِّكَ الَّذ۪ي خَلَقَۚ',
      ),
  ];

  testWidgets('tur görüldükten sonra takip kaydırması anahtar çakıştırmaz', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'tour_seen_reader': true});
    final prefs = await SharedPreferences.getInstance();
    final audio = _FakeAudio();
    final show = ValueNotifier(true);
    late WidgetRef outerRef;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            readerDataProvider(96).overrideWith(
              (ref) async => ReaderData(surah: surah, ayahs: ayahs),
            ),
            nextSurahProvider(96).overrideWith((ref) async => null),
            previousSurahProvider(96).overrideWith((ref) async => null),
            audioProvider.overrideWith((ref) => audio),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              outerRef = ref;
              return TestApp.wrap(
                ValueListenableBuilder<bool>(
                  valueListenable: show,
                  builder: (_, s, _) => s
                      ? const ReaderScreen(surahNumber: 96)
                      : const SizedBox(),
                ),
                theme: AppTheme.light,
              );
            },
          ),
        ),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    });
    await tester.pumpAndSettle();
    audio.ayah(2);
    await tester.pumpAndSettle();
    show.value = false;
    await tester.pumpAndSettle();
    outerRef.read(preferencesProvider.notifier).setHighlightWords(false);
    await tester.pumpAndSettle();
    show.value = true;
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pump();
    });
    await tester.pumpAndSettle();
    for (var n = 3; n <= 12; n++) {
      audio.ayah(n);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    outerRef.read(preferencesProvider.notifier).setHighlightWords(true);
    await tester.pumpAndSettle();
    audio.ayah(18);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
