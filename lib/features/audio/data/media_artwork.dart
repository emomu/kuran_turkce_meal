import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Kilit ekranı ve oynatma bildiriminde gösterilen uygulama logosu.
///
/// Sistem görseli yalnızca dosya ya da ağ adresinden okur, uygulama
/// paketindeki varlıklara erişemez. Logo bu yüzden bir kez uygulama
/// klasörüne yazılır ve adresi bütün ayetlerde paylaşılır.
class MediaArtwork {
  MediaArtwork._();

  static const _asset = 'assets/images/app_logo.png';

  /// Logo değişirse dosya adı da değişmeli; yoksa eski kopya kullanılmaya
  /// devam eder.
  static const _fileName = 'media_artwork_v1.png';

  static Future<Uri?>? _uri;

  /// Görselin dosya adresi. Yazılamazsa null döner ve bildirim görselsiz
  /// açılır; tilavet bunun yüzünden durmamalı.
  static Future<Uri?> uri() => _uri ??= _prepare();

  static Future<Uri?> _prepare() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_fileName');
      if (!file.existsSync()) {
        final data = await rootBundle.load(_asset);
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      return file.uri;
    } catch (_) {
      _uri = null;
      return null;
    }
  }
}
