import SwiftUI
import WidgetKit

/// Günün ayeti aracının tek bir zaman dilimi girdisi.
struct DailyAyahEntry: TimelineEntry {
    let date: Date
    var arabic: String? = nil
    let text: String?
    let reference: String?
    let route: String
    let strings: WidgetStrings

    /// Verinin bugüne ait olup olmadığı. Bayat veri gösterilmez: kullanıcı
    /// uygulamayı günlerdir açmadıysa aynı ayeti tekrar tekrar görüp aracın
    /// bozuk olduğunu düşünürdü.
    let isFresh: Bool
}

struct DailyAyahProvider: TimelineProvider {

    func placeholder(in context: Context) -> DailyAyahEntry {
        // Galeri önizlemesi. Gerçek veri okunmaz — kullanıcı aracı henüz
        // eklemedi, deposu boş olabilir.
        DailyAyahEntry(
            date: Date(),
            arabic: "رَبَّنَآ ءَاتِنَا فِي ٱلدُّنۡيَا حَسَنَةٗ وَفِي ٱلۡأٓخِرَةِ حَسَنَةٗ",
            text: "Rabbimiz! Bize dünyada da iyilik ver, ahirette de iyilik ver.",
            reference: "Bakara 201",
            route: "/",
            strings: WidgetStrings(languageCode: "tr"),
            isFresh: true
        )
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (DailyAyahEntry) -> Void
    ) {
        completion(context.isPreview ? placeholder(in: context) : readEntry())
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<DailyAyahEntry>) -> Void
    ) {
        // Önümüzdeki birkaç günün her gün başı için ayrı bir girdi yazılır.
        //
        // Uygulama takvimi zaten ortak depoya yazdı; her girdi kendi gününün
        // ayetini taşır. Böylece iOS gece yarısı aracı yeniden yüklemeyi
        // geciktirse ya da bütçe yüzünden atlasa bile araç doğru günün
        // ayetine kendiliğinden geçer. Tek girdi yazıldığında gün dönümünde
        // yenileme gelmeyince araç "Uygulamayı açın" durumunda kalıyordu.
        //
        // Gün başına birkaç dakika eklenir ki yenileme anı ile gün hesabı
        // arasındaki saniyelik fark araca bir gün eski veri çizdirmesin.
        let store = WidgetStore()
        let calendar = Calendar.current
        let now = Date()
        var entries = [readEntry(store: store, at: now)]
        let today = calendar.startOfDay(for: now)
        for offset in 1...Self.daysAhead {
            guard let dayStart = calendar.date(byAdding: .day, value: offset, to: today),
                  let at = calendar.date(byAdding: .minute, value: 2, to: dayStart)
            else { continue }
            entries.append(readEntry(store: store, at: at))
        }
        let reload = entries.last?.date ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: entries, policy: .after(reload)))
    }

    /// Zaman çizelgesine kaç günlük girdi yazılacağı. Uygulama 30 günlük
    /// takvim yazıyor; çizelge kısa tutulur ki iOS'un yeniden yüklemesi
    /// sırasında uygulamadan gelen taze veri (dil değişikliği gibi) geç
    /// kalmasın — çizelge bittiğinde zaten yeniden okunur.
    private static let daysAhead = 7

    private func readEntry(store: WidgetStore = WidgetStore(), at date: Date = Date()) -> DailyAyahEntry {
        let ayah = store.dayAyah(for: todayDayNumber(date))
        return DailyAyahEntry(
            date: date,
            arabic: ayah?.arabic,
            text: ayah?.text,
            reference: ayah?.reference,
            route: ayah?.route ?? "/",
            strings: WidgetStrings(
                languageCode: store.string(WidgetKeys.languageCode) ?? "tr"
            ),
            isFresh: ayah != nil
        )
    }
}

