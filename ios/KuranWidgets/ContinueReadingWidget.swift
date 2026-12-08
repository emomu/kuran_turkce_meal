import SwiftUI
import WidgetKit

struct ContinueEntry: TimelineEntry {
    let date: Date
    let surahName: String?
    let ayahLabel: String?
    let route: String
    let percent: Int
    let strings: WidgetStrings
}

struct ContinueProvider: TimelineProvider {

    func placeholder(in context: Context) -> ContinueEntry {
        ContinueEntry(
            date: Date(),
            surahName: "Bakara",
            ayahLabel: "142. ayet",
            route: "/",
            percent: 49,
            strings: WidgetStrings(languageCode: "tr")
        )
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (ContinueEntry) -> Void
    ) {
        completion(context.isPreview ? placeholder(in: context) : readEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<ContinueEntry>) -> Void
    ) {
        // Günün ayetinin aksine burada zamana bağlı bir içerik yok: son
        // okunan yer yalnızca kullanıcı okudukça değişir ve uygulama o anda
        // aracı zaten kendisi tazeliyor (WidgetCenter.reloadAllTimelines).
        // Yine de bir yedek yenileme bırakılır; uygulama beklenmedik bir
        // şekilde tazeleyemezse araç sonsuza kadar donmuş kalmasın.
        let refresh = Date().addingTimeInterval(6 * 3600)
        completion(Timeline(entries: [readEntry()], policy: .after(refresh)))
    }

    private func readEntry() -> ContinueEntry {
        let store = WidgetStore()

        return ContinueEntry(
            date: Date(),
            surahName: store.string(WidgetKeys.continueSurahName),
            ayahLabel: store.string(WidgetKeys.continueAyahLabel),
            route: store.string(WidgetKeys.continueRoute) ?? "/",
            percent: min(max(store.int(WidgetKeys.continuePercent) ?? 0, 0), 100),
            strings: WidgetStrings(
                languageCode: store.string(WidgetKeys.languageCode) ?? "tr"
            )
        )
    }
}

struct ContinueWidgetView: View {
    var entry: ContinueEntry

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular:
                lockScreenRectangular
                    // iOS 17: arka plan bildirilmezse kilit ekranında uyarı çıkar.
                    .widgetContainerBackground(.clear)
            case .accessoryInline:
                Text(entry.surahName ?? entry.strings.continueEmpty)
                    // iOS 17: arka plan bildirilmezse kilit ekranında uyarı çıkar.
                    .widgetContainerBackground(.clear)
            default:
                homeScreen
            }
        }
        .widgetURL(
            URL(string: "homeWidget://\(String(entry.route.drop(while: { $0 == "/" })))")
        )
    }

    /// Ana ekran görünümü — günün ayeti aracıyla aynı dil: ortalı serif
    /// başlık, ince ayraç, ilerleme ve altta düz etiket.
    private var homeScreen: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            Text(entry.surahName ?? entry.strings.continueEmpty)
                .font(.system(size: family == .systemSmall ? 22 : 24, weight: .semibold, design: .serif))
                .foregroundColor(WidgetTheme.ink(scheme))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)

            if let label = entry.ayahLabel {
                Text(label)
                    .font(.system(size: 13, design: .serif))
                    .foregroundColor(WidgetTheme.inkMuted(scheme))
                    .lineLimit(1)
                    .padding(.top, 3)
            }

            // İlerleme yalnızca okuma başlamışsa gösterilir; boş bir çubuk
            // "başlanmış ama ilerlememiş" izlenimi verirdi.
            if entry.surahName != nil {
                WidgetRule(scheme: scheme)
                    .padding(.vertical, 10)

                progressBar

                Text(entry.strings.percentRead(entry.percent))
                    .font(.system(size: 11))
                    .foregroundColor(WidgetTheme.inkFaint(scheme))
                    .lineLimit(1)
                    .padding(.top, 5)
            }

            Spacer(minLength: 0)

            WidgetChip(text: entry.strings.continueChip, scheme: scheme)
                .padding(.top, 8)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetPadding(16)
        .widgetContainerBackground(WidgetTheme.background(scheme))
    }

    /// İnce, düz ilerleme çizgisi. Kapsül yerine az yuvarlak dikdörtgen:
    /// araçların geri kalanındaki köşe diliyle aynı.
    private var progressBar: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(WidgetTheme.track(scheme))

                RoundedRectangle(cornerRadius: 1.5)
                    .fill(WidgetTheme.accent(scheme))
                    .frame(
                        width: geometry.size.width
                            * CGFloat(entry.percent) / 100
                    )
            }
        }
        .frame(height: 3)
    }

    private var lockScreenRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.strings.continueLabel)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)

            Text(entry.surahName ?? entry.strings.continueEmpty)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

            if let label = entry.ayahLabel {
                Text(label)
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ContinueReadingWidget: Widget {
    let kind = "ContinueReadingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ContinueProvider()) { entry in
            ContinueWidgetView(entry: entry)
        }
        .configurationDisplayName("Devam Et")
        .description("Kaldığın yerden okumaya devam et.")
        .supportedFamilies(supportedFamilies)
    }

    private var supportedFamilies: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium]
        if #available(iOS 16.0, *) {
            families.append(contentsOf: [.accessoryRectangular, .accessoryInline])
        }
        return families
    }
}
