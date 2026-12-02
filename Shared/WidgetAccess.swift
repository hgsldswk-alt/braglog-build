import Foundation

struct WidgetAccess: Codable, Sendable {
    static let group = "group.com.hgsldswk.braglog"
    static let key = "capture-access"
    static let captureURL = URL(string: "braglog://capture")!
    static let homeURL = URL(string: "braglog://home")!
    static let largeURL = URL(string: "braglog://widget-large")!
    static let lockURL = URL(string: "braglog://widget-lock")!

    var unlocked: Bool
    var expires: Date?
    var largeSample: Bool?
    var lockSample: Bool?

    func isOpen(at date: Date) -> Bool {
        unlocked && (expires.map { date < $0 } ?? true)
    }
}
