import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../../core/providers/preferences_provider.dart';
import '../../audio/providers/audio_provider.dart';
import '../widgets/center_on_item.dart';

/// Tilavet sırasında okuma listesinin çalan ayeti takip etmesi.
///
/// Sure okuma ekranı ve plan günü ekranı aynı davranışı paylaşır:
///
///  * Her yeni ayet ekranın ortasına alınır (bkz. [centerOnItem]).
///  * Kullanıcı ses çalarken listeyi kendisi kaydırırsa takip durur;
///    parmağını kaldırdıktan birkaç saniye sonra geri gelir.
///  * Tilavet çubuğuna dokunmak okunan ayete götürür ([showPlayingAyah]).
///  * Dinlerken kelimeye dokunmak o kelimeye atlar ([jumpToWord]).
///
/// Ekran listesini ve "çalan ayet bu listede nerede" sorusunun cevabını
/// verir; gerisi buradadır.
mixin AudioFollowMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  ItemScrollController get followController;
  ItemPositionsListener get followPositions;

  /// Çalan ayetin listedeki indeksi; ayet bu ekranda değilse null.
  int? playingItemIndex(AudioState audio);

  /// Listedeki öğe sayısı (başlık ve son kart dahil); veri henüz yoksa null.
  int? get followItemCount;

  /// Ses çalarken kullanıcı listeyi kendisi kaydırdı mı.
  ///
  /// Kaydırdıysa otomatik takip geçici olarak durur: kullanıcı başka bir
  /// ayete bakmak istemiştir ve liste onu zorla çalan ayete geri
  /// çekmemelidir.
  bool _userScrolled = false;

  /// Otomatik olarak kaydırılan son ayet (sure, ayet). Aynı ayet için
  /// tekrar kaydırma isteği gönderilmesin diye tutulur; plan gününde kuyruk
  /// sure sınırını aştığı için sure de anahtarın parçası.
  (int?, int?)? _lastFollowed;

  /// Şu an takip için kaydırma yapılıyor.
  ///
  /// `scrollTo` da kaydırma bildirimi üretir; bu bayrak olmasaydı otomatik
  /// kaydırma "kullanıcı kaydırdı" sayılır ve takip kendini ilk ayette
  /// kapatırdı.
  bool _isAutoScrolling = false;

  /// Kullanıcı kaydırmasından sonra takibi geri açan zamanlayıcı.
  Timer? _resumeTimer;

  /// Liste öğelerinin boyları; ekranın hemen dışındaki ayete tek hamlede
  /// kayabilmek için. Ekran liste öğelerini `followExtents.wrap` ile sarar,
  /// liste baştan kurulunca (sure/gün değişince) `followExtents.clear()`
  /// çağırır.
  final followExtents = ItemExtents();

  @override
  void dispose() {
    _resumeTimer?.cancel();
    super.dispose();
  }

  /// Çalan ayet değiştikçe listeyi kaydırır. `build` içinde çağrılır.
  ///
  /// Dinleme `ref.listen` ile kurulur, çizim içinden kaydırılmaz: takip
  /// listeyi kaydırmak için `setState`e yakın bir iş yapar ve çizim
  /// sırasında tetiklenirse aynı kare içinde ikinci bir düzen geçişi
  /// başlar. O durumda `ScrollablePositionedList` iki liste birden canlı
  /// tutar ve tur anahtarları aynı anda iki karede görünüp "Multiple
  /// widgets used the same GlobalKey" hatası verir.
  void listenToPlayback() {
    ref.listen(
      audioProvider.select((a) => (a.surahNumber, a.currentAyahNumber)),
      (_, _) => followPlaying(),
    );
  }

  /// Çalan ayeti ekranın ortasına alır (takip açıksa).
  void followPlaying() {
    if (!ref.read(preferencesProvider).autoScrollWithAudio) return;
    if (_userScrolled) return;

    final audio = ref.read(audioProvider);
    if (audio.currentAyahNumber == null) return;
    final key = (audio.surahNumber, audio.currentAyahNumber);
    if (_lastFollowed == key) return;

    final index = playingItemIndex(audio);
    if (index == null) return;
    _lastFollowed = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerOn(index);
    });
  }

  /// Tilavet çubuğuna dokunulunca okunan ayete kayar.
  ///
  /// Otomatik takipten farkı: kullanıcı açıkça istediği için takip tercihi
  /// kapalı olsa da kaydırılır ve kullanıcı kaydırmasıyla durmuş takip
  /// yeniden açılır. Ayet bu ekranda değilse false döner; çubuk o zaman
  /// sureyi kendisi açar.
  bool showPlayingAyah() {
    final audio = ref.read(audioProvider);
    final index = playingItemIndex(audio);
    if (index == null) return false;
    _resumeTimer?.cancel();
    _userScrolled = false;
    _lastFollowed = (audio.surahNumber, audio.currentAyahNumber);
    _centerOn(index);
    return true;
  }

  /// Yeni bir dinleme başlıyor: önceki dinlemede kullanıcının yaptığı
  /// kaydırma takibi kapalı bırakmasın.
  void resetFollow() {
    _resumeTimer?.cancel();
    _userScrolled = false;
    _lastFollowed = null;
  }

  /// Kaydırma bildirimlerini izler; ekranın kendi bildirim işleyicisinden
  /// çağrılır.
  void handleFollowScroll(ScrollNotification notification) {
    switch (notification) {
      case ScrollStartNotification(:final dragDetails):
        // Parmakla başlatılan kaydırma ses çalarken takibi durdurur.
        if (dragDetails != null &&
            !_isAutoScrolling &&
            ref.read(audioProvider).isActive) {
          _userScrolled = true;
          _resumeTimer?.cancel();
        }
      case ScrollEndNotification():
        // Takip kalıcı olarak kapanmaz — kullanıcı biraz sonra dinlemeye
        // döndüğünde metnin yine kendiliğinden akmasını bekler. Süre,
        // "baktım ve döndüm" ile "burayı okuyorum" arasını ayıracak kadar
        // uzun, kullanıcıyı bekletmeyecek kadar kısa seçildi.
        if (_userScrolled) {
          _resumeTimer?.cancel();
          _resumeTimer = Timer(const Duration(seconds: 6), () {
            if (!mounted) return;
            _userScrolled = false;
            // Takip açılınca çalan ayete dönülür; aksi halde kullanıcı
            // sıradaki ayet gelene kadar eski yerde kalırdı.
            _lastFollowed = null;
            followPlaying();
          });
        }
      default:
        break;
    }
  }

  /// Tilavet sırasında dokunulan kelimeye atlar.
  ///
  /// Ayet çalan kuyrukta yoksa (kuyruk daha ileriden başlamış ya da başka
  /// bir şey çalıyor) [restart] dinlemeyi o ayetin o kelimesinden yeniden
  /// başlatır; verilen süre kelimenin ayet içindeki başlangıcıdır.
  Future<void> jumpToWord({
    required int surahNumber,
    required int ayahNumber,
    required int word,
    required Future<void> Function(Duration startAt) restart,
  }) async {
    final audio = ref.read(audioProvider.notifier);
    final jumped = await audio.seekToWord(
      surahNumber: surahNumber,
      ayahNumber: ayahNumber,
      displayWord: word,
    );
    if (jumped || !mounted) return;
    await restart(
      audio.wordStart(
        surahNumber: surahNumber,
        ayahNumber: ayahNumber,
        displayWord: word,
      ),
    );
  }

  void _centerOn(int index) {
    final itemCount = followItemCount;
    if (itemCount == null) return;
    _isAutoScrolling = true;
    centerOnItem(
      controller: followController,
      positions: followPositions,
      index: index,
      itemCount: itemCount,
      extents: followExtents,
    ).whenComplete(() {
      if (mounted) _isAutoScrolling = false;
    });
  }
}
