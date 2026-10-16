import SwiftUI
import MedicineCore
import SwiftData

@main
struct MedicineApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .task { DemoSeed.seedIfRequested(context: AppModel.container.mainContext) }
        }
        .modelContainer(AppModel.container)
    }
}
