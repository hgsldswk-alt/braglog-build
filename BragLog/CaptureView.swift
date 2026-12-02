import PhotosUI
import SwiftUI

struct CaptureView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: StoreAccess
    @Binding var mediaBusy: Bool
    @State private var choosingDate = false
    @StateObject private var dictation = Dictation()
    @State private var addingRole = false
    @State private var photosPicker = false
    @State private var fixturePicker = false
    @State private var imageSelection: PhotosPickerItem?
    @State private var photoPermission: PremiumPermission?
    let focus: FocusState<Bool>.Binding
    let now: Date
    let details: () -> Void
    let edit: (Win) -> Void
    let history: () -> Void
    let counts: () -> Void
    let importCSV: () -> Void
    let upgrade: () -> Void
    let showFirstOffer: Bool

    private var recent: [Win] { Array(model.journal.visible(pro: store.pro, now: now).prefix(3)) }

    private var thisYear: Int {
        guard store.pro else { return recentWindowCount }
        let year = LocalDay(now).raw.prefix(4)
        return model.journal.wins.filter { $0.day.raw.hasPrefix(year) }.count
    }

    private var recentWindowCount: Int { model.journal.visible(pro: false, now: now).count }

    var body: some View {
        Page {
            HStack {
                Wordmark()
                Spacer()
                Text(LocalDay(now).display).font(.caption).foregroundStyle(D.muted)
                if focus.wrappedValue {
                    TextButton(key: "common.done", id: "capture.keyboard") { focus.wrappedValue = false }
                }
            }
            PageTitle(key: "capture.title")
            compose
            if showFirstOffer && !focus.wrappedValue {
                TextButton(key: "store.paywallTitle", id: "capture.firstOffer", symbol: "lock", action: upgrade)
                    .onAppear { self.store.markFirstOfferSeen() }
            }

            tally
            ViewThatFits(in: .horizontal) {
                HStack { roleActions; csvAction }
                VStack(alignment: .leading, spacing: 6) { roleActions; csvAction }
            }
            HStack {
                SectionName(key: "capture.recent")
                Spacer()
                if !recent.isEmpty { TextButton(key: "capture.seeAll", id: "capture.history", action: history) }
            }
            if recent.isEmpty {
                EmptyJournal(title: "capture.empty", hint: "capture.emptyHint", small: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(recent) { win in
                        WinRow(win: win, quickEdit: true) { edit(win) }
                        if win.id != recent.last?.id { Divider() }
                    }
                }
                .journalCard(padding: 11)
            }
        }
        .sheet(isPresented: $choosingDate) {
            QuickDateView(day: model.capture.day) { day in
                model.capture.day = day
                return true
            }
        }
        .sheet(isPresented: $addingRole) { RoleEditor(role: Role(), creating: true, focusName: true) }
        .photosPicker(isPresented: $photosPicker, selection: $imageSelection, matching: .images)
        .onChange(of: imageSelection) { _, item in
            guard let item else { return }
            attachPhoto { try await Evidence.jpeg(from: item) }
        }
        .sheet(isPresented: $fixturePicker) {
            Page {
                ActionButton(key: "photo.library", id: "capture.photo.fixture", primary: true, wide: true) {
                    fixturePicker = false
                    attachPhoto {
                        guard let fixturePhoto else { throw JournalFailure.attachment }
                        return try await Task.detached { try Evidence.jpeg(from: fixturePhoto) }.value
                    }
                }
            }
        }
    }

    private var compose: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionName(key: "field.action")
            TextField(L.t("field.action"), text: $model.capture.action,
                      prompt: Text(L.t("capture.placeholder")), axis: .vertical)
                .lineLimit(3...7)
                .textInputAutocapitalization(.sentences)
                .font(.body)
                .journalField()
                .focused(focus)
                .accessibilityIdentifier("capture.action")
                .writingToolsEnabled()
                .disabled(model.busy || mediaBusy)
            ViewThatFits(in: .horizontal) {
                HStack { dateAction; photoAction; voiceAction }
                VStack(alignment: .leading, spacing: 6) { dateAction; photoAction; voiceAction }
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    TextButton(key: "capture.details", id: "capture.details", symbol: "plus", action: details)
                    Spacer()
                    saveButton
                }
                VStack(alignment: .leading) {
                    TextButton(key: "capture.details", id: "capture.details", symbol: "plus", action: details)
                    saveButton
                }
            }
        }
        .journalCard()
        .disabled(mediaBusy || model.busy)
    }

    private var dateAction: some View {
        ActionButton(key: "field.date", id: "capture.date", symbol: "calendar",
                     display: model.capture.day.display) {
            focus.wrappedValue = false
            model.reviewCandidate = false
            choosingDate = true
        }
        .accessibilityLabel(L.t("field.date") + ", " + model.capture.day.display)
    }

    private var voiceAction: some View {
        ActionButton(key: dictation.listening ? "voice.stop" : "voice.start", id: "capture.voice",
                     symbol: dictation.listening ? "stop.circle.fill" : "mic") {
            model.reviewCandidate = false
            dictation.toggle(base: model.capture.action) { model.capture.action = $0 }
        }
        .alert(L.t("voice.failed"), isPresented: $dictation.failed) {
            Button(L.t("voice.ok"), role: .cancel) {}
        }
        .onDisappear { dictation.stop() }
    }

    private var photoAction: some View {
        let attached = model.capture.photoID != nil
        let sample = PremiumPermission.offersSample(.evidence, using: store)
        return ActionButton(key: sample ? "photo.sample" : attached ? "photo.replace" : "photo.add",
                            id: "capture.photo", symbol: attached ? "checkmark" : "paperclip") {
            focus.wrappedValue = false
            model.reviewCandidate = false
            guard let permission = PremiumPermission.inline(.evidence, using: store) else { upgrade(); return }
            photoPermission = permission
            if fixturePhoto != nil { fixturePicker = true }
            else { photosPicker = true }
        }
    }

    private var fixturePhoto: Data? {
        guard Launch.testing, let value = ProcessInfo.processInfo.environment["BRAG_PHOTO"] else { return nil }
        return Data(base64Encoded: value)
    }

    private func attachPhoto(load: @escaping () async throws -> Data) {
        guard let permission = photoPermission, !mediaBusy else { return }
        mediaBusy = true
        Task {
            defer { mediaBusy = false; imageSelection = nil; photoPermission = nil }
            do {
                let jpeg = try await load()
                guard permission.isValid(using: store) else { upgrade(); return }
                guard let next = await model.attach(jpeg, to: model.capture, key: "capture") else {
                    model.storageError = "error.photo"
                    return
                }
                if !store.hasPro, permission.finish(using: store) { store.sampledPhoto = next.photoID }
                model.capture = next
            } catch { model.storageError = "error.photo" }
        }
    }

    private var csvAction: some View {
        ActionButton(key: "settings.csvIn", id: "capture.csvIn", symbol: "square.and.arrow.down") {
            focus.wrappedValue = false
            importCSV()
        }
    }

    private var roleActions: some View {
        let current = model.journal.roles.first { $0.id == model.journal.currentRole }
        return Menu {
            Button {
                focus.wrappedValue = false
                model.reviewCandidate = false
                guard model.journal.canAddRole(pro: store.hasPro) else { upgrade(); return }
                addingRole = true
            } label: { Label(L.t("role.add"), systemImage: "plus") }
                .accessibilityIdentifier("capture.role.add")
            ForEach(model.journal.roles.filter { !$0.archived }) { role in
                Button {
                    focus.wrappedValue = false
                    Task { _ = await model.setRoleArchived(role.id, archived: true, end: LocalDay()) }
                } label: { Label(L.f("role.endArchive", role.label), systemImage: "archivebox") }
                    .accessibilityIdentifier(role.id == current?.id ? "capture.role.archive"
                                             : "capture.role.archive." + role.id.uuidString)
            }
        } label: {
            MenuLabel(title: current?.label ?? L.t("field.role"), icon: "person.crop.rectangle")
        }
        .accessibilityIdentifier("capture.role")
        .disabled(model.busy || mediaBusy)
    }

    private var saveButton: some View {
        ActionButton(key: "capture.save", id: "capture.save", primary: true) {
            guard model.journal.canAddWin(pro: store.hasPro) else { upgrade(); return }
            let win = model.capture
            Task {
                if await model.save(win, editing: false, pro: store.hasPro, sampledPhoto: store.sampledPhoto) { focus.wrappedValue = false }
            }
        }
        .disabled(!model.capture.valid || model.busy)
    }

    private var tally: some View {
        let sample = PremiumPermission.offersSample(.insights, using: store)
        return Button {
            guard let permission = PremiumPermission.inline(.insights, using: store),
                  permission.finish(using: store) else { upgrade(); return }
            counts()
        } label: {
            HStack(spacing: 13) {
                Text(thisYear.formatted()).font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .foregroundStyle(D.amber).monospacedDigit()
                VStack(alignment: .leading, spacing: 3) {
                    Text(L.t(store.pro ? "card.year" : "history.recent")).font(.subheadline.weight(.semibold))
                    Text(L.t(sample ? "card.viewSample" : "card.view")).font(.caption).foregroundStyle(D.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(D.accent)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .journalCard(padding: 11)
        .accessibilityIdentifier("capture.count")
        .disabled(mediaBusy)
    }
}
