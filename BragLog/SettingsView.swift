import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: StoreAccess
    @State private var roles = false
    @State private var template: ExportTemplate?
    @State private var working = false
    @State private var templateStatus: String?
    @State private var premium = PremiumGate()
    @State private var widgetHelp: PremiumFeature?
    @State private var applyingEarlyReminder = false
    let share: (ShareRequest) -> Void
    let upgrade: () -> Void
    let importCSV: () -> Void

    var body: some View {
        Page {
            Wordmark()
            PageTitle(key: "tab.settings")
            if !Launch.isFree { premiumCard }
            reminderCard.disabled(applyingEarlyReminder)
            appearanceCard
            widgetCard
            dataCard
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               let url = URL(string: "mailto:2522855586@qq.com?subject=Brag%20Log%20\(version)%20Feedback") {
                VStack(alignment: .leading, spacing: 3) {
                    Link(destination: url) {
                        Label(L.t("settings.feedback"), systemImage: "envelope")
                            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("settings.feedback")
                    Text("2522855586@qq.com").font(.caption).foregroundStyle(D.muted)
                }.journalCard()
            }
        }
        .premiumPrompt($premium)
        .sheet(isPresented: $roles) { RolesView() }
    }

    private var settings: Reminder { model.reminderSetting }

    private var reminderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { settings.enabled }, set: { value in
                var next = settings
                next.enabled = value
                model.setReminder(next, access: store.reminderAccess)
            })) {
                VStack(alignment: .leading, spacing: 4) {
                    SectionName(key: "reminder.title")
                    Text(L.t("reminder.body")).font(.footnote).foregroundStyle(D.muted)
                }
            }
            .accessibilityIdentifier("reminder.toggle")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(weekdays, id: \.self) { day in
                        Chip(title: Calendar.journal.shortWeekdaySymbols[day - 1],
                             id: "reminder.day." + String(day), selected: settings.weekday == day) {
                            var next = settings
                            next.weekday = day
                            model.setReminder(next, access: store.reminderAccess)
                        }
                        .accessibilityLabel(Calendar.journal.weekdaySymbols[day - 1])
                    }
                }
            }
            DatePicker(L.t("reminder.time"), selection: Binding(get: { time }, set: { date in
                let parts = Calendar.journal.dateComponents([.hour, .minute], from: date)
                var next = settings
                next.hour = parts.hour ?? 17
                next.minute = parts.minute ?? 0
                model.setReminder(next, access: store.reminderAccess)
            }), displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("reminder.time")
            if settings.enabled {
                Menu {
                    Button(L.t("reminder.earlyOne")) { setEarlyReminder(hours: 1) }
                    Button(L.t("reminder.earlyDay")) { setEarlyReminder(hours: 24) }
                    Button(L.t("reminder.earlyOff")) {
                        var next = settings
                        next.earlyHours = nil
                        next.oneTimeEarly = nil
                        model.setReminder(next, access: store.reminderAccess)
                    }
                } label: {
                    MenuLabel(title: L.t("reminder.early"), icon: store.pro ? "chevron.down" : "lock")
                }
                .accessibilityIdentifier("reminder.early")
                if store.pro, let hours = settings.earlyHours {
                    Text(L.t(hours == 24 ? "reminder.earlyDay" : "reminder.earlyOne"))
                        .font(.caption).foregroundStyle(D.muted)
                } else if let date = settings.oneTimeEarly, date > Date() {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(D.muted)
                }
            }
            if model.reminderDenied {
                Text(L.t("reminder.denied")).font(.footnote).foregroundStyle(D.muted)
                    .accessibilityIdentifier("reminder.denied")
                TextButton(key: "reminder.system", id: "reminder.system") {
                    if let url = URL(string: UIApplication.openSettingsURLString), !Launch.testing {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }.journalCard()
    }

    private func setEarlyReminder(hours: Int) {
        premium.request(.extraReminder, store: store, upgrade: upgrade) { permission in
            var next = settings
            next.earlyHours = hours
            next.oneTimeEarly = nil
            if !store.hasPro {
                guard let date = next.nextEarlyDate(hours: hours), permission.isValid(using: store) else { return }
                next.oneTimeEarly = date
                next.earlyHours = nil
            }
            applyingEarlyReminder = true
            model.setReminder(next, access: store.reminderAccess) { applied in
                applyingEarlyReminder = false
                if applied { _ = permission.finish(using: store) }
            }
        }
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionName(key: "settings.appearance")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) { themeChoices }
                VStack(alignment: .leading, spacing: 4) { themeChoices }
            }
        }.journalCard()
    }

    private var themeChoices: some View {
        ForEach(JournalTheme.allCases) { theme in
            Button {
                if theme == .classic { store.setTheme(theme) }
                else if theme != store.theme {
                    premium.request(.theme, store: store, upgrade: upgrade) { permission in
                        if permission.finish(using: store) { store.setTheme(theme) }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: store.theme == theme ? "checkmark.circle.fill" : "circle.fill")
                        .foregroundStyle(theme.accent).accessibilityHidden(true)
                    Text(theme.title).font(.footnote.weight(.semibold))
                    if theme != .classic && !store.pro && theme != store.theme {
                        Image(systemName: "lock").font(.caption2)
                    }
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 5)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(store.theme == theme ? .isSelected : [])
            .accessibilityIdentifier("theme." + theme.rawValue)
        }
    }

    private var widgetCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionName(key: "store.compareWidgets")
            Text(L.t("widget.basicHelp")).font(.footnote).foregroundStyle(D.muted)
            widgetButton(.largeWidget, key: "widget.large", symbol: "rectangle.on.rectangle")
            widgetButton(.lockWidget, key: "widget.lockScreen", symbol: "lock.rectangle")
            if widgetHelp != nil {
                Text(L.t(widgetHelp == .lockWidget ? "widget.lockHelp" : "widget.largeHelp"))
                    .font(.footnote).foregroundStyle(D.muted)
            }
        }.journalCard()
    }

    private func widgetButton(_ feature: PremiumFeature, key: String, symbol: String) -> some View {
        TextButton(key: key, id: key, symbol: store.pro ? symbol : "lock") {
            if store.hasPro || store.canSample(feature) {
                widgetHelp = widgetHelp == feature ? nil : feature
            } else {
                upgrade()
            }
        }
    }

    private var weekdays: [Int] {
        let first = Calendar.journal.firstWeekday
        return (0...6).map { (first - 1 + $0) % 7 + 1 }
    }

    private var time: Date {
        Calendar.journal.date(bySettingHour: settings.hour, minute: settings.minute, second: 0, of: Date()) ?? Date()
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            SectionName(key: "settings.data")
            TextButton(key: "role.manage", id: "settings.roles", symbol: "person.crop.rectangle") { roles = true }
            Divider()
            TextButton(key: "settings.csvOut", id: "settings.csvOut", symbol: store.pro ? "square.and.arrow.up" : "lock") {
                premium.request(.csvExport, store: store, upgrade: upgrade) { permission in
                    Task { await shareCSV(permission) }
                }
            }.disabled(working)
            Text(L.t("csv.textOnly")).font(.caption).foregroundStyle(D.muted)
            TextButton(key: "settings.csvIn", id: "settings.csvIn", symbol: "square.and.arrow.down", action: importCSV)
                .disabled(working)
            Divider()
            templateSection
        }.journalCard()
    }

    @ViewBuilder private var templateSection: some View {
        if Launch.testing, let code = ProcessInfo.processInfo.environment["BRAG_TEMPLATE"] {
            TextButton(key: "settings.paste", id: "settings.paste.test") { decode(code) }
        } else {
            PasteButton(payloadType: String.self) { items in
                if let code = items.first { decode(code) }
            }
            .labelStyle(.titleAndIcon)
            .tint(D.accent)
            .frame(minHeight: 44)
            .accessibilityLabel(L.t("settings.paste"))
            .accessibilityIdentifier("settings.paste")
        }
        if let template {
            let sample = !store.hasPro && store.canSample(.templateImport)
            VStack(alignment: .leading, spacing: 5) {
                Text(template.format.title).font(.subheadline.weight(.semibold))
                if template.includeProject || template.includeDate {
                    Text(template.fields.filter { $0 == .project ? template.includeProject : template.includeDate }
                        .map(\.title).joined(separator: " · "))
                        .font(.caption).foregroundStyle(D.muted)
                }
                if sample {
                    Text(L.t("premium.sampleHint")).font(.caption).foregroundStyle(D.muted)
                }
                ActionButton(key: sample ? "template.importSample" : "template.import", id: "settings.templateImport", primary: true) {
                    guard self.store.hasPro || (sample && self.store.canSample(.templateImport))
                    else { self.upgrade(); return }
                    let permission = PremiumPermission(feature: .templateImport, sampleConfirmed: sample)
                    Task { await self.saveTemplate(template, permission: permission) }
                }.disabled(model.busy)
            }.padding(.vertical, 6)
        }
        if let templateStatus {
            Text(L.t(templateStatus)).font(.footnote).foregroundStyle(D.muted)
                .accessibilityIdentifier("settings.templateStatus")
        }
        if !model.journal.templates.isEmpty {
            SectionName(key: "template.saved")
            ForEach(Array(model.journal.templates.enumerated()), id: \.element) { index, item in
                TextButton(key: "template.use", id: "settings.templateUse." + String(index), symbol: "text.document") {
                    model.exportTemplate = item
                    model.show("template.applied")
                }
                .accessibilityLabel(item.format.title)
                Text(item.format.title).font(.caption).foregroundStyle(D.muted)
            }
        }
    }

    private var premiumCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            if store.entitlement.purchasedPro {
                Label(L.t("store.owned"), systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(store.theme.accent)
            } else {
                Button(action: upgrade) {
                    PremiumHero(compact: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.upgrade")
                if let legacyStatus = store.legacyStatus {
                    Text(legacyStatus)
                        .font(.footnote).foregroundStyle(D.muted)
                }
            }
            TextButton(key: "store.restore", id: "settings.restore", symbol: "arrow.clockwise") {
                Task { await store.restore() }
            }.disabled(store.busy || !store.ready)
            if let message = store.message {
                Text(L.t(message)).font(.footnote).foregroundStyle(D.muted)
            }
        }
    }

    private func decode(_ code: String) {
        do {
            let decoded = try TemplateCode.decode(code)
            let duplicate = model.journal.templates.contains(decoded)
            template = duplicate ? nil : decoded
            templateStatus = duplicate ? "template.duplicate" : nil
        } catch {
            template = nil
            templateStatus = "error.template"
        }
    }

    private func saveTemplate(_ value: ExportTemplate, permission: PremiumPermission) async {
        if model.journal.templates.contains(value) {
            templateStatus = "template.duplicate"
            template = nil
            return
        }
        guard permission.isValid(using: store) else { upgrade(); return }
        let saved = await model.change {
            if !$0.templates.contains(value) { $0.templates.append(value) }
            $0.template = value
        }
        if saved {
            _ = permission.finish(using: store)
            model.exportTemplate = value
            template = nil
            templateStatus = "template.imported"
        }
    }

    private func shareCSV(_ permission: PremiumPermission) async {
        guard !working else { return }
        working = true
        defer { working = false }
        let snapshot = model.journal
        do {
            let url = try await Task.detached {
                let text = try JournalCSV.encode(snapshot)
                return try TransferFiles.temporary(Data(text.utf8), name: "BragLog.csv")
            }.value
            guard permission.finish(using: store) else {
                Task.detached { TransferFiles.remove(url) }
                upgrade()
                return
            }
            share(ShareRequest(items: [url], file: url))
        } catch { model.storageError = "error.csv" }
    }
}

