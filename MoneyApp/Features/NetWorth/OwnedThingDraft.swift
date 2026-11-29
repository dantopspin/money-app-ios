import Foundation

struct OwnedThingDraft: Identifiable {
    let id: UUID
    var isNew: Bool
    var name: String
    var value: Decimal?
    var currencyCode: String

    init(currencyCode: String) {
        id = UUID()
        isNew = true
        name = ""
        value = nil
        self.currencyCode = currencyCode
    }

    init(thing: OwnedThing) {
        id = thing.id
        isNew = false
        name = thing.name
        value = thing.value.decimalValue
        currencyCode = thing.value.currencyCode
    }

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && value != nil
    }

    func makeThing() -> OwnedThing? {
        guard canSave, let value else { return nil }
        return OwnedThing(id: id, name: name.trimmingCharacters(in: .whitespaces), value: Money(major: value, currencyCode: currencyCode))
    }
}
