import MedicineCore
import Observation

@Observable
final class AppRouter {
    /// Cữ đang mở màn Báo thức trong app.
    var presentedDose: DoseKey?
}
