import SwiftUI

struct QuickDateView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    @State private var input = ""
    @State private var saving = false
    @State private var failed = false
    let day: LocalDay
    let apply: (LocalDay) async -> Bool

    private var entered: LocalDay? { LocalDay(raw: input.trimmed) }

    var body: some View {
        Page {
            SheetHeader(key: "common.back") { dismiss() }
            PageTitle(key: "field.date")
            Text(day.display).font(.subheadline).foregroundStyle(D.muted)
            HStack {
                Chip(title: L.t("date.today"), id: "date.today") { select(LocalDay()) }
                Chip(title: L.t("date.yesterday"), id: "date.yesterday") {
                    let now = Date()
                    select(LocalDay(Calendar.journal.date(byAdding: .day, value: -1, to: now) ?? now))
                }
            }
            TextField(L.t("field.date"), text: $input, prompt: Text(L.t("date.format")))
                .keyboardType(.numbersAndPunctuation)
                .journalField()
                .focused($typing)
                .accessibilityIdentifier("date.input")
                .onSubmit { if let entered { select(entered) } }
            ActionButton(key: "common.apply", id: "date.apply", primary: true, wide: true) {
                if let entered { select(entered) }
            }
            .disabled(entered == nil)
            if failed { Text(L.t(model.storageError ?? "error.save")).font(.footnote) }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .task { typing = true }
    }

    private func select(_ value: LocalDay) {
        guard !saving else { return }
        saving = true
        Task {
            if await apply(value) { dismiss() }
            else { failed = true }
            saving = false
        }
    }
}
