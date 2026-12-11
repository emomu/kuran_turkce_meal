"""Yerlerin bugünkü sınırlarını OpenStreetMap'ten indirir.

tool/places_source.json'da 'osm' alanı olan her kayıt için (ör. "R12429517"
= Mekke şehir sınırı) Nominatim'den çokgeni alır, sadeleştirir ve
tool/boundaries/<kimlik>.geojson olarak kaydeder. tool/build_places.py bu
dosyaları okur; uygulama derlenirken internet gerekmez. Yalnızca sınırları
yenilemek için yeniden çalıştırılır.

Veri © OpenStreetMap katkıcıları, ODbL 1.0 (bkz. Kaynaklar sayfası).

- Nokta (N…): yalnızca konum alınır (ör. Cûdî Dağı zirvesi).
- Çizgi (Mes'a gibi): orta noktası alınır.
- 'osm_clip_land': true ise çokgen karayla kesilir — ülke ve kıyı sınırları
  OSM'de karasularını da kapsar, haritada denize taşardı.

Kullanım (shapely gerekir; Nominatim kuralı gereği istekler arası 1 sn):
  python3 tool/fetch_boundaries.py <natural-earth-klasörü> [kimlik ...]
"""

import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

from shapely.geometry import mapping, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'tool' / 'places_source.json'
OUT = ROOT / 'tool' / 'boundaries'
USER_AGENT = 'quran-places-build-tool/1.0'


def fetch(ref):
    query = urllib.parse.urlencode({
        'osm_ids': ref,
        'format': 'geojson',
        'polygon_geojson': 1,
    })
    request = urllib.request.Request(
        f'https://nominatim.openstreetmap.org/lookup?{query}',
        headers={'User-Agent': USER_AGENT},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        features = json.load(response)['features']
    if not features:
        raise SystemExit(f'{ref}: OSM\'de bulunamadı')
    return features[0]


def rounded(geom, digits):
    def walk(c):
        if isinstance(c[0], (int, float)):
            return [round(c[0], digits), round(c[1], digits)]
        return [walk(x) for x in c]
    m = mapping(geom)
    return {'type': m['type'], 'coordinates': walk(m['coordinates'])}


def main():
    land_dir = Path(sys.argv[1])
    only = set(sys.argv[2:])
    land = None
    OUT.mkdir(exist_ok=True)

    for place in json.loads(SOURCE.read_text())['places']:
        ref = place.get('osm')
        if not ref or (only and place['id'] not in only):
            continue
        feature = fetch(ref)
        time.sleep(1.1)
        geom = shape(feature['geometry'])
        name = feature['properties'].get('display_name', '')

        if geom.geom_type in ('Point', 'LineString', 'MultiLineString'):
            point = geom.representative_point() if geom.geom_type == 'Point' \
                else geom.interpolate(0.5, normalized=True) \
                if geom.geom_type == 'LineString' else geom.centroid
            out = {'type': 'Point',
                   'coordinates': [round(point.x, 6), round(point.y, 6)]}
        else:
            if place.get('osm_clip_land'):
                if land is None:
                    features = json.loads(
                        (land_dir / 'ne_10m_land.geojson').read_text())['features']
                    land = unary_union([shape(f['geometry']) for f in features])
                geom = geom.intersection(land)
            # Tolerans alanın büyüklüğüne göre: ülke ölçeğinde ~1 km, mescit
            # ölçeğinde birkaç metre. Ayrıntı ekranda görünmeyecek kadar küçük
            # olunca atılır, dosya küçük kalır.
            minx, miny, maxx, maxy = geom.bounds
            span = max(maxx - minx, maxy - miny)
            geom = geom.simplify(span * 0.0015, preserve_topology=True)
            digits = 6 if span < 0.05 else 4 if span < 2 else 3
            out = rounded(geom, digits)

        path = OUT / f'{place["id"]}.geojson'
        path.write_text(json.dumps({
            'type': 'Feature',
            'properties': {'osm': ref, 'name': name},
            'geometry': out,
        }, ensure_ascii=False, separators=(',', ':')))
        print(f'{place["id"]:16} {ref:12} {out["type"]:13} '
              f'{path.stat().st_size // 1024:4} KB  {name[:50]}')


if __name__ == '__main__':
    main()
