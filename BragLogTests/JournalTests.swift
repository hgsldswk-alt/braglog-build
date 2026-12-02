import XCTest

final class JournalTests: XCTestCase {
    func testRequiredFieldTrimmingAndMultilineAreLossless() throws {
        var journal = Journal()
        var entry = Win()
        entry.action = " \t\n "
        XCTAssertThrowsError(try journal.save(entry))
        XCTAssertTrue(journal.wins.isEmpty)
        entry.action = " \nFirst line\n\nSecond line \n"
        entry.metric = " 18 min → 7 min "
        _ = try journal.save(entry)
        XCTAssertEqual(journal.wins.first?.action, "First line\n\nSecond line")
        XCTAssertEqual(journal.wins.first?.metric, " 18 min → 7 min ")
        let before = try XCTUnwrap(journal.wins.first)
        entry.action = "Edited"
        _ = try journal.save(entry, now: Date().addingTimeInterval(60))
        XCTAssertEqual(journal.progress.saves, 1)
        XCTAssertEqual(journal.wins.first?.savedOrder, before.savedOrder)
        XCTAssertEqual(journal.wins.first?.createdAt, before.createdAt)
    }

    func testLocalDaySurvivesTimeZoneAndRejectsImpossibleDate() throws {
        var tokyo = Calendar.utcJournal
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        var losAngeles = Calendar.utcJournal
        losAngeles.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let instant = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-01-01T16:05:00Z"))
        let recorded = LocalDay(instant, calendar: tokyo)
        XCTAssertEqual(recorded.raw, "2026-01-02")
        XCTAssertEqual(LocalDay(instant, calendar: losAngeles).raw, "2026-01-01")
        let restored = try JSONDecoder().decode(LocalDay.self, from: JSONEncoder().encode(recorded))
        XCTAssertEqual(LocalDay(restored.date(calendar: losAngeles), calendar: losAngeles), recorded)
        XCTAssertNil(LocalDay(raw: "2026-02-29"))
    }

    func testPeriodBoundariesAndCombinedFilters() throws {
        let march = try day("2026-03-31")
        let april = try day("2026-04-01")
        let june = try day("2026-06-30")
        let july = try day("2026-07-01")
        let now = april.date(calendar: .utcJournal)
        XCTAssertEqual(Period.quarter.span(now: now, calendar: .utcJournal), april...june)
        XCTAssertEqual(Period.month.span(now: now, calendar: .utcJournal).upperBound, try day("2026-04-30"))
        var monday = Calendar.utcJournal
        monday.firstWeekday = 2
        XCTAssertEqual(Period.week.span(now: now, calendar: monday).lowerBound, try day("2026-03-30"))
        let role = UUID()
        var win = Win(day: april, action: "Delivered", metric: "18 min → 7 min", project: "Support",
                      tags: ["Impact"], roleID: role)
        var other = win
        other.id = UUID()
        win.day = june
        other.day = july
        let range = WinFilter(roleID: role, project: "Support", tag: "Impact", query: "18 min")
        XCTAssertEqual(range.apply([win, other], now: now, calendar: .utcJournal).map(\.id), [win.id])
        var custom = WinFilter(period: .custom, start: april, end: march)
        XCTAssertEqual(custom.span(), march...april)
        custom.query = "missing"
        XCTAssertTrue(custom.apply([win, other]).isEmpty)
    }

    func testFreeHistoryUsesLocalDaysAndDoesNotHideRecentRecordsAboveQuota() throws {
        var journal = Journal()
        let today = try day("2026-11-30")
        let calendar = Calendar.utcJournal
        let now = today.date(calendar: calendar)
        let firstVisible = try day("2026-11-01")
        let oldDay = try day("2026-10-31")
        let future = try day("2026-12-01")
        _ = try journal.save(Win(day: oldDay, action: "Older stored win"))
        journal.legacyHistoryOrder = journal.nextOrder
        for index in 0..<6 {
            _ = try journal.save(Win(day: firstVisible, action: "Win \(index)"))
        }
        _ = try journal.save(Win(day: future, action: "Future date"))
        XCTAssertEqual(journal.visible(pro: false, now: now, calendar: calendar).count, 6)
        XCTAssertEqual(journal.visible(pro: true).count, 8)
        XCTAssertTrue(journal.isLegacyRecord(journal.wins[0]))
        XCTAssertFalse(journal.isLegacyRecord(journal.wins[1]))
        XCTAssertFalse(journal.canAddWin(pro: false))
        XCTAssertTrue(journal.canAddWin(pro: true))
    }

