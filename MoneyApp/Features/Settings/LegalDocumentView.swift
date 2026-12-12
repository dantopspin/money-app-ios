import SwiftUI

enum LegalDocument: String, Identifiable {
    case privacy, terms, support

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .privacy: "Privacy Policy"
        case .terms: "Terms of Use"
        case .support: "Help & Support"
        }
    }

    var sections: [(String, String)] {
        switch self {
        case .privacy:
            [
                ("Who we are", "Koppi is a personal finance app provided by Imagine Inc. This policy describes the initial release. For privacy questions or requests, email 3762663087@qq.com."),
                ("Financial data on your device", "Koppi stores payments, cards and their balances, bills, budgets, debts, owned items, notes and preferences on your device. You enter or import this information. Koppi does not connect to your bank, require an account, or send your financial ledger to a server operated by Imagine Inc. The widget uses a limited summary in shared app storage."),
                ("Voice and receipts", "If you choose voice entry, microphone and speech permissions allow Apple Speech to transcribe your words. Recognition is on-device when supported; otherwise Apple may process audio through its services. Receipt photos you select or take are processed using Apple Vision on your device. We do not operate a receipt or voice upload service. You can revoke these permissions in iOS Settings."),
                ("Exchange rates and network requests", "Koppi retrieves exchange rates from ExchangeRate-API (open.er-api.com). Requests do not include your transactions or balances, but the service may receive ordinary network information such as your IP address. Rates may be cached locally. Apple and the exchange-rate provider process information under their respective policies."),
                ("Purchases, Shortcuts and notifications", "Apple processes App Store purchases and subscription payments; Koppi receives entitlement and transaction information needed to provide access, not your payment card details. Optional Apple Pay capture uses a personal Shortcuts automation you configure; it does not read Wallet history. Reminders use local notifications if you allow them."),
                ("Sharing, exports and backups", "Shared plans are disabled in this release. If you export data, choose a file provider, share a file or enable device backups, copies may be stored by the services or people you choose. Their handling is outside Koppi's control."),
                ("Analytics and advertising", "Koppi includes no developer-operated analytics, advertising or cross-app tracking SDK. We do not sell your financial data or use it for targeted advertising."),
                ("Retention and deletion", "Financial records are retained locally until you delete them. Settings → Delete all data removes the app's saved financial records and recovery copies, subject to successful completion. Separately exported files, device backups, Apple purchase records and copies outside the app are not deleted by this action. Deleting data or uninstalling does not cancel a subscription."),
                ("Support and your choices", "If you email us, we receive your email address and the information you choose to include, and use it to respond and resolve your request. We retain support correspondence as needed for that purpose and applicable obligations. Avoid sending financial records or sensitive identifiers. You may contact us to request access, correction or deletion of information we hold, subject to applicable law."),
                ("Changes", "We may update this policy when practices change. The revised version will be made available in the app or on the public policy page.")
            ]
        case .terms:
            [
                ("About Koppi", "Koppi is provided by Imagine Inc. Your use of the app is subject to Apple's standard Licensed Application End User License Agreement (EULA), applicable law and these supplementary terms. Nothing here limits mandatory consumer rights."),
                ("Personal finance tool", "Koppi helps you record spending and estimate how much you can spend. It is not a bank, payment service, accounting service or financial adviser. Estimates depend on your entries, dates, balances and available exchange rates. Check your actual account balances and obligations before making decisions."),
                ("Your records", "You are responsible for the accuracy of entries and for keeping appropriate backups or exports. Only import or share information you are entitled to use. Exchange rates, speech recognition and receipt extraction can be unavailable or inaccurate; review suggested entries before saving."),
                ("Koppi Pro", "Optional paid products unlock the features described on the purchase screen. The App Store displays the actual price, currency and billing period before purchase. Monthly and annual subscriptions renew automatically unless canceled through Apple. Lifetime access, if offered, is a one-time purchase, not a subscription. Existing card access is governed by the app's entitlement behavior."),
                ("Billing and cancellation", "Apple handles billing, renewals, cancellation and refund requests. Manage subscriptions in iOS Settings → Apple Account → Subscriptions. Cancel at least 24 hours before renewal to avoid renewal charges, subject to Apple's applicable terms. Restore Purchases is available in the app. Deleting Koppi or its data does not cancel a subscription."),
                ("Availability and responsibility", "We aim to keep Koppi reliable, but features and third-party services may be interrupted. To the extent permitted by law, Koppi is provided without guarantees of uninterrupted availability or accuracy of financial estimates. Apple's EULA and mandatory consumer protections continue to apply."),
                ("Contact", "For questions about Koppi or these terms, contact Imagine Inc. at 3762663087@qq.com.")
            ]
        case .support:
            [
                ("Contact us", "Email 3762663087@qq.com for help with Koppi. Include your app version, iOS version, a short description and steps to reproduce the problem. Do not send passwords, complete card numbers or sensitive financial records."),
                ("Getting started", "Create a card, set your balance and payday, and add recurring bills. Today shows an estimated daily allowance. Use the plus button to record a payment; review the amount, card and date before saving."),
                ("Purchases and restoration", "If Pro is missing, check that you use the Apple Account that purchased it, then choose Restore Purchases on the Pro screen. Manage or cancel subscriptions in iOS Settings → Apple Account → Subscriptions. For billing and refund requests use Apple's support."),
                ("Voice and receipt capture", "Check microphone, speech, camera and photo permissions in iOS Settings. Voice recognition may require connectivity for some languages. Receipt capture requires Pro. Always review recognized amounts before saving."),
                ("Exchange rates and data", "Use Update rates now in Settings if rates are out of date. You can export financial records from Settings. Delete all data removes local saved financial records and recovery copies; it does not remove exported copies or cancel subscriptions."),
                ("Privacy requests", "Contact Imagine Inc. at 3762663087@qq.com for privacy questions or requests regarding information we hold.")
            ]
        }
    }
}

/// Offline legal text; no web view or network request is needed to read it.
struct LegalDocumentView: View {
    let document: LegalDocument
    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Koppi · Imagine Inc.")
                    .font(.sectionTitle)
                    .foregroundStyle(Palette.ink)
                Text("Updated 7 December 2026")
                    .font(.rowDetail)
                    .foregroundStyle(Palette.iron)
                ForEach(document.sections.indices, id: \.self) { index in
                    let section = document.sections[index]
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: String(localized: String.LocalizationValue(section.0), locale: locale))
                            .font(.sectionTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: String(localized: String.LocalizationValue(section.1), locale: locale))
                            .font(.rowTitle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if document == .terms {
                    Link("Apple standard EULA", destination: LegalLinks.terms)
                        .frame(minHeight: Metrics.minTapTarget)
                }
                Link("Email support", destination: LegalLinks.supportEmail)
                    .frame(minHeight: Metrics.minTapTarget)
                if document == .privacy {
                    Link("Public privacy policy", destination: LegalLinks.privacy)
                        .frame(minHeight: Metrics.minTapTarget)
                }
            }
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerHorizontalMargins()
            .padding(.vertical, 20)
        }
        .koppiScrollSurface(.detailList)
        .navigationTitle(document.title)
        .toolbarTitleDisplayMode(.inline)
        .tint(Palette.violetText)
    }
}
