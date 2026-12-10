/// Ayet işaretlerini (yer imi, vurgu, not) değiştiren taraf.
///
/// Sure okuma ekranı işaretleri sure başına, plan ekranı gün başına tutar;
/// ikisi de bu arayüzü uygular ve aşağıdaki yapraklar ikisinde de aynı
/// çalışır.
abstract interface class AyahMarksEditor {
  Future<void> toggleBookmark(int ayahId);
  Future<void> setHighlight(int ayahId, int? color);
  Future<void> setNote(int ayahId, String? note);
}
