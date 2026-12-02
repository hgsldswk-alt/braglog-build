import SwiftUI
import UIKit

struct CountCardView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: StoreAccess
    @State private var period: SharePeriod
    @State private var art: UIImage?
    @State private var renderedJob: CardJob?
    @State private var request: ShareRequest?
    @State private var file: URL?
    @State private var sharing = false
    @State private var warning: String?
    @State private var upgrade = false

    init(initialLevel: Int?) {
        _period = State(initialValue: initialLevel.map(SharePeriod.milestone) ?? .year(Self.currentYear))
    }

    private static var currentYear: Int { Calendar.journal.component(.year, from: Date()) }
    private var currentQuarter: Int { (Calendar.journal.component(.month, from: Date()) - 1) / 3 + 1 }
    private var counts: Counts { period.counts(in: model.journal) }
    private var job: CardJob { CardJob(period: period, counts: counts) }

    private var years: [Int] {
        let current = Self.currentYear
        return Set(model.journal.wins.compactMap { Int($0.day.raw.prefix(4)) } + [current]).sorted(by: >)
    }

    private var quarters: [SharePeriod] {
        let current = SharePeriod.quarter(Self.currentYear, currentQuarter)
        let prefixes = Set(model.journal.wins.map { String($0.day.raw.prefix(7)) })
        let recorded: [SharePeriod] = years.flatMap { year in
            (1...4).reversed().compactMap { quarter in
                let startMonth = (quarter - 1) * 3 + 1
                let hasWins = (startMonth..<(startMonth + 3)).contains { month in
                    prefixes.contains(String(format: "%04d-%02d", year, month))
                }
                let value = SharePeriod.quarter(year, quarter)
                return hasWins && value != current ? value : nil
            }
        }
        return [current] + recorded
    }

    var body: some View {
        Page {
            SheetHeader(key: "tab.capture") { dismiss() }
            PageTitle(key: "card.title")
            selectors
            preview
            if counts.total > 0 { breakdown }
            Text(L.t("card.privacy")).font(.footnote).foregroundStyle(D.muted)
            milestones
            if let warning {
                Text(L.t(warning)).font(.footnote)
                    .accessibilityIdentifier(warning == "share.requested" ? "share.requested" : "card.message")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .task(id: job) {
            let item = job
            let storeID = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String ?? ""
            let image = await Task.detached(priority: .userInitiated) {
                ShareArt.render(counts: item.counts, period: item.period, storeID: storeID)
            }.value
            guard !Task.isCancelled, job == item else { return }
            art = image
            renderedJob = item
        }
        .sheet(item: $request, onDismiss: clean) { ActivitySheet(request: $0) }
        .interactiveDismissDisabled(sharing)
        .sheet(isPresented: $upgrade) { PaywallView() }
    }

    private var selectors: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(years, id: \.self) { year in
                        periodChip(.year(year), id: year == Self.currentYear ? "card.year" : "card.period.year.\(year)")
                    }
                }
            }
            .accessibilityIdentifier("card.yearMenu")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quarters, id: \.self) { value in
                        if case let .quarter(year, quarter) = value {
                            periodChip(value, id: year == Self.currentYear && quarter == currentQuarter
                                       ? "card.quarter" : "card.period.quarter.\(year).\(quarter)")
                        }
                    }
                }
            }
            .accessibilityIdentifier("card.quarterMenu")
        }
        .disabled(sharing)
    }

    private func periodChip(_ value: SharePeriod, id: String) -> some View {
        Chip(title: value.caption, id: id, selected: period == value) { period = value }
    }

    private var artLabel: String {
        var parts: [String] = []
        for category in PublicCategory.allCases {
            let n: Int = counts.buckets[category, default: 0]
            if n > 0 { parts.append(category.title + " " + n.formatted()) }
        }
        let head: String = period.caption + " · " + L.f("history.count", counts.total)
        return head + " · " + parts.joined(separator: ", ")
    }

    @ViewBuilder private var preview: some View {
        if let art, renderedJob == job {
            Image(uiImage: art).resizable().scaledToFit()
                .frame(maxHeight: 445)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 17))
                .shadow(color: D.ink.opacity(0.12), radius: 10, y: 5)
                .accessibilityLabel(artLabel)
                .accessibilityIdentifier("card.art")
            if counts.total == 0 {
                Text(L.t("card.empty")).font(.footnote).foregroundStyle(D.muted)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                .accessibilityLabel(L.t("common.loading"))
        }
    }

    private var breakdown: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionName(key: "card.breakdown")
            ForEach(PublicCategory.allCases) { category in
                let total = counts.buckets[category, default: 0]
                if total > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(category.title)
                            Spacer()
                            Text(total.formatted()).monospacedDigit()
                        }
                        .font(.footnote.weight(.medium))
                        ProgressView(value: Double(total), total: Double(counts.total))
                            .tint(store.theme.accent)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .journalCard()
    }

    private var milestones: some View {
        HStack {
            SectionName(key: "card.milestones")
            Spacer()
            ForEach(Progress.levels, id: \.self) { value in
                Chip(title: value.formatted(), id: "card.milestone." + String(value), selected: period == .milestone(value)) {
                    period = .milestone(value)
                }
                .disabled(sharing || !model.journal.progress.milestones.contains(value))
                .opacity(model.journal.progress.milestones.contains(value) ? 1 : 0.43)
            }
        }.journalCard(padding: 9)
    }

    private var footer: some View {
        let sample = PremiumPermission.offersSample(.cardShare, using: store)
        return ActionButton(key: sample ? "card.shareSample" : "card.share", id: "card.share",
                            symbol: "square.and.arrow.up", primary: true, wide: true) {
            guard let permission = PremiumPermission.inline(.cardShare, using: store) else { upgrade = true; return }
            Task { await share(permission) }
        }
        .disabled(counts.total == 0 || renderedJob != job || sharing)
        .padding(.horizontal, D.inset)
        .padding(.vertical, 8)
        .background(D.paper)
    }

    private func share(_ permission: PremiumPermission) async {
        guard let art, renderedJob == job, !sharing, counts.total > 0 else { return }
        sharing = true
        defer { sharing = false }
        do {
            let url = try await Task.detached {
                guard let data = art.pngData() else { throw JournalFailure.file }
                return try TransferFiles.temporary(data, name: "BragLog.png")
            }.value
            guard permission.finish(using: store) else {
                Task.detached { TransferFiles.remove(url) }
                upgrade = true
                return
            }
            if Launch.testing {
                warning = "share.requested"
                Task.detached { TransferFiles.remove(url) }
            } else {
                file = url
                request = ShareRequest(items: [url, ShareArt.hashtags], file: url)
            }
        } catch { warning = "error.share" }
    }

    private func clean() {
        let value = file
        file = nil
        Task.detached { TransferFiles.remove(value) }
    }

    private struct CardJob: Equatable {
        let period: SharePeriod
        let counts: Counts
    }
}
