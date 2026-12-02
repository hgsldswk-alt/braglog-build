import Foundation

struct Entitlement: Codable, Equatable, Sendable {
    static let legacyTrialDays = 30
    static let day: TimeInterval = 86_400

    var firstOpen: Date
    var proStartedAt: Date?
    var trialClaimedAt: Date?
    var purchasedPro: Bool
    var trialDays: Int
    var firstOfferPending: Bool?

    init(firstOpen: Date, proStartedAt: Date? = nil, trialClaimedAt: Date? = nil,
         purchasedPro: Bool = false, trialDays: Int = 0, firstOfferPending: Bool? = nil) {
        self.firstOpen = firstOpen
        self.proStartedAt = proStartedAt
        self.trialClaimedAt = trialClaimedAt
        self.purchasedPro = purchasedPro
        self.trialDays = trialDays
        self.firstOfferPending = firstOfferPending
    }

    private enum CodingKeys: String, CodingKey {
        case firstOpen, proStartedAt, trialClaimedAt, purchasedPro, trialDays, firstOfferPending
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        firstOpen = try values.decode(Date.self, forKey: .firstOpen)
        proStartedAt = try values.decodeIfPresent(Date.self, forKey: .proStartedAt)
        trialClaimedAt = try values.decodeIfPresent(Date.self, forKey: .trialClaimedAt)
        purchasedPro = try values.decodeIfPresent(Bool.self, forKey: .purchasedPro) ?? false
        trialDays = try values.decodeIfPresent(Int.self, forKey: .trialDays) ?? Self.legacyTrialDays
        firstOfferPending = try values.decodeIfPresent(Bool.self, forKey: .firstOfferPending)
    }

    var trialStart: Date {
        let local = proStartedAt ?? firstOpen
        return min(local, trialClaimedAt ?? local)
    }

    var trialEnd: Date { trialStart.addingTimeInterval(Double(trialDays) * Self.day) }

    func remainingDays(at now: Date) -> Int {
        guard trialDays > 0, now < trialEnd else { return 0 }
        if now <= trialStart { return trialDays }
        return Int(ceil(trialEnd.timeIntervalSince(now) / Self.day))
    }

    func hasPro(at now: Date, free: Bool = Launch.isFree) -> Bool {
        free || purchasedPro || (trialDays > 0 && trialStart <= now && now < trialEnd)
    }

    mutating func reconcile(pro: Bool, trialReceipt: Date?) {
        purchasedPro = pro
        if let trialReceipt {
            if trialDays == 0 { trialDays = Self.legacyTrialDays }
            firstOfferPending = nil
            trialClaimedAt = min(trialReceipt, trialClaimedAt ?? trialReceipt)
        }
    }
}

enum TrialReceipt {
    private static let marker = "424C5431"

    static func start(token: UUID?, purchaseDate: Date) -> Date {
        guard let token else { return purchaseDate }
        let parts = token.uuidString.split(separator: "-")
        guard parts[4].hasPrefix(marker), let millis = UInt64(String(parts[0]) + String(parts[1]), radix: 16)
        else { return purchaseDate }
        let decoded = Date(timeIntervalSince1970: Double(millis) / 1000)
        let age = purchaseDate.timeIntervalSince(decoded)
        guard age >= -60, age <= Double(Entitlement.legacyTrialDays) * Entitlement.day + 60 else { return purchaseDate }
        return min(purchaseDate, decoded)
    }
}
