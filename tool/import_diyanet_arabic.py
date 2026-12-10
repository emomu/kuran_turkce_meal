#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Ekranda gösterilen Arapça metni Diyanet mushafı yazımına geçirir.

Kullanım (proje kökünden):
    curl -L -o /tmp/kuran.json \\
      https://raw.githubusercontent.com/alperenugus/Kuran/ccc6caa2a1f7cf213b84a5b6b86a4a337105f6b8/kuran.json
    python3 tool/import_diyanet_arabic.py /tmp/kuran.json            # rapor
    python3 tool/import_diyanet_arabic.py /tmp/kuran.json --write    # yazar

NEDEN
-----
Türkiye'de basılan mushaflar Medine mushafından farklı bir imlayla
yazılır: "قَوۡمٗا مَّآ" yerine "قَوْمًا مَٓا", "إِنَّ" yerine "اِنَّ",
uzun î için esre-i memdude ("الرَّح۪يمِ"), secâvend durakları. Uygulama
Türkiye'deki okuyucuya hitap ettiği için metin, kullanıcının elindeki
mushafla aynı görünmelidir; Medine imlası "gereksiz şedde" gibi hata
sanılıyordu.

KAYNAK
------
alperenugus/Kuran (CC BY 4.0): Diyanet İşleri Başkanlığı'nın mushaf
sayfa verisi (kuran.diyanet.gov.tr/mushaf), basılı Bilgisayar Hatlı
mushafla kelime kelime karşılaştırılmış. Standart Unicode alanı
(`text_unicode`) kullanılır; Diyanet'in kendi fontu (Shaikh Hamdullah)
yeniden dağıtıma kapalı olduğu için metin SIL OFL lisanslı Scheherazade
New'den türetilen Kuran Naskh ile çizilir (bkz. build_arabic_font.py). Sabitlenmiş sürüm yukarıdaki adresteki commit'tir.

KELİME SIRASI
-------------
Tilavet kelime vurgusu (`assets/data/segments.bin`) ve kök verisi Medine
metninin kelime sırasıyla üretilir (bkz. `tool/arabic_medina.json`,
`build_segments.py`, `build_roots.py`). İki imla 396 ayette kelimeyi
farklı böler: Medine'de tek kelime olan "يَٰٓأَيُّهَا" Diyanet'te
"یَٓا اَیُّهَا"; Medine'de iki kelime olan "ذُو ٱلۡفَضۡلِ" Diyanet'te
"ذُوالْفَضْلِ". Kelimeler harf iskeletleri hizalanarak eşlenir:

  * `assets/data/word_map.json`: Medine kelime sırası -> Diyanet kelime
    sıraları. Yalnızca eşlemenin birebir olmadığı ayetler yazılır.
  * `assets/data/roots.json`: kelime sırası (`w`) ve biçimi (`a`) Diyanet
    metnine çevrilir. `build_roots.py` yeniden çalıştırılırsa bu araç da
    ardından yeniden çalıştırılmalıdır; çevrilmiş dosyayı ikinci kez
    çevirmemek için `orthography` alanına bakılır.
