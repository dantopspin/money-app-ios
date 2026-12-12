import StoreKit
import SwiftUI

/// One paywall for onboarding, Settings and every Pro entry point.
///
/// Calm and premium: one hero (your own Today number on a card, with Cash and
/// Credit fanning out behind it), one headline, three benefit tiles that show
/// rather than tell, a plan switch, and the billed price. Motion runs once on
/// arrival and then holds still; Reduce Motion shows the finished state.
struct ProPlansView: View {
    var onClose: (@MainActor () -> Void)? = nil
    var feature: ProFeature? = nil
    @Environment(PurchaseManager.self) private var purchases
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("hasSeenExitOffer") private var hasSeenExitOffer = false
    @AppStorage("today.maskBalances") private var maskBalances = false
    @State private var selectedID = PurchaseManager.yearlyID
    @State private var welcome = false
    @State private var busy = false
    @State private var message: LocalizedStringResource?
    @State private var didClose = false
    /// Arrival sequence: the cards fan out, today's number rolls in, the catch lands,
    /// and the tiles rise one by one.
    @State private var skipEntrance = false
    @State private var fanned = false
    @State private var shownAmount = 0
    @State private var caught = false
    @State private var shownTiles = 0
    @Namespace private var planSwitch

    private let tileCount = 3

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
        .task { await arrive() }
        .onChange(of: purchases.isPro) { _, pro in if pro && !busy { close() } }
        .onChange(of: store.allowance.remainingToday) { _, amount in if fanned { shownAmount = amount } }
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

    // MARK: Arrival

    /// Overlapping entrance beats keep the feature tiles readable sooner.
    /// Reduce Motion lands immediately on the end state.
    private func arrive() async {
        let amount = store.allowance.remainingToday
        guard !Task.isCancelled else { return }
        let returning = AppRouter.shared.didIntroducePlans
        AppRouter.shared.didIntroducePlans = true
        guard !reduceMotion, !returning else {
            skipEntrance = true
            fanned = true; shownAmount = amount; caught = true; shownTiles = tileCount
            return
        }
        withAnimation(.appCard) { fanned = true }
        // Schedule overlapping beats in one pass; feature visibility never waits
        // for a spring completion or its fallback timeout.
        withAnimation(.appSmooth.delay(0.15)) { shownAmount = amount }
        withAnimation(.appSmooth.delay(0.25)) { caught = true }
        withAnimation(.appSnappy) { shownTiles = tileCount }
    }

    // MARK: Layout

