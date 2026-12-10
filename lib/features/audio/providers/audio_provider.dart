import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../../core/providers/app_providers.dart';
import '../../../data/models/ayah.dart';
import '../../../data/models/reciter.dart';
import '../../../data/models/surah.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../core/providers/preferences_provider.dart';
import '../data/media_artwork.dart';

/// Tilavet oynatıcısının durumu.
///
/// Arayüzün ihtiyaç duyduğu her şey tek nesnede toplanır: hangi sure çalıyor,
/// hangi ayette, çalıyor mu duraklamış mı. Okuma ekranı bunu izleyip çalan
/// ayeti vurgular ve listeyi ona kaydırır.
class AudioState {
  const AudioState({
    this.surahNumber,
    this.currentAyahNumber,
    this.isPlaying = false,
    this.isLoading = false,
    this.speed = 1.0,
    this.errorMessage,
    this.isBismillah = false,
  });

  /// Çalınan ayetin suresi. Ses kapalıyken null.
  ///
  /// Kuyruğun tamamının suresi değil, o an duyulan ayetinki: plan gününde
  /// kuyruk birden çok sureye yayılır ve çalarken sure değişir.
  final int? surahNumber;

  /// Çalınan ayetin sure içindeki numarası.
  ///
  /// Birleşik meal bloklarında bu, o an duyulan ayettir — bloğun ilki
  /// olmayabilir. Vurgulama bloğun tamamını kapsar, bkz. [AudioState.isBlockActive].
  final int? currentAyahNumber;

  final bool isPlaying;

  /// Kuyruk hazırlanıyor ya da ilk ayet tamponlanıyor.
  final bool isLoading;

  final double speed;

  final String? errorMessage;

  /// Sure başındaki besmele çalıyor.
  ///
  /// Bu sırada [currentAyahNumber] surenin 1. ayetini gösterir (ekran oraya
  /// kayar) ama kelime vurgusu yapılmaz: duyulan ses o ayetin değildir.
  final bool isBismillah;

  /// Ses şu an bu ekranda etkin mi — çubuk buna göre görünür.
  bool get isActive => surahNumber != null;

  /// Verilen ayet bloğu şu an çalıyor mu.
  ///
  /// Blok karşılaştırması numara eşitliğiyle yapılamaz: birleşik meallerde bir
  /// blok birden çok ayeti kapsar (örn. Alak 9-10) ve o blok çalarken duyulan
  /// ayet 9 ya da 10 olabilir. İkisinde de aynı blok vurgulanmalı, aksi halde
  /// vurgu bloğun ortasında kaybolurdu.
  bool isBlockActive(Ayah ayah, int forSurah) {
    final current = currentAyahNumber;
    if (current == null || surahNumber != forSurah) return false;
    return current >= ayah.ayahNumber && current <= ayah.endAyahNumber;
  }
}

/// Tilaveti çalar.
///
/// Ayet dosyaları ayrı ayrı indirilir ama tek bir kesintisiz akış gibi çalınır:
/// [ConcatenatingAudioSource] sıradaki ayeti önceden tamponlar, aradaki geçiş
/// duyulmaz. Dosyaların ayrı olması sayesinde de metin ile ses tam senkron
/// kalır — tek dosya olsaydı hangi saniyede hangi ayetin okunduğunu bilmek
/// için ayrı bir zaman damgası verisi gerekirdi.
class AudioNotifier extends StateNotifier<AudioState> {
  AudioNotifier(this._ref) : super(const AudioState()) {
    _attachPlayer();
  }

  final Ref _ref;
  final AudioPlayer _player = AudioPlayer();

  StreamSubscription<int?>? _indexSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _fadeSub;

  /// En son uygulanan ses seviyesi; aynı değeri tekrar tekrar platforma
  /// göndermemek için.
  double _volume = 1;

  /// Ayet sonunda sesin sönme süresi.
  static const fadeOut = Duration(milliseconds: 200);

  /// Ayet başında sesin açılma süresi.
  static const fadeIn = Duration(milliseconds: 100);