"""
import argparse
import difflib
import json
import os
import sys
import unicodedata

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDINA = os.path.join(ROOT, 'tool', 'arabic_medina.json')
AYAHS = os.path.join(ROOT, 'assets', 'data', 'ayahs.json')
ROOTS = os.path.join(ROOT, 'assets', 'data', 'roots.json')
WORD_MAP = os.path.join(ROOT, 'assets', 'data', 'word_map.json')

ORTHOGRAPHY = 'diyanet'

# İki imlada aynı sesi taşıyan harf biçimleri tek biçime indirilir;
# hemze ve tatvil düşer. Yalnızca hizalama içindir, metne yazılmaz.
LETTER_MAP = str.maketrans({
    'ٱ': 'ا', 'أ': 'ا', 'إ': 'ا', 'آ': 'ا', 'ٲ': 'ا', 'ٳ': 'ا',
    'ى': 'ي', 'ی': 'ي', 'ۍ': 'ي', 'ئ': 'ي', 'ؤ': 'و', 'ۥ': 'و', 'ۦ': 'ي',
    'ء': '', 'ـ': '', 'ة': 'ه',
})


def skeleton(word):
    """Kelimenin harekesiz, sadeleştirilmiş harf iskeleti."""
    letters = (c for c in unicodedata.normalize('NFC', word)
               if unicodedata.category(c) == 'Lo')
    return ''.join(letters).translate(LETTER_MAP)


def align(medina_words, diyanet_words):
    """Her Medine kelimesi için {Diyanet kelime sırası: ortak harf sayısı}."""
    ms, mi = '', []
    for i, w in enumerate(medina_words):
        s = skeleton(w)
        ms += s
        mi += [i] * len(s)
    ds, di = '', []
    for j, w in enumerate(diyanet_words):
        s = skeleton(w)
        ds += s
        di += [j] * len(s)

    hits = [dict() for _ in medina_words]
    matcher = difflib.SequenceMatcher(None, ms, ds, autojunk=False)
    for a, b, n in matcher.get_matching_blocks():
        for k in range(n):
            h = hits[mi[a + k]]
            h[di[b + k]] = h.get(di[b + k], 0) + 1

    for i, h in enumerate(hits):
        if not h:
            # Ortak harf yoksa orantılı konum; pratikte görülmedi.
            j = round(i * len(diyanet_words) / max(1, len(medina_words)))
            h[min(len(diyanet_words) - 1, j)] = 0
    return hits


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kuran_json', help="alperenugus/Kuran kuran.json")
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()

    source = json.load(open(args.kuran_json, encoding='utf-8'))
    diyanet = {
        (s['number'], a['ayah']): ' '.join(a['text_unicode'].split())
        for s in source['surahs'] for a in s['ayahs']
    }
    if len(diyanet) != 6236:
        sys.exit('Beklenen 6236 ayet, bulunan %d' % len(diyanet))

    medina_rows = json.load(open(MEDINA, encoding='utf-8'))
    ayahs = json.load(open(AYAHS, encoding='utf-8'))
    if [a['id'] for a in ayahs] != [m['id'] for m in medina_rows]:
        sys.exit('ayahs.json ile arabic_medina.json aynı blokları taşımıyor')

    word_map = {}
    best = {}  # (sure, ayet) -> Medine sırası -> en çok örtüşen Diyanet sırası
    split_count = 0

    for a, m in zip(ayahs, medina_rows):
        lines = m['arabic'].split('\n')
        out_lines = []
        for i, line in enumerate(lines):
            key = (m['surah_number'], m['ayah_number'] + i)
            dy = diyanet[key]
            mw, dw = line.split(), dy.split()
            hits = align(mw, dw)
            mapping = [sorted(h) for h in hits]
            best[key] = [max(h, key=lambda j: (h[j], -j)) for h in hits]
            if mapping != [[i] for i in range(len(mw))]:
                word_map['%d:%d' % key] = mapping
                split_count += 1
            out_lines.append(dy)
        a['arabic'] = '\n'.join(out_lines)

    roots = json.load(open(ROOTS, encoding='utf-8'))
    remap_roots = roots.get('orthography') != ORTHOGRAPHY
    if remap_roots:
        verse_words = {
            key: diyanet[key].split() for key in diyanet
        }
        for w in roots['words']:
            key = (w['s'], w['v'])
            j = best[key][w['w']]
            w['w'] = j
            w['a'] = verse_words[key][j]
        # Alan, sürüm bilgisinin hemen ardına yazılsın diye sıra korunur.
        roots = {'version': roots['version'], 'orthography': ORTHOGRAPHY,
                 **{k: v for k, v in roots.items() if k != 'version'}}

    print('Ayet: %d, eşlemesi birebir olmayan: %d' % (len(diyanet), split_count))
    print('Kök verisi: %s' % ('çevrilecek' if remap_roots else 'zaten Diyanet imlasında'))

    if not args.write:
        return 0

    compact = dict(ensure_ascii=False, separators=(',', ':'))
    with open(AYAHS, 'w', encoding='utf-8') as f:
        json.dump(ayahs, f, **compact)
    with open(WORD_MAP, 'w', encoding='utf-8') as f:
        json.dump(word_map, f, **compact)
    with open(ROOTS, 'w', encoding='utf-8') as f:
        json.dump(roots, f, **compact)
    print('Yazıldı.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
