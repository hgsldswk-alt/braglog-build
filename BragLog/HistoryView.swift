import SwiftUI
import UIKit

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: StoreAccess
    @State private var custom = false
    @State private var fullHistory = false
    @State private var managingOlder = false
    @State private var premium = PremiumGate()
    @FocusState private var searching: Bool
    let now: Date
    let edit: (Win) -> Void
    let export: () -> Void
    let upgrade: () -> Void

    private var unrestrictedHistory: Bool { store.pro || fullHistory }
    private var available: [Win] { model.journal.visible(pro: unrestrictedHistory, now: now) }
    private var results: [Win] {
        let filter = model.filter
        if !unrestrictedHistory && (filter.period == .quarter || filter.period == .custom) {
            var recentFilter = filter
            recentFilter.unrestricted = true
            return recentFilter.apply(available, now: now)
        }
        return filter.apply(available, now: now)
    }
    private var olderRecords: [Win] {
        let visibleIDs = Set(available.map(\.id))
        return model.journal.wins.filter { !visibleIDs.contains($0.id) }.sorted(by: Win.recent)
    }

    var body: some View {
        Page {
            HStack {
                Wordmark()
                Spacer()
                quickRoleExport
                TextButton(key: "tab.export", id: "history.export", action: export)
            }
            PageTitle(key: "tab.history")
            search
            periods
            filters
            resultList
            if !unrestrictedHistory {
                TextButton(key: "history.unlock", id: "history.upgrade", symbol: "lock") {
                    accessFullHistory { model.filter = WinFilter(unrestricted: true) }
                }
                if !olderRecords.isEmpty { olderManagement }
            }
        }
        .premiumPrompt($premium)
        .onDisappear { fullHistory = false }
        .sheet(isPresented: $custom) {
            DateRangeSheet(now: now, sample: !unrestrictedHistory,
                           current: model.filter.period == .custom ? model.filter.span(now: now) : nil) { range in
                if !unrestrictedHistory {
                    guard let permission = PremiumPermission.inline(.history, using: store),
                          permission.finish(using: store) else { return false }
                    fullHistory = !store.hasPro
                }
                var filter = model.filter
                filter.start = range.lowerBound
                filter.end = range.upperBound
                filter.period = .custom
                filter.unrestricted = false
                model.filter = filter
                return true
            }
        }
    }

    private var search: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(D.muted)
            TextField(L.t("history.search"), text: $model.filter.query)
                .focused($searching)
                .submitLabel(.search)
                .onSubmit { searching = false }
                .accessibilityIdentifier("history.search")
            if !model.filter.query.isEmpty {
                Button { model.filter.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(D.muted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L.t("history.clearSearch"))
                .accessibilityIdentifier("history.clearSearch")
            }
        }.journalField()
    }

    private var periods: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Period.allCases) { period in
                    let locked = !unrestrictedHistory && (period == .quarter || period == .custom)
                    Chip(title: period.title, id: "history.period." + period.rawValue,
                         selected: !locked && !model.filter.unrestricted && model.filter.period == period) {
                        searching = false
                        if period == .custom {
                            if unrestrictedHistory || store.canSample(.history) { custom = true }
                            else { upgrade() }
                        } else if period == .quarter {
                            accessFullHistory { select(period) }
                        } else {
                            select(period)
                        }
                    }
                    .accessibilityLabel(locked ? period.title + " · " + L.t("store.proTier") : period.title)
                }
            }
        }
    }

    @ViewBuilder private var quickRoleExport: some View {
        if !model.journal.roles.isEmpty {
            let sample = PremiumPermission.offersSample(.textExport, using: store)
            let label = L.t(sample ? "export.roleSample" : "export.role")
            Menu {
                Section(label) {
                    ForEach(model.journal.roles) { role in
                        let wins = exportWins(for: role.id)
                        Button {
                            guard let permission = PremiumPermission.inline(.textExport, using: store),
                                  permission.finish(using: store) else { upgrade(); return }
                            UIPasteboard.general.string = model.exportTemplate.text(wins)
                            model.show("status.copied")
                        } label: {
                            Label(sample ? L.f("export.copyRoleOptionSample", role.label) : role.label,
                                  systemImage: "doc.on.doc")
                        }
                            .accessibilityIdentifier("history.copyRole." + role.id.uuidString)
                            .disabled(wins.isEmpty)
                    }
                }
            } label: {
                MenuLabel(title: L.t("export.role"), icon: "doc.on.doc")
            }
            .accessibilityLabel(label)
            .accessibilityIdentifier("history.copyRole")
        }
    }

    private func exportWins(for role: UUID) -> [Win] {
        var filter = model.filter
        filter.roleID = role
        return ExportView.candidates(in: model.journal, filter: filter, pro: store.pro, now: now)
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                Menu {
                    Button(L.t("history.allRoles")) { model.filter.roleID = nil }
                    ForEach(model.journal.roles) { role in
                        Button(role.label) { model.filter.roleID = role.id }
                    }
                } label: {
                    MenuLabel(title: model.journal.roles.first { $0.id == model.filter.roleID }?.label
                              ?? L.t("history.allRoles"))
                }
                .accessibilityIdentifier("history.role")
                Menu {
                    Button(L.t("history.allProjects")) { model.filter.project = nil }
                    ForEach(Set(available.map(\.project)).filter { !$0.isEmpty }.sorted(), id: \.self) { project in
                        Button(project) { model.filter.project = project }
                    }
                } label: {
                    MenuLabel(title: model.filter.project ?? L.t("history.allProjects"))
                }
                .accessibilityIdentifier("history.project")
                Menu {
                    Button(L.t("history.allTags")) { model.filter.tag = nil }
                    ForEach(Set(available.flatMap(\.tags)).sorted(), id: \.self) { tag in
                        Button(tag) { model.filter.tag = tag }
                    }
                } label: {
                    MenuLabel(title: model.filter.tag ?? L.t("field.tags"))
                }
                .accessibilityIdentifier("history.tags")
            }
        }
    }

    private func select(_ period: Period) {
        model.filter.unrestricted = false
        model.filter.period = period
    }

    private func accessFullHistory(_ action: @escaping () -> Void) {
        if unrestrictedHistory { action(); return }
        premium.request(.history, store: store, upgrade: upgrade) { permission in
            guard permission.finish(using: store) else { return }
            fullHistory = !store.hasPro
            action()
        }
    }

    private var olderManagement: some View {
        DisclosureGroup(L.t("history.manageOlder"), isExpanded: $managingOlder) {
            ForEach(olderRecords) { win in
                if model.journal.isLegacyRecord(win) {
                    WinRow(win: win, quickEdit: true) { edit(win) }
                } else {
                    HStack {
                        Text(win.day.display).font(.caption).foregroundStyle(D.muted)
                        Text(win.action).font(.footnote).lineLimit(1)
                        Spacer()
                        TextButton(key: "common.delete", id: "history.remove." + win.id.uuidString, symbol: "trash") {
                            Task { await model.delete(win.id) }
                        }.disabled(model.busy)
                    }
                }
            }
        }
        .journalCard(padding: 11)
        .accessibilityIdentifier("history.older")
    }

    private var resultList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(unrestrictedHistory ? RangeLabel.title(model.filter) : L.t("history.recent")).font(.subheadline.weight(.semibold))
                Spacer()
                Text(L.f("history.count", results.count)).font(.caption).foregroundStyle(D.muted)
                    .accessibilityIdentifier("history.count")
            }
            if results.isEmpty {
                EmptyJournal(title: "history.empty", hint: "history.emptyHint", icon: "magnifyingglass")
                TextButton(key: "history.clear", id: "history.clear") {
                    searching = false
                    model.filter = WinFilter(unrestricted: true)
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(results) { win in
                        WinRow(win: win, quickEdit: true) { edit(win) }
                        if win.id != results.last?.id { Divider() }
                    }
                }.journalCard(padding: 10)
            }
        }
    }
}

