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
    func testProSelectorSurvivesRepeatedPresentation() {
        for appearance in ["light", "dark"] {
            let app = launch("today", appearance: appearance, step: "trial")
            for id in ["com.dantopspin.moneyapp.pro.monthly", "pro.lifetime", "com.dantopspin.moneyapp.pro.yearly"] {
                let option = app.buttons["plan-option-" + id]
                guard waitFor(option, "Missing plan option") else { return }
                if !option.isHittable { app.swipeUp() }
                option.tap()
                XCTAssertTrue(option.wait(for: \.isSelected, toEqual: true, timeout: 5))
            }
            XCTAssertEqual(app.state, .runningForeground)
            app.terminate()
        }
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
            guard waitFor(app.staticTexts["Scan a receipt"], "Receipt action must show the actual Pro paywall") else { return }
            guard waitFor(app.buttons["plan-option-com.dantopspin.moneyapp.pro.yearly"], "Receipt paywall has no plans") else { return }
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
                    let currency = app.buttons["settings.shortcut.currency"]
                    guard waitFor(currency, "Currency shortcut missing") else { return }
                    currency.tap()
                    guard waitFor(app.navigationBars["Currency & exchange rates"], "Currency shortcut did not navigate") else { return }
                    app.navigationBars["Currency & exchange rates"].buttons.firstMatch.tap()
                    let membership = app.buttons["settings.shortcut.membership"]
                    guard waitFor(membership, "Membership shortcut missing") else { return }
                    membership.tap()
                    guard waitFor(app.staticTexts["Every tap, caught."], "Membership shortcut did not open Pro") else { return }
                    app.terminate()
                    let todayShortcutApp = launch("settings", appearance: appearance)
                    let todayShortcut = todayShortcutApp.buttons["settings.shortcut.today"]
                    guard waitFor(todayShortcut, "Today shortcut missing") else { return }
                    todayShortcut.tap()
                    guard waitFor(todayShortcutApp.navigationBars["Today"], "Today shortcut did not return to Today") else { return }
                    todayShortcutApp.terminate()
                    let captureApp = launch("settings", appearance: appearance)
                    let captureRow = captureApp.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Apple Pay capture")).firstMatch
                    for _ in 0..<8 {
                        // A sliver at the bottom edge counts as hittable, but a tap there
                        // lands on the home indicator. Bring the whole row up first.
                        if captureRow.isHittable, captureRow.frame.maxY < captureApp.frame.maxY - 60 { break }
                        captureApp.swipeUp()
                    }
                    guard waitFor(captureRow, "Apple Pay locked entry is missing") else { return }
                    captureRow.tap()
                    guard waitFor(captureApp.staticTexts["Log Apple Pay"], "Apple Pay must route to Pro") else { return }
                    guard waitFor(captureApp.buttons["plan-option-com.dantopspin.moneyapp.pro.yearly"], "Apple Pay paywall has no plans") else { return }
                    capture("locked-applepay-\(appearance)")
                    captureApp.terminate()
                    continue
                }
                app.terminate()
            }
        }
    }
}
