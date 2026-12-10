import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_typography.dart';
import '../../assistant/view/widgets/assistant_fab.dart';
import '../../../shared/widgets/responsive_layout.dart';
import '../../../data/models/ayah.dart';
import '../../../data/models/surah.dart';
import '../../audio/providers/audio_provider.dart';
import '../../audio/providers/download_provider.dart';
import '../../audio/widgets/audio_download_sheet.dart';
import '../../audio/widgets/audio_player_bar.dart';
import '../../review/providers/review_prompt.dart';
import '../../../core/providers/preferences_provider.dart';
import '../providers/reader_provider.dart';
import '../session/audio_follow.dart';
import '../session/ayah_sheets.dart';
import '../widgets/playing_ayah_tile.dart';
import '../widgets/surah_end_card.dart';
import '../widgets/surah_start_card.dart';
import '../../../shared/tour/tour_provider.dart';
import '../../../shared/tour/coach_mark.dart';
import '../../../shared/tour/tour_host.dart';

/// Bir surenin okuma ekranı.
///
/// [initialAyah] verilirse (aramadan, yer iminden veya bildirimden gelindiğinde)
/// liste o ayete konumlanır ve ayet kısa süre vurgulanır.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.surahNumber, this.initialAyah});

  final int surahNumber;
  final int? initialAyah;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

/// Asistan düğmesinin liste sonunda bıraktığı pay.
///
/// Düğme 56pt; üstüne bir nefes eklenir. Bu pay olmadan son ayetin alt
/// satırları düğmenin altında kalıyor ve okunamıyordu.
const double _fabClearance = 72;

