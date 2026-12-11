"""Kur'an'da anılan yerleri haritaya hazırlar.

Girdi : tool/places_source.json (elle yazılır; ayetler 'sure:ayet')
Çıktı : assets/data/places.geojson

Uygulamada ayet kimlikleri meal satırlarına göre verilir (bkz.
assets/data/ayahs.json): bazı satırlar birden çok ayeti kapsar. Kaynak dosyada
ayetler okunabilir biçimde 'sure:ayet' yazılır; burada içinde geçtikleri meal
satırının kimliğine çevrilir.

Denetimler (biri tutmazsa araç hata verir, dosya yazılmaz):
- her ayet meal verisinde bulunur;
- her ayetin Türkçe ya da İngilizce mealinde yerin anahtar kelimelerinden biri
  geçer — yanlış yazılmış bir ayet numarasını yakalamak için;
- kutsal mekânın bağlı olduğu yer vardır; peygamber kimlikleri geçerlidir;
- koordinatlar haritanın kapsadığı bölgededir.

Kullanım: python3 tool/build_places.py [--show]
  --show  her ayetin mealini yazdırır (elle gözden geçirmek için).
"""

import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'tool' / 'places_source.json'
AYAHS = ROOT / 'assets' / 'data' / 'ayahs.json'
PROPHETS = ROOT / 'assets' / 'data' / 'prophets.json'
OUT = ROOT / 'assets' / 'data' / 'places.geojson'
REVIEW = ROOT / 'tool' / 'places_review.md'
SOURCES = {'vikipedi': 'Vikipedi', 'baglam': 'Bağlam (adın geçtiği ayetin devamı)'}
BOUNDARIES = ROOT / 'tool' / 'boundaries'

# Haritanın kapsadığı bölge (bkz. tool/build_basemap.py). Değişirse ikisi
# birlikte değişir.
BBOX = (25.0, 10.0, 56.0, 42.0)  # batı, güney, doğu, kuzey


def ellipse(lon, lat, rx_km, ry_km, steps=32):
    """Verilen merkez ve yarıçaplarla (km) elips halkası."""
    ry = ry_km / 111.32
    rx = rx_km / (111.32 * math.cos(math.radians(lat)))
    ring = [
        [round(lon + rx * math.cos(2 * math.pi * i / steps), 5),
         round(lat + ry * math.sin(2 * math.pi * i / steps), 5)]
        for i in range(steps)
    ]
    return ring


def ring_of(area):
    ring = ellipse(*area['ellipse']) if isinstance(area, dict) else list(area)
    if ring[0] != ring[-1]:
        ring.append(ring[0])
    return ring


def inside(point, ring):
    """Işın atma ile nokta-çokgen testi."""
    x, y = point
    hit = False
    for (x1, y1), (x2, y2) in zip(ring, ring[1:]):
        if (y1 > y) != (y2 > y) and x < (x2 - x1) * (y - y1) / (y2 - y1) + x1:
            hit = not hit
    return hit


def inside_polygon(point, rings):
    """Dış halkanın içinde, deliklerin dışında mı."""
    return inside(point, rings[0]) and not any(inside(point, h) for h in rings[1:])


def boundary_of(pid):
    """tool/fetch_boundaries.py'nin indirdiği bugünkü sınır; yoksa None."""
    path = BOUNDARIES / f'{pid}.geojson'
    if not path.exists():
        return None
    return json.loads(path.read_text())['geometry']


def parse_refs(refs):
    for ref in refs:
        surah, ayahs = ref.split(':')
        if '-' in ayahs:
            start, end = (int(x) for x in ayahs.split('-'))
        else:
            start = end = int(ayahs)
        for a in range(start, end + 1):
            yield int(surah), a


