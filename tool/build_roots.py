#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Kuran kök verisini uygulamanın asset biçimine dönüştürür.

Kullanım (proje kökünden):
    python3 tool/build_roots.py

Girdiler
--------
tool/roots_data/quran-morphology.txt
    Quranic Arabic Corpus 0.4 morfolojik çözümlemesi. Depoya dahil DEĞİLDİR
    (6 MB); ilk çalıştırmadan önce indirin:

        curl -L -o tool/roots_data/quran-morphology.txt \
          https://raw.githubusercontent.com/mustafa0x/quran-morphology/master/quran-morphology.txt

tool/roots_data/roots_tr_merged.json
    Türkçe kök anlamları (Kuran-Rehberi reposundan birleştirildi).
tool/roots_data/missing_tr.json
    Korpusta olup sözlükte bulunmayan 57 kökün elle yazılmış anlamı.
tool/roots_data/synonyms_tr.json
    Sık köklerin eş anlamlı ve çekimli karşılıkları. Meal içi vurgulama
    kökün Türkçe karşılığını metinde arar; tek karşılık ("söylemek")
    mealdeki çekimi ("derler") yakalayamıyordu.
tool/roots_data/word-translations-tr.json
    Lemma (kelime) çevirileri.
tool/arabic_medina.json
    Uygulamanın mevcut ayet verisi; kelime hizalaması buna göre yapılır.

Çıktı
-----
assets/data/roots.json — { version, source, letters, roots[], words[] }