enum RangeLabel {
    static func title(_ filter: WinFilter) -> String {
        guard let range = filter.span() else { return L.t("history.allDates") }
        let format = DateIntervalFormatter()
        format.dateStyle = filter.period == .custom ? .medium : .short
        format.timeStyle = .none
        return format.string(from: range.lowerBound.date(), to: range.upperBound.date())
    }
}

private struct DateRangeSheet: View {
    private enum Field { case start, end }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var field: Field?
    @State private var startInput = ""
    @State private var endInput = ""
    @State private var failed = false
    let now: Date
    let sample: Bool
    let current: ClosedRange<LocalDay>?
    let apply: (ClosedRange<LocalDay>) -> Bool

    private var exactRange: ClosedRange<LocalDay>? {
        let start = startInput.trimmed.isEmpty ? current?.lowerBound : LocalDay(raw: startInput.trimmed)
        let end = endInput.trimmed.isEmpty ? current?.upperBound : LocalDay(raw: endInput.trimmed)
        guard let start, let end else { return nil }
        return min(start, end)...max(start, end)
    }

    var body: some View {
        Page {
            SheetHeader(key: "common.back") { dismiss() }
            PageTitle(key: "period.custom")
            if sample { Text(L.t("premium.sampleTitle")).font(.footnote).foregroundStyle(D.muted) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    preset("range.thisMonth", span: Period.month.span(now: now))
                    preset("range.lastQuarter", span: lastQuarter)
                    preset("range.thisYear", span: thisYear)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionName(key: "range.exact")
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout { startField; endField }
            }
            ActionButton(key: sample ? "range.applySample" : "common.apply", id: "range.apply",
                         primary: true, wide: true) {
                if let exactRange { select(exactRange) }
            }
            .disabled(exactRange == nil)
            if failed { Text(L.t("history.unlock")).font(.footnote) }
        }
        .task { field = .start }
        .onChange(of: startInput) { _, value in
            if field == .start && endInput.isEmpty && LocalDay(raw: value.trimmed) != nil {
                field = .end
            }
        }
    }

