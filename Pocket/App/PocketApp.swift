import SwiftUI
import SwiftData

/// Main entry point for the offline-first Pocket iOS application.
@main
public struct PocketApp: App {
    private let modelContainer: ModelContainer

    public init() {
        do {
            self.modelContainer = try PocketModelContainer.makeShared()
        } catch {
            fatalError("Failed to initialize local Pocket SwiftData store: \(error)")
        }
    }

    public var body: some Scene {
        WindowGroup {
            RootTabView()
                .modelContainer(modelContainer)
        }
    }
}
