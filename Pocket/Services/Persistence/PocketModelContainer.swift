import Foundation
import SwiftData

/// Central SwiftData schema and `ModelContainer` factory for Pocket.
public enum PocketModelContainer {

    public static let schema = Schema([
        Expense.self,
        ExpenseSplit.self,
        Friend.self,
        FriendGroup.self,
        Settlement.self,
        Budget.self,
        PaymentReminder.self
    ])

    /// Creates the default on-device offline SwiftData container.
    public static func makeShared() throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Creates an isolated in-memory SwiftData container for unit tests and SwiftUI previews.
    public static func makeInMemory() throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
