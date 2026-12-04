import StoreKit
import SwiftUI

/// One paywall for onboarding, Settings and every Pro entry point.
struct ProPlansView: View {
    var onClose: (@MainActor () -> Void)? = nil
    var cardLimit = false
    @Environment(PurchaseManager.self) private var purchases
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("hasSeenExitOffer") private var hasSeenExitOffer = false
    @State private var selectedID = PurchaseManager.yearlyID
    @State private var welcome = false
    @State private var busy = false
    @State private var message: LocalizedStringResource?
    @State private var shown = 0
    @State private var didClose = false

    private let tiers = [PurchaseManager.yearlyID, PurchaseManager.lifetimeID, PurchaseManager.monthlyID]
    private let benefits: [(String, LocalizedStringResource)] = [
        ("wave.3.right", "Apple Pay Auto-Catch"),
        ("camera", "Receipt Snap"),
        ("creditcard", "Unlimited Cards")
    ]

    private func selected(offer: Bool) -> Product? { purchases.product(id: offer ? PurchaseManager.welcomeID : selectedID) }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView { content(compact: false) }
            } else {
                ViewThatFits(in: .vertical) {
                    content(compact: false)
                    content(compact: true)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.ground)
        .foregroundStyle(Palette.ink)
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled(true)
        .task {
            if purchases.loadState == .idle { await purchases.load() }
            if purchases.isPro && !busy { close() }
        }
        .task {
            if reduceMotion { shown = benefits.count; return }
            for index in benefits.indices {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                withAnimation(.appSmooth) { shown = index + 1 }
            }
        }
        .onChange(of: purchases.isPro) { _, pro in if pro && !busy { close() } }
        .sheet(isPresented: $welcome, onDismiss: {
            if didClose { finishClose() }
        }) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    ScrollView { content(compact: false, offer: true) }
                } else {
                    ViewThatFits(in: .vertical) {
                        content(compact: false, offer: true)
                        content(compact: true, offer: true)
                    }
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.ground)
            .presentationDetents([.large])
            .interactiveDismissDisabled(true)
            .alert("Money Pro", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil; if purchases.isPro { close() } }
            } message: { if let message { Text(message) } }
        }
        .alert("Money Pro", isPresented: Binding(get: { !welcome && message != nil }, set: { if !$0 && !welcome { message = nil } })) {
            Button("OK", role: .cancel) { message = nil; if purchases.isPro { close() } }
        } message: {
            if let message { Text(message) }
        }
    }

    private func content(compact: Bool, offer: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 10) {
            HStack {
                Spacer()
                Button(action: offer ? close : exit) {
                    Image.app("xmark")
                        .foregroundStyle(Palette.ink)
                        .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                        .background(Palette.bone, in: .circle)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text("Close"))
                .disabled(busy)
            }
            Text(offer ? "A welcome price for you" : "Spend less time logging payments.")
                .font(compact ? .sectionTitle : .questionTitle)
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            Text("100% on-device. No bank logins.")
                .font(.caption)
                .foregroundStyle(Palette.iron)
            if cardLimit && !offer {
                Text("Free includes 2 cards. Get Pro to add more.")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
            ForEach(benefits.indices, id: \.self) { index in
                Label { Text(benefits[index].1) } icon: {
                    Image.app(benefits[index].0).foregroundStyle(Palette.violetText)
                }
                .font(.rowDetail)
                .opacity(index < shown ? 1 : 0)
                .offset(y: index < shown || reduceMotion ? 0 : 6)
            }
            if offer {
                if let product = selected(offer: true) { tier(product, compact: compact, selectable: false) }
                Text("Welcome annual price renews at the displayed yearly rate.").font(.caption).foregroundStyle(Palette.iron)
            } else {
                ForEach(tiers, id: \.self) { id in
                    if let product = purchases.product(id: id) {
                        tier(product, compact: compact, selectable: true)
                    }
                }
            }
            if let product = selected(offer: offer) {
                Button {
                    Task { await buy(product) }
                } label: {
                    Text(product.id == PurchaseManager.lifetimeID ? "Unlock Lifetime · \(product.displayPrice)" : "Get Pro · \(product.displayPrice)")
                        .font(.buttonLabel)
                        .foregroundStyle(Palette.inkInverse)
                        .frame(maxWidth: .infinity, minHeight: compact ? Metrics.minTapTarget : Metrics.primaryButtonHeight)
                        .background(Palette.ink, in: .capsule)
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                if offer {
                    Button("Continue with Free", action: close)
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                        .tint(Palette.iron)
                        .disabled(busy)
                }
                SubscriptionTerms(product: product, compact: compact, onRestore: restore)
            } else {
                if purchases.loadState == .loading || purchases.loadState == .idle {
                    ProgressView().frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                } else {
                    Text("Couldn't load prices").font(.rowDetail)
                    Button("Try again") { Task { await purchases.load() } }
                        .frame(minHeight: Metrics.minTapTarget)
                }
                Button("Continue with Free", action: offer ? close : exit)
                    .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                SubscriptionTerms(product: nil, compact: compact, onRestore: restore)
            }
        }
        .padding(.vertical, compact ? 0 : 4)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tier(_ product: Product, compact: Bool, selectable: Bool) -> some View {
        let isSelected = !selectable || selectedID == product.id
        return Button {
            if selectable { withAnimation(reduceMotion ? nil : .appSnappy) { selectedID = product.id } }
        } label: {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(product)).font(.rowValue)
                    if let badge = badge(product) {
                        Text(badge)
                            .font(.caption)
                            .foregroundStyle(Palette.violetText)
                            .padding(.horizontal, 6)
                            .background(Palette.lavender, in: .capsule)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(billed(product))
                        .font(.medeo(compact ? 18 : 22, weight: .semibold, relativeTo: .title2))
                        .foregroundStyle(Palette.ink)
                    if let monthly = product.monthlyEquivalent {
                        Text("\(monthly) per month")
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                    }
                }
                if selectable {
                    Image.app(isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, compact ? 4 : 8)
            .frame(minHeight: Metrics.minTapTarget)
            .background(Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.tileRadius)
                    .strokeBorder(isSelected ? Palette.violetText : Palette.ash, lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .allowsHitTesting(selectable)
        .accessibilityRemoveTraits(selectable ? [] : .isButton)
        .accessibilityAddTraits(selectable ? [] : .isStaticText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func title(_ product: Product) -> LocalizedStringResource {
        switch product.id {
        case PurchaseManager.lifetimeID: "Lifetime"
        case PurchaseManager.monthlyID: "Monthly"
        default: "Annual"
        }
    }

    private func billed(_ product: Product) -> LocalizedStringResource {
        switch product.id {
        case PurchaseManager.lifetimeID: "\(product.displayPrice)"
        case PurchaseManager.monthlyID: "\(product.displayPrice) per month"
        default: "\(product.displayPrice) per year"
        }
    }

    private func badge(_ product: Product) -> LocalizedStringResource? {
        if product.id == PurchaseManager.lifetimeID { return "Pay once" }
        let reference: Decimal?
        if product.id == PurchaseManager.yearlyID {
            reference = purchases.monthly.map { $0.price * 12 }
        } else if product.id == PurchaseManager.welcomeID {
            reference = purchases.yearly?.price
        } else { return nil }
        guard let reference, reference > product.price, reference > 0 else { return nil }
        let percent = NSDecimalNumber(decimal: (1 - product.price / reference) * 100).doubleValue
        return "Save \(Int(percent.rounded()))%"
    }

    private func buy(_ product: Product) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            switch try await purchase(product) {
            case .success(let verification):
                if await purchases.handle(.success(verification)) { close() }
                else { message = "Purchase could not be verified." }
            case .pending: message = "Purchase is pending approval."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { message = "Couldn't complete purchase. Please try again." }
    }

    private func restore() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await purchases.restoreWithFeedback()
                if purchases.isPro { message = "Purchases restored." }
                else { message = "No active Pro purchase was found." }
            } catch { message = "Couldn't restore purchases. Please try again." }
        }
    }

    private func exit() {
        guard !busy else { return }
        if !welcome, !purchases.isPro, !hasSeenExitOffer,
           purchases.product(id: PurchaseManager.welcomeID) != nil {
            hasSeenExitOffer = true
            welcome = true
        } else { close() }
    }

    private func close() {
        guard !didClose else { return }
        didClose = true
        if welcome { welcome = false } else { finishClose() }
    }

    private func finishClose() {
        if let onClose { onClose() } else { dismiss() }
    }
}
