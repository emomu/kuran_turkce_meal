import SwiftUI

/// Araçların renk paleti.
///
/// Değerler lib/core/theme/app_colors.dart ile birebir aynı; araç ana
/// ekranda uygulamanın bir parçası gibi görünmeli. Palet değişirse iki
/// dosya birlikte güncellenmeli.
///
/// Renkler asset kataloğu yerine kodda tanımlandı: katalog kullanmak araç
/// hedefine ayrı bir kaynak paketi eklemeyi gerektiriyor ve bu dosyaların
/// Xcode'da elle hedefe bağlanması gerekiyordu. Kodda tanımlamak, hedefe
/// yalnızca Swift dosyalarını eklemeyi yeterli kılıyor.
enum WidgetTheme {

    // Açık tema — AppColors light karşılıkları.
    // Zemin: uygulamanın "çökük yüzey" tonu (AppColors.lightSurfaceSunken).
    // Kartların beyazı (0xFFFEFB) ana ekranda parlak bir leke gibi
    // duruyordu; kâğıt tonu daha sakin.
    private static let lightBackground = Color(hex: 0xF1EFEA)
    private static let lightDivider = Color(hex: 0xDCD8CF)
    private static let lightChip = Color(hex: 0xE6E3DC)
    private static let lightInk = Color(hex: 0x1C1B18)
    private static let lightInkMuted = Color(hex: 0x6B6862)
    private static let lightInkFaint = Color(hex: 0x9C9891)
    private static let lightAccent = Color(hex: 0x3F6B54)
    private static let lightTrack = Color(hex: 0xDFE7E1)

    // Koyu tema — AppColors dark karşılıkları.
    private static let darkBackground = Color(hex: 0x1D1C18)
    private static let darkDivider = Color(hex: 0x3A372F)
    private static let darkChip = Color(hex: 0x2A2823)
    private static let darkInk = Color(hex: 0xEDEAE3)
    private static let darkInkMuted = Color(hex: 0x9A968D)
    private static let darkInkFaint = Color(hex: 0x6A665E)
    private static let darkAccent = Color(hex: 0x7FB394)
    private static let darkTrack = Color(hex: 0x33463C)

    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBackground : lightBackground
    }

    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkInk : lightInk
    }

    static func inkMuted(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkInkMuted : lightInkMuted
    }

    static func inkFaint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkInkFaint : lightInkFaint
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkAccent : lightAccent
    }

    /// Araçlardaki en küçük yazı boyutu (pt). `minimumScaleFactor` ile
    /// küçülen metinler bunun altına inmez; daha küçüğü ana ekranda ve kilit
    /// ekranında okunmuyor.
    static let minimumTextSize: CGFloat = 11

    /// İnce ayraç çizgisi.
    static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkDivider : lightDivider
    }

    /// Künye etiketinin düz zemini. Gölge ve geçiş yok, bilinçli olarak.
    static func chip(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkChip : lightChip
    }

    /// Arapça metnin fontu: uygulamadaki Kur'an yüzü (Kuran Naskh;
    /// metin Diyanet mushafı imlasındadır).
    /// Uzantının Info.plist'inde UIAppFonts ile tanıtılır; yüklenemezse
    /// sistem Arapça fontuna düşülür.
    static func arabic(size: CGFloat) -> Font {
        .custom("KuranNaskh-Regular", size: size)
    }

    static func track(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkTrack : lightTrack
    }
}

extension Color {
    /// 0xRRGGBB biçiminde bir sabitten renk kurar.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// Aracın zeminini boyar.
///
/// iOS 17'de araç zemini `containerBackground` ile verilmek zorunda; eski
/// yöntem (doğrudan `background`) iOS 17'de aracın kenarlarında beyaz bir
/// çerçeve bırakıyor. Eski sürümler bu API'yi tanımadığı için sürüm
/// ayrımı burada tek bir yerde yapılır.
extension View {
    @ViewBuilder
    func widgetContainerBackground(_ color: Color) -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(color, for: .widget)
        } else {
            background(color)
        }
    }

    /// Kilit ekranında vurgu rengini alabilen metin.
    ///
    /// `widgetAccentable` iOS 16'da geldi; araçlar iOS 15'i de desteklediği
    /// için doğrudan çağrılamıyor (arşivleme hatası verir). Kilit ekranı
    /// araçları zaten yalnızca iOS 16+'da var, eski sürümde etkisiz kalır.
    @ViewBuilder
    func widgetAccentableIfAvailable() -> some View {
        if #available(iOS 16.0, *) {
            widgetAccentable()
        } else {
            self
        }
    }

    /// Aracın iç boşluğu.
    ///
    /// iOS 17'den itibaren sistem araç içeriğine kendi kenar boşluğunu
    /// (yaklaşık 16 pt) ekliyor. Bizim boşluğumuz da üstüne eklenince içerik
    /// kenarlardan iki kat içeride duruyor ve araç sıkışık görünüyordu. Bu
    /// yüzden boşluk yalnızca sistemin boşluk eklemediği eski sürümlerde
    /// verilir.
    @ViewBuilder
    func widgetPadding(_ length: CGFloat) -> some View {
        if #available(iOS 17.0, *) {
            self
        } else {
            padding(length)
        }
    }
}

/// Aracın altındaki künye/başlık etiketi: düz zemin, az yuvarlak köşe.
/// Gölge ve geçiş yok — bütün araçlarda aynı.
struct WidgetChip: View {
    let text: String
    let scheme: ColorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(WidgetTheme.accent(scheme))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(WidgetTheme.chip(scheme))
            )
    }
}

/// İnce yatay ayraç.
struct WidgetRule: View {
    let scheme: ColorScheme

    var body: some View {
        Rectangle()
            .fill(WidgetTheme.divider(scheme))
            .frame(height: 0.5)
    }
}