LİSANS
------
Morfoloji verisi Quranic Arabic Corpus'tan gelir; GPL ile dağıtılır ve
kaynağın belirtilmesini şart koşar. Uygulamada Ayarlar ekranının altındaki
atıf satırı bu şartı karşılar (roots.sourceLabel), kaldırmayın.
"""
import json, os, re, collections

# Yollar proje köküne göredir; betik tool/ içinden de çalıştırılabilsin diye
# kök, bu dosyanın konumundan türetilir.
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, 'tool', 'roots_data')

MORPH = os.path.join(DATA, 'quran-morphology.txt')
# Kelime sırası Medine metnine göredir (ses zamanlaması ve kök çözümlemesi
# o metinle üretilir). Ekrandaki Diyanet metni ayrı tutulur; eşleme için
# bkz. tool/import_diyanet_arabic.py.
AYAHS = os.path.join(ROOT, 'tool', 'arabic_medina.json')
OUT   = os.path.join(ROOT, 'assets', 'data', 'roots.json')

# ---------------------------------------------------------------- yardımcılar

# Yuvarlak tenvin: bu işaretten sonra gelen yalın elif/ya ayrı kelime değildir.
ROUND_TANWEEN = re.compile('[ࣰࣱࣲ]')
# Sadece elif/ya + duraklama işaretlerinden oluşan artık parça.
TANWEEN_TAIL = re.compile('^[اى][ؐ-ؚۖ-ࣰۭ-ࣿ]*$')

HARAKAT = re.compile('[ؐ-ًؚ-ٰٟۖ-ࣰۭ-ࣿـ]')

def strip_harakat(s: str) -> str:
    """Harekeleri ve duraklama işaretlerini atar, iskeleti bırakır."""
    return HARAKAT.sub('', s)

# Kelime sonundaki i'rab harekesi: cümledeki görevi gösterir, kelimenin
# kendisine ait değildir.
FINAL_IRAB = re.compile('[ً-َُِْ]+$')

def canonical_lemma(lem: str) -> str:
    """Lemma'yı sondaki i'rab harekesinden arındırır.

    Korpus aynı kelimeyi cümledeki görevine göre farklı yazar: صابِر
    (özne) ve صابِرُ (merfû) aynı kelimedir ama ayrı lemma görünür ve
    türeyen kelimeler listesinde iki satıra bölünürdü.

    Yalnızca sondaki hareke atılır; kelime içindeki harekeler kalır,
    çünkü onlar kelimeyi birbirinden ayırır (عالِم "bilen" ≠ عالَم
    "evren").
    """
    trimmed = FINAL_IRAB.sub('', lem)
    # Tamamen hareke olan ya da tek harfe inen biçimlerde dokunulmaz.
    return trimmed if len(trimmed) >= 2 else lem

def normalize_letters(s: str) -> str:
    """Hemze ve elif varyantlarını tek biçime indirger."""
    for a, b in (('آ','ا'), ('أ','ا'), ('إ','ا'),
                 ('ٱ','ا'), ('ؤ','ء'), ('ئ','ء'),
                 ('ى','ي'), ('ة','ه')):
        s = s.replace(a, b)
    return s

def split_words(text: str):
    """Ayet metnini kelimelere böler, tenvin artığını önceki kelimeye yapıştırır."""
    out = []
    for tok in text.split():
        if out and ROUND_TANWEEN.search(out[-1]) and TANWEEN_TAIL.match(tok):
            out[-1] += tok
        else:
            out.append(tok)
    return out

# Arap harfi -> fonetik latin karşılığı (arama için).
# Birden çok karşılık verilebilir; kullanıcı hangisini yazarsa yazsın bulsun.
TRANSLIT = {
    'ء': ['', 'a', 'e'],          # ء hemze
    'ا': ['a', 'e', ''],          # ا elif
    'ب': ['b'],                   # ب be
    'ت': ['t'],                   # ت te
    'ث': ['s', 'th'],             # ث se
    'ج': ['c', 'j'],              # ج cim
    'ح': ['h'],                   # ح ha
    'خ': ['h', 'kh', 'x'],        # خ hı
    'د': ['d'],                   # د dal
    'ذ': ['z', 'dh'],             # ذ zel
    'ر': ['r'],                   # ر re
    'ز': ['z'],                   # ز ze
    'س': ['s'],                   # س sin
    'ش': ['s', 'sh', 'ş'],        # ش şın
    'ص': ['s'],                   # ص sad
    'ض': ['d', 'dh'],             # ض dad
    'ط': ['t'],                   # ط tı
    'ظ': ['z', 'zh'],             # ظ zı
    'ع': ['', 'a'],               # ع ayn
    'غ': ['g', 'gh', 'ğ'],        # غ gayn
    'ف': ['f'],                   # ف fe
    'ق': ['k', 'q'],              # ق kaf
    'ك': ['k'],                   # ك kef
    'ل': ['l'],                   # ل lam
    'م': ['m'],                   # م mim
    'ن': ['n'],                   # ن nun
    'ه': ['h'],                   # ه he
    'و': ['v', 'w', 'u', 'o'],    # و vav
    'ي': ['y', 'i'],              # ي ye
}

# Harf adları — arayüzdeki harf filtresi bunları etiket olarak gösterir.
LETTER_NAMES = {
    'ء': 'hemze', 'ا': 'elif', 'ب': 'be',  'ت': 'te',
    'ث': 'se',    'ج': 'cim',  'ح': 'ha',  'خ': 'hı',
    'د': 'dal',   'ذ': 'zel',  'ر': 're',  'ز': 'ze',
    'س': 'sin',   'ش': 'şın',  'ص': 'sad', 'ض': 'dad',
    'ط': 'tı',    'ظ': 'zı',   'ع': 'ayn', 'غ': 'gayn',
    'ف': 'fe',    'ق': 'kaf',  'ك': 'kef', 'ل': 'lam',
    'م': 'mim',   'ن': 'nun',  'ه': 'he',  'و': 'vav',
    'ي': 'ye',
}

# Harekeli metni Türkçe okunuşa çevirmek için ünsüz karşılıkları.
# Amaç bilimsel transkripsiyon değil, kullanıcının klavyeden yazacağı biçim:
# رَسُول -> "resul", كِتاب -> "kitab".
READING = {
    'ء': '', 'ا': 'a', 'ب': 'b', 'ت': 't', 'ث': 's', 'ج': 'c',
    'ح': 'h', 'خ': 'h', 'د': 'd', 'ذ': 'z', 'ر': 'r', 'ز': 'z',
    'س': 's', 'ش': 'ş', 'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z',
    'ع': '',  'غ': 'g', 'ف': 'f', 'ق': 'k', 'ك': 'k', 'ل': 'l',
    'م': 'm', 'ن': 'n', 'ه': 'h', 'و': 'v', 'ي': 'y',
    'ى': 'a', 'ة': 'e', 'ٱ': 'a', 'أ': 'a', 'إ': 'i', 'آ': 'a',
    'ؤ': 'v', 'ئ': 'y',
}
# Hareke -> sesli harf.
VOWELS = {
    'َ': 'e',  # fetha
    'ُ': 'u',  # damme
    'ِ': 'i',  # kesra
    'ً': 'en', # fethateyn
    'ٌ': 'un', # dammeteyn
    'ٍ': 'in', # kesrateyn
    'ٰ': 'a',  # hançer elif
}
SKIP = {'ْ', 'ّ'}  # sükun, şedde (şedde ünsüzü ikizler ama arama için gereksiz)

def turkish_reading(lemma: str) -> str:
    """
    Harekeli lemmayı kabaca Türkçe okunuşa çevirir.

    Uzun ünlüler ayrıca ele alınır: damme+vav "û", kesra+ya "î" sesidir;
    harf harf çevrilseydi "resûl" yerine "resuvl" çıkardı.
    """
    out = []
    i = 0
    chars = [c for c in lemma if c not in SKIP]
    while i < len(chars):
        ch = chars[i]
        nxt = chars[i + 1] if i + 1 < len(chars) else ''
        # Uzun ünlü çiftleri.
        if ch == 'ُ' and nxt == 'و':
            out.append('u'); i += 2; continue
        if ch == 'ِ' and nxt == 'ي':
            out.append('i'); i += 2; continue
        if ch == 'َ' and nxt in ('ا', 'ى', 'ٰ'):
            out.append('a'); i += 2; continue
        if ch in VOWELS:
            out.append(VOWELS[ch]); i += 1; continue
        if ch in READING:
            out.append(READING[ch]); i += 1; continue
        if HARAKAT.match(ch):
            i += 1; continue
        out.append(ch); i += 1
    s = ''.join(out)
    # Aynı harfin ardışık tekrarını sadeleştir ("ss" -> "s").
    s = re.sub(r'(.)\1+', r'\1', s)
    return s


def translit_variants(root: str, cap: int = 24):
    """Kökün olası latin yazımlarını üretir. 'rsl', 'rasul' değil — iskelet."""
    combos = ['']
    for ch in root:
        opts = TRANSLIT.get(ch, [ch])
        nxt = []
        for pre in combos:
            for o in opts:
                nxt.append(pre + o)
        combos = nxt
        if len(combos) > cap * 8:
            combos = combos[:cap * 8]
    seen, out = set(), []
    for c in combos:
        if c and c not in seen:
            seen.add(c)
            out.append(c)
    return out[:cap]

# ---------------------------------------------------------------- veri okuma

def load_tr_dict():
    d = {}
    d.update(json.load(open(os.path.join(DATA, 'roots_tr_merged.json'), encoding='utf-8')))
    d.update(json.load(open(os.path.join(DATA, 'missing_tr.json'), encoding='utf-8')))
    # En sık köklerin anlamları eş anlamlılarla genişletilir. Meal içi
    # vurgulama kökün Türkçe karşılığını metinde arar; tek karşılık
    # ("söylemek") mealdeki çekimi ("dediler") yakalayamıyordu.
    d.update(json.load(open(os.path.join(DATA, 'synonyms_tr.json'), encoding='utf-8')))
    return d

def load_lemma_tr():
    wt = json.load(open(os.path.join(DATA, 'word-translations-tr.json'), encoding='utf-8'))
    raw = wt.get('translations', {})
    # Lemma anahtarları harekeli; hareketsiz biçimle de erişilebilsin.
    out = {}
    for k, v in raw.items():
        out[k] = v
        out.setdefault(normalize_letters(strip_harakat(k)), v)
    return out

def lemma_meaning(lemma_tr, lem):
    """Lemma'nın Türkçe karşılığı; sözlükte yoksa None.

    Anlam harekeli biçimle aranır. Sözlük i'rab harekesini taşıyan biçimi
    de içerebildiği için (صَبَرَ) sondaki hareke geri eklenerek ikinci bir
    deneme yapılır.

    Harekesiz eşleşme denenmez: iskelet aynı olan farklı kelimeler
    çarpışıyor ve yanlış anlam veriyordu — عالِم (bilen) ile عالَم (evren)
    harekesiz ikisi de عالم.
    """
    meaning = lemma_tr.get(lem)
    if meaning:
        return meaning
    for mark in ('َ', 'ُ', 'ِ'):
        meaning = lemma_tr.get(lem + mark)
        if meaning:
            return meaning
    return None

# ------------------------------------------------------------ İngilizce anlam
#
# Kaynak, morfolojiyle aynı korpus: Quranic Arabic Corpus'un API deposundaki
# kelime kelime İngilizce çeviri ve lemma sözlüğü (kaisdukes/quranic-corpus-api,
# GPL). Depoya dahil değildir; ilk çalıştırmadan önce indirin:
#
#   B=https://raw.githubusercontent.com/kaisdukes/quranic-corpus-api/main/src/main/resources/data
#   curl -L -o tool/roots_data/qac_api/morphology.txt  $B/morphology.txt
#   curl -L -o tool/roots_data/qac_api/word-by-word.txt $B/translation/word-by-word.txt
#   curl -L -o tool/roots_data/qac_api/lemmas.txt      $B/lemmas.txt
#
# İki dosyada da satır başına bir kelime var, sırası korpusun kelime sırası;
# MORPH dosyasındaki (sure, ayet, kelime) sırasıyla birebir aynı (77.429).
# Kelimeler bu yüzden harf çevirisi tahmini yapılmadan, konumdan eşlenir.

QAC = os.path.join(DATA, 'qac_api')

# Kelime çevirisinin başında anlam taşımayan sözcükler: bağlaç, edat, yardımcı
# fiil, zamir. Korpus çevirisi kelimeyi ön ekleriyle çevirir ("and (the) men");
# kökün anlamı için yalnızca çekirdek gerekir ("men").
_EN_LEAD = set('''
and so then indeed surely verily truly the a an of to in into for by with
from on upon at as about over under against than that which who whom whose
what when while if not no nor do does did is are was were be been being am
has have had will shall would should could can may might let o
you your yours they their them we our us he his him she her it its i my me
those these this there
'''.split())
_EN_TAIL = {'them', 'you', 'him', 'her', 'it', 'us', 'me', 'of'}

def clean_gloss(g: str) -> str:
    """Korpusun kelime çevirisinden kökün anlamı için çekirdeği çıkarır."""
    g = re.sub(r'\([^)]*\)', ' ', g)
    g = re.sub(r'[,.;:!?"“”‘’]', ' ', g)
    words = [w for w in g.split() if w.strip('-–—')]
    while len(words) > 1 and words[0].lower() in _EN_LEAD:
        words.pop(0)
    while len(words) > 1 and words[-1].lower() in _EN_TAIL:
        words.pop()
    if len(words) == 1 and words[0].lower() in _EN_LEAD:
        return ''
    return ' '.join(words).strip('-–— ')

def load_english():
    """(sure, ayet, kelime) -> (Buckwalter lemma | None, kelime çevirisi);
    ve Buckwalter lemma -> sözlük anlamı. Dosyalar yoksa boş döner."""
    morph_p = os.path.join(QAC, 'morphology.txt')
    wbw_p = os.path.join(QAC, 'word-by-word.txt')
    lem_p = os.path.join(QAC, 'lemmas.txt')
    if not all(os.path.exists(p) for p in (morph_p, wbw_p, lem_p)):
        print('! İngilizce anlam dosyaları yok; "me" alanları yazılmayacak.')
        return {}, {}
    positions = []
    seen = set()
    for line in open(MORPH, encoding='utf-8'):
        parts = line.rstrip('\n').split('\t')
        if len(parts) < 4:
            continue
        try:
            key = tuple(map(int, parts[0].split(':')[:3]))
        except ValueError:
            continue
        if key not in seen:
            seen.add(key)
            positions.append(key)
    qmorph = open(morph_p, encoding='utf-8').read().splitlines()
    wbw = open(wbw_p, encoding='utf-8').read().splitlines()
    if not (len(positions) == len(qmorph) == len(wbw)):
        raise SystemExit(f'İngilizce dosyalar hizalanmıyor: {len(positions)} / '
                         f'{len(qmorph)} / {len(wbw)} kelime')
    by_pos = {}
    for key, m, g in zip(positions, qmorph, wbw):
        lm = re.search(r'LEM:(\S+)', m)
        by_pos[key] = (lm.group(1) if lm else None, g.strip())
    dictionary = {}
    for line in open(lem_p, encoding='utf-8'):
        if '\t' in line:
            k, v = line.rstrip('\n').split('\t', 1)
            dictionary[k] = v.replace('\t', ', ').strip()
    return by_pos, dictionary

def first_senses(gloss: str, n: int = 2) -> str:
    """"to come, to bring, to arrive" -> "to come, to bring"."""
    parts = [p.strip() for p in gloss.split(',') if p.strip()]
    out = []
    for p in parts:
        if p.lower() not in (x.lower() for x in out):
            out.append(p)
        if len(out) == n:
            break
    return ', '.join(out)

def load_morphology():
    """(surah, ayah) -> [ {w, form, root, lemma, pos}, ... ]"""
    verses = collections.defaultdict(dict)
    for line in open(MORPH, encoding='utf-8'):
        line = line.rstrip('\n')
        if not line:
            continue
        parts = line.split('\t')
        if len(parts) < 4:
            continue
        loc, form, tag, feat = parts[0], parts[1], parts[2], parts[3]
        try:
            s, v, w, seg = map(int, loc.split(':'))
        except ValueError:
            continue
        slot = verses[(s, v)].setdefault(w, {'form': '', 'root': None,
                                             'lemma': None, 'pos': None,
                                             'kind': None, 'vf': None,
                                             'cw': w})
        slot['form'] += form
        rm = re.search(r'ROOT:([^|]+)', feat)
        if rm and not slot['root']:
            slot['root'] = rm.group(1)
            slot['pos'] = tag
            # Kelimenin ne olduğu: türemiş biçim etiketi varsa o, yoksa
            # kaba tür (N/V/P). Etiketler korpusun kendi kısaltmaları;
            # Türkçeye çeviri uygulama tarafında yapılır, veri ham kalır.
            #
            # Sıra önemli: bir kelime hem ACT_PCPL hem ADJ olabilir
            # (ism-i fail sıfat olarak kullanılmış). Daha belirleyici olan
            # önce aranır, yoksa etiket kelimenin asıl yapısını gizler.
            for mark in ('ACT_PCPL', 'PASS_PCPL', 'VN', 'PN', 'ADJ'):
                if mark in feat.split('|'):
                    slot['kind'] = mark
                    break
            # Fiil kalıbı (bab). Arapçada kalıp anlamı değiştirir: I "yapmak",
            # II "yaptırmak", VII "yapılmak". Yalnızca fiillerde anlamlı.
            vm = re.search(r'VF:(\d+)', feat)
            if vm:
                slot['vf'] = int(vm.group(1))
        lm = re.search(r'LEM:([^|]+)', feat)
        if lm and not slot['lemma'] and rm:
            slot['lemma'] = lm.group(1)
    return verses

# ---------------------------------------------------------------- hizalama

def align(app_words, corpus_words):
    """
    Uygulama metnindeki kelimeleri korpus kelimeleriyle eşler.
    Dönen liste app_words ile aynı uzunlukta; her eleman korpus indeksi ya da None.

    Sayılar eşitse birebir eşlenir. Değilse iskelet karşılaştırmasıyla
    ilerlenir: uyuşmayan yerde kelimeler birleştirilerek denenir, çünkü
    fark daima bitişik/ayrı yazım kaynaklı (örn. "مَا لَآ" ~ "مَالَآ").
    """
    n, m = len(app_words), len(corpus_words)
    if n == m:
        return list(range(m))

    def skel(x):
        return normalize_letters(strip_harakat(x))

    a = [skel(x) for x in app_words]
    c = [skel(x) for x in corpus_words]
    res = [None] * n
    i = j = 0
    while i < n and j < m:
        if a[i] == c[j]:
            res[i] = j; i += 1; j += 1; continue
        # app tarafında bölünmüş: birkaç app kelimesi tek korpus kelimesi
        merged = a[i]
        k = i
        matched = False
        while k + 1 < n and len(merged) < len(c[j]):
            k += 1
            merged += a[k]
            if merged == c[j]:
                for t in range(i, k + 1):
                    res[t] = j
                i = k + 1; j += 1; matched = True; break
        if matched:
            continue
        # korpus tarafında bölünmüş: tek app kelimesi birkaç korpus kelimesi
        merged = c[j]
        k = j
        matched = False
        while k + 1 < m and len(merged) < len(a[i]):
            k += 1
            merged += c[k]
            if merged == a[i]:
                res[i] = j
                i += 1; j = k + 1; matched = True; break
        if matched:
            continue
        # eşleşmedi; ikisini de ilerlet
        res[i] = j
        i += 1; j += 1
    return res

# ---------------------------------------------------------------- ana akış

def main():
    tr = load_tr_dict()
    lemma_tr = load_lemma_tr()
    morph = load_morphology()
    en_by_pos, en_dict = load_english()
    ayahs = json.load(open(AYAHS, encoding='utf-8'))
    # Lemma -> İngilizce kelime çevirilerinin sıklığı; lemma -> sözlük anlamı.
    lemma_gloss_en = collections.defaultdict(collections.Counter)
    lemma_dict_en = {}

    root_occurrences = collections.defaultdict(list)  # root -> [word_index]
    root_lemmas = collections.defaultdict(collections.Counter)
    # Lemma -> tür. Türeyen kelimeler listesinde her kelimenin yanında
    # ne olduğu yazsın diye tutulur; ilk görülen tür kalır.
    root_lemma_kind = collections.defaultdict(dict)
    # Kök -> {bab: kaç kez}. Fiil kalıbı dağılımı için.
    root_forms = collections.defaultdict(collections.Counter)
    # Kök -> bab -> {fiil lemma: kaç kez}. Her kalıbın örnek fiili için:
    # "IV" tek başına bir şey anlatmıyor, أَقْرَأَ yanında anlatıyor.
    root_form_lemmas = collections.defaultdict(
        lambda: collections.defaultdict(collections.Counter))
    words_out = []
    stats = collections.Counter()

    for a in ayahs:
        sn = a['surah_number']
        lines = a['arabic'].split('\n')
        verse_nums = list(range(a['ayah_number'], a['end_ayah_number'] + 1))
        if len(lines) != len(verse_nums):
            # Beklenmedik; bloğu tek ayet gibi ele al.
            stats['satir_uyusmazligi'] += 1
            lines = ['\n'.join(lines)]
            verse_nums = verse_nums[:1]

        for vn, line in zip(verse_nums, lines):
            app_words = split_words(line)
            cmap = morph.get((sn, vn), {})
            corpus = [cmap[k] for k in sorted(cmap)]
            mapping = align(app_words, [c['form'] for c in corpus])

            for wi, (word, ci) in enumerate(zip(app_words, mapping)):
                if ci is None or ci >= len(corpus):
                    stats['eslesmeyen_kelime'] += 1
                    continue
                info = corpus[ci]
                if not info['root']:
                    continue
                root = info['root']
                idx = len(words_out)
                entry = {
                    's': sn,             # sure
                    'v': vn,             # ayet
                    'w': wi,             # ayet içindeki kelime sırası (0 tabanlı)
                    'a': word,           # uygulama metnindeki Arapça kelime
                    'r': root,           # kök
                    'l': info['lemma'] or '',
                }
                # Tür ve kalıp yalnızca varsa yazılır: 50 bin kelimenin
                # tamamına boş alan koymak dosyayı gereksiz büyütürdü.
                kind = info.get('kind') or info.get('pos')
                if kind:
                    entry['p'] = kind    # kelime türü / türetme biçimi
                if info.get('vf'):
                    entry['f'] = info['vf']  # fiil kalıbı (bab), 1-10
                words_out.append(entry)
                root_occurrences[root].append(idx)
                en = en_by_pos.get((sn, vn, info['cw']))
                if en and info['lemma']:
                    canon = canonical_lemma(info['lemma'])
                    bw, gloss = en
                    if bw and bw in en_dict:
                        lemma_dict_en.setdefault(canon, en_dict[bw])
                    core = clean_gloss(gloss)
                    if core:
                        lemma_gloss_en[canon][core] += 1
                if info['lemma']:
                    root_lemmas[root][canonical_lemma(info['lemma'])] += 1
                    # Lemma'nın hangi türde geçtiği: türeyen kelimeler
                    # listesinde "kitap (isim)" diye gösterilir.
                    if kind:
                        root_lemma_kind[root].setdefault(
                            canonical_lemma(info['lemma']), kind)
                if info.get('vf'):
                    root_forms[root][info['vf']] += 1
                    # Örnek olarak yalnızca fiiller sayılır: kalıp etiketi
                    # ism-i fail ve masdarlarda da var (مُسْتَغْفِر), ama
                    # kalıbı en açık fiil anlatır (اسْتَغْفَرَ).
                    if info.get('pos') == 'V' and info['lemma']:
                        root_form_lemmas[root][info['vf']][
                            canonical_lemma(info['lemma'])] += 1
                stats['kokler_eslesti'] += 1

    def lemma_en(lem):
        """Lemmanın İngilizce anlamı: fiilde korpus sözlüğü, yoksa Kuran'daki
        en sık çevirisi. Büyük harfli biçim yalnızca küçük harflisi hiç
        geçmiyorsa kalır ("Allah" kalır, "Men" -> "men")."""
        if lem in lemma_dict_en:
            return first_senses(lemma_dict_en[lem])
        glosses = lemma_gloss_en.get(lem, {})
        counts = collections.Counter()
        for g, c in glosses.items():
            low = g[0].lower() + g[1:]
            counts[low if low in glosses else g] += c
        return counts.most_common(1)[0][0] if counts else ''

    def root_en(root):
        """Kökün İngilizce anlamı: önce fiil anlamları, sonra sık türevler;
        en fazla üç karşılık, Türkçe anlamın biçimiyle ("okumak, Kuran")."""
        verbs, others = [], []
        # Nadir türevler kökün anlamını temsil etmez: ربب kökünde 980 "rab"
        # yanında birkaç kez geçen "Rabbis" ikinci sıraya çıkıyordu. En sık
        # türev her zaman alınır; diğerleri geçişlerin %3'ünü tutmalı.
        total = sum(root_lemmas[root].values())
        floor = max(2, total * 0.03)
        for i, (lem, n) in enumerate(root_lemmas[root].most_common()):
            if i > 0 and n < floor:
                continue
            m = lemma_en(lem)
            if not m:
                continue
            sense = first_senses(m, 1)
            target = verbs if lem in lemma_dict_en and sense.startswith('to ') else others
            target.append(sense)
        # "to pray" ile "pray" aynı anlam sayılır; ikisi birden yazılmaz.
        same = lambda x: re.sub(r'^to ', '', x.lower())
        out = []
        for sense in verbs + others:
            if same(sense) not in (same(o) for o in out):
                out.append(sense)
            if len(out) == 3:
                break
        return ', '.join(out)

    # Kök kayıtları
    roots_out = []
    for root, occ in sorted(root_occurrences.items(), key=lambda x: -len(x[1])):
        skeleton = normalize_letters(root)
        # En sık 4 türev kelimenin Türkçe okunuşu — "resul", "kitab" gibi
        # kullanıcının klavyeden yazacağı biçimler aramaya girsin.
        readings = []
        for lem, _ in root_lemmas[root].most_common(4):
            rd = turkish_reading(lem)
            if len(rd) >= 2 and rd not in readings:
                readings.append(rd)
        # Türeyen kelimeler: kökün hangi kelimelere dönüştüğü, sıklığına
        # göre. Kullanıcı kökü görüyor ama ondan ne türediğini görmüyordu;
        # "k-t-b" kökünün kitap, yazdı, yazılı olduğunu bilmek kök
        # kavramını somutlaştırır.
        #
        # 12 ile sınırlı: bazı kökler 40'tan fazla türev veriyor ve hepsini
        # yazmak hem dosyayı şişirir hem de ekranda okunmaz bir liste
        # üretir. Sık olanlar zaten kökün karakterini anlatır.
        derived = []
        for lem, n in root_lemmas[root].most_common(12):
            item = {'l': lem, 'c': n}
            meaning = lemma_meaning(lemma_tr, lem)
            if meaning:
                item['m'] = meaning
            meaning_en = lemma_en(lem)
            if meaning_en:
                item['me'] = meaning_en
            kind = root_lemma_kind[root].get(lem)
            if kind:
                item['p'] = kind
            derived.append(item)

        # Sure dağılımı: kökün hangi surelerde kaç kez geçtiği. Ekranda
        # kökün Kuran'a nasıl yayıldığını gösteren şerit buradan çizilir.
        surah_dist = collections.Counter(words_out[i]['s'] for i in occ)

        record = {
            'r': root,                                  # Arapça kök
            'n': normalize_letters(strip_harakat(root)),# normalize kök (arama)
            'm': tr.get(root, ''),                      # Türkçe anlam
            'me': root_en(root),                        # İngilizce anlam (korpus)
            'c': len(occ),                              # geçiş sayısı
            'o': occ,                                   # words[] indeksleri
            't': translit_variants(skeleton),           # fonetik iskelet yazımlar
            'k': readings,                              # Türkçe okunuşlar
            'L': sorted({c for c in skeleton}),         # içerdiği harfler
            'd': derived,                               # türeyen kelimeler
            'u': sorted(surah_dist.items()),            # [(sure, adet), ...]
        }
        # Fiil kalıpları yalnızca fiil olarak geçen köklerde yazılır;
        # isimden türeyen köklerde alan hiç olmaz.
        if root_forms[root]:
            forms = []
            for vf, n in sorted(root_forms[root].items()):
                item = {'f': vf, 'c': n}
                verbs = root_form_lemmas[root][vf]
                if verbs:
                    lem = verbs.most_common(1)[0][0]
                    item['l'] = lem
                    meaning = lemma_meaning(lemma_tr, lem)
                    if meaning:
                        item['m'] = meaning
                    meaning_en = lemma_en(lem)
                    if meaning_en:
                        item['me'] = meaning_en
                forms.append(item)
            record['b'] = forms
        roots_out.append(record)

    payload = {
        'version': 1,
        'source': 'Quranic Arabic Corpus 0.4 (GPL) — corpus.quran.com',
        'letters': [{'a': ch, 'n': name} for ch, name in
                    sorted(LETTER_NAMES.items(), key=lambda x: x[0])],
        'roots': roots_out,
        'words': words_out,
    }

    with open(OUT, 'w', encoding='utf-8') as f:
        json.dump(payload, f, ensure_ascii=False, separators=(',', ':'))

    size = os.path.getsize(OUT) / 1024 / 1024
    print(f'✓ {len(roots_out)} kök, {len(words_out)} kelime → {OUT} ({size:.2f} MB)')
    withen = sum(1 for r in roots_out if r.get('me'))
    print(f'  İngilizce anlamı olan kök: {withen}/{len(roots_out)}')
    withtr = sum(1 for r in roots_out if r['m'])
    print(f'  Türkçe anlamı olan kök: {withtr}/{len(roots_out)} '
          f'(%{withtr/len(roots_out)*100:.1f})')
    for k, v in sorted(stats.items()):
        print(f'  {k}: {v}')

if __name__ == '__main__':
    main()