class _ReaderScreenState extends ConsumerState<ReaderScreen>
    with AudioFollowMixin<ReaderScreen> {
  final _itemScrollController = ItemScrollController();
  final _positionsListener = ItemPositionsListener.create();

  /// Ekranda gösterilen sure.
  ///
  /// Sure sonunda sıradakine geçilirken yeni bir ekran açılmaz, bu alan
  /// değiştirilir. Böylece gezinme yığını her surede bir katman şişmez ve
  /// kullanıcı geri tuşuna bastığında okumaya başladığı yere döner.
  late int _surahNumber = widget.surahNumber;

  /// Aramadan gelindiğinde geçici olarak vurgulanan ayet.
  int? _focusedAyahNumber;
  Timer? _focusTimer;

  /// İlerleme kaydını kısıtlamak için; her kaydırma karesinde veritabanına
  /// yazmak yerine kullanıcı durunca yazılır.
  Timer? _progressDebounce;

  /// Sure sonunda listeyi aşan kaydırma miktarı (piksel).
  ///
  /// Kullanıcı son ayeti geçip kaydırmayı sürdürdükçe artar; eşiğe
  /// ulaştığında sıradaki sureye geçilir. Bu, "kaydırınca sonraki sureye
  /// geç" mekaniğinin ölçüm tarafıdır.
  double _overscroll = 0;

  /// Sure başında listenin üstünü aşan kaydırma miktarı (piksel).
  ///
  /// [_overscroll]'un ayna hali: kullanıcı ilk ayetin üstünde yukarı
  /// çekmeyi sürdürdükçe artar, eşiğe ulaştığında bir önceki sureye
  /// geçilir.
  double _overscrollTop = 0;

  /// Geçişin tetikleneceği aşım eşiği.
  ///
  /// Kazara geçişi önleyecek kadar büyük, kullanıcıyı yormayacak kadar
  /// küçük seçildi; yaklaşık bir baş parmak hareketi kadar.
  static const _pullThreshold = 130.0;

  /// Kullanıcının parmağı ekranda mı.
  ///
  /// Geçiş yalnızca parmak kaldırıldığında tetiklenir. Aksi halde hızlı
  /// kaydırmanın ataleti eşiği kendiliğinden aşar ve kullanıcı istemeden
  /// arka arkaya sure atlar.
  bool _isDragging = false;

  /// Geçiş sırasında tekrar tetiklenmeyi engeller.
  bool _isAdvancing = false;

  /// Tanıtım turunun işaret ettiği öğeler.
  ///
  /// İlk ayet karesi ve ayar düğmesi; turun delikleri bunların ekrandaki
  /// yerine göre açılır.
  final _firstAyahKey = GlobalKey();
  final _settingsButtonKey = GlobalKey();
  final _listenButtonKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _focusedAyahNumber = widget.initialAyah;

    // Vurgu birkaç saniye sonra söner; kalıcı olsaydı kullanıcının kendi
    // vurgularıyla karışırdı.
    if (_focusedAyahNumber != null) {
      _focusTimer = Timer(const Duration(milliseconds: 2600), () {
        if (mounted) setState(() => _focusedAyahNumber = null);
      });
    }

    _positionsListener.itemPositions.addListener(_onScroll);
  }

  @override
  void dispose() {
    _positionsListener.itemPositions.removeListener(_onScroll);
    _focusTimer?.cancel();
    _progressDebounce?.cancel();
    super.dispose();
  }

  @override
  ItemScrollController get followController => _itemScrollController;

  @override
  ItemPositionsListener get followPositions => _positionsListener;

  List<Ayah>? get _ayahs =>
      ref.read(readerDataProvider(_surahNumber)).valueOrNull?.ayahs;

  @override
  int? get followItemCount {
    final ayahs = _ayahs;
    return ayahs == null ? null : ayahs.length + 2; // başlık + ayetler + son
  }

  @override
  int? playingItemIndex(AudioState audio) {
    final playing = audio.currentAyahNumber;
    final ayahs = _ayahs;
    if (audio.surahNumber != _surahNumber || playing == null || ayahs == null) {
      return null;
    }
    return _indexOfAyah(ayahs, playing);
  }

  /// Okunan yeri kaydeder.
  ///
  /// Ölçüt, ekranda görünen *son* ayettir: kullanıcı bir ayeti gördüyse onu
  /// okumuş sayılır. İlk görünen ayet alınsaydı sure sonuna gelindiğinde bile
  /// ilerleme ekran yüksekliği kadar geride kalır, çubuk hiç dolmazdı.
  void _onScroll() {
    final positions = _positionsListener.itemPositions.value;
    if (positions.isEmpty) return;

    // Ekranın altından taşanları saymayız; görünür son öğe alınır.
    final lastVisible = positions
        .where((p) => p.itemLeadingEdge < 1)
        .fold<int?>(
          null,
          (max, p) => max == null || p.index > max ? p.index : max,
        );

    if (lastVisible == null) return;

    _progressDebounce?.cancel();
    _progressDebounce = Timer(const Duration(milliseconds: 600), () {
      final ayahs = ref
          .read(readerDataProvider(_surahNumber))
          .valueOrNull
          ?.ayahs;
      if (ayahs == null || ayahs.isEmpty) return;

      // 0. indeks sure başlığı, 1..n ayet blokları, sonuncusu bitiş kartı.
      // Blok indeksi ayet numarasına eşit değildir: birleşik meallerde bir
      // blok birden çok ayeti kapsar (örn. Alak 15-16).
      final blockIndex = (lastVisible - 1).clamp(0, ayahs.length - 1);

      // Bloğun son ayeti kaydedilir; blok tamamen görünmüşse o ayete kadar
      // okunmuş demektir.
      final ayahNumber = ayahs[blockIndex].endAyahNumber;

      ref.read(saveProgressProvider)(_surahNumber, ayahNumber);
    });
  }

  /// Sure sonundaki taşma kaydırmasını izler.
  ///
  /// [ScrollablePositionedList] listenin sonuna gelindiğinde taşma bildirimi
  /// üretir; bu bildirimler toplanıp eşiğe ulaşınca sıradaki sureye geçilir.
  /// Kullanıcı parmağını eşiğe varmadan kaldırırsa sayaç sıfırlanır.
  bool _onScrollNotification(ScrollNotification notification) {
    if (_isAdvancing) return false;

    // Listenin sonundan ne kadar taşıldığını konumdan ölçer.
    //
    // `OverscrollNotification` kullanılmaz: yaylanan fizik (BouncingScroll)
    // sınırın ötesini normal kaydırma sayar ve o bildirimi üretmez. Konum
    // farkı ise her iki fizikte de doğru sonucu verir.
    double overscrollOf(ScrollMetrics m) =>
        (m.pixels - m.maxScrollExtent).clamp(0.0, double.infinity);

    // Aynı ölçümün baş tarafı: listenin başlangıcından ne kadar yukarı
    // çekildiği.
    double overscrollTopOf(ScrollMetrics m) =>
        (m.minScrollExtent - m.pixels).clamp(0.0, double.infinity);

    handleFollowScroll(notification);

    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        // Sürükleme ayrıntısı varsa hareketi parmak başlattı; yoksa bu
        // atalet (fling) kaydırmasıdır.
        _isDragging = dragDetails != null;

      // Taşma yalnızca parmak ekrandayken sayılır: hızlı kaydırmanın ataleti
      // de sınırı aşar ve sayılsaydı kullanıcı istemeden sure atlardı.
      case ScrollUpdateNotification(:final metrics, :final dragDetails):
        if (dragDetails == null) break;
        final pulled = overscrollOf(metrics);
        final pulledTop = overscrollTopOf(metrics);
        if (pulled != _overscroll || pulledTop != _overscrollTop) {
          setState(() {
            _overscroll = pulled;
            _overscrollTop = pulledTop;
          });
        }

      // Parmak kaldırıldı: eşik aşıldıysa geçiş burada tetiklenir. Böylece
      // kullanıcı kaydırırken değil bıraktığında geçer — eşiğe varmadan
      // vazgeçme şansı olur.
      case ScrollEndNotification():
        final shouldAdvance = _isDragging && _overscroll >= _pullThreshold;
        final shouldGoBack = _isDragging && _overscrollTop >= _pullThreshold;
        _isDragging = false;

        if (shouldAdvance) {
          _advanceToNextSurah();
        } else if (shouldGoBack) {
          _returnToPreviousSurah();
        } else if (_overscroll > 0 || _overscrollTop > 0) {
          setState(() {
            _overscroll = 0;
            _overscrollTop = 0;
          });
        }

      default:
        break;
    }

    return false;
  }

  /// Sıradaki sureye geçer.
  ///
  /// Yeni ekran açmak yerine mevcut ekranın suresi değiştirilir; liste başa
  /// sarılır. Böylece geri tuşu okumaya başlanan yere döner, her surede bir
  /// katman biriktirmez.
  Future<void> _advanceToNextSurah() async {
    if (_isAdvancing) return;

    final next = await ref.read(nextSurahProvider(_surahNumber).future);
    if (next == null || !mounted) return;

    // Geçiş hissedilir olsun; kullanıcı ekrana bakmadan da sure değiştiğini
    // anlar.
    unawaited(HapticFeedback.mediumImpact());

    // Sureyi sonuna kadar okuyup çıkıldı: ilerleme tam sayılır. Kaydırma
    // ölçümüne bırakılsaydı son ayet ekranın altında kalabileceği için
    // çubuk %100'e ulaşmayabilirdi.
    final current = ref.read(readerDataProvider(_surahNumber)).valueOrNull;
    if (current != null) {
      _progressDebounce?.cancel();
      await ref.read(saveProgressProvider)(
        _surahNumber,
        current.surah.ayahCount,
      );
    }

    setState(() {
      _isAdvancing = true;
      _overscroll = 0;
    });

    // Liste yeni surenin başına konumlanır. Sıçrama yerine kısa bir kayma
    // kullanılır; kullanıcı sure değiştiğini görsün.
    if (_itemScrollController.isAttached) {
      await _itemScrollController.scrollTo(
        index: 0,
        duration: Motion.normal,
        curve: Motion.standard,
      );
    }

    if (!mounted) return;
    setState(() {
      _surahNumber = next.number;
      followExtents.clear();
      _focusedAyahNumber = null;
      _isAdvancing = false;
    });

    // Geçiş bittikten sonra: pencere kayan listenin üstüne açılmasın.
    unawaited(recordMilestoneAndMaybeRequestReview(ref));
  }

  /// Bir önceki sureye döner.
  ///
  /// [_advanceToNextSurah]'nın aynası, iki farkla:
  ///
  ///  1. İlerleme kaydı yazılmaz. Geri gitmek "burayı okudum" demek değil;
  ///     yazılsaydı kullanıcı geri her dönüşünde önceki sureyi bitirmiş
  ///     sayılır ve ilerleme çubuğu gerçeği anlatmazdı.
  ///  2. Yeni surenin başına değil sonuna konumlanılır. Kullanıcı geriye
  ///     doğru okuyor; önceki surenin başına atılsaydı az önce bulunduğu
  ///     yerin tam tersine düşerdi.
  Future<void> _returnToPreviousSurah() async {
    if (_isAdvancing) return;

    final previous = await ref.read(previousSurahProvider(_surahNumber).future);
    if (previous == null || !mounted) return;

    unawaited(HapticFeedback.mediumImpact());

    // Bekleyen ilerleme yazımı iptal edilir. Zamanlayıcı sure değiştikten
    // sonra ateşlerse okunan ayeti yeni sureye yazardı: kullanıcı geri
    // gittiği surenin başına, az önce çıktığı surenin ayet numarasıyla
    // işaretlenirdi.
    _progressDebounce?.cancel();

    setState(() {
      _isAdvancing = true;
      _overscrollTop = 0;
      _overscroll = 0;
    });

    if (!mounted) return;
    setState(() {
      _surahNumber = previous.number;
      followExtents.clear();
      _focusedAyahNumber = null;
      _isAdvancing = false;
    });

    // Liste yeni surenin sonuna konumlanır. Sure değiştiğinde
    // `ScrollablePositionedList` anahtarıyla birlikte yeniden kurulur, bu
    // yüzden kaydırma yeni liste çizildikten sonra yapılmalı.
    _pendingScrollToEnd = true;
  }

  /// Geri geçişten sonra listenin sonuna konumlanma isteği.
  ///
  /// Sure değişimi listeyi baştan kurar; konumlanma ancak yeni liste
  /// çizildikten sonra yapılabildiği için istek burada bekletilir ve
  /// [_scrollToEndIfPending] onu ilk karede tüketir.
  bool _pendingScrollToEnd = false;

  void _scrollToEndIfPending(List<Ayah> ayahs) {
    if (!_pendingScrollToEnd) return;
    _pendingScrollToEnd = false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_itemScrollController.isAttached) return;
      // Son ayet: 0 = başlık, 1..n = ayetler olduğu için indeks uzunluğa
      // eşit. Bitiş kartı değil son ayet hedeflenir; kullanıcı kartı değil
      // metni görmek ister.
      _itemScrollController.jumpTo(index: ayahs.length);
    });
  }

  /// Başlangıç ayetine konumlanma bir kez yapılır.
  ///
  /// Sonraki sureye geçildikten sonra tekrar tetiklenmemeli; aksi halde yeni
  /// surede eski ayet numarasına atlanırdı.
  bool _didScrollToInitial = false;

  /// Ayet numarasının listedeki karşılığını bulur.
  ///
  /// Ayet numarası doğrudan indeks olarak kullanılamaz. İki kayma vardır:
  ///
  ///  1. Listenin ilk öğesi sure başlığıdır; ayetler 1'den başlar.
  ///  2. Bazı meallerde çevirmen ardışık ayetleri tek blokta karşılar
  ///     (örn. Sâffât'ta 18 ayet birleşiktir). O surelerde blok sayısı ayet
  ///     sayısından azdır ve fark biriktikçe hedef ayet ekranın dışında
  ///     kalırdı — 200. ayet istenip 210. ayet gösterilmesinin sebebi buydu.
  ///
  /// Aranan numara bir bloğun içindeyse o bloğun indeksi döner.
  int? _indexOfAyah(List<Ayah> ayahs, int ayahNumber) {
    for (var i = 0; i < ayahs.length; i++) {
      final a = ayahs[i];
      if (ayahNumber >= a.ayahNumber && ayahNumber <= a.endAyahNumber) {
        return i + 1; // 0 = sure başlığı
      }
    }
    return null;
  }

  void _scrollToInitialAyah(List<Ayah> ayahs) {
    if (_didScrollToInitial) return;

    final target = widget.initialAyah;
    if (target == null) {
      _didScrollToInitial = true;
      return;
    }
    final index = _indexOfAyah(ayahs, target);
    if (index == null) {
      _didScrollToInitial = true;
      return;
    }
    _didScrollToInitial = true;

    // Liste çizildikten sonra konumlanır.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_itemScrollController.isAttached) return;
      _itemScrollController.scrollTo(
        index: index,
        duration: Motion.slow,
        curve: Motion.standard,
        alignment: 0.15,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final asyncData = ref.watch(readerDataProvider(_surahNumber));
    final marks = ref.watch(surahMarksProvider(_surahNumber));
    final prefs = ref.watch(preferencesProvider);
    final nextSurah = ref.watch(nextSurahProvider(_surahNumber)).valueOrNull;
    final previousSurah = ref
        .watch(previousSurahProvider(_surahNumber))
        .valueOrNull;
    final audio = ref.watch(audioProvider);

    // Çalan ayet değiştikçe liste onu takip eder (bkz. [AudioFollowMixin]).
    listenToPlayback();

    // İlk ayetin tur anahtarı yalnızca tur gösterilecekken ya da açıkken
    // takılır. Liste uzak bir ayete kayarken bir süre iki liste birden
    // çizer; ilk ayet ikisinde de çizilince aynı GlobalKey iki yerde
    // görünür ve "Multiple widgets used the same GlobalKey" hatası ekranı
    // kırmızıya boyar. Tilavet takibi her ayette kaydırdığı için bu, tur
    // bittikten sonra anahtarı taşımaya devam etmeyi göze alınamaz kılıyor.
    final needsTourKey =
        !ref.watch(tourProvider).contains(TourId.reader) ||
        ref.watch(isTourActiveProvider(TourId.reader));

    // Araçtan/bildirimden doğrudan açıldığında geride yığın olmaz; sistem
    // geri jesti uygulamayı kapatmak yerine ana sayfaya dönsün (bkz.
    // [popOrHome]).
    return PopScope(
      canPop: canPopRoute(context),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) popOrHome(context);
      },
      child: Scaffold(
        // Asistan düğmesi okuma ekranında da durur: aklına takılan soruyu
        // okurken sormak, çıkıp bir sekmeye gitmekten doğal.
        //
        // Tilavet çubuğu burada `bottomNavigationBar` yuvasında değil, gövdenin
        // en altında duruyor (bkz. aşağıdaki `AudioPlayerBar`); `Scaffold` onu
        // hesaba katmadığı için düğme çalarken çubuğun üstüne biner. Pay bu
        // yüzden elle veriliyor.
        floatingActionButton: AssistantFab(
          bottomOffset: audio.surahNumber == _surahNumber && audio.isActive
              ? AudioPlayerBar.barHeight
              : 0,
          // Okuma turu açıkken düğme gizlenir; baloncuğun düğmelerine
          // binmesin ve tanıtım yarıda kesilmesin.
          hideDuringTour: TourId.reader,
        ),
        body: asyncData.when(
          loading: () => const Center(child: CupertinoStyleLoader()),
          error: (error, _) => _ReaderError(message: '$error'),
          data: (data) {
            _scrollToInitialAyah(data.ayahs);
            _scrollToEndIfPending(data.ayahs);

            // Tanıtım turu ancak ayetler çizildikten sonra başlayabilir;
            // hedef karelerin ekrandaki yeri ondan önce ölçülemez.
            return TourHost(
              tour: TourId.reader,
              enabled: data.ayahs.isNotEmpty,
              steps: () => _tourSteps(context),
              child: SafeArea(
                bottom: false,
                left: false,
                right: false,
                child: Column(
                  children: [
                    _ReaderAppBar(
                      surah: data.surah,
                      settingsKey: _settingsButtonKey,
                      listenKey: _listenButtonKey,
                      onSettings: () => showReaderSettings(context),
                      isAudioActive: audio.surahNumber == _surahNumber,
                      onListen: () => _startAudio(data.surah),
                    ),
                    Expanded(
                      child: NotificationListener<ScrollNotification>(
                        onNotification: _onScrollNotification,
                        child: ScrollablePositionedList.builder(
                          // Sure değiştiğinde liste yeniden kurulur; aksi halde
                          // önceki surenin kaydırma konumu taşınır ve kullanıcı
                          // yeni surenin ortasında açılırdı.
                          key: ValueKey(_surahNumber),
                          itemScrollController: _itemScrollController,
                          itemPositionsListener: _positionsListener,
                          // Taşma kaydırmasının ölçülebilmesi için sınırda
                          // yaylanan fizik gerekir; aksi halde liste sonunda
                          // hiç bildirim üretilmez.
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          // 0 = sure başlığı, 1..n = ayetler, son = bitiş kartı.
                          itemCount: data.ayahs.length + 2,
                          // Yatayda ayet metni tüm genişliğe yayılmaz; ortada
                          // konforlu bir satır genişliğinde kalır. Dolgu
                          // üzerinden kurulduğu için kaydırma alanı yine tüm
                          // ekranı kaplar ve kaydırma çubuğu kenarda durur.
                          padding: centeredContentPadding(
                            context,
                            maxWidth: ContentWidth.reading,
                            // Üst çubuk ile metin arasında nefes payı.
                            top: Insets.xs,
                            // Alt güvenli alan + nefes payı; son ayet çentiğin
                            // altında kalmasın. Asistan düğmesi de sağ altta
                            // duruyor: 56pt düğme + nefes kadar pay bırakılır,
                            // yoksa son ayetin son satırı düğmenin altında
                            // kalır ve okunamaz.
                            bottom:
                                MediaQuery.paddingOf(context).bottom +
                                Insets.xl +
                                _fabClearance,
                          ),
                          itemBuilder: followExtents.wrap((context, index) {
                            if (index == 0) {
                              return _SurahHeader(
                                surah: data.surah,
                                previousSurah: previousSurah,
                                showRevelationOrder: prefs.sortByRevelation,
                                pullProgress: _overscrollTop / _pullThreshold,
                                onPrevious: _returnToPreviousSurah,
                              );
                            }

                            // Listenin sonu: sure bitti, sıradakine geçiş kartı.
                            if (index == data.ayahs.length + 1) {
                              return SurahEndCard(
                                current: data.surah,
                                nextSurah: nextSurah,
                                showRevelationOrder: prefs.sortByRevelation,
                                pullProgress: _overscroll / _pullThreshold,
                                onTap: _advanceToNextSurah,
                              );
                            }

                            final ayah = data.ayahs[index - 1];

                            // Kelime vurgusu yalnızca çalan ayette dinlenir;
                            // ayrıntı için bkz. [PlayingAyahTile]. Tip her ayette
                            // aynı tutulur: çalan ayet için başka bir widget
                            // kullanılsaydı ses ilk ayete geldiğinde tur
                            // anahtarı iki ağaçta birden görünür ve
                            // "Duplicate GlobalKey" hatası verirdi.
                            final tile = PlayingAyahTile(
                              ayah: ayah,
                              prefs: prefs,
                              mark: marks[ayah.id],
                              isFocused: _focusedAyahNumber == ayah.ayahNumber,
                              isPlaying: audio.isBlockActive(
                                ayah,
                                _surahNumber,
                              ),
                              onLongPress: () =>
                                  _openActions(context, ayah, data.surah),
                              // Kelimeye dokunup atlamak yalnızca tilavet
                              // açıkken çalışır: okurken ekrana dokunmak
                              // istemeden ses başlatmasın. Başlatmak için
                              // uzun basıp "Buradan dinle".
                              onWordTap: audio.isActive
                                  ? (ayahNumber, word) => jumpToWord(
                                      surahNumber: data.surah.number,
                                      ayahNumber: ayahNumber,
                                      word: word,
                                      restart: (startAt) => _startAudio(
                                        data.surah,
                                        fromAyah: ayahNumber,
                                        startAt: startAt,
                                      ),
                                    )
                                  : null,
                            );

                            // Tanıtım turu ilk ayeti işaret eder. Anahtar
                            // `AyahTile`'ın kendisine verilemez: o anahtar
                            // widget kimliğidir ve liste öğeleri geri
                            // dönüştürüp yeniden konumlandırdığı için ölçüm
                            // yanlış kareye denk gelir. Ölçüm için ayrı bir
                            // sarmalayıcı kullanılır.
                            if (index != 1 || !needsTourKey) return tile;
                            return KeyedSubtree(
                              key: _firstAyahKey,
                              child: tile,
                            );
                          }),
                        ),
                      ),
                    ),
                    // Tilavet çubuğu listenin altında, güvenli alanın
                    // üstünde durur. Listenin üzerine bindirilmedi: metnin
                    // son satırını kapatmasın, kullanıcı okuduğu yeri
                    // görebilsin.
                    AudioPlayerBar(
                      surahNumber: _surahNumber,
                      onShowPlaying: showPlayingAyah,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Okuma ekranının tanıtım adımları.
  ///
  /// Sıra bilinçli: önce en çok kaçırılan jest (basılı tutma), sonra
  /// okuma konforunu değiştiren ayar, en sonda sure sonundaki geçiş.
  /// Kullanıcı ilk adımı görür görmez uygulamanın asıl gücünü öğrenmiş
  /// olur; kalanlar üstüne eklenir.
  List<TourStep> _tourSteps(BuildContext context) {
    return [
      TourStep(
        targetKey: _firstAyahKey,
        icon: Icons.touch_app_outlined,
        title: 'tour.reader.longPressTitle'.tr(),
        body: 'tour.reader.longPressBody'.tr(),
      ),
      TourStep(
        targetKey: _listenButtonKey,
        shape: SpotlightShape.circle,
        icon: Icons.headphones_rounded,
        title: 'tour.reader.listenTitle'.tr(),
        body: 'tour.reader.listenBody'.tr(),
      ),
      TourStep(
        targetKey: _settingsButtonKey,
        shape: SpotlightShape.circle,
        icon: Icons.text_fields_rounded,
        title: 'tour.reader.settingsTitle'.tr(),
        body: 'tour.reader.settingsBody'.tr(),
      ),
      TourStep(
        // Sure sonu kartı listenin en altında; kullanıcı oraya kaydırmadan
        // ölçülemez. Hedefsiz adım ekranın ortasında gösterilir.
        icon: Icons.swipe_up_rounded,
        title: 'tour.reader.endCardTitle'.tr(),
        body: 'tour.reader.endCardBody'.tr(),
      ),
    ];
  }

  /// Sureyi baştan ya da belirli bir ayetten dinlemeye başlar.
  ///
  /// Ses dosyaları cihazda yoksa önce indirme onayı istenir. Sessizce
  /// indirilmez: indirme kullanıcının verisini harcar ve uygulamanın ağa
  /// çıktığı tek an burasıdır.
  Future<void> _startAudio(
    Surah surah, {
    int? fromAyah,
    Duration startAt = Duration.zero,
  }) async {
    // Dosya kontrolü diskten okunur ve ekran açılır açılmaz bitmiş olmayabilir.
    // Beklenmeseydi indirilmiş bir surede bile indirme yaprağı açılırdı.
    final download = await ref
        .read(surahDownloadProvider(surah.number).notifier)
        .ensureLoaded();

    if (!mounted) return;

    if (!download.isReady) {
      // Yaprak indirmeyi kendi içinde yürütür ve ancak tamamlandığında
      // `true` döner. İndirme burada tekrarlanmaz; kullanıcı vazgeçtiyse
      // ya da indirme başarısız olduysa yaprak zaten durumu göstermiştir.
      final downloaded = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        // İndirme sürerken yaprağın kazara kapanmaması için dışarı dokunuşla
        // kapanmaz; vazgeçmek için açık bir "Vazgeç" düğmesi var.
        isDismissible: false,
        builder: (_) => AudioDownloadSheet(surah: surah),
      );

      if (downloaded != true || !mounted) return;
    }

    if (!mounted) return;

    resetFollow();

    if (!context.mounted) return;
    await ref.read(playSurahProvider)(
      surah.number,
      fromAyah: fromAyah,
      startAt: startAt,
      languageCode: context.locale.languageCode,
    );
  }

  void _openActions(BuildContext context, Ayah ayah, Surah surah) {
    showAyahActions(
      context: context,
      ref: ref,
      ayah: ayah,
      // Paylaşım kartı, not başlığı ve kök seçicide arayüz dilindeki ad.
      surahName: surah.nameFor(context.locale.languageCode),
      marks: surahMarksProvider(_surahNumber),
      editor: ref.read(surahMarksProvider(_surahNumber).notifier),
      onListenFromHere: () => _startAudio(surah, fromAyah: ayah.ayahNumber),
    );
  }
}

/// Okuma ekranının üst çubuğu. Geri düğmesi, sure adı ve ayar düğmesi.
class _ReaderAppBar extends StatelessWidget {
  const _ReaderAppBar({
    required this.surah,
    required this.onSettings,
    required this.onListen,
    required this.isAudioActive,
    this.settingsKey,
    this.listenKey,
  });

  final Surah surah;
  final VoidCallback onSettings;

  /// Sureyi baştan dinlemeye başlar.
  final VoidCallback onListen;

  /// Bu surenin tilaveti şu an çalıyor mu. Çalıyorsa düğme vurgulanır ve
  /// kullanıcı sesin nereden geldiğini görür.
  final bool isAudioActive;

  /// Tanıtım turunun ayar düğmesini işaret edebilmesi için.
  final GlobalKey? settingsKey;

  /// Tanıtım turunun dinleme düğmesini işaret edebilmesi için.
  final GlobalKey? listenKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Çubuk tüm genişliği kaplar (metin gibi daraltılmaz) ama yatayda
    // düğmeler çentiğin altında kalmasın diye güvenli alan kadar içeri alınır.
    final safe = MediaQuery.paddingOf(context);

    return Container(
      height: 48,
      // Opak zemin: kaydırılan ayet metni çubuğun arkasından görünmemeli.
      color: theme.scaffoldBackgroundColor,
      padding: EdgeInsets.only(
        left: Insets.xs + safe.left,
        right: Insets.xs + safe.right,
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
            onPressed: () => popOrHome(context),
            tooltip: 'common.back'.tr(),
          ),
          Expanded(
            child: Text(
              surah.nameFor(context.locale.languageCode),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
          ),
          IconButton(
            key: listenKey,
            icon: Icon(
              isAudioActive
                  ? Icons.headphones_rounded
                  : Icons.headphones_outlined,
              size: 21,
              color: isAudioActive ? theme.colorScheme.primary : null,
            ),
            onPressed: onListen,
            tooltip: 'audio.listen'.tr(),
          ),
          IconButton(
            key: settingsKey,
            icon: const Icon(Icons.text_fields_rounded, size: 21),
            onPressed: onSettings,
            tooltip: 'reader.settings'.tr(),
          ),
        ],
      ),
    );
  }
}

/// Listenin başındaki sure künyesi.
class _SurahHeader extends StatelessWidget {
  const _SurahHeader({
    required this.surah,
    required this.previousSurah,
    required this.showRevelationOrder,
    required this.pullProgress,
    required this.onPrevious,
  });

  final Surah surah;

  /// Bir önceki sure; başlığın üstündeki geri geçiş kartı için. İlk surede
  /// null gelir ve kart çizilmez.
  final Surah? previousSurah;

  final bool showRevelationOrder;

  /// Yukarı kaydırarak geri geçişin ilerlemesi (0–1).
  final double pullProgress;

  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.only(top: Insets.md, bottom: Insets.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Geri geçiş kartı başlığın üstünde, listenin ilk öğesinin içinde
          // durur. Ayrı bir liste öğesi yapılsaydı bütün indeksler bir kayar,
          // `_indexOfAyah` ve tur anahtarı dahil her hesap bozulurdu.
          //
          // Çekilmediği sürece yüksekliği sıfırdır ve yer kaplamaz; başlık
          // sayfanın en üstünde kalır.
          SurahStartCard(
            previousSurah: previousSurah,
            showRevelationOrder: showRevelationOrder,
            pullProgress: pullProgress,
            onTap: onPrevious,
          ),
          Text(
            surah.nameFor(context.locale.languageCode),
            style: theme.textTheme.displaySmall,
          ),
          const SizedBox(height: Insets.xxs),
          Text(
            surah.meaningFor(context.locale.languageCode),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: Insets.sm),
          // Rozetler sabit bir satırda durmaz: dar ekranda, uzun çevirilerde
          // ve büyük sistem puntosunda üçü yan yana sığmıyor ve satır
          // taşıyordu. `Wrap` sığmayanı alt satıra indirir.
          Wrap(
            spacing: Insets.xs,
            runSpacing: Insets.xs,
            children: [
              _MetaChip(
                label: 'home.revealedNth'.tr(
                  args: ['${surah.revelationOrder}'],
                ),
              ),
              _MetaChip(label: surah.revelationPlace.labelKey.tr()),
              _MetaChip(
                label: 'common.verseCount'.tr(args: ['${surah.ayahCount}']),
              ),
            ],
          ),
          const SizedBox(height: Insets.lg),
          Divider(color: theme.dividerColor, height: 1),
        ],
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.xs,
        vertical: Insets.xxs,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(label, style: theme.textTheme.labelSmall),
    );
  }
}

/// Sade, dönen yükleme göstergesi.
class CupertinoStyleLoader extends StatelessWidget {
  const CupertinoStyleLoader({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
      ),
    );
  }
}

class _ReaderError extends StatelessWidget {
  const _ReaderError({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Insets.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 36,
              color: theme.colorScheme.onSurface.withValues(alpha: 0.25),
            ),
            const SizedBox(height: Insets.md),
            Text('reader.surahFailed'.tr(), style: theme.textTheme.titleMedium),
            const SizedBox(height: Insets.xs),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