  /// Ayet içindeki konuma göre ses seviyesi (0–1).
  ///
  /// Ayet dosyaları kesintisiz bir kayıttan ayet sınırlarında kesilmiştir.
  /// Yankısı bol kayıtlarda (özellikle Alafasy) uzatmanın kuyruğu dosyanın
  /// sonunda yarıda kalır, sonraki dosyanın başında da önceki ayetten kalan
  /// yankı duyulur. Sınırlarda sesi kısa bir süre kısıp açmak bu sert kesilmeyi
  /// yumuşak bir sönmeye çevirir. Sessizlikle biten kayıtlarda fark duyulmaz.
  static double transitionVolume(Duration position, Duration? duration) {
    double ramp(Duration d, Duration length) =>
        (d.inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0);
    var volume = ramp(position, fadeIn);
    if (duration != null && duration > Duration.zero) {
      final remaining = ramp(duration - position, fadeOut);
      if (remaining < volume) volume = remaining;
    }
    return volume;
  }

  /// Kuyruktaki her öğenin sure ve ayet numarası.
  ///
  /// Kuyruk indeksi ayet numarasına eşit değildir: kuyruk seçilen ayetten
  /// başlayabilir ve plan gününde birden çok sureye yayılır. Eşleme burada
  /// tutulur.
  ///
  /// Sure başındaki besmele [_bismillahAyah] ile işaretlenir; böylece ayet
  /// aramaları (`indexWhere`) besmeleye hiç düşmez.
  List<({int surah, int ayah})> _queue = const [];

  static const _bismillahAyah = 0;

  bool _sessionConfigured = false;

  /// Çalma isteklerini ayırt eder.
  ///
  /// Kuyruk hazırlanması ayet sayısıyla orantılı sürer (her ayet için dosya
  /// yolu çözülür). Kullanıcı bu sırada başka bir şey başlatırsa eski istek
  /// tamamlanıp yeni kuyruğun üstüne yazabilirdi.
  int _playToken = 0;

  void _attachPlayer() {
    // Çalan öğe değiştikçe durum güncellenir; okuma ekranı bunu dinleyip
    // vurguyu ve kaydırmayı takip eder.
    _indexSub = _player.currentIndexStream.listen((index) {
      if (index == null || index >= _queue.length) return;
      final entry = _queue[index];
      final isBismillah = entry.ayah == _bismillahAyah;
      // Sure de güncellenir: plan gününde kuyruk sure sınırını aşarak akar ve
      // vurgu ancak doğru sureyle birlikte doğru ayete düşer.
      state = AudioState(
        surahNumber: entry.surah,
        currentAyahNumber: isBismillah ? 1 : entry.ayah,
        isPlaying: state.isPlaying,
        speed: state.speed,
        isBismillah: isBismillah,
      );
    });

    // Geçişleri yumuşatmak için konum sık örneklenir; ses yalnızca sınırlara
    // yakın pencerelerde değişir, aradaki sürede platforma çağrı gitmez.
    _fadeSub = _player
        .createPositionStream(
          minPeriod: const Duration(milliseconds: 20),
          maxPeriod: const Duration(milliseconds: 20),
        )
        .listen((position) {
          final volume = transitionVolume(position, _player.duration);
          if ((volume - _volume).abs() < 0.02 &&
              !(volume == 1 && _volume != 1) &&
              !(volume == 0 && _volume != 0)) {
            return;
          }
          _volume = volume;
          unawaited(_player.setVolume(volume));
        });

    _stateSub = _player.playerStateStream.listen((playerState) {
      // Sure bitti: ses durur ve çubuk kapanır. Sıradaki sureye kendiliğinden
      // geçilmez — kullanıcı okumaya devam etmek isteyip istemediğine kendisi
      // karar verir; sure sonu kartı zaten oradadır.
      if (playerState.processingState == ProcessingState.completed) {
        _finish();
        return;
      }

      final isLoading =
          playerState.processingState == ProcessingState.loading ||
          playerState.processingState == ProcessingState.buffering;

      state = AudioState(
        surahNumber: state.surahNumber,
        currentAyahNumber: state.currentAyahNumber,
        isPlaying: playerState.playing,
        isLoading: isLoading,
        speed: state.speed,
        isBismillah: state.isBismillah,
      );
    });
  }