struct DailyAyahWidgetView: View {
    var entry: DailyAyahEntry

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            // Kilit ekranı aileleri tek renk çizilir; sistem her şeyi
            // beyaza indirger. Bu yüzden renk ve ikincil metin yerine
            // yalnızca en gerekli bilgi gösterilir.
            case .accessoryRectangular:
                lockScreenRectangular
            case .accessoryInline:
                Text(entry.isFresh ? (entry.reference ?? "") : entry.strings.empty)
                    .widgetContainerBackground(.clear)
            default:
                homeScreen
            }
        }
        .widgetURL(URL(string: "homeWidget://\(routePath)"))
    }

    /// Aracın açacağı yol. Veri bayatsa ayete değil ana sayfaya gidilir;
    /// dünün ayetine götürmek kullanıcıyı yanıltırdı.
    private var routePath: String {
        let target = entry.isFresh ? entry.route : "/"
        return String(target.drop(while: { $0 == "/" }))
    }

    /// Ana ekran görünümü.
    ///
    /// Düzen: üstte ortalı Arapça metin, ince bir ayraç, ortalı meal ve
    /// altta künye etiketi. Düz renkler; gölge, geçiş ya da parlak zemin
    /// yok — araç ana ekranda sakin durmalı.
    ///
    /// Küçük boyda Arapça gösterilmez: o alanda iki metin birden okunmaz
    /// hâle geliyor, meal tek başına daha anlamlı.
    private var homeScreen: some View {
        VStack(spacing: 0) {
            if entry.isFresh, let text = entry.text {
                // Arapça, ayraç ve meal tek blok olarak dikeyde ortalanır;
                // künye en altta sabit durur.
                Spacer(minLength: 0)

                if let arabic = entry.arabic, family != .systemSmall {
                    Text(arabic)
                        .font(WidgetTheme.arabic(size: arabicSize))
                        .foregroundColor(WidgetTheme.ink(scheme))
                        .multilineTextAlignment(.center)
                        .lineSpacing(family == .systemLarge ? 6 : 2)
                        .lineLimit(arabicLines)
                        // En fazla %30 küçülür, ama 11 pt'nin altına inmez.
                        .minimumScaleFactor(
                            max(0.7, WidgetTheme.minimumTextSize / arabicSize)
                        )
                        .environment(\.layoutDirection, .rightToLeft)
                        .frame(maxWidth: .infinity)
                        // Arapça önce yerleşir; sığmayan kısım mealden
                        // kesilir. Aksi halde Arapça tek satıra sıkışıp
                        // okunmaz derecede küçülüyordu.
                        .layoutPriority(1)

                    Rectangle()
                        .fill(WidgetTheme.divider(scheme))
                        .frame(height: 0.5)
                        .padding(.vertical, family == .systemLarge ? 14 : 8)
                }

                Text(text)
                    .font(.system(size: mealSize, weight: .regular, design: .serif))
                    .foregroundColor(WidgetTheme.inkMuted(scheme))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    // Küçülme 11 pt'de durur; daha küçüğü okunmuyor, sığmayan
                    // metin sonda "…" ile kesilir.
                    .minimumScaleFactor(WidgetTheme.minimumTextSize / mealSize)
                    .frame(maxWidth: .infinity)

                Spacer(minLength: 0)

                if let reference = entry.reference {
                    Text(reference)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(WidgetTheme.accent(scheme))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(WidgetTheme.chip(scheme))
                        )
                        .padding(.top, 8)
                        .layoutPriority(1)
                }
            } else {
                Spacer()
                Text(entry.strings.empty)
                    .font(.system(size: 14))
                    .foregroundColor(WidgetTheme.inkMuted(scheme))
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetPadding(family == .systemSmall ? 12 : 16)
        .widgetContainerBackground(WidgetTheme.background(scheme))
    }

    /// Arapça punto. Hafs hattı aynı puntoda Latin harflerinden küçük
    /// göründüğü için mealden büyük tutulur.
    /// Kuran Naskh'ın harfleri önceki mushaf yüzünden ~%11 büyük; boyut
    /// buna göre küçültüldü ki ekrandaki büyüklük değişmesin.
    private var arabicSize: CGFloat { family == .systemLarge ? 23 : 14.5 }

    private var arabicLines: Int { family == .systemLarge ? 6 : 2 }

    private var mealSize: CGFloat {
        switch family {
        case .systemSmall: return 13
        case .systemLarge: return 15
        default: return 12
        }
    }

    /// Kilit ekranı görünümü.
    ///
    /// Üstte kalın künye ("Talâk 65:5"), altında meal; meal kalan alanı
    /// doldurur. Önceden yalnızca iki satır gösteriliyordu ve ayetlerin
    /// çoğu daha cümlenin başında kesiliyordu. Kısa ve orta uzunluktaki
    /// ayetler artık tamamen sığıyor: punto gerektiğinde biraz küçülür
    /// (`minimumScaleFactor`), ancak bu da yetmezse sonda kesilir.
    ///
    /// Kilit ekranında sistem renkleri kendisi belirler (tek renk ya da
    /// duvar kâğıdına göre tonlanır). Bu yüzden renk verilmez; künye
    /// `widgetAccentable` ile vurgu rengini alabilir.
    private var lockScreenRectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if entry.isFresh {
                Text(entry.reference ?? "")
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentableIfAvailable()

                Text(entry.text ?? "")
                    .font(.system(size: 12, weight: .semibold))
                    .lineSpacing(0)
                    .lineLimit(5)
                    .minimumScaleFactor(WidgetTheme.minimumTextSize / 12)
                    .multilineTextAlignment(.leading)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
            } else {
                Text(entry.strings.empty)
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // iOS 17'den itibaren her araç ailesi bir arka plan bildirmeli;
        // bildirmezse kilit ekranında içerik yerine "containerBackground
        // API'sini benimseyin" uyarısı çıkıyor. Kilit ekranında arka plan
        // görünmesin diye şeffaf verilir — görseldeki gibi metin doğrudan
        // duvar kâğıdının üstünde durur.
        .widgetContainerBackground(.clear)
    }
}

struct DailyAyahWidget: Widget {
    let kind = "DailyAyahWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DailyAyahProvider()) { entry in
            DailyAyahWidgetView(entry: entry)
        }
        .configurationDisplayName("Günün Ayeti")
        .description("Her gün yeni bir ayet.")
        .supportedFamilies(supportedFamilies)
    }

    /// Desteklenen boyutlar.
    ///
    /// Kilit ekranı aileleri iOS 16'da geldi; eski sürümlerde listeye
    /// eklemek aracın hiç görünmemesine yol açar.
    private var supportedFamilies: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        if #available(iOS 16.0, *) {
            families.append(contentsOf: [.accessoryRectangular, .accessoryInline])
        }
        return families
    }
}
