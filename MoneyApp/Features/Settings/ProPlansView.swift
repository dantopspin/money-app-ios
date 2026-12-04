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
    private let benefits: [(String, LocalizedStringResource, LocalizedStringResource)] = [
        ("wave.3.right", "Apple Pay Auto-Catch", "Catch payments as they happen."),
        ("camera", "Receipt Snap", "Turn receipts into payments."),
        ("creditcard", "Unlimited Cards", "Keep every card in one place.")
    ]

    private func selected(offer: Bool) -> Product? { purchases.product(id: offer ? PurchaseManager.welcomeID : selectedID) }

    var body: some View {
        paywallLayout(offer: false)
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
            paywallLayout(offer: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.ground)
            .presentationDetents([.large])
            .interactiveDismissDisabled(true)
            .alert("Koppi Pro", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) { message = nil; if purchases.isPro { close() } }
            } message: { if let message { Text(message) } }
        }
        .alert("Koppi Pro", isPresented: Binding(get: { !welcome && message != nil }, set: { if !$0 && !welcome { message = nil } })) {
            Button("OK", role: .cancel) { message = nil; if purchases.isPro { close() } }
        } message: {
            if let message { Text(message) }
        }
    }

    @ViewBuilder
    private func paywallLayout(offer: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(offer: offer)
                .padding(.horizontal, Metrics.groupedHorizontal)
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView {
                    paywallStack(compact: false, offer: offer)
                    ctaSection(compact: false, offer: offer)
                        .padding(.horizontal, Metrics.groupedHorizontal)
                }
            } else {
                ViewThatFits(in: .vertical) {
                    standardLayout(compact: false, offer: offer)
                    standardLayout(compact: true, offer: offer)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(alignment: .top) {
            LinearGradient(colors: [Palette.violet.opacity(0.23), Palette.lavender, Palette.ground],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .mask {
                    LinearGradient(colors: [Palette.ink, Palette.ink, .clear],
                                   startPoint: .top, endPoint: .bottom)
                }
                .frame(height: 240)
                .ignoresSafeArea(edges: .top)
                .accessibilityHidden(true)
        }
    }

    private func standardLayout(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 4 : 8) {
            paywallStack(compact: compact, offer: offer)
            Spacer(minLength: 0)
            ctaSection(compact: compact, offer: offer)
                .padding(.horizontal, Metrics.groupedHorizontal)
        }
    }

    private func paywallStack(compact: Bool, offer: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            heroHeader(compact: compact, offer: offer)
            benefitsList(compact: compact)
            planCards(compact: compact, offer: offer)
        }
        .padding(.horizontal, Metrics.groupedHorizontal)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func topBar(offer: Bool) -> some View {
        HStack {
            Spacer()
            Button {
                if offer { close() } else { exit() }
            } label: {
                Image.app("xmark")
                    .foregroundStyle(Palette.ink)
                    .frame(width: Metrics.minTapTarget, height: Metrics.minTapTarget)
                    .background(Palette.paper, in: .circle)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(Text("Close"))
            .disabled(busy)
        }
    }

    private func heroHeader(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 3 : 6) {
            if offer {
                Text("One-time welcome offer")
                    .font(.caption)
                    .foregroundStyle(Palette.inkInverse)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Palette.ink, in: .capsule)
                if let product = selected(offer: true), let savings = badge(product) {
                    Text(savings)
                        .font(.displayTitle)
                        .foregroundStyle(Palette.ink)
                }
            } else {
                heroCards(compact: compact)
            }
            Text("Koppi Pro")
                .font(compact ? .questionTitle : .displayTitle)
                .accessibilityAddTraits(.isHeader)
            Text("No bank logins. Private by design.")
                .font(.caption)
                .foregroundStyle(Palette.iron)
            if cardLimit && !offer {
                Text("Free includes 2 cards. Get Pro to add more.")
                    .font(.caption)
                    .foregroundStyle(Palette.iron)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func heroCards(compact: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.tileRadius)
                .fill(Card.Tint.lavender.surfaceGradient(increasedContrast: false))
                .frame(width: 88, height: compact ? 40 : 54)
                .rotationEffect(.degrees(-12))
                .offset(x: -13)
                .modifier(CardElevation(compact: true))
            HStack(spacing: 5) {
                Image.app("creditcard")
                Text("PRO").font(.caption)
            }
            .foregroundStyle(Card.Tint.violet.foreground)
            .frame(width: 88, height: compact ? 40 : 54)
            .modifier(CardSurfaceStyle(tint: .violet, radius: Metrics.tileRadius))
            .rotationEffect(.degrees(6))
            .offset(x: 12)
        }
        .padding(.vertical, compact ? 2 : 8)
        .accessibilityHidden(true)
    }

    private func benefitsList(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            ForEach(benefits.indices, id: \.self) { index in
                benefitRow(index: index, compact: compact)
            }
        }
    }

    private func benefitRow(index: Int, compact: Bool) -> some View {
        HStack(spacing: Metrics.rowSpacing) {
            Image.app(benefits[index].0)
                .foregroundStyle(Palette.violetText)
                .frame(width: compact ? 32 : Metrics.rowIconSize, height: compact ? 32 : Metrics.rowIconSize)
                .background(Palette.lavender, in: .rect(cornerRadius: Metrics.iconTileRadius))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(benefits[index].1).font(.rowValue)
                Text(benefits[index].2).font(.caption).foregroundStyle(Palette.iron)
            }
            Spacer(minLength: 0)
        }
        .opacity(index < shown ? 1 : 0)
        .offset(y: index < shown || reduceMotion ? 0 : 6)
    }

    @ViewBuilder
    private func planCards(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 7 : 10) {
            if offer {
                if let product = selected(offer: true) {
                    tier(product, compact: compact, selectable: false)
                } else {
                    pricePlaceholder
                }
            } else {
                ForEach(tiers, id: \.self) { id in
                    if let product = purchases.product(id: id) {
                        tier(product, compact: compact, selectable: true)
                    } else {
                        pricePlaceholder
                    }
                }
            }
        }
    }

    private var pricePlaceholder: some View {
        HStack(spacing: Metrics.rowSpacing) {
            Image.app("circle").foregroundStyle(Palette.ash)
            RoundedRectangle(cornerRadius: Metrics.chipRadius)
                .fill(Palette.ash.opacity(0.28))
                .frame(width: 74, height: 13)
            Spacer()
            RoundedRectangle(cornerRadius: Metrics.chipRadius)
                .fill(Palette.ash.opacity(0.28))
                .frame(width: 92, height: 20)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 50)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
        .accessibilityHidden(true)
    }

    private func ctaSection(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 0 : 4) {
            if let product = selected(offer: offer) {
                purchaseButton(product, compact: compact)
                if offer {
                    Button("Continue with Free") { close() }
                        .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                        .tint(Palette.iron)
                        .disabled(busy)
                }
                SubscriptionTerms(product: product, compact: compact, onRestore: restore)
            } else {
                unavailablePrices
                Button("Continue with Free") {
                    if offer { close() } else { exit() }
                }
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
                SubscriptionTerms(product: nil, compact: compact, onRestore: restore)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func purchaseButton(_ product: Product, compact: Bool) -> some View {
        let title: LocalizedStringResource = product.id == PurchaseManager.lifetimeID
            ? "Unlock Lifetime · \(product.displayPrice)"
            : "Get Koppi Pro · \(product.displayPrice)"
        return Button {
            Task { await buy(product) }
        } label: {
            Text(title)
                .font(.buttonLabel)
                .foregroundStyle(Palette.inkInverse)
                .frame(maxWidth: .infinity, minHeight: compact ? Metrics.minTapTarget : Metrics.primaryButtonHeight)
                .background(Palette.ink, in: .capsule)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
    }

    @ViewBuilder
    private var unavailablePrices: some View {
        if purchases.loadState == .loading || purchases.loadState == .idle {
            ProgressView("Loading prices")
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        } else {
            Text("Couldn't load prices").font(.rowDetail)
            Button("Try again") { Task { await purchases.load() } }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .tint(Palette.violetText)
                .frame(minHeight: Metrics.minTapTarget)
        }
    }

    private func tier(_ product: Product, compact: Bool, selectable: Bool) -> some View {
        let isSelected = !selectable || selectedID == product.id
        return Button {
            if selectable { withAnimation(reduceMotion ? nil : .appSnappy) { selectedID = product.id } }
        } label: {
            tierFace(product, compact: compact, isSelected: isSelected)
        }
        .buttonStyle(.cardPressable)
        .disabled(busy)
        .allowsHitTesting(selectable)
        .accessibilityRemoveTraits(selectable ? [] : .isButton)
        .accessibilityAddTraits(selectable ? [] : .isStaticText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func tierFace(_ product: Product, compact: Bool, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.tileRadius)
        return tierReadout(product, compact: compact, isSelected: isSelected)
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 4 : 8)
            .padding(.top, badge(product) == nil ? 0 : 5)
            .frame(minHeight: Metrics.minTapTarget)
            .background {
                shape.fill(isSelected ? Palette.lavender : Palette.paper)
                    .modifier(CardElevation(compact: true))
            }
            .overlay {
                shape.strokeBorder(isSelected ? Palette.violetText : Palette.ash, lineWidth: isSelected ? 2 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if let badge = badge(product) {
                    Text(badge)
                        .font(.medeo(11, weight: .semibold, relativeTo: .caption))
                        .foregroundStyle(Palette.inkInverse)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Palette.ink, in: .capsule)
                        .offset(x: -12, y: -9)
                }
            }
            .contentShape(.rect)
    }

    private func tierReadout(_ product: Product, compact: Bool, isSelected: Bool) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        return layout {
            HStack(spacing: 8) {
                Image.app(isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Palette.violetText : Palette.iron)
                    .accessibilityHidden(true)
                Text(title(product)).font(.rowValue)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 2) }
            VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 1) {
                Text(billed(product))
                    .font(.medeo(compact ? 18 : 22, weight: .semibold, relativeTo: .title2))
                    .foregroundStyle(Palette.ink)
                if let monthly = product.monthlyEquivalent {
                    Text("\(monthly) per month")
                        .font(.caption)
                        .foregroundStyle(Palette.iron)
                }
            }
        }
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
