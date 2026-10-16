import SwiftUI
import MedicineCore
import SwiftData

@main
struct MedicineApp: App {
    var body: some Scene {
        WindowGroup {
            SpikeRootView()
                .task { DemoSeed.seedIfRequested(context: AppModel.container.mainContext) }
        }
        .modelContainer(AppModel.container)
    }
}
