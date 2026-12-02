import XCTest
import UIKit

final class FlowUITests: XCTestCase {
    private let uiTimeout: TimeInterval = 15

    override func setUpWithError() throws { continueAfterFailure = false }

    func testFirstLaunchFocusSavesAndRestoresDraftAfterRelaunch() {
        let id = UUID().uuidString
        let app = launch(id: id)
        let input = field(app, "capture.action")
        XCTAssertTrue(input.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: uiTimeout))
        input.typeText("Built a better handoff")
        tap(app, "capture.save")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        tap(app, "tab.history")
        let row = indexedButtons(app, prefix: "win.row.").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(row.label.contains("Built a better handoff"))

        tap(app, "tab.capture")
        let draft = field(app, "capture.action")
        tap(draft, in: app)
        draft.typeText("An unfinished draft")
        XCUIDevice.shared.press(.home)
        app.terminate()
        let reopened = launch(id: id, reset: false)
        XCTAssertTrue(field(reopened, "capture.action").waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(field(reopened, "capture.action").value as? String, "An unfinished draft")
    }

    func testDetailsEditingDeletionAndUndo() {
        let app = launch(["-no-focus"], environment: ["BRAG_DRAFT": "Outcome from the handoff\nFollow-up"],
                         draft: true)
        tap(app, "capture.details")
        let result = field(app, "edit.result")
        XCTAssertTrue(result.waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(field(app, "edit.action").value as? String, "Outcome from the handoff\nFollow-up")
        tap(result, in: app, scroll: true)
        result.typeText("Staff can run the handoff")
        dismissEditKeyboardIfVisible(in: app)
        let metric = field(app, "edit.metric")
        tap(metric, in: app, scroll: true)
        metric.typeText("18 min to 7 min")
        dismissEditKeyboardIfVisible(in: app)
        tap(app, "edit.save")
        tap(app, "tab.history")
        let row = indexedButtons(app, prefix: "win.row.").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: uiTimeout))
        let editedRow = app.buttons[row.identifier]
        tap(editedRow, in: app, scroll: true)
        let action = field(app, "edit.action")
        replace(action, with: "Handoff playbook", in: app)
        dismissEditKeyboardIfVisible(in: app)
        tap(app, "edit.save")
        let save = app.buttons["edit.save"].firstMatch
        let editorClosed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [editorClosed], timeout: uiTimeout), .completed,
                       "The editor did not close after saving")
        XCTAssertTrue(editedRow.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(editedRow.label.contains("Handoff playbook"))
        tap(editedRow, in: app, scroll: true)
        XCTAssertTrue(action.waitForExistence(timeout: uiTimeout), "The editor did not reopen")
        XCTAssertEqual(action.value as? String, "Handoff playbook")

        let delete = app.buttons["edit.delete"].firstMatch
        guard let deleteButton = readyElement(in: app, scroll: true, name: "edit.delete above the save footer",
                                              file: #filePath, line: #line, find: {
            guard self.isTappable(delete), save.exists, delete.frame.maxY <= save.frame.minY else { return nil }
            return delete
        }) else { return }
        deleteButton.tap()

        let count = app.staticTexts["history.count"]
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !save.exists && count.exists && count.label == "Wins: 0" && !editedRow.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [removed], timeout: uiTimeout), .completed,
                       "Delete did not remove \(editedRow):\n\(app.debugDescription)")
        let undo = app.buttons["status.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: uiTimeout),
                      "Undo did not appear after deletion:\n\(app.debugDescription)")
        tap(app, "status.undo")
        XCTAssertTrue(editedRow.waitForExistence(timeout: uiTimeout), "Undo did not restore the deleted win")
    }

    func testHistoryFiltersAndHistoryExportUseSameSelection() {
        let app = launch(["-seed", "-no-focus", "-owned"])
        tap(app, "tab.history")
        tap(app, "history.period.week")
        tap(app, "history.period.month")
        tap(app, "history.period.quarter")
        tap(app, "history.period.custom")
        tap(app, "range.thisMonth")
        tap(app, "history.role")
        tap(app, "Product Ops · Studio North")
        tap(app, "history.export")
        XCTAssertEqual(app.staticTexts["export.selected"].label, "2 selected")
        tap(app, "export.format.star")
        tap(app, "export.preview", scroll: true)
        let preview = app.staticTexts["export.fullText"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(preview.label.contains("18 min → 7 min"))
        tap(app, "export.copy")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        tap(app, "export.share")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: uiTimeout))

        tap(app, "tab.history")
        let search = field(app, "history.search")
        tap(search, in: app)
        search.typeText("not a matching win")
        tap(app, "history.clear", scroll: true)
        XCTAssertTrue(app.staticTexts["history.count"].label.contains("3"))
    }

    func testFreeQuotaKeepsExistingRecordsEditableAndRestoreRemovesLimit() {
        let app = launch(["-seed-many", "-restore-owned", "-no-focus"],
                         environment: ["BRAG_DRAFT": "Extra win"], draft: true)
        tap(app, "tab.history")
        XCTAssertEqual(app.staticTexts["history.count"].label, "Wins: 22")
        let item = indexedButtons(app, prefix: "win.row.").firstMatch
        tap(item, in: app, scroll: true)
        XCTAssertTrue(field(app, "edit.action").waitForExistence(timeout: uiTimeout))
        tap(app, "sheet.back")

        tap(app, "tab.capture")
        tap(app, "capture.save")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        tap(app, "paywall.restore")
        XCTAssertTrue(app.staticTexts["paywall.owned"].waitForExistence(timeout: uiTimeout))
        tap(app, "paywall.close")
        tap(app, "capture.save")
        tap(app, "tab.history")
        XCTAssertEqual(app.staticTexts["history.count"].label, "Wins: 23")
    }

    func testFreshInstallOffersPremiumOnceAndLegacyAndOwnedUsersSkipIt() {
        let id = UUID().uuidString
        let fresh = launch(["-no-focus"], id: id, environment: ["BRAG_DRAFT": "First win"],
                           draft: true, skipFirstPaywall: false)
        XCTAssertTrue(field(fresh, "capture.action").waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(fresh.buttons["paywall.close"].exists)
        tap(fresh, "capture.save")
        XCTAssertTrue(fresh.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        tap(fresh, "capture.firstOffer")
        tap(fresh, "paywall.close")
        fresh.terminate()
        let reopened = launch(["-no-focus"], id: id, reset: false, skipFirstPaywall: false)
        XCTAssertTrue(field(reopened, "capture.action").waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(reopened.buttons["capture.firstOffer"].exists)
        reopened.terminate()
        for flag in ["-legacy-access", "-owned"] {
            let existing = launch(["-no-focus", flag], skipFirstPaywall: false)
            XCTAssertTrue(field(existing, "capture.action").waitForExistence(timeout: uiTimeout))
            XCTAssertFalse(existing.buttons["capture.firstOffer"].exists)
            existing.terminate()
        }
    }

    func testExportSampleIsOneUseAndPersistsIndependentlyOfTheme() {
        let id = UUID().uuidString
        let app = launch(["-seed", "-no-focus"], id: id)
        tap(app, "tab.export")
        tap(indexedButtons(app, prefix: "export.win.").firstMatch, in: app)
        tap(app, "export.copyFormat.star", scroll: true)
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertEqual(app.staticTexts["export.selected"].label, "2 selected")
        XCTAssertTrue(app.buttons["export.format.star"].isSelected)
        app.terminate()

        let reopened = launch(["-no-focus"], id: id, reset: false)
        tap(reopened, "tab.export")
        tap(reopened, "export.share")
        XCTAssertTrue(reopened.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
        tap(reopened, "paywall.close")
        tap(reopened, "tab.settings")
        tap(reopened, "theme.ocean", scroll: true)
        tapConfirmation(reopened, "Use it now")
        XCTAssertTrue(reopened.buttons["theme.ocean"].isSelected)
        tap(reopened, "theme.forest")
        XCTAssertTrue(reopened.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testPaywallPurchaseOpensFeatures() {
        let app = launch(["-paywall", "-no-focus"])
        tap(app, "paywall.buy")
        let owned = app.descendants(matching: .any)["paywall.owned"].firstMatch
        XCTAssertTrue(owned.waitForExistence(timeout: uiTimeout))
    }

    func testDeniedPermissionsLeaveCaptureAvailable() {
        let app = launch(["-deny-camera", "-deny-notifications", "-no-focus"],
                         environment: ["BRAG_DRAFT": "Save with permissions off"], draft: true)
        tap(app, "tab.settings")
        let toggle = app.switches["reminder.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: uiTimeout))
        tap(toggle, in: app, scroll: true)
        XCTAssertTrue(app.staticTexts["reminder.denied"].waitForExistence(timeout: uiTimeout))
        tap(app, "tab.capture")
        tap(app, "capture.details")
        tap(app, "edit.camera", scroll: true)
        tapConfirmation(app, "Use it now")
        XCTAssertTrue(app.staticTexts["edit.photoMessage"].waitForExistence(timeout: uiTimeout))
        tap(app, "edit.save")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
    }

    func testMilestoneCardAndIdleReview() {
        var app = launch(["-milestone-ready", "-no-focus", "-owned"], environment: ["BRAG_DRAFT": "Tenth win"], draft: true)
        tap(app, "capture.save")
        tap(app, "status.milestone")
        XCTAssertTrue(app.images["card.art"].waitForExistence(timeout: uiTimeout))
        tap(app, "card.share")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: uiTimeout))
        XCTAssertFalse(app.staticTexts["review.requested"].exists)
        app.terminate()
        let id = UUID().uuidString
        app = launch(["-review-ready", "-no-focus", "-owned"], id: id,
                     environment: ["BRAG_DRAFT": "A win on a second day"], draft: true)
        tap(app, "capture.save")
        XCTAssertTrue(app.staticTexts["review.requested"].waitForExistence(timeout: uiTimeout))
        app.terminate()
        app = launch(["-no-focus", "-owned"], id: id, reset: false,
                     environment: ["BRAG_DRAFT": "Another win"], draft: true)
        tap(app, "capture.save")
        XCTAssertFalse(app.staticTexts["review.requested"].waitForExistence(timeout: uiTimeout))
    }

    func testTemplatePreviewImportAndRoleManagement() {
        let code = Data("""
        {"version":1,"format":"star","fields":["project","date"],"includeProject":false,"includeDate":false}
        """.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let app = launch(["-no-focus"], environment: ["BRAG_TEMPLATE": "BLT1:" + code])
        tap(app, "tab.settings")
        tap(app, "settings.paste.test", scroll: true)
        XCTAssertEqual(app.buttons["settings.templateImport"].label, "Import once for free")
        tap(app, "settings.templateImport", scroll: true)
        XCTAssertTrue(app.staticTexts["settings.templateStatus"].waitForExistence(timeout: uiTimeout))
        tap(app, "tab.export")
        XCTAssertTrue(app.buttons["export.format.star"].isSelected)
        tap(app, "tab.settings")
        tap(app, "settings.paste.test", scroll: true)
        XCTAssertEqual(app.staticTexts["settings.templateStatus"].label, "You already have this template.")
        XCTAssertFalse(app.buttons["settings.templateImport"].exists)
        tap(app, "settings.roles", scroll: true)
        tap(app, "role.add")
        let name = field(app, "role.name")
        tap(name, in: app, scroll: true)
        name.typeText("Stage 2")
        tap(app, "role.save", scroll: true)
        XCTAssertTrue(indexedButtons(app, prefix: "role.row.").firstMatch.waitForExistence(timeout: uiTimeout))
    }

    func testCSVPreviewAndImportWorkflow() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let fixture = """
        date,action,metric
        \(formatter.string(from: Date())),Restored from a backup,12 days
        2026-02-30,Invalid row,0
        """
        let app = launch(["-no-focus"], environment: ["BRAG_CSV": fixture])
        tap(app, "capture.csvIn", scroll: true)
        tap(app, "csv.fixture")
        XCTAssertTrue(app.staticTexts["Preview CSV import"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.staticTexts["Invalid rows: 3"].exists)
        XCTAssertEqual(app.buttons["csv.apply"].label, "Import once for free")
        tap(app, "csv.apply", scroll: true)
        tap(app, "tab.history")
        let win = indexedButtons(app, prefix: "win.row.").firstMatch
        XCTAssertTrue(win.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(win.label.contains("Restored from a backup"))
        tap(app, "tab.capture")
        tap(app, "capture.csvIn", scroll: true)
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testQuickCaptureDateAndHistoryMetadataUpdates() {
        let app = launch(["-seed", "-owned", "-no-focus"],
                         environment: ["BRAG_DRAFT": "Backfilled win"], draft: true)
        let date = app.buttons["capture.date"].firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: uiTimeout))
        let originalDate = date.label
        tap(app, "capture.date")
        tap(app, "date.yesterday")
        XCTAssertNotEqual(date.label, originalDate)
        tap(app, "capture.save")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))

        tap(app, "tab.history")
        let role = indexedButtons(app, prefix: "win.role.").firstMatch
        XCTAssertTrue(role.waitForExistence(timeout: uiTimeout))
        let previousRole = role.label
        tap(role, in: app)
        tap(app, "No role")
        XCTAssertTrue(role.label.contains("No role"))
        XCTAssertNotEqual(role.label, previousRole)

        let oldDate = indexedButtons(app, prefix: "win.date.").firstMatch
        XCTAssertTrue(oldDate.waitForExistence(timeout: uiTimeout))
        let recordDate = app.buttons[oldDate.identifier]
        let original = recordDate.label
        tap(recordDate, in: app)
        tap(app, "date.yesterday")
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !recordDate.exists || recordDate.label != original
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: uiTimeout), .completed)
    }

    func testExactCustomRangeAutoAdvancesAndUsesOneSample() {
        let app = launch(["-seed-past", "-no-focus"])
        tap(app, "tab.history")
        tap(app, "history.period.custom")
        let start = field(app, "range.start")
        let end = field(app, "range.end")
        XCTAssertTrue(start.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: uiTimeout))
        let lastYear = Calendar(identifier: .gregorian).component(.year, from: Date()) - 1
        start.typeText("\(lastYear)-01-01")
        end.typeText("\(lastYear)-01-31")
        tap(app, "range.apply")
        XCTAssertEqual(app.staticTexts["history.count"].label, "Wins: 1")
        XCTAssertTrue(indexedButtons(app, prefix: "win.row.").firstMatch.label.contains("A win from a past quarter"))
        tap(app, "tab.capture")
        tap(app, "tab.history")
        tap(app, "history.period.custom")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testHistoryCopiesByRoleFromItsHeader() {
        let app = launch(["-seed", "-no-focus"])
        tap(app, "tab.history")
        tap(app, "history.copyRole")
        tap(app, "Product Ops · Studio North · Copy once for free")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        tap(app, "history.export")
        tap(app, "export.copy")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testShareOnlyOneSelectedWinInAnotherFormat() {
        let app = launch(["-seed", "-no-focus", "-owned"])
        tap(app, "tab.export")
        tap(indexedButtons(app, prefix: "export.only.").firstMatch, in: app)
        tap(app, "export.shareFormat.star", scroll: true)
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: uiTimeout))
        XCTAssertEqual(app.staticTexts["export.selected"].label, "1 selected")
        XCTAssertTrue(app.buttons["export.format.star"].isSelected)
    }

    func testCapturePhotoSampleSavesAnAttachment() {
        let rect = CGRect(x: 0, y: 0, width: 8, height: 8)
        let png = UIGraphicsImageRenderer(size: rect.size).pngData { context in
            UIColor.systemBlue.setFill()
            context.cgContext.fill(rect)
        }
        let app = launch(["-no-focus"], environment: [
            "BRAG_DRAFT": "Win with photo", "BRAG_PHOTO": png.base64EncodedString()
        ], draft: true)
        tap(app, "capture.photo")
        tap(app, "capture.photo.fixture")
        let attached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Replace photo"),
                                                  object: app.buttons["capture.photo"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [attached], timeout: uiTimeout), .completed)
        tap(app, "capture.save")
        XCTAssertTrue(app.staticTexts["status.message"].waitForExistence(timeout: uiTimeout))
        tap(indexedButtons(app, prefix: "win.row.").firstMatch, in: app, scroll: true)
        let photo = app.images["edit.evidence"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: uiTimeout))
        tap(app, "sheet.back")
        tap(app, "capture.photo")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testPastQuarterCardSharesWithOneFreeViewAndOneFreeShare() {
        let app = launch(["-seed-past", "-no-focus"])
        tap(app, "capture.count")
        let lastYear = Calendar(identifier: .gregorian).component(.year, from: Date()) - 1
        tap(app, "card.period.quarter.\(lastYear).1")
        let art = app.images["card.art"].firstMatch
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            art.exists && art.label.contains(String(lastYear)) && art.label.contains("Wins: 1")
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: uiTimeout), .completed,
                       "card.art 实际标签：\(art.exists ? art.label : "（不存在）")\n\(app.debugDescription.prefix(2500))")
        tap(app, "card.share")
        XCTAssertTrue(app.staticTexts["share.requested"].waitForExistence(timeout: uiTimeout))
        tap(app, "card.share")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
        tap(app, "paywall.close")
        tap(app, "sheet.back")
        tap(app, "capture.count")
        XCTAssertTrue(app.buttons["paywall.buy"].waitForExistence(timeout: uiTimeout))
    }

    func testHomeRoleMenuAddsAndArchivesCurrentRole() {
        let app = launch(["-no-focus"])
        tap(app, "capture.role", scroll: true)
        tap(app, "Add a role")
        let name = field(app, "role.name")
        XCTAssertTrue(name.waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: uiTimeout))
        name.typeText("Stage 2")
        tap(app, "role.save")
        tap(app, "capture.role")
        tap(app, "End and archive Stage 2")
        tap(app, "tab.settings")
        tap(app, "settings.roles", scroll: true)
        XCTAssertTrue(app.staticTexts["Archived roles"].waitForExistence(timeout: uiTimeout))
        XCTAssertTrue(indexedButtons(app, prefix: "role.row.").firstMatch.label.contains("Stage 2"))
    }

    @discardableResult
    private func launch(_ flags: [String] = [], id: String = UUID().uuidString, reset: Bool = true,
                        environment: [String: String] = [:], draft: Bool = false, skipFirstPaywall: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + (reset ? ["-reset"] : []) + (draft ? ["-draft"] : [])
            + (skipFirstPaywall ? ["-skip-first-paywall"] : []) + flags
        app.launchEnvironment = environment.merging(["BRAG_TEST_ID": id]) { _, new in new }
        var retryLaunch = false
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { issue in
            guard issue.compactDescription.contains("Failed to get launch progress") else { return false }
            retryLaunch = true
            return true
        }
        XCTExpectFailure("The simulator intermittently loses launch progress", options: options) {
            app.launch()
        }
        if retryLaunch { app.launch() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: uiTimeout), "App did not reach the foreground")
        return app
    }

    private func field(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        let query = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND (elementType == %d OR elementType == %d)",
            id, XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue))
        return query.firstMatch
    }

    private func indexedButtons(_ app: XCUIApplication, prefix: String) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    private func replace(_ item: XCUIElement, with value: String, in app: XCUIApplication,
                         file: StaticString = #filePath, line: UInt = #line) {
        guard let field = readyElement(in: app, scroll: true, name: item.debugDescription,
                                       file: file, line: line, find: { self.isTappable(item) ? item : nil })
        else { return }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let count = (field.value as? String ?? "").count + 2
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + value)
    }

    private func tap(_ app: XCUIApplication, _ name: String, scroll: Bool = false,
                     file: StaticString = #filePath, line: UInt = #line) {
        let query = app.buttons.matching(identifier: name)
        readyElement(in: app, scroll: scroll, name: name, file: file, line: line) {
            query.allElementsBoundByIndex.first(where: self.isTappable)
        }?.tap()
    }

    private func tap(_ item: XCUIElement, in app: XCUIApplication, scroll: Bool = false,
                     file: StaticString = #filePath, line: UInt = #line) {
        readyElement(in: app, scroll: scroll, name: item.debugDescription, file: file, line: line) {
            self.isTappable(item) ? item : nil
        }?.tap()
    }

    private func tapConfirmation(_ app: XCUIApplication, _ label: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let matchingLabel = NSPredicate(format: "label == %@", label)
        let alertButton = app.alerts.buttons.matching(matchingLabel).firstMatch
        let sheetButton = app.sheets.buttons.matching(matchingLabel).firstMatch
        readyElement(in: app, scroll: false, name: label, file: file, line: line) {
            [alertButton, sheetButton].first(where: self.isTappable)
        }?.tap()
    }

    private func dismissEditKeyboardIfVisible(in app: XCUIApplication) {
        let done = app.buttons["edit.keyboard"].firstMatch
        if isTappable(done) { done.tap() }
    }

    private func isTappable(_ item: XCUIElement) -> Bool {
        item.exists && item.isHittable && item.isEnabled
    }

    private func readyElement(in app: XCUIApplication, scroll: Bool, name: @autoclosure () -> String,
                              file: StaticString, line: UInt,
                              find: @escaping () -> XCUIElement?) -> XCUIElement? {
        if let item = find() { return item }
        if scroll {
            for _ in 0..<5 {
                app.swipeUp(velocity: .slow)
                if let item = find() { return item }
            }
        }
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in find() != nil }, object: nil)
        if XCTWaiter.wait(for: [ready], timeout: uiTimeout) == .completed, let item = find() { return item }
        XCTFail("Element not visible and tappable: \(name())", file: file, line: line)
        return nil
    }
}
