"""Mekânlar haritasının altlığını üretir.

Girdi : Natural Earth 1:10m GeoJSON dosyaları (kamu malı,
        https://github.com/nvkelso/natural-earth-vector/tree/master/geojson):
        ne_10m_land, ne_10m_lakes, ne_10m_rivers_lake_centerlines
Çıktı : assets/data/basemap.geojson

Harita çevrimdışı çalışır: internetten karo (tile) çekmek hem bağlantı ister
hem de kullanıcının baktığı bölgeyi bir sunucuya bildirir. Bunun yerine bölgenin
kara, göl ve ana nehirleri uygulamaya gömülür. Kırpılıp sadeleştirildiği için
dosya küçüktür.

Ülke sınırları bilerek konmadı: Kur'an'daki yerler bugünkü sınırlarla
anlatılmaz, sınırlar da tartışmalı olabilir.

Kullanım (shapely gerekir):
  python3 tool/build_basemap.py <natural-earth-klasörü>
"""

import json
import sys
from pathlib import Path

from shapely.geometry import box, mapping, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / 'assets' / 'data' / 'basemap.geojson'

# Yerlerin bulunduğu bölgeden (bkz. tool/build_places.py) bilerek geniş:
# harita bu sınırın dışına kaydırılamaz ama kenara yaklaşınca karanın düz bir
# çizgiyle kesildiği görünmesin diye çevresinde pay bırakılır.
BBOX = (15.0, 0.0, 70.0, 48.0)

# Sadeleştirme toleransı (derece). ~0,01° ≈ 1 km: haritanın en yakın
# yakınlaştırmasında kıyı çizgisi hâlâ düzgün görünür.
TOLERANCE = 0.01

RIVERS = {'Nile', 'Euphrates', 'Tigris', 'Jordan'}

# Küçük gölcükler harita üstünde leke gibi durur; yalnızca okunur büyüklükte
# olanlar alınır (derece kare).
MIN_LAKE_AREA = 0.01


def rounded(geom):
    """Koordinatları 3 basamağa yuvarlar (~100 m); dosyayı yarıya indirir."""
    def walk(c):
        if isinstance(c[0], (int, float)):
            return [round(c[0], 3), round(c[1], 3)]
        return [walk(x) for x in c]
    m = mapping(geom)
    return {'type': m['type'], 'coordinates': walk(m['coordinates'])}


def load(folder, name):
    return json.loads((folder / f'{name}.geojson').read_text())['features']


def main():
    folder = Path(sys.argv[1])
    clip = box(*BBOX)
    features = []

    land = unary_union([
        shape(f['geometry']).intersection(clip)
        for f in load(folder, 'ne_10m_land')
        if shape(f['geometry']).intersects(clip)
    ]).simplify(TOLERANCE, preserve_topology=True)
    features.append({
        'type': 'Feature',
        'geometry': rounded(land),
        'properties': {'layer': 'land'},
    })

    for f in load(folder, 'ne_10m_lakes'):
        # Baraj gölleri (Nasır, Atatürk, Keban…) modern yapılar; Kur'an'daki
        # yerlerin coğrafyasında yoklar.
        if f['properties'].get('featurecla') == 'Reservoir':
            continue
        g = shape(f['geometry'])
        if not g.intersects(clip):
            continue
        g = g.intersection(clip)
        if g.area < MIN_LAKE_AREA:
            continue
        features.append({
            'type': 'Feature',
            'geometry': rounded(g.simplify(TOLERANCE / 2, preserve_topology=True)),
            'properties': {'layer': 'lake', 'name': f['properties'].get('name')},
        })

    for f in load(folder, 'ne_10m_rivers_lake_centerlines'):
        name = f['properties'].get('name_en') or f['properties'].get('name')
        if name not in RIVERS:
            continue
        g = shape(f['geometry'])
        if not g.intersects(clip):
            continue
        g = g.intersection(clip).simplify(TOLERANCE, preserve_topology=False)
        if g.is_empty:
            continue
        features.append({
            'type': 'Feature',
            'geometry': rounded(g),
            'properties': {'layer': 'river', 'name': name},
        })

    OUT.write_text(json.dumps(
        {'type': 'FeatureCollection', 'bbox': list(BBOX), 'features': features},
        separators=(',', ':'),
    ))
    print(f'{OUT.relative_to(ROOT)}: {len(features)} öğe, '
          f'{OUT.stat().st_size // 1024} KB')


if __name__ == '__main__':
    main()