  /// Ses oturumunu bir kez yapılandırır.
  ///
  /// Bu olmadan tilavet, telefon geldiğinde susmaz, kulaklık çıkarıldığında
  /// hoparlörden bağırmaya devam eder ve başka bir uygulama ses çaldığında
  /// üst üste binerdi. Konuşma kategorisi seçildi: tilavet müzik değil,
  /// dinlenerek takip edilen bir okumadır.
  Future<void> _ensureSession() async {
    if (_sessionConfigured) return;
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    _sessionConfigured = true;
  }

  /// Bir sureyi çalar.
  ///
  /// [fromAyah] verilirse kuyruk o ayetten başlar. Ses dosyalarının cihazda
  /// hazır olduğu varsayılır — çağıran taraf indirmeyi önceden tamamlar.
  Future<void> playSurah({
    required Surah surah,
    int? fromAyah,
    Duration startAt = Duration.zero,
    // Kilit ekranı ve bildirimde görünen sure adı arayüz dilinde olsun.
    // Sağlayıcının bağlamı yok; dili çağıran ekran verir.
    String languageCode = 'tr',
  }) {
    if (surah.ayahCount == 0) return Future.value();

    // Kuyruk blok listesi üzerinden değil ayet numaraları üzerinden kurulur:
    // birleşik meal bloklarında (örn. Alak 9-10) her ayetin ayrı bir ses
    // dosyası vardır ve ikisi de sırayla çalınmalıdır. Blok listesi
    // kullanılsaydı bloğun yalnızca ilk ayeti duyulur, kalanı atlanırdı.
    final start = fromAyah ?? 1;
    return playAyahs(
      startAt: startAt,
      entries: [
        for (var n = start; n <= surah.ayahCount; n++)
          (
            surah: surah.number,
            ayah: n,
            surahName: surah.nameFor(languageCode),
          ),
      ],
    );
  }

  /// Verilen ayetleri sırayla çalar.
  ///
  /// Kuyruk tek bir sureyle sınırlı değildir: plan günü birden çok sureye
  /// yayılabilir ve o gün baştan sona kesintisiz dinlenebilmelidir. Sure
  /// sınırı [ConcatenatingAudioSource] için bir anlam taşımaz; geçişler
  /// duyulmaz.
  ///
  /// [startAt] ilk ayetin içinde başlanacak an: kelimeye dokunarak başlatılan
  /// dinleme o kelimeden açılır.
  ///
  /// Kuyruktaki her surenin 1. ayetinden önce besmele çalınır (Fâtiha ve
  /// Tevbe hariç, bkz. [AudioRepository.opensWithBismillah]). Ortadan
  /// başlayan dinlemede 1. ayet kuyrukta olmadığı için besmele de yoktur.
  Future<void> playAyahs({
    required List<({int surah, int ayah, String surahName})> entries,
    Duration startAt = Duration.zero,
  }) async {
    if (entries.isEmpty) return;

    final reciter = Reciter.byId(_ref.read(preferencesProvider).reciterId);
    final repository = _ref.read(audioRepositoryProvider);
    final speed = _ref.read(preferencesProvider).playbackSpeed;

    final first = entries.first;
    state = AudioState(
      surahNumber: first.surah,
      currentAyahNumber: first.ayah,
      isLoading: true,
      speed: speed,
    );

    // Bu çalma isteğinin kimliği. Kuyruk hazırlanırken kullanıcı başka bir
    // şey başlatmış olabilir; o durumda bu istek sessizce bırakılır.
    final token = ++_playToken;

    try {
      await _ensureSession();
      final artUri = await MediaArtwork.uri();

      final queue = <({int surah, int ayah})>[];
      final sources = <AudioSource>[];

      // Kelimeden başlatılan dinleme ilk ayetin ortasına atlar; o zaman
      // önüne besmele konmaz.
      final needsBismillah = [
        for (final (i, e) in entries.indexed)
          e.ayah == 1 &&
              AudioRepository.opensWithBismillah(e.surah) &&
              !(i == 0 && startAt > Duration.zero),
      ];
      final bismillah = needsBismillah.contains(true)
          ? await repository.bismillahPath(reciter)
          : null;

      for (final (i, e) in entries.indexed) {
        if (bismillah != null && needsBismillah[i]) {
          queue.add((surah: e.surah, ayah: _bismillahAyah));
          sources.add(
            AudioSource.file(
              bismillah,
              tag: MediaItem(
                // Kimlik sureyi taşır: plan gününde birden çok sure
                // besmeleyle açılır ve kimlikler çakışmamalı.
                id: '${e.surah}:bismillah',
                title: e.surahName,
                album: 'audio.bismillah'.tr(),
                artist: reciter.name,
                artUri: artUri,
              ),
            ),
          );
        }

        final path = await repository.filePathFor(reciter, e.surah, e.ayah);
        queue.add((surah: e.surah, ayah: e.ayah));
        sources.add(
          AudioSource.file(
            path,
            // Kilit ekranı ve bildirim çubuğu bu künyeyi gösterir. Kimlik
            // ayet referansından türetilir; kuyruk indeksinden türetilseydi
            // aynı ayet farklı başlangıçlarda farklı kimlik alırdı.
            //
            // Başlık sure adını taşır, ayet numarasını değil: kilit
            // ekranında en büyük puntoyla yazılan satır budur ve kullanıcı
            // orada "Bakara" görmek ister, "5. ayet" değil.
            tag: MediaItem(
              id: '${e.surah}:${e.ayah}',
              title: e.surahName,
              album: 'common.verse'.tr(args: ['${e.ayah}']),
              artist: reciter.name,
              artUri: artUri,
            ),
          ),
        );
      }

      if (token != _playToken || !mounted) return;

      _queue = queue;

      await _player.setAudioSource(ConcatenatingAudioSource(children: sources));
      await _player.setSpeed(speed);
      if (startAt > Duration.zero) {
        await _player.seek(startAt, index: 0);
      }

      // Kuyruk hazırlanırken kullanıcı durdurmuş ya da başka bir şey
      // başlatmış olabilir; o zaman bu ses hiç başlamamalı.
      if (token != _playToken || !mounted) return;

      await _player.play();
    } catch (error) {
      if (token != _playToken || !mounted) return;
      state = AudioState(errorMessage: '$error');
    }
  }

