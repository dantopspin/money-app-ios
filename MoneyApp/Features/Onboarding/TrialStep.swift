import StoreKit
import SwiftUI

/// Soft trial offer after the plan. Every price, period and trial length comes from
/// the App Store in the person's own currency. No invented reviews or stats.
struct TrialStep: View {
    @Bindable var model: OnboardingModel
    @Environment(PurchaseManager.self) private var purchases

    var body: some View {
        QuestionScaffold(title: title, subtitle: "Cancel any time in Settings. We'll remind you before it ends.") {
            if trialDays != nil {
                VStack(alignment: .leading, spacing: 16) {
                    TrialTimelineRow(systemImage: "lock.open", title: "Today", detail: "Your plan, the Check list and charts.")
                    TrialTimelineRow(systemImage: "bell", title: reminderDayTitle, detail: "A reminder that your trial ends soon.")
                    TrialTimelineRow(systemImage: "star", title: endDayTitle, detail: "Your subscription starts. Cancel before and pay nothing.")
                }
            }

            switch purchases.loadState {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            case .failed:
                ContentUnavailableView {
                    Label("Couldn't load prices", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Check your connection. You can also tap Not now and subscribe later in Settings.")
                } actions: {
                    Button("Try again") { Task { await purchases.load() } }
                }
            case .loaded:
                VStack(spacing: 10) {
                    ForEach(purchases.products, id: \.id) { product in
                        PlanTile(product: product, isSelected: model.trialProductID == product.id) {
                            withAnimation(.appSnappy) { model.trialProductID = product.id }
                        }
                    }
                }
                .haptic(.selection, trigger: model.trialProductID)

                SubscriptionTerms(product: purchases.product(id: model.trialProductID), trialDays: trialDays)
            }
        }
        .task {
            if purchases.loadState == .idle { await purchases.load() }
        }
    }

    /// Only shown when the App Store says this person gets a free trial.
    private var trialDays: Int? {
        guard purchases.isEligibleForTrial else { return nil }
        return purchases.product(id: model.trialProductID)?.freeTrialDays
    }

    private var title: LocalizedStringResource {
        if let trialDays {
            trialDays == 7 ? "Try everything free for a week" : "Try everything free for ^[\(trialDays) day](inflect: true)"
        } else {
            "Keep your plan going"
        }
    }

    private var reminderDayTitle: LocalizedStringResource {
        "Day \(max(1, (trialDays ?? 7) - 2))"
    }

    private var endDayTitle: LocalizedStringResource {
        "Day \(trialDays ?? 7)"
    }
}

private struct TrialTimelineRow: View {
    let systemImage: String
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rowTitle)
                Text(detail).font(.rowDetail).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Palette.violetText)
        }
    }
}
