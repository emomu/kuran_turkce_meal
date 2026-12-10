#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Ayet metnindeki yuvarlak tenvinleri mushaf fontunun beklediği kod
noktalarına çevirir.

Kullanım (proje kökünden):
    python3 tool/normalize_tanween.py            # ne değişeceğini gösterir
    python3 tool/normalize_tanween.py --write    # dosyayı günceller

NEDEN
-----
Metin, tenvinin idgam/ihfa ile okunduğu yerlerde yuvarlak (açık) tenvin
işaretlerini kullanır (U+08F0, U+08F1, U+08F2). Bu işaretler Unicode'a
2012'de eklendi; uygulamanın mushaf fontu (KFGQPC HAFS Uthmanic Script,
sürüm 18 — en güncel Hafs sürümü) onları içermez ve kutu çizer.

Font açık tenvini kendi kodlamasıyla taşır: Kral Fahd Mushaf
Matbaası'nın bu fontla yayımladığı metin (hafsData_v18) açık fethatanı
U+0657, açık dammetanı U+065E, açık kesratanı U+0656 ile yazar. Bu araç
da aynı eşlemeyi uygular; böylece mushaftaki "قَوۡمٗا" ile "عَذَابٌ"
arasındaki ayrım (tecvid ipucu) korunur. Eşleme matbaa metniyle 6236
ayetin tamamında birebir doğrulandı.

Eskiden yuvarlak tenvinler düz tenvine (U+064B-064D) çevriliyordu; tecvid
bilgisi siliniyor ve uygulama mushaftan farklı görünüyordu.

KELİME SINIRI
-------------
Yuvarlak tenvinden sonra gelen yalın elif/ya ayrı bir kelime gibi
yazılır ama tek kelimedir: `هُدࣰ ى` → "hüden". Dönüşüm sırasında aradaki
boşluk da kaldırılır, yoksa kelime ikiye bölünür ve tilavet kelime
vurgusunun hizalaması kayar (`assets/data/segments.bin` kelime sırasına
göre adreslenir).

Boşluk kaldırılmasaydı 6179 ayetin 1731'inde kelime sayısı değişirdi.
"""
import argparse
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Ekrandaki metin Diyanet imlasındadır (tool/import_diyanet_arabic.py);
# bu araç araçların kullandığı Medine metni üzerinde çalışır.
AYAHS = os.path.join(ROOT, 'tool', 'arabic_medina.json')

# Yuvarlak tenvin -> mushaf fontunun (KFGQPC Hafs) açık tenvin kod noktası.
TANWEEN = {
    '\u08F0': '\u0657',  # açık fethatan
    '\u08F1': '\u065E',  # açık dammetan
    '\u08F2': '\u0656',  # açık kesratan
}

# Yuvarlak tenvin + boşluk + (elif ya da elif maksûre). Boşluk kelimeyi
# bölmüş gibi görünür ama tek kelimedir; dönüşümde boşluk da yutulur.
SPLIT_TAIL = re.compile(
    '([{}]) (?=[اى])'.format(''.join(TANWEEN))
)


def convert(text: str) -> str:
    """Bir ayet metnini dönüştürür."""
    # Önce kopuk kuyruk birleştirilir, sonra kalan tenvinler çevrilir.
    # Sıra önemli: ters yapılsaydı desen artık eşleşmezdi.
    text = SPLIT_TAIL.sub(lambda m: TANWEEN[m.group(1)], text)
    return ''.join(TANWEEN.get(c, c) for c in text)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        '--write',
        action='store_true',
        help='değişikliği dosyaya yaz (varsayılan: yalnızca rapor)',
    )
    args = parser.parse_args()

    with open(AYAHS, encoding='utf-8') as f:
        ayahs = json.load(f)

    changed = 0
    marks = 0
    joins = 0
    sample = None

    for ayah in ayahs:
        original = ayah.get('arabic')
        if not original:
            continue
        marks += sum(original.count(c) for c in TANWEEN)
        joins += len(SPLIT_TAIL.findall(original))

        converted = convert(original)
        if converted != original:
            changed += 1
            if sample is None:
                sample = (ayah['surah_number'], ayah['ayah_number'],
                          original, converted)
            if args.write:
                ayah['arabic'] = converted

    print(f'Yuvarlak tenvin işareti : {marks}')
    print(f'Birleştirilen kuyruk    : {joins}')
    print(f'Etkilenen ayet          : {changed} / {len(ayahs)}')

    if sample:
        surah, number, before, after = sample
        print()
        print(f'Örnek — {surah}:{number}')
        print(f'  önce : {before[:60]}')
        print(f'  sonra: {after[:60]}')

    if args.write:
        with open(AYAHS, 'w', encoding='utf-8') as f:
            json.dump(ayahs, f, ensure_ascii=False, separators=(',', ':'))
        print()
        print(f'Yazıldı: {AYAHS}')
        print('Sonra çalıştırın: python3 tool/build_roots.py')
    else:
        print()
        print('Yazmak için: python3 tool/normalize_tanween.py --write')

    return 0


if __name__ == '__main__':
    sys.exit(main())