struct CSVImport: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @State private var preview: BackupPreview?
    @State private var working = false
    @State private var selectedFixture = false
    @Binding var showing: Bool

    private var fixture: String? {
        Launch.testing ? ProcessInfo.processInfo.environment["BRAG_CSV"] : nil
    }

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: fixture == nil ? $showing : .constant(false),
                          allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                switch result {
                case .success(let url): Task { await previewCSV { try TransferFiles.read(url) } }
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError { model.storageError = "error.csv" }
                }
            }
            .sheet(isPresented: fixture != nil ? $showing : .constant(false), onDismiss: openFixture) {
                Page {
                    ActionButton(key: "settings.csvIn", id: "csv.fixture", primary: true, wide: true) {
                        selectedFixture = true
                        showing = false
                    }
                }
            }
            .sheet(item: $preview) { item in BackupImportView(preview: item.preview) }
    }

    private func openFixture() {
        guard selectedFixture, let fixture else { return }
        selectedFixture = false
        Task { await previewCSV { fixture } }
    }

    private func previewCSV(read: @escaping @Sendable () throws -> String) async {
        guard !working else { return }
        working = true
        defer { working = false }
        let snapshot = model.journal
        do {
            let value = try await Task.detached {
                try JournalCSV.preview(read(), existing: snapshot)
            }.value
            preview = BackupPreview(preview: value)
        } catch { model.storageError = "error.csv" }
    }
}

