"""App Store görsellerini SVG olarak üretir.

Çıktılar Figma'ya sürükle-bırak ile aktarılır; her <g id="..."> Figma'da
adlandırılmış bir katman olur, metinler düzenlenebilir kalır.

    python3 store_assets/generate.py

Renkler ve yazı tipleri lib/core/theme/ ile birebir aynıdır.
"""

from __future__ import annotations

import math
from pathlib import Path
from xml.sax.saxutils import escape

OUT = Path(__file__).parent / "app_store"

# lib/core/theme/app_colors.dart
LIGHT = dict(
    bg="#FAF9F6", surface="#FFFEFB", sunken="#F1EFEA", ink="#1C1B18",
    muted="#6B6862", faint="#9C9891", divider="#E6E3DC", accent="#3F6B54",
    gold="#9A7424", bezel="#1C1B18", bezel_edge="#1C1B18",
)
DARK = dict(
    bg="#14130F", surface="#1D1C18", sunken="#262420", ink="#EDEAE3",
    muted="#9A968D", faint="#6A665E", divider="#2E2C27", accent="#7FB394",
    gold="#E6C47A", bezel="#0B0A08", bezel_edge="#3A3832",
)

SERIF = "Source Serif 4"
SANS = "Inter"


def pointed_arch(x: float, y: float, w: float, bottom: float, r: float) -> str:
    """Sivri (Osmanlı) kemer. `y` tepe noktası, `r` yay yarıçapı (>= w/2)."""
    s = math.sqrt(r * r - (r - w / 2) ** 2)
    return (
        f"M{x:.1f} {bottom:.1f} V{y + s:.1f} "
        f"A{r:.1f} {r:.1f} 0 0 1 {x + w / 2:.1f} {y:.1f} "
        f"A{r:.1f} {r:.1f} 0 0 1 {x + w:.1f} {y + s:.1f} "
        f"V{bottom:.1f} Z"
    )


def text(x, y, s, *, size, color, family=SANS, weight=400, anchor="middle",
         spacing=0.0, ident=None):
    idattr = f' id="{ident}"' if ident else ""
    return (
        f'<text{idattr} x="{x}" y="{y}" font-family="{family}" '
        f'font-size="{size}" font-weight="{weight}" fill="{color}" '
        f'text-anchor="{anchor}" letter-spacing="{spacing}">{escape(s)}</text>'
    )


def illustration_slot(path_d: str, c: dict, label: str, ident: str,
                      label_xy: tuple[float, float]) -> str:
    """AI illüstrasyonunun yerleşeceği şekil.

    Figma'da şekli seçip "Make image" ile doldurun; doldurulunca etiket ve
    kesikli çizgi katmanını silin.
    """
    lx, ly = label_xy
    return f"""
  <g id="{ident}">
    <path id="{ident}-sekil" d="{path_d}" fill="{c['sunken']}"/>
    <g id="{ident}-rehber (doldurunca sil)">
      <path d="{path_d}" fill="none" stroke="{c['accent']}" stroke-opacity="0.45"
            stroke-width="3" stroke-dasharray="14 12"/>
      {text(lx, ly, label, size=26, color=c['accent'], weight=600, spacing=1.5)}
    </g>
  </g>"""


def phone(x: float, y: float, w: float, c: dict, screen_label: str) -> str:
    """iPhone çerçevesi. Ekran katmanına ekran görüntüsünü fill olarak koyun."""
    h = w * 2622 / 1206
    bez = w * 0.028
    rx = w * 0.145
    sx, sy, sw, sh = x + bez, y + bez, w - 2 * bez, h - 2 * bez
    island_w, island_h = sw * 0.30, sw * 0.088
    return f"""
  <g id="telefon">
    <rect id="telefon-govde" x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}"
          rx="{rx:.1f}" fill="{c['bezel']}" stroke="{c['bezel_edge']}" stroke-width="3"/>
    <rect id="EKRAN — ekran görüntüsünü buraya fill olarak koy" x="{sx:.1f}" y="{sy:.1f}"
          width="{sw:.1f}" height="{sh:.1f}" rx="{rx - bez:.1f}" fill="{c['surface']}"/>
    <g id="ekran-rehber (görüntüyü koyunca sil)">
      {text(x + w / 2, sy + sh / 2 - 20, screen_label, size=34, color=c['faint'], weight=600)}
      {text(x + w / 2, sy + sh / 2 + 32, "1206 × 2622 ekran görüntüsü", size=26, color=c['faint'])}
    </g>
    <rect id="dynamic-island" x="{x + w / 2 - island_w / 2:.1f}" y="{sy + sw * 0.03:.1f}"
          width="{island_w:.1f}" height="{island_h:.1f}" rx="{island_h / 2:.1f}" fill="#000"/>
  </g>"""


def svg(w: int, h: int, body: str, bg: str, title: str) -> str:
    return f"""<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
  <title>{escape(title)}</title>
  <rect id="zemin" width="{w}" height="{h}" fill="{bg}"/>{body}
</svg>
"""


# --------------------------------------------------------------- Ekran görüntüleri

