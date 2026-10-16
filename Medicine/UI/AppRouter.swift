import MedicineCore
import Observation

enum AppTab { case today, cabinet, history }

@Observable
final class AppRouter {
    /// Cữ đang mở màn Báo thức trong app.
    var presentedDose: DoseKey?
    var tab = AppTab.today
    /// Đợt đang mở màn Chấm điểm; đặt ở gốc để sống sót khi Chi tiết nhóm tự quay về.
    var ratingCourse: Course?
}
