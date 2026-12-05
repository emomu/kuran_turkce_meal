import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_providers.dart';

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  final service = AppUpdateService(ref.watch(sharedPreferencesProvider));
  ref.onDispose(service.dispose);
  return service;
});

/// Android'de yeni sürüm olduğunu haber verir ve güncellemeyi arka planda
/// indirir (Google Play uygulama içi güncelleme, esnek mod).
///
/// Kontrolü uygulama değil, cihazdaki Play Store yapar; uygulama kendisi ağ
/// isteği göndermez. Gizlilik politikasındaki "ses indirmesi uygulamanın ağ
/// kullandığı tek yerdir" sözü bu yüzden geçerliliğini korur. iOS'ta Apple'ın
/// karşılığı yok; orada sürüm sorgusu uygulamanın kendi ağ isteği olurdu,
/// bu yüzden iOS'ta hiçbir şey yapılmaz (iPhone'larda otomatik güncelleme
/// zaten varsayılan olarak açık).
///
/// Akış:
///  1. Açılışta Play'e yeni sürüm olup olmadığı sorulur.
///  2. Varsa Play'in kendi onay penceresi açılır; kullanıcı kabul ederse
///     indirme arka planda sürer, uygulama kullanılmaya devam eder.
///  3. İndirme bitince [onDownloaded] çağrılır; arayüz "yeniden başlat"
///     şeridini gösterir, kullanıcı basınca [install] kurulumu başlatır.
///
/// Zorlamaz: reddedilen bir sürüm aynı sürüm için [_cooldown] boyunca
/// yeniden sorulmaz, her açılışta pencere çıkması kullanıcıyı yorardı.
class AppUpdateService {
  AppUpdateService(this._prefs);

  final SharedPreferences _prefs;

  static const _kPromptedAt = 'update_prompted_at';
  static const _kPromptedVersion = 'update_prompted_version';
  static const _cooldown = Duration(days: 3);

  StreamSubscription<InstallStatus>? _statusSub;

  /// Yalnızca Play'den kurulmuş Android sürümlerinde anlamlı. Hata ayıklama
  /// derlemesinde Play API'si hata verir; testlerde ve iOS'ta da çalışmaz.
  static bool get isSupported =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      kReleaseMode;

  /// Yeni sürüm varsa kullanıcıya sorar ve indirme bitince [onDownloaded]
  /// çağırır. Bütün hatalar yutulur: güncelleme kontrolü uygulamanın
  /// akışını hiçbir durumda bozmamalı (Play Store yoksa, sideload kurulumda
  /// ya da çevrimdışıyken API hata verir).
  Future<void> check({required VoidCallback onDownloaded}) async {
    if (!isSupported) return;
    try {
      final info = await InAppUpdate.checkForUpdate();

      // Önceki açılışta inmiş ama kurulmamış güncelleme: yalnızca şeridi
      // göster, yeniden indirme isteme.
      if (info.installStatus == InstallStatus.downloaded) {
        onDownloaded();
        return;
      }

      if (info.updateAvailability != UpdateAvailability.updateAvailable ||
          !info.flexibleUpdateAllowed) {
        return;
      }

      final version = info.availableVersionCode ?? 0;
      if (_recentlyPrompted(version)) return;
      await _markPrompted(version);

      // İndirmenin bittiği an olay akışından öğrenilir; startFlexibleUpdate
      // kullanıcı kabul ettiğinde döner, indirmenin bitmesini beklemez.
      await _statusSub?.cancel();
      _statusSub = InAppUpdate.installUpdateListener.listen((status) {
        if (status == InstallStatus.downloaded) {
          onDownloaded();
          _statusSub?.cancel();
          _statusSub = null;
        }
      }, onError: (_) {});

      final result = await InAppUpdate.startFlexibleUpdate();
      if (result != AppUpdateResult.success) {
        await _statusSub?.cancel();
        _statusSub = null;
      }
    } catch (_) {
      await _statusSub?.cancel();
      _statusSub = null;
    }
  }

  /// İnmiş güncellemeyi kurar. Uygulama Play tarafından yeniden başlatılır.
  Future<void> install() async {
    try {
      await InAppUpdate.completeFlexibleUpdate();
    } catch (_) {
      // Kurulum başlatılamadıysa bir sonraki açılışta şerit yeniden çıkar.
    }
  }

  bool _recentlyPrompted(int version) {
    if (_prefs.getInt(_kPromptedVersion) != version) return false;
    final at = _prefs.getInt(_kPromptedAt);
    if (at == null) return false;
    final since = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(at),
    );
    return since < _cooldown;
  }

  Future<void> _markPrompted(int version) async {
    await _prefs.setInt(_kPromptedVersion, version);
    await _prefs.setInt(_kPromptedAt, DateTime.now().millisecondsSinceEpoch);
  }

  void dispose() {
    _statusSub?.cancel();
    _statusSub = null;
  }
}
