import MedicineCore
import Observation

enum AppTab { case today, cabinet, history }

@Observable
final class AppRouter {
    /// Cữ đang mở màn Báo thức trong app.
    var presentedDose: DoseKey?
    var tab = AppTab.today
}
