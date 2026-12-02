import SwiftData
import SwiftUI

@main
struct YnoAdsApp: App {
    private let container: ModelContainer

    init() {
        do {
            container = try AppDatabase.container()
        } catch {
            fatalError("Не удалось открыть SwiftData: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            PlayerScreen()
        }
        .modelContainer(container)
    }
}
