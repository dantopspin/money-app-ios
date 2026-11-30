import StoreKit
import SwiftUI

/// Pro, on the dark background, after the plan is already working.
struct TrialStep: View {
    @Bindable var model: OnboardingModel
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownPoints = 0

    private let points: [(symbol: String, title: LocalizedStringResource, detail: LocalizedStringResource)] = [
        ("person.2", "Spend together", "A shared plan with your partner."),
        ("creditcard", "Every card, one total", "Any bank, cash, any currency."),
        ("square.grid.2x2", "The Home Screen widget", "Today's number without opening the app."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Your plan is set.\nMake it go further.")
                        .font(.medeo(32, weight: .semibold, relativeTo: .largeTitle))
                        .lineHeight(.multiple(factor: 1.05))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.rowTitle)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(points.indices, id: \.self) { index in
                        point(points[index])
                            .opacity(index < shownPoints ? 1 : 0)
                            .offset(y: index < shownPoints || reduceMotion ? 0 : 10)
                    }
                }

                plans
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task {
            if purchases.loadState == .idle { await purchases.load() }
        }
        .task { await showPoints() }
    }

    private func point(_ point: (symbol: String, title: LocalizedStringResource, detail: LocalizedStringResource)) -> some View {
        HStack(spacing: 14) {
            Image(systemName: point.symbol)
                .font(.rowTitle)
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Palette.ink.opacity(0.1), in: .rect(cornerRadius: Metrics.tileRadius))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(point.title)
                    .font(.rowValue)
                    .foregroundStyle(Palette.ink)
                Text(point.detail)
                    .font(.rowDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var plans: some View {
        switch purchases.loadState {
        case .idle, .loading:
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        case .failed:
            ContentUnavailableView {
                Label("Couldn't load prices", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Check your connection. You can also keep the free version and subscribe later in Settings.")
            } actions: {
                Button("Try again") { Task { await purchases.load() } }
            }
        case .loaded:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ForEach(purchases.products, id: \.id) { product in
                        planOption(product)
                    }
                }
                .haptic(.selection, trigger: model.trialProductID)
                SubscriptionTerms(product: purchases.product(id: model.trialProductID), trialDays: trialDays)
            }
        }
    }

    private func planOption(_ product: Product) -> some View {
        let isOn = model.trialProductID == product.id
        return Button {
            withAnimation(.appSnappy) { model.trialProductID = product.id }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(product.displayName)
                    .font(.rowValue)
                Text(product.displayPrice)
                    .font(.medeo(22, weight: .semibold, relativeTo: .title2))
                Group {
                    if let perMonth = product.monthlyEquivalent {
                        Text("\(perMonth) a month")
                    } else {
                        Text(product.periodText)
                    }
                }
                .font(.caption)
                .opacity(0.7)
            }
            .foregroundStyle(isOn ? Palette.inkInverse : Palette.ink)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? Palette.ink : Palette.ink.opacity(0.08), in: .rect(cornerRadius: Metrics.tileRadius))
            .contentShape(.rect(cornerRadius: Metrics.tileRadius))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var trialDays: Int? {
        guard purchases.isEligibleForTrial else { return nil }
        return purchases.product(id: model.trialProductID)?.freeTrialDays
    }

    private var subtitle: LocalizedStringResource {
        if let trialDays {
            "Pro free for ^[\(trialDays) day](inflect: true). We'll remind you before it ends."
        } else {
            "Pro adds these on top of your plan."
        }
    }

    private func showPoints() async {
        guard shownPoints == 0 else { return }
        if reduceMotion {
            shownPoints = points.count
            return
        }
        for index in points.indices {
            do { try await Task.sleep(for: .milliseconds(index == 0 ? 250 : 140)) } catch { return }
            withAnimation(.appSmooth) { shownPoints = index + 1 }
        }
    }
}