SCREENS = [
    dict(slug="01-okuyucu", theme=LIGHT, eyebrow="TÜRKÇE MEAL",
         title=["Kur’an’ı kendi", "dilinde anla"],
         sub=["Arapça metin ve meal yan yana,", "göz yormayan sade bir sayfada."],
         screen="Okuyucu ekranı", prompt="P1"),
    dict(slug="02-inis-sirasi", theme=LIGHT, eyebrow="İNİŞ SIRASI",
         title=["Vahyin indiği", "sırayla oku"],
         sub=["Sureleri mushaf ya da iniş sırasına", "göre tek dokunuşla diz."],
         screen="Ana sayfa · İniş sırası", prompt="P2"),
    dict(slug="03-kok-analizi", theme=LIGHT, eyebrow="KÖK ANALİZİ",
         title=["Bir kelimenin", "izini sür"],
         sub=["Arapça kökün Kur’an’daki her", "geçişini bir arada gör."],
         screen="Kök detayı", prompt="P3"),
    dict(slug="04-fihrist-kissalar", theme=LIGHT, eyebrow="FİHRİST · KISSALAR",
         title=["Aradığın konu", "hangi ayette?"],
         sub=["Konulara göre fihrist ve iniş", "sırasıyla peygamber kıssaları."],
         screen="Keşfet", prompt="P4"),
    dict(slug="05-asistan", theme=LIGHT, eyebrow="MEAL ASİSTANI",
         title=["Aklındakini sor,", "ayeti bul"],
         sub=["Bir konu ya da durum yaz; asistan", "mealde arayıp ayetleri getirsin."],
         screen="Asistan", prompt="P5"),
    dict(slug="06-planlar-gece", theme=DARK, eyebrow="OKUMA PLANLARI · TİLAVET",
         title=["Her gün", "biraz daha"],
         sub=["Kendi temponda oku, hafızdan dinle;", "gece teması gözünü yormaz."],
         screen="Plan / koyu tema okuyucu", prompt="P6"),
]


def screenshot(s: dict) -> str:
    c = s["theme"]
    W, H = 1206, 2622
    cx = W / 2
    parts = ['\n  <g id="metin">']
    parts.append(text(cx, 236, s["eyebrow"], size=32, color=c["accent"], weight=600,
                      spacing=4, ident="ust-etiket"))
    for i, line in enumerate(s["title"]):
        parts.append(text(cx, 372 + i * 110, line, size=96, color=c["ink"],
                          family=SERIF, weight=600, spacing=-1.5,
                          ident=f"baslik-{i + 1}"))
    for i, line in enumerate(s["sub"]):
        parts.append(text(cx, 600 + i * 56, line, size=40, color=c["muted"],
                          ident=f"alt-metin-{i + 1}"))
    parts.append("  </g>")

    arch_w = 1000
    arch = pointed_arch((W - arch_w) / 2, 730, arch_w, H, 560)
    parts.append(illustration_slot(arch, c, f"AI İLLÜSTRASYON · {s['prompt']}",
                                   "illustrasyon", (cx, 820)))
    parts.append(phone(213, 900, 780, c, s["screen"]))
    return svg(W, H, "\n".join(parts), c["bg"], s["slug"])


# ----------------------------------------------------------------------- Başlık

def header() -> str:
    c = LIGHT
    W, H = 3840, 1646
    cx = W / 2
    parts = []

    # Yanlardaki illüstrasyon kemerleri — dar kırpımda kesilebilirler,
    # bu yüzden metin taşımazlar.
    left = pointed_arch(120, 300, 840, H, 480)
    right = pointed_arch(W - 120 - 840, 300, 840, H, 480)
    parts.append(illustration_slot(left, c, "AI İLLÜSTRASYON · H1", "illustrasyon-sol",
                                   (120 + 420, 410)))
    parts.append(illustration_slot(right, c, "AI İLLÜSTRASYON · H2", "illustrasyon-sag",
                                   (W - 120 - 420, 410)))

    # Küçük ara kemerler: ritim için, düz renk.
    for i, x in enumerate((1010, W - 1010 - 110)):
        parts.append(f'  <path id="ara-kemer-{i + 1}" d="{pointed_arch(x, 1180, 110, H, 64)}" '
                     f'fill="{c["accent"]}" fill-opacity="0.12"/>')

    parts.append('  <g id="metin">')
    parts.append(text(cx, 560, "KUR’AN-I KERİM · TÜRKÇE MEAL", size=46, color=c["accent"],
                      weight=600, spacing=7, ident="ust-etiket"))
    parts.append(text(cx, 760, "Kur’an’ı kendi dilinde,", size=136, color=c["ink"],
                      family=SERIF, weight=600, spacing=-2.5, ident="baslik-1"))
    parts.append(text(cx, 930, "indiği sırayla oku", size=136, color=c["ink"],
                      family=SERIF, weight=600, spacing=-2.5, ident="baslik-2"))
    parts.append(text(cx, 1060, "Meal · kök analizi · fihrist · tilavet — metin çevrimdışı",
                      size=54, color=c["muted"], ident="alt-metin"))
    parts.append("  </g>")

    # Güvenli alan rehberi — dışa aktarmadan önce gizle.
    parts.append(f'''  <g id="REHBER güvenli alan (dışa aktarmadan önce gizle)">
    <rect x="{cx - 880}" y="380" width="1760" height="840" fill="none" stroke="#C0483C"
          stroke-width="3" stroke-dasharray="18 14"/>
  </g>''')
    return svg(W, H, "\n".join(parts), c["bg"], "header-3840x1646")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "header-3840x1646.svg").write_text(header(), encoding="utf-8")
    for s in SCREENS:
        (OUT / f"iphone-{s['slug']}-1206x2622.svg").write_text(screenshot(s), encoding="utf-8")
    print(f"{1 + len(SCREENS)} dosya → {OUT}")


if __name__ == "__main__":
    main()
