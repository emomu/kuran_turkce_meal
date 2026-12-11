import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/app_providers.dart';
import '../../../data/models/ayah.dart';
import '../../../data/models/user_marks.dart';
import '../../roots/view/root_detail_screen.dart';
import '../../roots/widgets/word_picker_sheet.dart';
import '../widgets/ayah_actions_sheet.dart';
import '../widgets/note_editor_sheet.dart';
import '../widgets/reader_settings_sheet.dart';
import 'ayah_marks_editor.dart';

export 'ayah_marks_editor.dart';

/// Ayete uzun basınca açılan işlem yaprağı.
///
/// [marks] işaret haritasını veren sağlayıcıdır; yaprak onu canlı izler ve
/// içeriden yapılan bir değişiklik (örn. yer imi) yaprak kapanmadan görünür.
void showAyahActions({
  required BuildContext context,
  required WidgetRef ref,
  required Ayah ayah,
  required String surahName,
  required ProviderListenable<Map<int, AyahMark>> marks,
  required AyahMarksEditor editor,
  required VoidCallback onListenFromHere,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (_, sheetRef, _) {
        // Ayet haritadaki bir yeri anıyorsa menüde "Haritada göster" çıkar.
        // Birden çok yer anıyorsa en belirgini (kutsal mekân) seçilir.
        final place = sheetRef
            .watch(placeDataProvider)
            .valueOrNull
            ?.forAyah(ayah.id)
            .firstOrNull;
        return AyahActionsSheet(
          ayah: ayah,
          surahName: surahName,
          mark: sheetRef.watch(marks)[ayah.id],
          onToggleBookmark: () => editor.toggleBookmark(ayah.id),
          onSetHighlight: (color) => editor.setHighlight(ayah.id, color),
          onEditNote: () => showNoteEditor(
            context: context,
            ayah: ayah,
            surahName: surahName,
            initialNote: ref.read(marks)[ayah.id]?.note,
            editor: editor,
          ),
          onAnalyseRoots: () => showWordPicker(
            context: context,
            ayah: ayah,
            surahName: surahName,
          ),
          onListenFromHere: onListenFromHere,
          placeName: place?.nameFor(context.locale.languageCode),
          onShowOnMap: place == null
              ? null
              : () => context.push('/mekanlar?yer=${place.id}'),
        );
      },
    ),
  );
}

void showNoteEditor({
  required BuildContext context,
  required Ayah ayah,
  required String surahName,
  required String? initialNote,
  required AyahMarksEditor editor,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => NoteEditorSheet(
      ayah: ayah,
      surahName: surahName,
      initialNote: initialNote,
      onSave: (note) => editor.setNote(ayah.id, note),
    ),
  );
}

/// Ayetin kelimelerini gösterir; seçilen kelimenin kök detayına götürür.
///
/// Gezinme, yaprağın değil açan ekranın gezinginiyle yapılır: kelime
/// seçildiğinde yaprak önce kapanır, kapanmış bir yaprağın context'i ise
/// artık ağaçta değildir ve `Navigator.of` üzerinden gezinme başarısız
/// olurdu.
void showWordPicker({
  required BuildContext context,
  required Ayah ayah,
  required String surahName,
}) {
  final navigator = Navigator.of(context);

  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => WordPickerSheet(
      ayah: ayah,
      surahName: surahName,
      onSelect: (word) => navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => RootDetailScreen(
            rootArabic: word.root,
            // Kullanıcı kendi ayetini listede bulabilsin.
            focusSurah: word.surahNumber,
            focusAyah: word.ayahNumber,
          ),
        ),
      ),
    ),
  );
}

void showReaderSettings(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const ReaderSettingsSheet(),
  );
}