  Future<void> pause() async {
    await _player.pause();
  }

  Future<void> resume() async {
    await _player.play();
  }

  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await pause();
    } else {
      await resume();
    }
  }

  /// Sıradaki ayete geçer. Kuyruğun sonundaysa hiçbir şey yapmaz.
  Future<void> next() async {
    if (_player.hasNext) await _player.seekToNext();
  }

  /// Önceki ayete döner.
  ///
  /// Ayetin başına sarmak yerine doğrudan önceki ayete geçilir: tilavette
  /// kullanıcı "geri" derken çoğunlukla kaçırdığı ayeti kastediyor.
  Future<void> previous() async {
    if (_player.hasPrevious) await _player.seekToPrevious();
  }

  /// Kuyruk içinde belirli bir ayete atlar.
  Future<void> seekToAyah(int surahNumber, int ayahNumber) async {
    final index = _queue.indexWhere(
      (e) => e.surah == surahNumber && e.ayah == ayahNumber,
    );
    if (index < 0) return;
    await _player.seek(Duration.zero, index: index);
  }

  /// Ekrandaki ayet metninin [displayWord]. kelimesinin seste başladığı an.
  ///
  /// Zamanlama verisi yoksa (paket yüklenemediyse, kari o ayeti
  /// kapsamıyorsa) ayetin başı döner.
  Duration wordStart({
    required int surahNumber,
    required int ayahNumber,
    required int displayWord,
  }) {
    final repo = _ref.read(segmentDataProvider).valueOrNull;
    if (repo == null) return Duration.zero;
    final reciter = Reciter.byId(_ref.read(preferencesProvider).reciterId);
    final segments = repo.segmentsFor(
      reciterId: reciter.id,
      surahNumber: surahNumber,
      ayahNumber: ayahNumber,
    );
    if (segments == null) return Duration.zero;
    final word = repo.timingWordFor(
      surahNumber: surahNumber,
      ayahNumber: ayahNumber,
      displayWord: displayWord,
    );
    return Duration(milliseconds: segments.startOf(word) ?? 0);
  }

  /// Kuyruktaki bir ayetin belirli bir kelimesine atlar ve çalmaya devam
  /// eder (duraklatılmışsa da).
  ///
  /// Ayet kuyrukta yoksa false döner: kuyruk dokunulan ayetten sonra
  /// başlamış ya da başka bir sure çalıyor olabilir. Çağıran o zaman
  /// dinlemeyi o ayetten yeniden başlatır.
  Future<bool> seekToWord({
    required int surahNumber,
    required int ayahNumber,
    required int displayWord,
  }) async {
    final index = _queue.indexWhere(
      (e) => e.surah == surahNumber && e.ayah == ayahNumber,
    );
    if (index < 0) return false;
    final at = wordStart(
      surahNumber: surahNumber,
      ayahNumber: ayahNumber,
      displayWord: displayWord,
    );
    await _player.seek(at, index: index);
    if (!_player.playing) await _player.play();
    return true;
  }

  Future<void> setSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    await _player.setSpeed(clamped);
    _ref.read(preferencesProvider.notifier).setPlaybackSpeed(clamped);
    state = AudioState(
      surahNumber: state.surahNumber,
      currentAyahNumber: state.currentAyahNumber,
      isPlaying: state.isPlaying,
      isLoading: state.isLoading,
      speed: clamped,
      isBismillah: state.isBismillah,
    );
  }

  /// Çalan ayetin içindeki konum.
  ///
  /// Durum nesnesine konmadı: konum saniyede onlarca kez değişir ve
  /// [AudioState]'e yazılsaydı tilavet boyunca tüm okuma ekranı o sıklıkta
  /// yeniden çizilirdi. Akış olarak verilir; yalnızca kelime vurgusunu
  /// çizen widget dinler.
  Stream<Duration> get positionStream => _player.positionStream;

  /// Sesi tamamen kapatır; çubuk gizlenir.
  Future<void> stop() async {
    _playToken++;
    await _player.stop();
    _queue = const [];
    if (mounted) state = const AudioState();
  }

  /// Kuyruk doğal olarak bittiğinde çağrılır.
  void _finish() {
    _queue = const [];
    _player.stop();
    if (mounted) state = const AudioState();
  }

  @override
  void dispose() {
    _indexSub?.cancel();
    _stateSub?.cancel();
    _fadeSub?.cancel();
    _player.dispose();
    super.dispose();
  }
}