    @ViewBuilder
    private func paywallLayout(offer: Bool) -> some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, Metrics.groupedHorizontal)
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView { standardLayout(compact: true, offer: offer) }
            } else {
                // Long languages (Kazakh, Russian) and small phones take the compact
                // layout; if even that can't fit, the page scrolls rather than clips.
                ViewThatFits(in: .vertical) {
                    standardLayout(compact: false, offer: offer)
                    // Longer languages: keep the big hero and headline, drop the tile lines first.
                    standardLayout(compact: false, offer: offer, details: false)
                    standardLayout(compact: true, offer: offer)
                    ScrollView { standardLayout(compact: true, offer: offer) }
                        .scrollClipDisabled()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(alignment: .top) {
            LinearGradient(colors: [Palette.violet.opacity(0.23), Palette.lavender, Palette.ground],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 420)
                .ignoresSafeArea(edges: .top)
                .accessibilityHidden(true)
        }
    }

    private func standardLayout(compact: Bool, offer: Bool, details: Bool = true) -> some View {
        VStack(spacing: 0) {
            // Spare height becomes air under the close button, never a hole between
            // the benefits and the plans: the whole page sits together above the thumb.
            Spacer(minLength: 0)
            hero(compact: compact, offer: offer)
            headline(compact: compact, offer: offer)
                .padding(.top, compact ? 8 : Metrics.groupedHorizontal)
            benefitTiles(compact: compact, details: details && !compact)
                .padding(.top, compact ? Metrics.rowSpacing - 2 : Metrics.rowSpacing + 2)
            // The second share of the spare height: the hero block and the buying
            // block each get room, instead of all the air pooling in one place.
            Spacer(minLength: compact ? Metrics.rowSpacing : Metrics.groupedHorizontal)
            if !offer {
                planSwitcher(compact: compact)
                if !hasSeenExitOffer, !purchases.isPro,
                   let annual = purchases.product(id: PurchaseManager.yearlyID),
                   let deal = purchases.product(id: PurchaseManager.welcomeID),
                   deal.priceFormatStyle.currencyCode == annual.priceFormatStyle.currencyCode,
                   deal.price < annual.price {
                    Button("View annual offer") {
                        hasSeenExitOffer = true
                        welcome = true
                    }
                    .frame(minHeight: Metrics.minTapTarget)
                    .tint(Palette.violetText)
                    .disabled(busy)
                }
            }
            priceBlock(compact: compact, offer: offer)
                .padding(.top, compact ? 6 : 10)
            ctaSection(compact: compact, offer: offer)
                .padding(.top, compact ? 6 : 10)
        }
        .padding(.horizontal, Metrics.groupedHorizontal)
    }

    private var topBar: some View {
        HStack {
            Button("Continue with Free", action: close)
                .frame(minHeight: Metrics.minTapTarget)
                .tint(Palette.violetText)
                .disabled(busy)
            Spacer()
            Button(action: close) {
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

    // MARK: Hero

    @ViewBuilder
    private func hero(compact: Bool, offer: Bool) -> some View {
        if offer {
            Text("One-time welcome offer")
                .font(.caption)
                .foregroundStyle(Palette.inkInverse)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Palette.ink, in: .capsule)
                .padding(.top, Metrics.rowSpacing)
        } else {
            cardStack(compact: compact)
        }
    }

    private func cardStack(compact: Bool) -> some View {
        let size = compact ? CGSize(width: 200, height: 116) : CGSize(width: 280, height: 160)
        return ZStack {
            backCard(.sun, size: size)
                .rotationEffect(.degrees(fanned ? -9 : 0), anchor: .bottom)
                .offset(x: fanned ? -size.width * 0.09 : 0, y: fanned ? -6 : 0)
            backCard(.ink, size: size)
                .rotationEffect(.degrees(fanned ? 7 : 0), anchor: .bottom)
                .offset(x: fanned ? size.width * 0.085 : 0, y: fanned ? -12 : 0)
            todayCard(size: size, compact: compact)
        }
        .frame(height: size.height + (compact ? 18 : 24))
        .overlay(alignment: .bottom) {
            if caught {
                catchPill
                    .offset(y: compact ? 18 : 20)
                    .transition(.appRise)
            }
        }
        .padding(.top, compact ? 0 : 4)
        .padding(.bottom, compact ? 12 : 14)
        .accessibilityHidden(true)
    }

    private func backCard(_ tint: Card.Tint, size: CGSize) -> some View {
        Color.clear
            .frame(width: size.width, height: size.height)
            .modifier(CardSurfaceStyle(tint: tint))
    }

    private func todayCard(size: CGSize, compact: Bool) -> some View {
        let tint = Card.Tint.violet
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Today").font(compact ? .caption : .rowTitle)
                Spacer()
                proChip
            }
            Spacer(minLength: 0)
            Text(store.allowance.isOver ? "You're over today" : "You can spend today")
                .font(.caption)
                .foregroundStyle(tint.secondaryForeground)
            amountText(tint: tint)
                .font(compact ? .tileValue : .screenValue)
                .tracking(-0.5)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(maskBalances || reduceMotion ? .opacity : .numericText(value: Double(shownAmount)))
        }
        .foregroundStyle(tint.foreground)
        .padding(compact ? 14 : 18)
        .frame(width: size.width, height: size.height)
        .background(alignment: .trailing) {
            Image.app("wave.3.right")
                .resizable()
                .scaledToFit()
                .frame(height: size.height * 0.7)
                .foregroundStyle(tint.foreground.opacity(0.14))
                .offset(x: size.height * 0.12)
        }
        .clipShape(.rect(cornerRadius: Metrics.cardRadius))
        .modifier(CardSurfaceStyle(tint: tint))
    }

    private func amountText(tint: Card.Tint) -> Text {
        if maskBalances { return Text("••••••") }
        return BalanceTypography.text(Money(minorUnits: abs(shownAmount), currencyCode: store.currencyCode),
                                      locale: locale, primary: tint.foreground, secondary: tint.secondaryForeground)
    }

    private var proChip: some View {
        Label { Text("PRO") } icon: { Image.app("sparkle") }
            .labelStyle(.titleAndIcon)
            .font(.caption)
            .foregroundStyle(Palette.onObsidian)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background {
                RoundedRectangle(cornerRadius: Metrics.chipRadius).fill(Card.Tint.violet.foreground)
            }
    }

    private var catchPill: some View {
        HStack(spacing: 8) {
            Image.app("wave.3.right")
                .font(.caption)
                .foregroundStyle(Palette.inkInverse)
                .frame(width: 24, height: 24)
                .background(Palette.ink, in: .circle)
            Text("Apple Pay · caught for you")
                .font(.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 6)
        .background {
            Capsule().fill(Palette.paper).modifier(CardElevation(compact: true))
        }
    }

    // MARK: Headline and benefits

    private var entryTitle: LocalizedStringResource {
        switch feature {
        case .receipt: "Scan a receipt"
        case .applePayCapture: "Log Apple Pay"
        case .additionalCards: "Add more cards"
        case nil: "Every tap, caught."
        }
    }

    private var entryDetail: LocalizedStringResource {
        switch feature {
        case .receipt: "Take a photo, review the amount, then save."
        case .applePayCapture: "Send purchases to Check with a Shortcuts automation."
        case .additionalCards: "Free includes 2 cards. Get Pro to add more."
        case nil: "No typing. No bank logins."
        }
    }

    private func headline(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 4 : 8) {
            if offer, let product = selected(offer: true), let savings = badge(product) {
                Text(savings)
                    .font(compact ? .questionTitle : .displayTitle)
                    .accessibilityAddTraits(.isHeader)
            } else {
                Text(AppLanguage.localized(entryTitle, locale: locale))
                    .font(compact ? .questionTitle : .displayTitle)
                    // Small phones: one line, shrinking a little for long languages,
                    // rather than a second line the page has no room for.
                    .lineLimit(compact ? 1 : nil)
                    .minimumScaleFactor(compact ? 0.75 : 1)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(AppLanguage.localized(entryDetail, locale: locale))
                .font(.rowDetail)
                .foregroundStyle(Palette.iron)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func benefitTiles(compact: Bool, details: Bool) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            benefitTile(index: 0, compact: compact, details: details, title: "Auto-Catch", detail: "Apple Pay, logged") { autoCatchArt }
            benefitTile(index: 1, compact: compact, details: details,
                        title: LocalizedStringResource("paywall.tile.snap", defaultValue: "Receipt Snap"),
                        detail: "Photo to payment") { receiptArt }
            benefitTile(index: 2, compact: compact, details: details, title: "Every card", detail: "No 2-card limit") { cardsArt }
        }
        // Equal heights, as tall as the tallest tile's words and no taller.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func benefitTile<Art: View>(index: Int, compact: Bool, details: Bool, title: LocalizedStringResource,
                                        detail: LocalizedStringResource, @ViewBuilder art: () -> Art) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            art()
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 36 : 44)
                .background(Palette.ground, in: .rect(cornerRadius: Metrics.iconTileRadius))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).fontWeight(.semibold)
                if details {
                    Text(detail).font(.caption).foregroundStyle(Palette.iron)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(compact ? 8 : 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.paper, in: .rect(cornerRadius: Metrics.tileRadius))
        .opacity(index < shownTiles ? 1 : 0)
        .offset(y: index < shownTiles || reduceMotion ? 0 : 8)
        .animation(reduceMotion || skipEntrance ? nil : .appSnappy.delay(0.25 + Double(index) * 0.08), value: shownTiles)
        .accessibilityElement(children: .combine)
    }

    /// A tiny Apple Pay alert: the contactless mark and two lines of text.
    private var autoCatchArt: some View {
        HStack(spacing: 5) {
            Image.app("wave.3.right")
                .font(.caption)
                .imageScale(.small)
                .foregroundStyle(Palette.inkInverse)
                .frame(width: 16, height: 16)
                .background(Palette.ink, in: .rect(cornerRadius: Metrics.chartMarkRadius))
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Palette.ash).frame(width: 40, height: 3)
                Capsule().fill(Palette.lavender).frame(width: 24, height: 3)
            }
        }
        .padding(5)
        .background {
            RoundedRectangle(cornerRadius: Metrics.chipRadius).fill(Palette.paper).modifier(CardElevation(compact: true))
        }
    }

    /// A small receipt with the scan line read across it.
    private var receiptArt: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule().fill(Palette.ash).frame(width: 22, height: 3)
            Capsule().fill(Palette.ash).frame(width: 16, height: 3)
            Capsule().fill(Palette.ash).frame(width: 19, height: 3)
            Capsule().fill(Palette.ink).frame(width: 12, height: 3)
        }
        .padding(6)
        .overlay {
            Capsule().fill(Palette.violet).frame(height: 2).offset(y: 2)
        }
        .background {
            RoundedRectangle(cornerRadius: Metrics.chartMarkRadius).fill(Palette.paper).modifier(CardElevation(compact: true))
        }
    }

    /// Three cards fanned: more than Free's two.
    private var cardsArt: some View {
        ZStack {
            miniCard(.sun).rotationEffect(.degrees(-12)).offset(x: -10)
            miniCard(.ink).rotationEffect(.degrees(10)).offset(x: 10)
            miniCard(.violet)
        }
    }

    private func miniCard(_ tint: Card.Tint) -> some View {
        RoundedRectangle(cornerRadius: Metrics.chartMarkRadius + 2)
            .fill(tint.surfaceGradient(increasedContrast: false))
            .frame(width: 36, height: 24)
    }

    // MARK: Plans

    private func planSwitcher(compact: Bool) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            // Keep fixed children. iOS 18 can evaluate a dynamic ForEach
            // closure off the main actor while resolving the adaptive layout.
            planOption(PurchaseManager.yearlyID)
            planOption(PurchaseManager.monthlyID)
            planOption(PurchaseManager.lifetimeID)
        }
        .padding(3)
        .background(Palette.ink.opacity(0.07), in: .capsule)
        .haptic(.selection, trigger: selectedID)
        .disabled(busy)
    }

    private func planOption(_ id: String) -> some View {
        let isSelected = selectedID == id
        return Button {
            withAnimation(reduceMotion ? nil : .appSnappy) { selectedID = id }
        } label: {
            Text(AppLanguage.localized(title(id: id), locale: locale))
                .font(.rowValue)
                .foregroundStyle(isSelected ? Palette.ink : Palette.iron)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Palette.paper)
                            .shadow(color: Palette.ink.opacity(0.12), radius: 2, y: 1)
                            .matchedGeometryEffect(id: "plan", in: planSwitch)
                    }
                }
                .frame(minHeight: Metrics.minTapTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan-option-" + id)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    @ViewBuilder
    private func priceBlock(compact: Bool, offer: Bool) -> some View {
        if let product = selected(offer: offer) {
            VStack(spacing: compact ? 4 : 6) {
                priceLine(product, compact: compact)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.opacity)
                HStack(spacing: 8) {
                    if let monthly = product.monthlyEquivalent, product.id != PurchaseManager.monthlyID {
                        Text("\(monthly) per month")
                            .font(.caption)
                            .foregroundStyle(Palette.iron)
                    }
                    if let badge = badge(product) {
                        Text(badge)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(Palette.violetText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Palette.lavender, in: .capsule)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        } else if purchases.loadState == .loading || purchases.loadState == .idle {
            pricePlaceholder(compact: compact)
        }
    }

    /// The billed price is the biggest money on the page (App Review 3.1.2); its unit
    /// comes from the localized string, so word order follows the language
    /// ("£29.99 per year", "Жылына 14 990 ₸").
    private func priceLine(_ product: Product, compact: Bool) -> Text {
        var line = AttributedString(AppLanguage.localized(billed(product), locale: locale))
        line.font = .rowTitle
        line.foregroundColor = Palette.iron
        if let range = line.range(of: product.displayPrice) {
            line[range].font = compact ? .tileValue : .screenValue
            line[range].foregroundColor = Palette.ink
        }
        return Text(line)
    }

    private func pricePlaceholder(compact: Bool) -> some View {
        VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: Metrics.chipRadius)
                .fill(Palette.ash.opacity(0.28))
                .frame(width: 140, height: compact ? 28 : 36)
            RoundedRectangle(cornerRadius: Metrics.chipRadius)
                .fill(Palette.ash.opacity(0.28))
                .frame(width: 96, height: 13)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func ctaSection(compact: Bool, offer: Bool) -> some View {
        VStack(spacing: compact ? 0 : 4) {
            if let product = selected(offer: offer) {
                PrimaryActionButton(ctaTitle(product)) {
                    Task { await buy(product) }
                }
                .disabled(busy)
                SubscriptionTerms(product: product, compact: compact, onRestore: restore)
            } else {
                unavailablePrices
                SubscriptionTerms(product: nil, compact: compact, onRestore: restore)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func ctaTitle(_ product: Product) -> LocalizedStringResource {
        product.id == PurchaseManager.lifetimeID
            ? "Unlock Lifetime · \(product.displayPrice)"
            : "Get Koppi Pro · \(product.displayPrice)"
    }

    @ViewBuilder
    private var unavailablePrices: some View {
        if purchases.loadState == .loading || purchases.loadState == .idle {
            ProgressView("Loading prices")
                .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        } else {
            // One line, so a failed load doesn't push the page into its compact layout.
            HStack(spacing: Metrics.rowSpacing) {
                Text("Couldn't load prices").font(.rowDetail).foregroundStyle(Palette.iron)
                Button("Try again") { Task { await purchases.load() } }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .tint(Palette.violetText)
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.minTapTarget)
        }
    }

    private func title(id: String) -> LocalizedStringResource {
        switch id {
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

    // MARK: Actions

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

    private func close() {
        guard !didClose else { return }
        didClose = true
        if welcome { welcome = false } else { finishClose() }
    }

    private func finishClose() {
        if let onClose { onClose() } else { dismiss() }
    }
}
