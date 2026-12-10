#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Kur'an metni fontunu (Kuran Naskh) Scheherazade New'den üretir.

Kullanım (proje kökünden; fontTools gerekir: pip install fonttools):
    curl -L -o /tmp/sch.zip \\
      https://github.com/silnrsi/font-scheherazade/releases/download/v4.500/ScheherazadeNew-4.500.zip
    unzip -o /tmp/sch.zip -d /tmp/sch
    python3 tool/build_arabic_font.py \\
      /tmp/sch/ScheherazadeNew-4.500/ScheherazadeNew-Regular.ttf

Çıktı: assets/fonts/KuranNaskh-Regular.ttf, ve aynı dosyanın iOS ve
Android widget kopyaları.

NEDEN
-----
Metin Diyanet mushafı imlasındadır (bkz. tool/import_diyanet_arabic.py).
Scheherazade New bu imlanın bütün işaretlerini kapsayan açık lisanslı
fontlardan biridir, ama harekeyi her harfin hemen üstüne koyar: kısa
harflerde (ayın, be, mim) hareke alçakta, uzun harflerde (lam, elif)
yüksekte kalır. "عَلٰى" kelimesinde ayının fethası lamın üstündeki
uzatma işaretinin çok altına düşer ve bozuk görünür. Türk mushaflarında
(Osmanlı hat geleneği) harekeler aynı hizada durur.

Bu araç üstte duran harekelerin bağlanma noktalarına bir alt sınır koyar
(MARK_FLOOR): o sınırın altındaki noktalar sınıra kaldırılır, üstündekiler
değişmez. Harf şekillerine dokunulmaz.

LİSANS
------
Scheherazade New, SIL Open Font License 1.1 ile dağıtılır. Lisans
değiştirilmiş sürümün özgün font adını ("Scheherazade", "SIL")
kullanmasını yasaklar; bu yüzden font "Kuran Naskh" adıyla yeniden
adlandırılır. Telif bildirimi ve lisans korunur
(assets/fonts/OFL-KuranNaskh.txt).
"""
import os
import shutil
import sys

from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets', 'fonts', 'KuranNaskh-Regular.ttf')
COPIES = [
    os.path.join(ROOT, 'ios', 'KuranWidgets', 'KuranNaskh-Regular.ttf'),
    os.path.join(ROOT, 'android', 'app', 'src', 'main', 'res', 'font',
                 'kuran_naskh.ttf'),
]

# Font birimi (1 em = 2048). Önce 1350 denendi; kısa harflerin harekeleri
# elif ve lamelifinkilerden hâlâ alçak kaldığı için 1450'ye çıkarıldı.
MARK_FLOOR = 1450

FAMILY = 'Kuran Naskh'
POSTSCRIPT = 'KuranNaskh-Regular'


def raise_marks(font):
    """Üst harekelerin taban bağlanma noktalarını MARK_FLOOR'a kaldırır."""
    fatha = font.getBestCmap()[0x064E]
    changed = 0
    for lookup in font['GPOS'].table.LookupList.Lookup:
        for sub in lookup.SubTable:
            sub = getattr(sub, 'ExtSubTable', sub)
            if type(sub).__name__ != 'MarkBasePos':
                continue
            marks = sub.MarkCoverage.glyphs
            if fatha not in marks:
                continue
            # Fethanın sınıfı "üstte duran harekeler" sınıfıdır (ötre, cezm,
            # şedde, uzatma da aynı sınıftadır).
            above = sub.MarkArray.MarkRecord[marks.index(fatha)].Class
            for record in sub.BaseArray.BaseRecord:
                anchor = record.BaseAnchor[above]
                if anchor is not None and anchor.YCoordinate < MARK_FLOOR:
                    anchor.YCoordinate = MARK_FLOOR
                    changed += 1
    return changed


def dagger_alef_on_top(font):
    """Uzatma işaretini (hançere elif, U+0670) harfin tam üstüne koyar.

    Scheherazade'da uzatma işaretini yalnızca kendisi için ayrı bir kuralla
    (bütün harflerde) harfin yanına ve daha aşağıya taşıyan bir yerleştirme
    tablosu vardır; diğer harekelerin tablosundan sonra çalışıp onu ezer.
    Türk mushafında ise uzatma harfin tam üstünde dikey bir çizgidir ve med
    işareti (ٓ) onun da üstüne oturur ("عَلٰٓى"). O tablo `mark` özelliğinden
    çıkarılınca işaret üst harekelerin ortak tablosuyla yerleşir; med'i
    üstüne istifleyen tablo (mkmk) zaten vardır.
    """
    gpos = font['GPOS'].table
    dagger = {'uni0670', 'uni0670.large'}
    side = set()
    for index, lookup in enumerate(gpos.LookupList.Lookup):
        subs = [getattr(s, 'ExtSubTable', s) for s in lookup.SubTable]
        if subs and all(type(s).__name__ == 'MarkBasePos' and
                        set(s.MarkCoverage.glyphs) <= dagger for s in subs):
            side.add(index)
    for record in gpos.FeatureList.FeatureRecord:
        record.Feature.LookupListIndex = [
            i for i in record.Feature.LookupListIndex if i not in side]
        record.Feature.LookupCount = len(record.Feature.LookupListIndex)
    return len(side)


def rename(font):
    names = font['name']
    version = names.getDebugName(5) or ''
    for record in list(names.names):
        if record.nameID in (1, 3, 4, 6, 16, 17, 21, 22):
            names.removeNames(nameID=record.nameID)
    names.setName(FAMILY, 1, 3, 1, 0x409)
    names.setName('Regular', 2, 3, 1, 0x409)
    names.setName('%s Regular; %s' % (FAMILY, version), 3, 3, 1, 0x409)
    names.setName('%s Regular' % FAMILY, 4, 3, 1, 0x409)
    names.setName(POSTSCRIPT, 6, 3, 1, 0x409)
    names.setName(
        'Modified version of Scheherazade New by SIL Global: above-mark '
        'anchors raised for Turkish mushaf alignment. Licensed under the '
        'SIL Open Font License 1.1.',
        10, 3, 1, 0x409,
    )
    # Mac platformu kayıtları da aynı adı taşısın (iOS ad eşlemesi için).
    for nid in (1, 4, 6):
        value = names.getName(nid, 3, 1, 0x409).toUnicode()
        names.setName(value, nid, 1, 0, 0)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    font = TTFont(sys.argv[1])
    if 'Scheherazade' not in (font['name'].getDebugName(1) or ''):
        sys.exit('Girdi Scheherazade New değil')
    changed = raise_marks(font)
    removed = dagger_alef_on_top(font)
    if removed == 0:
        sys.exit('Uzatma işaretinin yan yerleşim tablosu bulunamadı')
    rename(font)
    font.save(OUT)
    for copy in COPIES:
        shutil.copyfile(OUT, copy)
    print('Kaldırılan bağlanma noktası: %d' % changed)
    print('Yazıldı: %s (+ %d kopya)' % (OUT, len(COPIES)))


if __name__ == '__main__':
    main()