/// Oynatıcı uygulama ömrü boyunca tektir.
///
/// Okuma ekranına bağlansaydı kullanıcı ekrandan çıktığında ses kesilirdi;
/// oysa arka planda dinlemek tilavetin en çok kullanılan biçimi.
final audioProvider = StateNotifierProvider<AudioNotifier, AudioState>(
  (ref) => AudioNotifier(ref),
);

/// Tilavette şu an okunan kelimenin sırası.
///
/// Değer sure, ayet ve ekrandaki kelime aralığıdır: vurgunun hangi ayete ait
/// olduğu bilinmeden kelime sırası tek başına anlamsızdır — kuyruk sure
/// sınırını aşarak akabilir.
///
/// Zamanlama verisi olmayan ayetlerde (ve paket hiç yüklenemediğinde) null
/// döner; o durumda vurgu ayet düzeyinde kalır.
///
/// Akış, ayet değiştiğinde yeniden kurulur: her ayetin kendi ses dosyası
/// vardır ve konum o dosyanın başından ölçülür.
final playingWordProvider = StreamProvider.autoDispose<PlayingWord?>((ref) {
  final audio = ref.watch(audioProvider);
  final surahNumber = audio.surahNumber;
  final ayahNumber = audio.currentAyahNumber;

  if (surahNumber == null || ayahNumber == null) {
    return Stream.value(null);
  }

  // Besmele çalarken ekranda 1. ayet durur ama duyulan o ayet değildir.
  if (audio.isBismillah) return Stream.value(null);

  // Tercih kapalıysa akış hiç kurulmaz: konum dinlemenin maliyeti boşuna
  // ödenmesin.
  if (!ref.watch(preferencesProvider.select((p) => p.highlightWords))) {
    return Stream.value(null);
  }

  final repo = ref.watch(segmentDataProvider).valueOrNull;
  if (repo == null) return Stream.value(null);

  // Kimlik oynatıcıdaki ile aynı kuralla çözülmeli: tercih boşsa ya da
  // tanınmayan bir kariyi gösteriyorsa ses varsayılan kariden çalar,
  // zamanlama da o karinin olmalı.
  final reciter = Reciter.byId(
    ref.watch(preferencesProvider.select((p) => p.reciterId)),
  );
  final segments = repo.segmentsFor(
    reciterId: reciter.id,
    surahNumber: surahNumber,
    ayahNumber: ayahNumber,
  );
  if (segments == null) return Stream.value(null);

  return ref
      .watch(audioProvider.notifier)
      .positionStream
      .map((position) {
        final index = segments.wordAt(position.inMilliseconds);
        if (index == null) return null;
        // Zamanlama Medine metninin kelime sırasıyla tutulur; ekrandaki
        // Diyanet metninde aynı kelime başka sırada ya da iki parça olabilir.
        final display = repo.displayWords(
          surahNumber: surahNumber,
          ayahNumber: ayahNumber,
          wordIndex: index,
        );
        return PlayingWord(
          surahNumber: surahNumber,
          ayahNumber: ayahNumber,
          firstWord: display.first,
          lastWord: display.last,
        );
      })
      // Konum akışı kelime değişmese de sürekli akar; aynı kelime için
      // tekrar tekrar çizim yapılmasın diye yinelenenler elenir.
      .distinct();
});

