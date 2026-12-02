import SwiftUI

enum PremiumFeature: String {
    case history, insights, cardShare, textExport, csvExport, csvImport, templateCode, templateImport
    case evidence, largeWidget, lockWidget, theme, extraReminder
}

enum JournalTheme: String, CaseIterable, Identifiable {
    case classic, ocean, forest
    var id: Self { self }
    var title: String { L.t("theme." + rawValue) }
    var accent: Color {
        switch self {
        case .classic: D.accent
        case .ocean: Color(red: 0.16, green: 0.36, blue: 0.50)
        case .forest: Color(red: 0.16, green: 0.37, blue: 0.29)
        }
    }
}

private struct JournalThemeKey: EnvironmentKey {
    static let defaultValue = JournalTheme.classic
}

extension EnvironmentValues {
    var journalTheme: JournalTheme {
        get { self[JournalThemeKey.self] }
        set { self[JournalThemeKey.self] = newValue }
    }
}

struct PremiumPreferences {
    private let defaults: UserDefaults

    init() {
        let testID = ProcessInfo.processInfo.environment["BRAG_TEST_ID"] ?? "default"
        defaults = Launch.testing ? UserDefaults(suiteName: "BragLog.PremiumTests." + testID)! : .standard
    }

    var firstOfferSeen: Bool {
        get { defaults.bool(forKey: "premium.offerSeen") }
        nonmutating set { defaults.set(newValue, forKey: "premium.offerSeen") }
    }

    var sampledPhoto: UUID? {
        get { defaults.string(forKey: "premium.sampledPhoto").flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: "premium.sampledPhoto") }
    }

    var theme: JournalTheme {
        get { defaults.string(forKey: "journal.theme").flatMap(JournalTheme.init(rawValue:)) ?? .classic }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "journal.theme") }
    }

    func used(_ feature: PremiumFeature) -> Bool {
        defaults.bool(forKey: "premium.sample." + feature.rawValue)
    }

    func consume(_ feature: PremiumFeature) {
        defaults.set(true, forKey: "premium.sample." + feature.rawValue)
    }
}

struct PremiumPermission {
    let feature: PremiumFeature
    let sampleConfirmed: Bool

    @MainActor
    static func inline(_ feature: PremiumFeature, using store: StoreAccess) -> Self? {
        let permission = Self(feature: feature, sampleConfirmed: !store.hasPro)
        return permission.isValid(using: store) ? permission : nil
    }

    @MainActor
    static func offersSample(_ feature: PremiumFeature, using store: StoreAccess) -> Bool {
        !store.hasPro && store.canSample(feature)
    }

    @MainActor
    func isValid(using store: StoreAccess) -> Bool {
        store.hasPro || (sampleConfirmed && store.canSample(feature))
    }

    @MainActor
    func finish(using store: StoreAccess) -> Bool {
        isValid(using: store) && store.consumeSample(feature)
    }
}

struct PremiumGate {
    var prompt: (() -> Void)?

    @MainActor
    mutating func request(_ feature: PremiumFeature, store: StoreAccess,
                          upgrade: @escaping () -> Void, perform: @escaping (PremiumPermission) -> Void) {
        if store.hasPro { perform(PremiumPermission(feature: feature, sampleConfirmed: false)) }
        else if store.canSample(feature) {
            prompt = {
                let permission = PremiumPermission(feature: feature, sampleConfirmed: true)
                if permission.isValid(using: store) { perform(permission) }
                else { upgrade() }
            }
        } else { upgrade() }
    }
}

extension View {
    func premiumPrompt(_ gate: Binding<PremiumGate>) -> some View {
        alert(L.t("premium.sampleTitle"), isPresented: Binding(
            get: { gate.wrappedValue.prompt != nil },
            set: { if !$0 { gate.wrappedValue.prompt = nil } }
        ), presenting: gate.wrappedValue.prompt) { confirm in
            Button(L.t("premium.sampleConfirm"), action: confirm)
                .accessibilityIdentifier("premium.sample.confirm")
            Button(L.t("common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(L.t("premium.sampleHint"))
        }
    }
}
