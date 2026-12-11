import Foundation
import Testing
@testable import MoneyApp

@MainActor
struct ApplePayConfirmationTests {
    private struct DiskFull: Error {}
    private struct UnexpectedError: Error {}

    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "ApplePayConfirmationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (defaults, suite)
    }

    private func makeStore(
        cards: [Card]? = nil,
        failingWrites: Bool = false
    ) -> MoneyStore {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let main = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 200_000, isSpendable: true)
        let plan = SpendingPlan(
            limit: Money(minorUnits: 150_000, currencyCode: "USD"),
            start: now,
            end: cal.date(byAdding: .day, value: 14, to: now)!,
            cycleOpeningCash: 200_000
        )
        let snapshot = MoneySnapshot(cards: cards ?? [main], payments: [], bills: [], plan: plan, checkItems: [])
        let writer: SnapshotWriter = failingWrites
            ? SnapshotWriter(save: { _ in throw DiskFull() }, remove: {})
            : SnapshotWriter(save: { _ in }, remove: {})
        return MoneyStore(snapshot: snapshot, now: now, calendar: cal, writer: writer)
    }

    @Test func preferenceDefaultsToReviewLaterAndRespectsGateAndPrivacy() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(ApplePayReviewMode.stored(defaults: defaults) == .reviewLater)
        #expect(ApplePayReviewMode.effectiveMode(defaults: defaults, isAppLocked: false, isBalanceMasked: false, prototypeSupported: true) == .reviewLater)

        // Invalid raw value migrates safely to .reviewLater
        defaults.set("unknownMode", forKey: ApplePayReviewMode.storageKey)
        #expect(ApplePayReviewMode.stored(defaults: defaults) == .reviewLater)

        // Stored immediate mode requires prototype gate AND unlocked + unmasked state
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        #expect(ApplePayReviewMode.effectiveMode(defaults: defaults, isAppLocked: false, isBalanceMasked: false, prototypeSupported: false) == .reviewLater)
        #expect(ApplePayReviewMode.effectiveMode(defaults: defaults, isAppLocked: true, isBalanceMasked: false, prototypeSupported: true) == .reviewLater)
        #expect(ApplePayReviewMode.effectiveMode(defaults: defaults, isAppLocked: false, isBalanceMasked: true, prototypeSupported: true) == .reviewLater)
        #expect(ApplePayReviewMode.effectiveMode(defaults: defaults, isAppLocked: false, isBalanceMasked: false, prototypeSupported: true) == .reviewImmediately)

        #if DEBUG
        ApplePayReviewMode.persistPrototypeLaunchArgumentIfPresent(
            arguments: ["MoneyApp", "-\(ApplePayReviewMode.prototypeGateKey)", "YES"],
            defaults: defaults
        )
        #expect(ApplePayReviewMode.isImmediateReviewSupported(defaults: defaults))
        ApplePayReviewMode.persistPrototypeLaunchArgumentIfPresent(
            arguments: ["MoneyApp", "-\(ApplePayReviewMode.prototypeGateKey)", "NO"],
            defaults: defaults
        )
        #expect(!ApplePayReviewMode.isImmediateReviewSupported(defaults: defaults))
        #endif
    }

    @Test func reviewLaterQueuesSilentlyWithoutPrompting() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = makeStore()
        var prompted = false

        let outcome = try await CatchApplePayIntent.execute(
            amount: 12.50,
            merchant: "Coffee Lab",
            currencyCode: "USD",
            store: store,
            defaults: defaults,
            captureDate: store.now,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, _ in
                prompted = true
                return .confirmed
            }
        )

        #expect(outcome == .queuedForCheckList)
        #expect(!prompted)
        #expect(store.payments.isEmpty)
        #expect(store.checkItems.count == 1)
        #expect(store.checkItems[0].amount.minorUnits == 1250)
    }

    @Test func immediateConfirmationLogsOnceWithNoDuplicateCheckItem() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        let store = makeStore()
        let captureDate = store.now
        var observedProposal: MoneyStore.ApplePayProposal?

        let outcome = try await CatchApplePayIntent.execute(
            amount: 8.75,
            merchant: "Starbucks",
            currencyCode: "USD",
            store: store,
            defaults: defaults,
            captureDate: captureDate,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { proposal, _, _ in
                observedProposal = proposal
                // Zero mutations before confirmation completes
                #expect(store.payments.isEmpty)
                #expect(store.checkItems.isEmpty)
                return .confirmed
            }
        )

        #expect(observedProposal?.amount.minorUnits == 875)
        #expect(observedProposal?.captureDate == captureDate)
        if case .loggedImmediately(let id) = outcome {
            #expect(store.payments.count == 1)
            #expect(store.payments[0].id == id)
            #expect(store.payments[0].date == captureDate)
            #expect(store.checkItems.isEmpty)
        } else {
            Issue.record("Expected loggedImmediately, got \(outcome)")
        }

        // Duplicate invocation within dedup window does not record a second expense
        let second = try await CatchApplePayIntent.execute(
            amount: 8.75,
            merchant: "Starbucks",
            currencyCode: "USD",
            store: store,
            defaults: defaults,
            captureDate: captureDate.addingTimeInterval(2),
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, _ in .confirmed }
        )
        #expect(store.payments.count == 1)
        #expect(second == .queuedForCheckList || second == .deduplicatedImmediate)
    }

    @Test func invalidInputsFailBeforePromptIsShown() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        let store = makeStore()
        var promptCalls = 0

        for (badAmount, badCurrency) in [(0.0, "USD"), (-5.0, "USD"), (Double.nan, "USD"), (10.0, "ZZZ")] {
            do {
                _ = try await CatchApplePayIntent.execute(
                    amount: badAmount,
                    merchant: "Shop",
                    currencyCode: badCurrency,
                    store: store,
                    defaults: defaults,
                    captureDate: store.now,
                    prototypeSupported: true,
                    hasFinishedOnboarding: { true },
                    isPro: { true },
                    isAppLocked: { false },
                    isBalanceMasked: { false },
                    confirmPrompt: { _, _, _ in
                        promptCalls += 1
                        return .confirmed
                    }
                )
                Issue.record("Expected validation error for (\(badAmount), \(badCurrency))")
            } catch {
                // Expected
            }
        }
        #expect(promptCalls == 0)
        #expect(store.payments.isEmpty)
        #expect(store.checkItems.isEmpty)
    }

    @Test func cancellationMakesZeroMutations() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        let store = makeStore()

        let outcome = try await CatchApplePayIntent.execute(
            amount: 15.0,
            merchant: "Bakery",
            currencyCode: "USD",
            store: store,
            defaults: defaults,
            captureDate: store.now,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, _ in .cancelled }
        )

        #expect(outcome == .cancelled)
        #expect(store.payments.isEmpty)
        #expect(store.checkItems.isEmpty)
    }

    @Test func entitlementLossDuringPromptAbortsWithoutSaving() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        let store = makeStore()
        var proActive = true

        do {
            _ = try await CatchApplePayIntent.execute(
                amount: 20.0,
                merchant: "Pharmacy",
                currencyCode: "USD",
                store: store,
                defaults: defaults,
                captureDate: store.now,
                prototypeSupported: true,
                hasFinishedOnboarding: { true },
                isPro: { proActive },
                isAppLocked: { false },
                isBalanceMasked: { false },
                confirmPrompt: { _, _, _ in
                    proActive = false
                    return .confirmed
                }
            )
            Issue.record("Expected entitlement error after Pro was revoked during prompt")
        } catch {
            #expect(store.payments.isEmpty)
            #expect(store.checkItems.isEmpty)
        }
    }

    @Test func lockMaskingOrArchivedAccountDuringPromptNeverCommitsUnsafely() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)

        // Case 1: App becomes locked during prompt -> falls back to Check list instead of immediate commit
        let store1 = makeStore()
        var locked = false
        let outcome1 = try await CatchApplePayIntent.execute(
            amount: 9.50,
            merchant: "Transit",
            currencyCode: "USD",
            store: store1,
            defaults: defaults,
            captureDate: store1.now,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { locked },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, _ in
                locked = true
                return .confirmed
            }
        )
        #expect(outcome1 == .queuedForCheckList)
        #expect(store1.payments.isEmpty)
        #expect(store1.checkItems.count == 1)

        // Case 2: Target account archived during prompt -> immediate commit rejects archived card
        let main = Card(name: "Main", currencyCode: "USD", tint: .violet, openingBalance: 100_000, isSpendable: true)
        let backup = Card(name: "Backup", currencyCode: "USD", tint: .mint, openingBalance: 100_000, isSpendable: true)
        let store2 = makeStore(cards: [main, backup])
        let proposal = try #require(store2.proposeApplePayCapture(amount: Money(minorUnits: 500, currencyCode: "USD"), merchant: "Cafe", at: store2.now))
        #expect(store2.archiveCard(id: proposal.suggestedCardID))
        #expect(store2.commitImmediateApplePay(proposal: proposal) == .ineligible)
        #expect(store2.payments.isEmpty)
    }

    @Test func foreignCurrencyOrUnavailablePresentationAndArbitraryErrorsBehaveSafely() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        defaults.set(AppLanguage.russian.rawValue, forKey: AppLanguage.storageKey)

        // Foreign currency (EUR on USD-only store) skips immediate prompt and queues for Check list
        let store1 = makeStore()
        var prompted = false
        let foreignOutcome = try await CatchApplePayIntent.execute(
            amount: 14.0,
            merchant: "Bistro",
            currencyCode: "EUR",
            store: store1,
            defaults: defaults,
            captureDate: store1.now,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, _ in
                prompted = true
                return .confirmed
            }
        )
        #expect(!prompted)
        #expect(foreignOutcome == .queuedForCheckList)
        #expect(store1.checkItems.count == 1)

        // Presentation unavailable falls back to Check list with stable capture date & active locale passed
        let store2 = makeStore()
        let fixedDate = store2.now.addingTimeInterval(-30)
        var receivedLocale: Locale?
        let unavailableOutcome = try await CatchApplePayIntent.execute(
            amount: 6.0,
            merchant: "Kiosk",
            currencyCode: "USD",
            store: store2,
            defaults: defaults,
            captureDate: fixedDate,
            prototypeSupported: true,
            hasFinishedOnboarding: { true },
            isPro: { true },
            isAppLocked: { false },
            isBalanceMasked: { false },
            confirmPrompt: { _, _, locale in
                receivedLocale = locale
                return .presentationUnavailable
            }
        )
        #expect(receivedLocale?.language.languageCode?.identifier == "ru")
        #expect(unavailableOutcome == .queuedForCheckList)
        #expect(store2.checkItems.first?.date == fixedDate)

        // Arbitrary thrown error is never treated as consent or silent fallback
        let store3 = makeStore()
        do {
            _ = try await CatchApplePayIntent.execute(
                amount: 6.0,
                merchant: "Kiosk",
                currencyCode: "USD",
                store: store3,
                defaults: defaults,
                captureDate: store3.now,
                prototypeSupported: true,
                hasFinishedOnboarding: { true },
                isPro: { true },
                isAppLocked: { false },
                isBalanceMasked: { false },
                confirmPrompt: { _, _, _ in .failed(UnexpectedError()) }
            )
            Issue.record("Expected arbitrary error to be rethrown")
        } catch {
            #expect(store3.payments.isEmpty)
            #expect(store3.checkItems.isEmpty)
        }
    }

    @Test func persistenceFailureOnImmediateCommitThrowsAndPreservesEmptyLedger() async {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(ApplePayReviewMode.reviewImmediately.rawValue, forKey: ApplePayReviewMode.storageKey)
        let store = makeStore(failingWrites: true)

        do {
            _ = try await CatchApplePayIntent.execute(
                amount: 25.0,
                merchant: "Market",
                currencyCode: "USD",
                store: store,
                defaults: defaults,
                captureDate: store.now,
                prototypeSupported: true,
                hasFinishedOnboarding: { true },
                isPro: { true },
                isAppLocked: { false },
                isBalanceMasked: { false },
                confirmPrompt: { _, _, _ in .confirmed }
            )
            Issue.record("Expected write failure to throw")
        } catch {
            #expect(store.payments.isEmpty)
            #expect(store.checkItems.isEmpty)
        }
    }

    @Test func silentCaptureWriteFailurePreservesPriorLedger() async throws {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = makeStore(failingWrites: true)
        let priorAmount = Money(minorUnits: 700, currencyCode: "USD")
        #expect(store.catchPayment(amount: priorAmount, merchant: "Existing", at: store.now, persistImmediately: false))
        let priorIDs = store.checkItems.map(\.id)
        let priorPayments = store.payments.map(\.id)
        do {
            _ = try await CatchApplePayIntent.execute(
                amount: 12.50,
                merchant: "New purchase",
                currencyCode: "USD",
                store: store,
                defaults: defaults,
                captureDate: store.now,
                prototypeSupported: false,
                hasFinishedOnboarding: { true },
                isPro: { true },
                isAppLocked: { false },
                isBalanceMasked: { false },
                confirmPrompt: { _, _, _ in .confirmed }
            )
            Issue.record("Expected silent capture write failure")
        } catch {
            #expect(store.checkItems.map(\.id) == priorIDs)
            #expect(store.payments.map(\.id) == priorPayments)
        }
    }

}