def main():
    show = '--show' in sys.argv
    source = json.loads(SOURCE.read_text())
    ayahs = json.loads(AYAHS.read_text())
    prophets = json.loads(PROPHETS.read_text())
    prophet_ids = {p['id'] for p in prophets}
    story_ids = {p['id']: set(p['ayah_ids']) for p in prophets}
    review = ['# Mekânlar — ayet dökümü', '',
              'tool/build_places.py üretir; elle düzenlenmez. Gözden geçirmek '
              'için: her yerin adının geçtiği ayetler ve ilgili ayet grupları '
              '(kaynağıyla).', '']

    # (sure, ayet) → meal satırı
    by_ref = {}
    for row in ayahs:
        for a in range(row['ayah_number'], row['end_ayah_number'] + 1):
            by_ref[(row['surah_number'], a)] = row

    places = source['places']
    ids = [p['id'] for p in places]
    errors = []
    if len(ids) != len(set(ids)):
        errors.append('yinelenen kimlik var')
    place_ids = {p['id'] for p in places if p.get('kind', 'place') == 'place'}

    features = []
    for p in places:
        pid = p['id']
        kind = p.get('kind', 'place')
        if kind not in ('place', 'site'):
            errors.append(f'{pid}: bilinmeyen tür {kind}')
        if kind == 'site' and p.get('place') not in place_ids:
            errors.append(f'{pid}: bağlı olduğu yer yok ({p.get("place")})')
        for prophet in p.get('prophet_ids', []):
            if prophet not in prophet_ids:
                errors.append(f'{pid}: bilinmeyen peygamber {prophet}')
        lon, lat = p['point']
        if not (BBOX[0] <= lon <= BBOX[2] and BBOX[1] <= lat <= BBOX[3]):
            errors.append(f'{pid}: koordinat bölge dışında {p["point"]}')
        if p.get('certainty', 'known') not in ('known', 'disputed'):
            errors.append(f'{pid}: bilinmeyen kesinlik')

        keywords = p.get('keywords', [])
        unchecked = set(p.get('unchecked', []))
        ayah_ids = []
        for surah, ayah in parse_refs(p['refs']):
            row = by_ref.get((surah, ayah))
            if row is None:
                errors.append(f'{pid}: {surah}:{ayah} meal verisinde yok')
                continue
            text = row['translation'] + ' ' + (row.get('translation_en') or '')
            ref = f'{surah}:{ayah}'
            if show:
                print(f'[{pid}] {ref} (#{row["id"]}): {row["translation"]}')
            if ref not in unchecked and not any(k in text for k in keywords):
                errors.append(f'{pid}: {ref} mealinde anahtar kelime yok')
            if row['id'] not in ayah_ids:
                ayah_ids.append(row['id'])

        # Mushaf sırası: kimlikler mushaf sırasıyla artar.
        ayah_ids.sort()

        def snippet(sa):
            row = by_ref[sa]
            return f'{sa[0]}:{sa[1]} — {row["translation"][:110]}'

        review.append(f'## {p["name"]} ({pid})')
        review.append('')
        review.append('**Adının geçtiği ayetler:** ' + ', '.join(p['refs']))
        review.append('')

        # İlgili ayetler: adı geçmese de o yerde geçen olaylar.
        related = []
        named = set(ayah_ids)
        for group in p.get('related', []):
            source = group['source']
            ids = []
            for surah, ayah in parse_refs(group['refs']):
                row = by_ref.get((surah, ayah))
                if row is None:
                    errors.append(f'{pid}: ilgili {surah}:{ayah} meal verisinde yok')
                    continue
                if source.startswith('kissa:'):
                    prophet = source.split(':', 1)[1]
                    if row['id'] not in story_ids.get(prophet, set()):
                        errors.append(f'{pid}: {surah}:{ayah} {prophet} '
                                      'kıssasında yok')
                elif source not in SOURCES:
                    errors.append(f'{pid}: bilinmeyen kaynak {source}')
                if row['id'] not in named and row['id'] not in ids:
                    ids.append(row['id'])
            ids.sort()
            if ids:
                related.append({
                    'about': group['about'],
                    'about_en': group['about_en'],
                    'source': source,
                    'ayah_ids': ids,
                })
            label = (f'Kıssalar ({source.split(":", 1)[1]})'
                     if source.startswith('kissa:') else SOURCES.get(source, source))
            first = next(parse_refs(group['refs']))
            review.append(f'- **{group["about"]}** — {", ".join(group["refs"])} '
                          f'· kaynak: {label} · {len(ids)} ayet')
            review.append(f'  - {snippet(first)}…')
        review.append('')

        props = {
            'id': pid,
            'kind': kind,
            'name': p['name'],
            'name_en': p['name_en'],
            'ayah_ids': ayah_ids,
        }
        if kind == 'site':
            props['place'] = p['place']
        if related:
            props['related'] = related
        for key in ('prophet_ids', 'certainty', 'note', 'note_en', 'label',
                    'label_en', 'aliases'):
            if key in p:
                props[key] = p[key]
        # Öncelik bugünkü sınırda (OSM); yoksa elle verilen yaklaşık alan.
        boundary = boundary_of(pid) if 'osm' in p else None
        if 'osm' in p and boundary is None:
            errors.append(f'{pid}: sınır indirilmemiş '
                          '(tool/fetch_boundaries.py çalıştırılmalı)')
        if boundary and boundary['type'] == 'Point':
            # Zirve gibi nokta kayıtları: konum OSM'den gelir.
            geometry = boundary
        elif boundary:
            polygons = (boundary['coordinates'] if boundary['type'] == 'MultiPolygon'
                        else [boundary['coordinates']])
            if not any(inside_polygon(p['point'], poly) for poly in polygons):
                errors.append(f'{pid}: ad noktası sınırın dışında')
            props['anchor'] = p['point']
            geometry = boundary
        elif 'area' in p:
            ring = ring_of(p['area'])
            if len(ring) < 4:
                errors.append(f'{pid}: alan en az üç köşe ister')
            if not inside(p['point'], ring):
                errors.append(f'{pid}: ad noktası alanın dışında')
            # Alanın kendisi geometri olur; ad ve nokta 'anchor'da durur.
            props['anchor'] = p['point']
            geometry = {'type': 'Polygon', 'coordinates': [ring]}
        else:
            geometry = {'type': 'Point', 'coordinates': p['point']}
        features.append({
            'type': 'Feature',
            'geometry': geometry,
            'properties': props,
        })

    if errors:
        print('\n'.join(errors), file=sys.stderr)
        sys.exit(1)

    REVIEW.write_text('\n'.join(review) + '\n')
    OUT.write_text(json.dumps(
        {'type': 'FeatureCollection', 'features': features},
        ensure_ascii=False, separators=(',', ':'),
    ))
    sites = sum(1 for f in features if f['properties']['kind'] == 'site')
    areas = sum(1 for f in features if f['geometry']['type'] != 'Point')
    print(f'{OUT.relative_to(ROOT)}: {len(features) - sites} yer, '
          f'{sites} kutsal mekân, {areas} alan')


if __name__ == '__main__':
    main()