private struct BackupPreview: Identifiable {
    let id = UUID()
    let preview: CSVPreview
}

private struct BackupImportView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: StoreAccess
    @State private var keep = false
    @State private var upgrade = false
    @State private var importing = false
    let preview: CSVPreview

    var body: some View {
        Page {
            SheetHeader(key: "common.back") { dismiss() }
            PageTitle(key: "csv.preview")
            VStack(alignment: .leading, spacing: 9) {
                Text(L.f("csv.summary", preview.validCount, preview.duplicates, preview.badLines.count))
                    .font(.subheadline.weight(.semibold))
                if !preview.backupRoles.isEmpty {
                    Text(L.f("csv.roles", preview.backupRoles.count)).font(.caption).foregroundStyle(D.muted)
                }
                if !preview.badLines.isEmpty {
                    Text(L.f("csv.badLines", preview.badLines.map(String.init).joined(separator: ", ")))
                        .font(.caption).foregroundStyle(D.muted)
                }
                Toggle(L.t("csv.keep"), isOn: $keep)
                    .accessibilityIdentifier("csv.keep")
            }.journalCard()
            VStack(alignment: .leading, spacing: 6) {
                SectionName(key: "csv.mapping")
                ForEach(preview.mapping) { item in
                    Text(item.header + " → " + item.column.title).font(.footnote)
                }
            }.journalCard()
            if let error = model.storageError {
                Text(L.t(error)).font(.footnote)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { importButton }
        .interactiveDismissDisabled(importing)
        .sheet(isPresented: $upgrade) { PaywallView() }
    }

    private var importButton: some View {
        let sample = PremiumPermission.offersSample(.csvImport, using: store)
        return ActionButton(key: sample ? "template.importSample" : "common.import", id: "csv.apply",
                            primary: true, wide: true) {
            guard !importing else { return }
            importing = true
            let keepDuplicates = keep
            Task { await apply(keepDuplicates: keepDuplicates) }
        }
        .disabled(model.busy || importing ||
                  (preview.validCount == 0 && preview.backupRoles.isEmpty
                     && (!keep || !preview.items.contains { $0.duplicate && !$0.explicitID })))
        .padding(.horizontal, D.inset)
        .padding(.vertical, 8)
        .background(D.paper)
    }

    private func apply(keepDuplicates: Bool) async {
        defer { importing = false }
        guard let permission = PremiumPermission.inline(.csvImport, using: store)
        else { upgrade = true; return }
        if !store.hasPro {
            let original = model.journal
            let importPlan = preview
            let exceedsQuota = await Task.detached {
                var proposed = original
                _ = importPlan.apply(to: &proposed, keepDuplicates: keepDuplicates)
                return proposed.wins.count > max(Journal.freeWinLimit, original.wins.count)
                    || proposed.roles.count > max(Journal.freeRoleLimit, original.roles.count)
            }.value
            guard store.hasPro || !exceedsQuota, permission.isValid(using: store)
            else { upgrade = true; return }
        }
        let pro = store.hasPro
        let plan = preview
        if await model.change({ journal in
            let winLimit = max(Journal.freeWinLimit, journal.wins.count)
            let roleLimit = max(Journal.freeRoleLimit, journal.roles.count)
            _ = plan.apply(to: &journal, keepDuplicates: keepDuplicates)
            guard pro || (journal.wins.count <= winLimit && journal.roles.count <= roleLimit)
            else { throw JournalFailure.premiumLimit }
        }) {
            _ = permission.finish(using: store)
            if !model.capture.valid { model.capture.roleID = model.journal.currentRole }
            model.show("csv.imported")
            dismiss()
        }
    }
}
