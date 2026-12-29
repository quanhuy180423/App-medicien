import Foundation
import MedicineCore
import Observation

enum AppTab { case today, cabinet, history }

@Observable
final class AppRouter {
    /// Cữ đang mở màn Báo thức trong app.
    var presentedDose: DoseKey? {
        didSet { presentedDoseChanged?() }
    }
    /// Cửa sổ màn uống (`AlarmWindowAnchor`) nghe ở đây, không qua view vì view bị che có thể không cập nhật.
    @ObservationIgnored var presentedDoseChanged: (() -> Void)?
    /// Lần reo đã tự mở màn Báo thức khi app đang hiện, để không mở lại.
    var openedAlarms: Set<UUID> = []
    var tab = AppTab.today
    /// Đợt đang mở màn Chấm điểm; đặt ở gốc để sống sót khi Chi tiết nhóm tự quay về.
    var ratingCourse: Course?
}