/// Tilavette okunan kelimenin adresi.
class PlayingWord {
  const PlayingWord({
    required this.surahNumber,
    required this.ayahNumber,
    required this.firstWord,
    required this.lastWord,
  });

  final int surahNumber;
  final int ayahNumber;

  /// Okunan kelimenin ekrandaki ayet metninde kapladığı ilk ve son kelime
  /// (0 tabanlı, ikisi dahil). Çoğunlukla ikisi aynıdır; Medine metninde
  /// tek olan bir kelime Diyanet metninde iki parça olabilir ("یَٓا اَیُّهَا").
  final int firstWord;
  final int lastWord;

  @override
  bool operator ==(Object other) =>
      other is PlayingWord &&
      other.surahNumber == surahNumber &&
      other.ayahNumber == ayahNumber &&
      other.firstWord == firstWord &&
      other.lastWord == lastWord;

  @override
  int get hashCode => Object.hash(surahNumber, ayahNumber, firstWord, lastWord);
}

/// Çalan surenin künyesi. Ses kapalıyken null.
///
/// Tilavet çubuğu uygulamanın her yerinde görünebildiği için sure adını
/// dışarıdan alamaz: kabuk hangi surenin çaldığını bilmez. Ad buradan
/// çözülür.
final playingSurahProvider = FutureProvider<Surah?>((ref) async {
  final surahNumber = ref.watch(
    audioProvider.select((state) => state.surahNumber),
  );
  if (surahNumber == null) return null;
  return ref.watch(quranRepositoryProvider).surah(surahNumber);
});

/// Okunan sureyi sesli çalmaya hazırlar: gerekirse indirir, sonra başlatır.
///
/// İndirme akışı arayüzde yürütülür (kullanıcı onayı gerekir); bu sağlayıcı
/// yalnızca dosyalar hazır olduğunda çağrılır.
final playSurahProvider = Provider((ref) => PlaySurah(ref));

class PlaySurah {
  const PlaySurah(this._ref);
  final Ref _ref;

  Future<void> call(
    int surahNumber, {
    int? fromAyah,
    Duration startAt = Duration.zero,
    String languageCode = 'tr',
  }) async {
    // Sure künyesi doğrudan veritabanından okunur; okuma ekranının
    // verisine dayanılsaydı ses özelliği okuma ekranına bağımlı kalırdı.
    final surah = await _ref.read(quranRepositoryProvider).surah(surahNumber);
    if (surah == null) return;
    await _ref
        .read(audioProvider.notifier)
        .playSurah(
          surah: surah,
          fromAyah: fromAyah,
          startAt: startAt,
          languageCode: languageCode,
        );
  }
}
