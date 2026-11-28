# App Store görselleri: Figma rehberi

## Dosyalar

| Dosya | Boyut | App Store alanı |
|---|---|---|
| `header-3840x1646.svg` | 3840 × 1646 | Ürün sayfası **Header** |
| `iphone-01-okuyucu-1206x2622.svg` … `iphone-06-planlar-gece-1206x2622.svg` | 1206 × 2622 | **iPhone 6.3"** ekran görüntüleri (10'a kadar) |

SVG'ler `store_assets/generate.py` ile üretilir. Metni değiştirirseniz betiği yeniden çalıştırın ya da doğrudan Figma'da düzenleyin.

## 1. Figma'ya aktarma
1. SVG'leri Figma sayfasına sürükleyin. Her biri katmanları adlandırılmış bir frame olarak gelir.
2. Yazı tipleri: **Inter** ve **Source Serif 4** Figma'da hazır gelen Google yazı tipleri. "Missing font" uyarısı çıkarsa bu ikisini seçin.
3. Başlık ağırlıkları: başlıklar Source Serif 4 **SemiBold (600)**, üst etiketler Inter **SemiBold** ve büyük harfli.

## 2. Ekran görüntülerini yerleştirme
1. **iPhone 16 Pro** ya da **iPhone 17** simülatöründe uygulamayı açın. Bu cihazların çözünürlüğü tam olarak 1206 × 2622.
   ```
   xcrun simctl io booted screenshot ~/Desktop/okuyucu.png
   ```
   Önerilen ekranlar: okuyucu (Arapça ve meal görünür halde), ana sayfa (iniş sırası açık), kök detayı, Keşfet, asistan (bir soru ve cevabı açıkken), plan detayı (koyu tema).
2. Figma'da `EKRAN — ekran görüntüsünü buraya fill olarak koy` katmanını seçin. **Fill → Image** ile görüntüyü seçin, mod: **Fill**. Köşe yarıçapı ekranın köşelerini zaten kırpar.
3. `ekran-rehber` katmanını silin.

## 3. Illüstrasyonları Figma AI ile üretme
Her frame'de kesikli çizgili bir **kemer şekli** var: `illustrasyon-sekil`. Bu şekli seçin ve Figma AI'nin **Make image** aracını açın. Aşağıda **ortak stil** bloğunu ve o kemerin kendi prompt'unu (P1…P6, H1/H2) bulacaksınız; ikisini birlikte yapıştırın. Sonuç iyi olunca `…-rehber (doldurunca sil)` katmanını silin.

> Neden İngilizce? Görsel üreten modeller İngilizce prompt'ta daha tutarlı sonuç veriyor. Her prompt'un altına ne anlattığını Türkçe yazdım.

### Ortak stil (her prompt'un başına ekleyin)
```
Flat geometric editorial illustration, minimal and calm. Soft layered shapes:
arches, half-circles, gentle curved bands, horizon lines. Subtle paper grain
texture, soft radial glow as the only light source, no hard shadows, no outlines.
Muted, low-saturation palette only: warm paper #FAF9F6, sand #F1EFEA,
sage green #3F6B54 and #7FB394, muted gold #9A7424 and #E6C47A,
slate blue #4A6B7C, dusty plum #6B4F6B, teal #4A7068, warm brown #7C6545,
ink #1C1B18. Composition fills a tall pointed-arch window.
Strictly NO text, NO letters, NO Arabic calligraphy or script, NO numbers,
NO people, NO faces, NO hands, NO animals, NO logos, NO photorealism,
NO neon or saturated colors, NO gradients that look glossy.
```
*Uygulamadaki fihrist görselleriyle aynı dil: düz geometri, kâğıt dokusu, sakin tonlar. Yazı, Arapça hat, insan ya da hayvan figürü kesinlikle yok. Yapay zekâ Arapça yazıyı bozar; bozuk bir hattın ayet gibi algılanması da istenmez.*