    private var startField: some View {
        dateField("field.start", value: $startInput, prior: current?.lowerBound, field: .start, id: "range.start")
            .onSubmit { field = .end }
    }

    private var endField: some View {
        dateField("field.end", value: $endInput, prior: current?.upperBound, field: .end, id: "range.end")
            .onSubmit { if let exactRange { select(exactRange) } }
    }

    private func dateField(_ key: String, value: Binding<String>, prior: LocalDay?, field target: Field,
                           id: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L.t(key)).font(.caption).foregroundStyle(D.muted)
            TextField(L.t(key), text: value, prompt: Text(prior?.raw ?? L.t("date.format")))
                .keyboardType(.numbersAndPunctuation)
                .journalField()
                .frame(minWidth: 130)
                .focused($field, equals: target)
                .accessibilityIdentifier(id)
        }
    }

    private var lastQuarter: ClosedRange<LocalDay> {
        let previous = Period.quarter.span(now: now).lowerBound.date()
        let day = Calendar.journal.date(byAdding: .day, value: -1, to: previous) ?? now
        return Period.quarter.span(now: day)
    }

    private var thisYear: ClosedRange<LocalDay> {
        guard let year = Calendar.journal.dateInterval(of: .year, for: now) else {
            return LocalDay(now)...LocalDay(now)
        }
        return LocalDay(year.start)...LocalDay(year.end.addingTimeInterval(-1))
    }

    private func preset(_ key: String, span: ClosedRange<LocalDay>) -> some View {
        Chip(title: L.t(key), id: key) { select(span) }
            .accessibilityHint(sample ? L.t("premium.sampleTitle") : "")
    }

    private func select(_ range: ClosedRange<LocalDay>) {
        if apply(range) { dismiss() }
        else { failed = true }
    }
}
