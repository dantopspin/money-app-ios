import SwiftUI
import UIKit

/// The two reminders onboarding offers, each switchable. If notifications are
/// off for the app, says so and links straight to the system switch.
struct RemindersSection: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Reminders.billsKey) private var remindBills = true
    @AppStorage(Reminders.morningKey) private var remindMorning = true
    @AppStorage(Reminders.limitsKey) private var remindLimits = false
    @State private var isAllowed: Bool?

    var body: some View {
        Section {
            if isAllowed == false {
                Button {
                    Task { await turnOn() }
                } label: {
                    Label { Text("Turn on notifications") } icon: { Image.app("bell.badge") }
                        .labelStyle(.settingsRow)
                }
            }
            Toggle(isOn: $remindBills) {
                Label { Text("Bills due tomorrow") } icon: { Image.app("calendar.badge.clock") }
                    .labelStyle(.settingsRow)
            }
            .disabled(isAllowed != true)
            Toggle(isOn: $remindMorning) {
                Label { Text("Morning number") } icon: { Image.app("sun.max") }
                    .labelStyle(.settingsRow)
            }
            .disabled(isAllowed != true)
            Toggle(isOn: $remindLimits) {
                Label { Text("Spending limit alerts") } icon: { Image.app("bell.badge") }
                    .labelStyle(.settingsRow)
            }
            .disabled(isAllowed != true)
        } header: {
            SettingsHeader("Reminders")
        } footer: {
            Text(footer)
        }
        .disabled(isAllowed == nil)
        .onChange(of: remindBills) { reschedule() }
        .onChange(of: remindMorning) { reschedule() }
        .onChange(of: remindLimits) { reschedule() }
        // Back from the system's Settings with notifications turned on.
        .task(id: scenePhase) { isAllowed = await Reminders.isAllowed() }
    }

    private var footer: LocalizedStringResource {
        if isAllowed == false {
            "Notifications are off for Koppi, so these won't arrive."
        } else {
            "Bill reminders, morning numbers and optional alerts at 80% and 100% of category limits. Never ads."
        }
    }

    /// Asks once; after a "Don't Allow", iOS only lets the person change it in Settings.
    private func turnOn() async {
        let status = await Reminders.authorizationStatus()
        if status == .denied {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                openURL(url)
            }
            return
        }
        let granted = await Reminders.requestPermission()
        isAllowed = granted
        if granted {
            await Reminders.reschedule(for: store)
        }
    }

    private func reschedule() {
        Task { await Reminders.reschedule(for: store) }
    }
}
