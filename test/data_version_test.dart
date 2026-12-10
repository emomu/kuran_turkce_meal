import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kuran_turkce_meal/data/db/app_database.dart';

/// Paketlenen ayet verisi değişince veritabanı sürümü de artırılmalı.
///
/// Telefondaki veritabanı yalnızca sürüm artınca yeniden kurulur. Sürüm
/// artırılmazsa yeni metin pakette durur ama kullanıcı eskisini görmeye
/// devam eder — Diyanet imlasına geçişte tam olarak bu oldu: sürüm bir
/// önceki veri değişikliğinde zaten artırılmıştı ve yeni metin hiç
/// yüklenmedi.
///
/// Veri dosyasının özeti sürümle birlikte burada tutulur. `ayahs.json`
/// değiştiyse: `AppDatabase._schemaVersion`'ı bir artırın, sonra aşağıdaki
/// tabloya yeni sürümü ve testin hata mesajındaki özeti ekleyin.
const _dataHashByVersion = <int, String>{
  5: '9ce2773e',
};

void main() {
  test('ayet verisi değiştiyse veritabanı sürümü artırılmış', () {
    final hash = _fnv1a(File('assets/data/ayahs.json').readAsBytesSync());
    final version = AppDatabase.schemaVersion;

    expect(
      _dataHashByVersion[version],
      hash,
      reason:
          'assets/data/ayahs.json değişmiş (özet $hash) ama veritabanı '
          'sürümü ($version) bu veriyle eşleşmiyor. Sürümü artırın ve '
          'tabloya ekleyin; aksi halde telefonlar eski metni gösterir.',
    );
  });
}

/// 32 bit FNV-1a özeti. Kriptografik değil; yalnızca değişikliği yakalar.
String _fnv1a(List<int> bytes) {
  var hash = 0x811c9dc5;
  for (final b in bytes) {
    hash = ((hash ^ b) * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