### Ekran görüntüleri
**P1 · Okuyucu**
```
Abstract open book seen from the front, its pages rendered as stacked soft
arches in sand and paper tones, a warm gold dawn glow rising behind the pages,
thin sage-green horizon bands at the bottom. Quiet, contemplative, lots of
empty space at the top.
```
*Şafak ışığında açılan sayfalar, okuma huzuru.*

**P2 · İniş sırası**
```
A gentle curved path climbing upward across layered hills, with a sequence of
small crescent-moon phases placed along the path from bottom to top, as if
marking time passing over many years. Night-to-dawn transition: deep slate
blue at the top fading into warm sand at the bottom. Muted gold moons.
```
*Yıllara yayılan vahiy: yol boyunca dizilen ay evreleri.*

**P3 · Kök analizi**
```
A single stylised tree made of simple geometric shapes: a small rounded canopy
above, and below the ground line a large, elegant root system drawn as
branching curved bands in sage green and warm brown, spreading wide. The roots
are the focus and take two thirds of the image.
```
*Görünenden fazlası altta: kelimenin kökü.*

**P4 · Fihrist ve kıssalar**
```
A calm mosaic of eight small pointed-arch windows arranged in a staggered grid,
each window filled with a different muted color: slate blue #4A6B7C,
sage #3F6B54, warm brown #7C6545, dusty rose #8A5A5F, muted indigo #5A5A78,
plum #6B4F6B, teal #4A7068, khaki #7A6A52. Each contains one tiny abstract
landscape (sun, hill, wave, star). Warm paper background between windows.
```
*Fihristin 8 bölümü, uygulamadaki kendi renkleriyle.*

**P5 · Asistan**
```
A traditional hanging oil lamp (kandil) as a simple geometric silhouette in
muted gold, emitting soft concentric rings of warm light that gently illuminate
a few floating abstract shapes (arches, small circles) around it. Sand and
sage background, very calm.
```
*Soruya ışık tutan kandil.*

**P6 · Planlar (koyu tema)**
```
Night landscape: layered desert dunes in deep warm charcoal #1D1C18 and #262420,
a thin muted-gold crescent moon #E6C47A high in the sky, a few small soft
stars, a faint sage-green #7FB394 glow on the horizon suggesting the coming
dawn. Dark, low contrast, restful for the eyes. Background must stay very dark
to blend with #14130F.
```
*Gece okuması, karanlıkta göz yormayan tonlar.*

### Başlık görseli (Header)
**H1 · Sol kemer: gündüz**
```
Dawn landscape: soft layered rolling hills in sage greens and sand, a large
warm gold sun glow rising behind them, one small distant pointed arch
silhouette on a hill. Bright, airy, peaceful.
```
**H2 · Sağ kemer: gece**
```
Mirror companion of a dawn scene, but at night: the same layered rolling hills
in deep slate blue and plum, a thin muted-gold crescent moon, a few soft stars,
one small distant pointed arch silhouette on a hill. Calm and quiet.
```
*İki kemer aynı manzaranın gündüzü ve gecesi gibi duruyor; ikisi birlikte "her an okunabilir" fikrini anlatıyor. İkisini aynı oturumda üretin ve ikinci prompt'a "same style as the previous image" ekleyin, böylece stil tutarlı kalır.*

## 4. Dışa aktarma
- `REHBER güvenli alan` katmanını gizleyin. Kırmızı kesikli çizgi, metnin dar kırpımlarda da görünür kalması için önerilen alanı gösteriyor. Kesin kırpımı App Store Connect'teki **Preview** düğmesiyle kontrol edin.
- Frame'leri **PNG, 1x** olarak dışa aktarın. App Store saydamlık kabul etmez; `zemin` katmanı bu yüzden opak.
- 5244 × 2950 boyutunda başlık da isterseniz frame'i bu boyuta ölçekleyip kemerleri yanlara doğru genişletmeniz yeterli.