    func testArchivingKeepsRelationshipAndWeekdayReminderIsFloating() throws {
        var journal = Journal()
        let role = Role(title: "Designer", organization: "Studio")
        journal.roles.append(role)
        journal.makeCurrent(role.id)
        _ = try journal.save(Win(action: "Delivered", roleID: role.id))
        journal.archive(role.id)
        XCTAssertNil(journal.currentRole)
        XCTAssertEqual(journal.wins.first?.roleID, role.id)
        XCTAssertEqual(journal.roles.first?.archived, true)
        let reminder = Reminder()
        XCTAssertEqual(reminder.components.weekday, 6)
        XCTAssertEqual(reminder.components.hour, 17)
        XCTAssertNil(reminder.components.timeZone)
        let reference = try day("2026-11-25")
        for identifier in ["Asia/Tokyo", "America/Los_Angeles"] {
            var calendar = Calendar.journal
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: identifier))
            let next = try XCTUnwrap(calendar.nextDate(after: reference.date(calendar: calendar),
                matching: reminder.components, matchingPolicy: .nextTime))
            XCTAssertEqual(calendar.component(.hour, from: next), 17)
            XCTAssertEqual(calendar.component(.weekday, from: next), 6)
        }
    }

    func testReviewThresholdAndEveryMilestoneOnce() throws {
        var progress = Progress()
        let first = try day("2026-11-24")
        let second = try day("2026-11-25")
        let win = Win(action: "Confidential", tags: [PublicCategory.problem.title, "Private"])
        XCTAssertNil(progress.record(day: first, win: win))
        XCTAssertFalse(progress.reviewEligible)
        XCTAssertNil(progress.record(day: first, win: win))
        XCTAssertFalse(progress.reviewEligible)
        XCTAssertNil(progress.record(day: second, win: win))
        XCTAssertTrue(progress.reviewEligible)
        var awarded: [Int] = []
        for _ in 4...110 {
            if let level = progress.record(day: second, win: win) { awarded.append(level) }
        }
        XCTAssertEqual(awarded, [10, 50, 100])
        XCTAssertEqual(progress.cards[10]?.buckets[.problem], 10)
        XCTAssertEqual(progress.cards[100]?.total, 100)
    }

    func testNewInstallHasNoTimedAccessAndOldPayloadKeepsThirtyDays() throws {
        let now = Date(timeIntervalSinceReferenceDate: 120_000)
        var fresh = Entitlement(firstOpen: now)
        XCTAssertEqual(fresh.trialDays, 0)
        XCTAssertEqual(fresh.trialEnd, now)
        XCTAssertEqual(fresh.remainingDays(at: now), 0)
        XCTAssertFalse(fresh.hasPro(at: now, free: false))
        XCTAssertTrue(fresh.hasPro(at: now, free: true))
        let roundTrip = try JSONDecoder().decode(Entitlement.self, from: JSONEncoder().encode(fresh))
        XCTAssertEqual(roundTrip, fresh)
        fresh.purchasedPro = true
        XCTAssertTrue(fresh.hasPro(at: now.addingTimeInterval(100 * Entitlement.day), free: false))

        let payload = Data(#"{"firstOpen":100000,"proStartedAt":120000,"purchasedPro":false}"#.utf8)
        let legacy = try JSONDecoder().decode(Entitlement.self, from: payload)
        XCTAssertEqual(legacy.trialDays, 30)
        XCTAssertEqual(legacy.trialEnd, now.addingTimeInterval(30 * Entitlement.day))
        XCTAssertEqual(legacy.remainingDays(at: now), 30)
        XCTAssertEqual(legacy.remainingDays(at: legacy.trialEnd.addingTimeInterval(-1)), 1)
        XCTAssertEqual(legacy.remainingDays(at: legacy.trialEnd), 0)
        XCTAssertTrue(legacy.hasPro(at: now, free: false))
        XCTAssertFalse(legacy.hasPro(at: legacy.trialEnd, free: false))
        XCTAssertNil(legacy.firstOfferPending)
    }

    func testLegacyBoundaryFreeLaunchAndReceiptReconciliation() {
        let first = Date(timeIntervalSince1970: 100_000)
        let paid = first.addingTimeInterval(86_400)
        var access = Entitlement(firstOpen: first, proStartedAt: paid, trialDays: 30)
        XCTAssertEqual(access.trialStart, paid)
        XCTAssertTrue(access.hasPro(at: access.trialEnd.addingTimeInterval(-1), free: false))
        XCTAssertFalse(access.hasPro(at: access.trialEnd, free: false))
        XCTAssertTrue(access.hasPro(at: access.trialEnd, free: true))
        access.reconcile(pro: false, trialReceipt: paid.addingTimeInterval(200))
        XCTAssertEqual(access.trialStart, paid)
        access.reconcile(pro: true, trialReceipt: first)
        XCTAssertEqual(access.trialStart, first)
        XCTAssertTrue(access.hasPro(at: access.trialEnd, free: false))
        access.reconcile(pro: false, trialReceipt: nil)
        XCTAssertFalse(access.hasPro(at: access.trialEnd, free: false))
        let widget = WidgetAccess(unlocked: true, expires: access.trialEnd)
        XCTAssertFalse(widget.isOpen(at: access.trialEnd))
        XCTAssertTrue(widget.isOpen(at: access.trialEnd.addingTimeInterval(-1)))
        var reinstalled = Entitlement(firstOpen: paid, firstOfferPending: true)
        reinstalled.reconcile(pro: false, trialReceipt: first)
        XCTAssertEqual(reinstalled.trialEnd, first.addingTimeInterval(30 * Entitlement.day))
        XCTAssertNil(reinstalled.firstOfferPending)
    }

    func testVerifiedTrialReceiptCanRestoreOriginalStartWhenClaimedLater() throws {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let token = try XCTUnwrap(UUID(uuidString: "01A0C450-6C00-4567-8901-424C5431ABCD"))
        let purchase = start.addingTimeInterval(17 * 86_400)
        XCTAssertEqual(TrialReceipt.start(token: token, purchaseDate: purchase), start)
        XCTAssertEqual(TrialReceipt.start(token: nil, purchaseDate: purchase), purchase)
        let tooLate = start.addingTimeInterval(31 * 86_400)
        XCTAssertEqual(TrialReceipt.start(token: token, purchaseDate: tooLate), tooLate)
    }

    func testOneOnOneBriefGroupsByProject() throws {
        let a = Win(day: try day("2026-11-20"), action: "Cut ticket time", metric: "18 → 7 min", project: "Support")
        let b = Win(day: try day("2026-11-21"), action: "Wrote runbook", project: "Support")
        let c = Win(day: try day("2026-11-22"), action: "Mentored intern")
        let text = ExportTemplate(format: .brief).text([a, b, c])
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.first, L.f("brief.header", 3))
        XCTAssertEqual(lines.filter { $0.hasPrefix("• ") }.count, 3)
        XCTAssertTrue(lines.contains("【Support】"))
        XCTAssertTrue(lines.contains("• Cut ticket time — 18 → 7 min"))
        XCTAssertTrue(lines.contains(L.t("brief.other")))
        XCTAssertEqual(lines.last, L.t("brief.next"))
    }

    private func day(_ raw: String) throws -> LocalDay {
        try XCTUnwrap(LocalDay(raw: raw))
    }
}
