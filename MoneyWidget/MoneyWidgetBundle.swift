import SwiftUI
import WidgetKit

@main
struct MoneyWidgetBundle: WidgetBundle {
    var body: some Widget {
        SpendTodayWidget()
        SavingsGoalsWidget()
        SubscriptionsWidget()
        QuickAddWidget()
    }
}
