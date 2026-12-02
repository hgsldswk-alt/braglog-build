import SwiftUI
import WidgetKit

struct CaptureEntry: TimelineEntry {
    let date: Date
    let access: WidgetAccess?
    var preview = false
}

struct CaptureProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureEntry {
        CaptureEntry(date: Date(), access: nil, preview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) {
        completion(CaptureEntry(date: Date(), access: access(), preview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) {
        let now = Date()
        let value = access()
        var entries = [CaptureEntry(date: now, access: value)]
        if let end = value?.expires, end > now {
            entries.append(CaptureEntry(date: end, access: value))
        }
        completion(Timeline(entries: entries, policy: .never))
    }

    private func access() -> WidgetAccess? {
        guard let data = UserDefaults(suiteName: WidgetAccess.group)?.data(forKey: WidgetAccess.key) else { return nil }
        return try? JSONDecoder().decode(WidgetAccess.self, from: data)
    }
}

struct CaptureWidgetView: View {
    let entry: CaptureEntry
    @Environment(\.widgetFamily) private var family

    private var lockScreen: Bool { family == .accessoryRectangular || family == .accessoryCircular }
    private var small: Bool { family == .systemSmall }
    private var canCapture: Bool { small || entry.preview || entry.access?.isOpen(at: entry.date) == true }
    private var title: String {
        let sample = lockScreen ? entry.access?.lockSample : entry.access?.largeSample
        return L.t(canCapture ? "widget.new" : sample == false ? "store.paywallTitle" : "widget.offer")
    }
    private var icon: String { canCapture ? "square.and.pencil" : "lock.fill" }

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: icon).font(.headline)
                }
                .accessibilityLabel(title)
            } else if lockScreen {
                Label(title, systemImage: icon)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                home
            }
        }
        .containerBackground(for: .widget) { Color(red: 0.97, green: 0.96, blue: 0.94) }
        .widgetURL(small ? WidgetAccess.captureURL : lockScreen ? WidgetAccess.lockURL : WidgetAccess.largeURL)
    }

    private var home: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: "book.closed.fill")
                    .font(small ? .title2 : .largeTitle)
                    .foregroundStyle(Color(red: 0.21, green: 0.24, blue: 0.55))
                    .accessibilityHidden(true)
                Text(L.t("app.name")).font(.system(.headline, design: .serif))
                Label(title, systemImage: icon).font(.footnote.weight(.semibold))
            }
            if !small {
                Spacer()
                Image(systemName: "bookmark.fill")
                    .font(.system(size: family == .systemLarge ? 64 : 40))
                    .foregroundStyle(Color(red: 0.55, green: 0.36, blue: 0.16))
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

@main
struct BragLogWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BragLog.Capture", provider: CaptureProvider()) { CaptureWidgetView(entry: $0) }
            .configurationDisplayName(L.t("widget.new"))
            .description(L.t("widget.description"))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}
