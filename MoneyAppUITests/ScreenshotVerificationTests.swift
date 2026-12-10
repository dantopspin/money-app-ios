import XCTest

/// Real user interaction, never a fabricated menu or overridden entitlement.
final class ScreenshotVerificationTests: XCTestCase {
    @MainActor
    private func launch(_ screen: String, appearance: String, step: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-appearance", appearance,
            "-hasFinishedOnboarding", step == nil ? "YES" : "NO",
            "-hasSeenTour", "YES",
            "-screenshotScreen", screen
        ]
        if let step { app.launchArguments += ["-screenshotOnboardingStep", step] }
        app.launch()
        return app
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, _ description: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let exists = element.waitForExistence(timeout: 15)
        XCTAssertTrue(exists, description, file: file, line: line)
        return exists
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testNativeMenuAndLockedReceipt() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch("addmenu", appearance: appearance)
            let plus = app.buttons["Add payment"]
            guard waitFor(plus, "Native add control must be visible") else { return }
            plus.tap()
            let type = app.buttons["Type it"]
            guard waitFor(type, "Native menu did not open") else { return }
            let snap = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Snap it")).firstMatch
            guard waitFor(snap, "Native receipt menu action missing") else { return }
            capture("native-addmenu-\(appearance)")
            snap.tap()
            guard waitFor(app.staticTexts["Every tap, caught."], "Receipt action must show the actual Pro paywall") else { return }
            capture("locked-receipt-\(appearance)")
            app.terminate()
        }
    }

    @MainActor
    func testMainDestinationsAndSettingsGate() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            for screen in ["today", "history", "plan", "settings", "checklist"] {
                let app = launch(screen, appearance: appearance)
                let title = ["today":"Today", "history":"History", "plan":"Plan", "settings":"Settings", "checklist":"Check list"][screen]!
                guard waitFor(app.navigationBars[title], "Wrong destination: \(screen)") else { return }
                capture("verified-\(screen)-\(appearance)")
                if screen == "plan" {
                    guard waitFor(app.descendants(matching: .any)["plan.hub.netWorth"].firstMatch, "Net worth hero missing") else { return }
                    guard waitFor(app.descendants(matching: .any)["plan.hub.tile.0"].firstMatch, "Savings goals tile missing") else { return }
                    let edit = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Edit plan")).firstMatch
                    guard waitFor(edit, "Edit plan missing") else { return }
                    edit.tap()
                    let reserve = app.textFields["plan.edit.reserve"]
                    if !reserve.exists { app.swipeUp() }
                    guard waitFor(reserve, "Draft reserve field missing") else { return }
                    capture("verified-plan-editor-\(appearance)")
                    app.buttons["Cancel"].tap()
                }
                if screen == "settings" {
                    let captureRow = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Apple Pay capture")).firstMatch
                    guard waitFor(captureRow, "Apple Pay locked entry is missing") else { return }
                    captureRow.tap()
                    guard waitFor(app.staticTexts["Every tap, caught."], "Apple Pay must route to Pro") else { return }
                    capture("locked-applepay-\(appearance)")
                }
                app.terminate()
            }
        }
    }
}
