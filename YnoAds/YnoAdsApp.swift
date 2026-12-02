import SwiftData
import SwiftUI

@_silgen_name("YnoadsInstallFullscreenExitBridge")
private func installFullscreenExitBridge()

@main
struct YnoAdsApp: App {
    private let container: ModelContainer

    init() {
        installFullscreenExitBridge()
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
