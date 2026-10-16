# Nhóm thuốc theo bệnh — Kế hoạch triển khai

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tủ thuốc xếp theo nhóm do mẹ đặt tên. Nhóm kết thúc bằng "Hết bệnh", "Ngưng thuốc" hoặc tự đóng khi hết thuốc, rồi được cất vào Lịch sử kèm điểm 1–10 và ghi chú. Mẹ tìm và lọc lại được các nhóm cũ và "Dùng lại" theo số ngày hoặc số liều.

**Architecture:** Model `Prescription` hiện có được dùng làm **nhóm**. Thêm model `Course` (đợt dùng), và mỗi `Medication` thuộc đúng một đợt. Phần lõi thêm hai mốc đầu/cuối cho lịch (`startKey`/`endKey`), phép thử "nhóm đã hết thuốc" và phép tính "Dùng lại". Mọi luồng báo thức, Hôm nay và sắp hết chỉ nhìn thuốc của **đợt đang mở**; Lịch sử theo ngày nhìn mọi thuốc, kèm mốc đầu/cuối của từng thuốc.

**Tech Stack:** Swift 6.3, SwiftUI, SwiftData, MedicineCore (Swift Testing), AlarmKit (không đổi).

**Spec:** `docs/superpowers/specs/2026-10-17-nhom-thuoc-design.md` (thắng). Đọc kèm `docs/superpowers/specs/2026-10-16-v3-giao-dien-con-lai.md` để biết token, cỡ chữ, nút.

## Global Constraints

- iOS 26.0, offline, không thư viện ngoài. Chữ hiển thị tiếng Việt, ngày dạng `d/M/yyyy` hoặc "d tháng M".
- Mọi nút đều có chữ. Nút chính hình capsule, cao 68pt; nút phụ chỉ có chữ, cao ≥ 56pt. Trạng thái luôn có icon, chữ và màu. Dùng text style để hỗ trợ Dynamic Type.
- Thang điểm 1–10, một điểm và một ghi chú cho mỗi **đợt** của nhóm.
- Lý do kết thúc chỉ có hai giá trị: "Hết bệnh" (`cured`) và "Ngưng thuốc" (`stopped`). Tự đóng ghi `cured`, kèm cờ `autoClosed = true`.
- "Dùng lại": 2 liều/ngày = Sáng + Tối, 3 liều/ngày = Sáng + Trưa + Tối. Số viên mỗi liều = số lớn nhất trong các cữ của thuốc ở đợt trước. Số viên còn = số liều × số viên mỗi liều.
- Báo thức vẫn gộp theo cữ, không đổi công thức ID báo thức.
- Đợt mới và thuốc mới chỉ tính từ **cữ chưa tới giờ đầu tiên** (không có "Bỏ lỡ" cho các cữ đã qua trong ngày).
- Ngày bắt đầu nhóm chỉ chọn được từ hôm nay trở đi, và chỉ sửa được khi đợt chưa có lần uống nào.
- Commit kết thúc bằng một dòng trống rồi `Co-Authored-By: <model của bạn> <noreply@anthropic.com>`.

## Review Focus

1. **Nhóm vừa tạo, chưa có thuốc, không được tự đóng.** Test `emptyGroupIsNotFinished` ở Task 1, và chốt chặn trong `closeFinishedCourses` ở Task 2.
2. **Thêm thuốc lúc 15:00 không làm Sáng/Trưa hôm nay thành "Bỏ lỡ".** Test `startKeySkipsEarlierSlots` ở Task 1.
3. **Nhóm đã kết thúc không còn reo, không hiện trên Hôm nay, nhưng các ngày cũ vẫn hiện trong Lịch sử theo ngày.** Test `endKeyBoundsSchedule` ở Task 1; self-test trên simulator ở Task 2.
4. **Dùng lại không làm sai số viên và không đổi lịch sử của đợt cũ.** Self-test trên simulator ở Task 2: số viên của đợt mới bằng đúng số cần, và trạng thái các ngày của đợt cũ không đổi.
5. **Bấm "Hết bệnh" giữa ngày thì các cữ sau đó trong ngày biến mất, kể cả báo thức đang chờ.** Test `endKeyBoundsSchedule` (phần cùng ngày) ở Task 1, kiểm tay ở Task 4.

---

## File Structure

```
Packages/MedicineCore/Sources/MedicineCore/
  Plan.swift        # sửa: MedPlan.startKey/endKey, lịch tôn trọng hai mốc
  Course.swift      # mới: DoseKey.firstStarting/lastStarting, Snapshot.isFinished, ReuseMath
Packages/MedicineCore/Tests/MedicineCoreTests/CourseTests.swift  # mới
Medicine/Data/Models.swift       # sửa: @Model Course, Medication.course, plan(calendar:times:)
Medicine/Data/DoseService.swift  # sửa: snapshot chỉ lấy thuốc đang dùng, các thao tác nhóm/đợt
Medicine/Data/DemoSeed.swift     # sửa: dữ liệu mẫu theo nhóm
Medicine/UI/Cabinet/CabinetView.swift        # sửa: danh sách nhóm đang dùng
Medicine/UI/Cabinet/MedCard.swift            # mới: thẻ thuốc tách từ CabinetView
Medicine/UI/Cabinet/NewGroupView.swift       # mới
Medicine/UI/Cabinet/GroupDetailView.swift    # mới
Medicine/UI/Cabinet/RatingSheet.swift        # mới
Medicine/UI/NewMed/NewMedFlow.swift          # sửa: lưu vào một đợt cho trước
Medicine/UI/Today/TodayView.swift            # sửa: thẻ mời chấm điểm, nút trống "Tạo nhóm thuốc"
Medicine/UI/History/HistoryView.swift        # sửa: phân đoạn Theo ngày | Nhóm đã dùng
Medicine/UI/History/PastGroupsView.swift     # mới: tìm, lọc
Medicine/UI/History/PastGroupDetailView.swift # mới: các đợt, Dùng lại
Medicine/UI/History/ReuseSheet.swift         # mới
```

---

### Task 1: Lõi — mốc đầu/cuối của lịch, nhóm đã hết, phép tính Dùng lại

**Files:** Modify `Plan.swift`. Create `Course.swift`, `Tests/MedicineCoreTests/CourseTests.swift`.

**Interfaces:**
- Produces:
  - `MedPlan` thêm `startKey: DoseKey?` và `endKey: DoseKey?`. Init nhận hai tham số này với mặc định `nil`, để mọi call site cũ vẫn biên dịch được.
  - Ý nghĩa: một cữ thuộc lịch của thuốc khi `key ≥ (startKey ?? DoseKey(day: startDay, slot: .sang))` và `key ≤ endKey` (nếu `endKey` có giá trị).
  - `lastCoveredKey` và `isScheduled` phải tôn trọng cả hai mốc: `lastCoveredKey` dừng sau `endKey`; `isScheduled` trả `false` ngoài khoảng. `status`, `keys(on:)` và `alarmOccurrences` tự đúng vì dựa trên hai hàm này.
  - `extension DoseKey`:
    - `static func firstStarting(atOrAfter date: Date, times: SlotTimes, calendar: Calendar) -> DoseKey`: cữ đầu tiên có `start ≥ date`. Hết cữ trong ngày thì lấy Sáng ngày hôm sau.
    - `static func lastStarting(atOrBefore date: Date, times: SlotTimes, calendar: Calendar) -> DoseKey`: cữ cuối cùng có `start ≤ date`. Nếu chưa tới Sáng thì lấy Tối hôm trước.
  - `extension Snapshot`: `func isFinished(_ medIDs: Set<UUID>, now: Date) -> Bool`. Trả `false` khi tập rỗng. Trả `true` khi mọi thuốc có ID trong tập đều nằm trong `meds`, đã tới cữ bắt đầu (`now ≥ startKey.start`) và có `lastCoveredKey == nil`.
  - `public enum ReuseMath`:
    - `static func slots(perDay: Int) -> [Slot]`: 2 → `[.sang, .toi]`; 3 → `[.sang, .trua, .toi]`; số khác thì precondition fail.
    - `static func doses(days: Int, perDay: Int) -> Int`.
    - `static func days(doses: Int, perDay: Int) -> Int`: làm tròn lên.
    - `static func lastKey(from start: DoseKey, slots: [Slot], doses: Int, calendar: Calendar) -> DoseKey`: đi lần lượt các cữ `≥ start` thuộc `slots`, trả cữ thứ `doses`.

- [ ] **Step 1: Viết test thất bại** (`CourseTests.swift`). Fixture: thuốc A doses `[.sang:1, .toi:1]`, total 30, start ngày 16.

```swift
@Test func firstAndLastStarting()      // firstStarting(atOrAfter: oct(16,15,0)) == key(16,.toi); atOrAfter oct(16,19,0) == key(17,.sang); atOrAfter oct(16,12,0) == key(16,.trua)
                                       // lastStarting(atOrBefore: oct(16,15,0)) == key(16,.trua); atOrBefore oct(16,7,0) == key(15,.toi)
@Test func startKeySkipsEarlierSlots() // A.startKey = key(16,.toi), now oct(16,19,0): status(key(16,.sang)) == nil; keys(on: 16) == [key(16,.toi)]
@Test func endKeyBoundsSchedule()      // A.endKey = key(16,.sang), now oct(16,9,0): isScheduled(key(16,.toi)) == false; lastCoveredKey == key(16,.sang); alarmOccurrences không có key(16,.toi) hay ngày 17
@Test func emptyGroupIsNotFinished()   // isFinished([], now:) == false
@Test func finishedWhenNoCoverage()    // A total 2, uống 16 sang + 16 toi, now oct(16,19,0) → isFinished([A.id]) == true; total 3 → false
@Test func notFinishedBeforeStart()    // A.startKey = key(20,.sang), total 0 → isFinished([A.id], now: oct(16,9,0)) == false
@Test func reuseMath()                 // doses(days: 5, perDay: 2) == 10; days(doses: 10, perDay: 3) == 4
                                       // lastKey(from: key(16,.toi), slots: [.sang,.toi], doses: 10) == key(21,.sang)
                                       // lastKey(from: key(16,.sang), slots: [.sang,.trua,.toi], doses: 10) == key(19,.sang)
```

Viết đủ các `#expect` theo đúng giá trị trong comment.

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: lỗi biên dịch.
- [ ] **Step 3: Viết code** theo các interface ở trên. Không đổi `alarmID`; test golden MD5 phải còn pass.
- [ ] **Step 4: Chạy toàn bộ test.** Lệnh như Step 2. Kết quả mong đợi: PASS hết, gồm cả 53 test cũ.
- [ ] **Step 5: Commit:** `feat(core): schedule start/end keys, finished check, reuse math`.

---

### Task 2: Dữ liệu và service cho nhóm/đợt

**Files:** Modify `Medicine/Data/Models.swift`, `DoseService.swift`, `DemoSeed.swift`, cùng mọi call site của `Medication.plan(calendar:)` và `defaultPrescription()`.

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `@Model final class Course { id: UUID; startDate: Date; endDate: Date?; endReasonRaw: String?; autoClosed: Bool = false; rating: Int?; note: String?; plannedDoses: Int?; ratingDismissed: Bool = false; group: Prescription?; @Relationship(inverse: \Medication.course) meds: [Medication] }`, được thêm vào `AppModel.container`.
  - `enum CourseEnd: String { case cured, stopped }` với `title`: "Hết bệnh" / "Ngưng thuốc".
  - `Course.isOpen: Bool` (`endDate == nil`).
  - `Prescription` thêm `@Relationship(deleteRule: .cascade, inverse: \Course.group) courses: [Course]`, `currentCourse: Course?` (đợt có `startDate` muộn nhất) và `isActive: Bool`.
  - `Medication` thêm `course: Course?`.
  - `Medication.plan(calendar:times:) -> MedPlan`:
    - `startKey = DoseKey.firstStarting(atOrAfter: startDate, …)`;
    - `endKey = course?.endDate.map { DoseKey.lastStarting(atOrBefore: $0, …) }`.
    - Mọi call site cũ truyền thêm `times` lấy từ `AppSettings.load().times`, hoặc từ snapshot đang có.
  - `DoseService`:
    - `loadSnapshot(meds:)`: khi `meds == nil`, chỉ lấy **thuốc của đợt đang mở** (`course?.isOpen == true`).
    - `allMedsSnapshot() -> Snapshot`: lấy mọi thuốc, dùng cho Lịch sử theo ngày.
    - `ensureCourses()`: mỗi `Prescription` chưa có đợt nào thì được tạo một `Course(startDate: prescription.startDate)` và gắn mọi thuốc của nó vào đợt đó. Gọi một lần lúc app khởi động.
    - `createGroup(name: String, start: Date, now: Date = .now) -> Prescription`. Nếu `start` là hôm nay thì `startDate = now`; nếu là ngày sau thì lấy 0:00 của ngày đó. Hàm tạo đợt đầu tiên luôn.
    - `addMedication(_ med: Medication, to course: Course, now: Date = .now)`: `med.startDate = max(now, course.startDate)`; gắn `course` và `prescription`.
    - `rename(_ group: Prescription, to: String)`.
    - `setStart(_ course: Course, to: Date) -> Bool`: trả `false` và không đổi gì nếu đợt đã có lần uống nào. Nếu đổi được thì cập nhật cả `startDate` của các thuốc trong đợt.
    - `endCourse(_ course: Course, reason: CourseEnd, at: Date = .now)`.
    - `rate(_ course: Course, rating: Int?, note: String?)`, kẹp điểm trong 1…10; `dismissRating(_ course: Course)`.
    - `closeFinishedCourses(now: Date = .now)`: với mỗi đợt đang mở có thuốc, nếu `isFinished` thì `endCourse(reason: .cured)`, đặt `autoClosed = true`, và lấy `endDate` = `start` của cữ có lần uống muộn nhất trong đợt (chưa uống lần nào thì lấy `now`). Gọi ở đầu `refreshReminders` và khi app chuyển sang active.
    - `reuse(_ group: Prescription, doses: Int, perDay: Int, now: Date = .now) -> Course`: với mỗi thuốc của đợt gần nhất, tạo một `Medication` mới:
      - giữ tên, ảnh, `spacingMinHours`;
      - `slotDoses` = `ReuseMath.slots(perDay:)` với số viên = số lớn nhất của đợt trước;
      - `totalPills = doses × số viên đó`, `startDate = now`;
      - tạo đợt mới với `plannedDoses = doses`, rồi `didChange`.
    - Bỏ `defaultPrescription()`. Nơi nào đang gọi thì chuyển sang `addMedication(_:to:)`.
  - `DemoSeed`, chỉ trong DEBUG:
    - nhóm đang dùng "Đau bao tử" (Omeprazol, Metformin), "Xoang" (Thuốc xoang), "Bổ sung" (Canxi D3), với cùng số viên và các lần uống như hiện tại;
    - một nhóm đã kết thúc "Thuốc cảm": Paracetamol 500mg + Vitamin C, từ 12 ngày trước tới 8 ngày trước, `cured`, điểm 8, ghi chú "Đỡ sau 3 ngày", có các lần uống trong khoảng đó;
    - một nhóm đã kết thúc "Đau lưng": `stopped`, chưa chấm điểm.
- [ ] **Step 1: Viết code** theo các interface ở trên.
- [ ] **Step 2: Kiểm tra build.** Build app với 0 cảnh báo, chạy `swift test`. Nếu store cũ trên simulator không mở được thì `xcrun simctl uninstall` rồi ghi chú lại; không thêm cơ chế tự xoá dữ liệu.
- [ ] **Step 3: Self-test DEBUG tạm trên simulator** (xoá trước khi commit, ghi các giá trị quan sát được vào report):
  - Sau `-seedDemo`, `loadSnapshot()` chỉ có thuốc của 3 nhóm đang dùng, còn `allMedsSnapshot()` có cả Paracetamol.
  - `AlarmManager.shared.alarms` không có báo thức nào của Paracetamol.
  - `createGroup` lúc hiện tại, thêm một thuốc có `totalPills = 0`, gọi `closeFinishedCourses` → nhóm **không** tự đóng khi chưa có thuốc. Có thuốc mà hết phủ thì tự đóng, lý do `cured`, `autoClosed`.
  - `reuse("Thuốc cảm", doses: 10, perDay: 2)`: mỗi thuốc mới có `remaining = 10`; trạng thái các ngày của đợt cũ (lấy từ `allMedsSnapshot`) giữ nguyên.
  - `endCourse` giữa ngày: các cữ sau thời điểm đó trong ngày không còn trong `keys(on:)` của `allMedsSnapshot`.
- [ ] **Step 4: Commit:** `feat(data): medicine groups with courses, auto-close, reuse`.

---

### Task 3: Tủ thuốc theo nhóm (danh sách, tạo, chi tiết, thêm thuốc)

**Files:**
- Create: `Medicine/UI/Cabinet/MedCard.swift`, `NewGroupView.swift`, `GroupDetailView.swift`
- Modify: `CabinetView.swift`, `NewMedFlow.swift`, `TodayView.swift` (nút trống)

**Interfaces:**
- Consumes: Task 2 (`createGroup`, `addMedication`, `rename`, `setStart`, `Prescription.isActive/currentCourse`).
- Produces:
  - `MedCard(med:snap:now:low:onRestock:)`: thẻ thuốc hiện tại, tách nguyên từ `CabinetView`.
  - `GroupDetailView(group:)`, được Task 4 dùng lại để thêm hai nút kết thúc.
  - `NewMedFlow(course: Course)`.

- [ ] **Step 1: Viết `CabinetView`** theo mục "Tủ thuốc: danh sách nhóm đang dùng" của spec:
  - Thanh trên: "Tủ thuốc", "N nhóm thuốc", nút "+ Tạo nhóm mới".
  - Thẻ nhóm: tên; dòng "N loại thuốc · bắt đầu d tháng M"; hàng ảnh 56pt; dòng "Đủ đến ngày …" (ngày muộn nhất); hộp cam "Có thuốc sắp hết" nếu có.
  - Chạm thẻ thì mở `GroupDetailView`, dùng `NavigationLink(value:)` + `navigationDestination`.
  - Trạng thái trống theo spec.
- [ ] **Step 2: Viết `NewGroupView`:**
  - Câu hỏi "Nhóm thuốc này tên gì?", ô nhập với gợi ý "Ví dụ: Thuốc cảm".
  - "Bắt đầu từ": `DatePicker` kiểu ngày, `in: today...`.
  - Nút "Tạo nhóm", khoá khi tên trống sau khi trim. Bấm vào thì `createGroup`, mở `GroupDetailView` của nhóm mới và tự mở `NewMedFlow(course:)`.
- [ ] **Step 3: Viết `GroupDetailView`:**
  - Tên kèm nút chữ "Sửa tên" (alert có ô nhập).
  - Dòng "Tạo ngày d/M/yyyy · Bắt đầu d/M/yyyy". Nút "Đổi ngày bắt đầu" chỉ hiện khi đợt chưa có lần uống nào.
  - Các `MedCard` của đợt đang mở, mở `MedicationDetailView` như hiện tại.
  - Nút "+ Thêm thuốc" mở `NewMedFlow(course: group.currentCourse!)`.
  - Chừa chỗ cho hai nút kết thúc (Task 4).
- [ ] **Step 4: Sửa `NewMedFlow`** để nhận `course` và lưu bằng `addMedication(_:to:)`. Nút trạng thái trống trên Hôm nay đổi chữ thành "Tạo nhóm thuốc" và mở `NewGroupView`.
- [ ] **Step 5: Kiểm tra trên simulator** với `-seedDemo`. Tủ thuốc phải có 3 nhóm. Tạo nhóm "Thuốc ho", thêm 1 thuốc nhập tay 10 viên, chọn Sáng và Tối: nhóm mới xuất hiện, Hôm nay có cữ của thuốc đó. Nếu tạo lúc đã qua giờ Sáng thì Sáng hôm nay không thành "Bỏ lỡ". Thử sửa tên. Chụp màn hình.
- [ ] **Step 6: Commit:** `feat(ui): cabinet by medicine group, create group, group detail`.

---

### Task 4: Kết thúc nhóm, chấm điểm, thẻ mời chấm trên Hôm nay

**Files:** Create `Medicine/UI/Cabinet/RatingSheet.swift`. Modify `GroupDetailView.swift`, `TodayView.swift`, `RootView.swift` (gọi `closeFinishedCourses` khi app active).

**Interfaces:**
- Consumes: `endCourse`, `rate`, `dismissRating`, `closeFinishedCourses`.
- Produces: `RatingSheet(course:)`, được Task 5 dùng lại.

- [ ] **Step 1: Thêm hai nút cuối `GroupDetailView`:** "Hết bệnh" (nút chính) và "Ngưng thuốc" (nút phụ). Mỗi nút mở `confirmationDialog` với đúng câu chữ trong spec. Đồng ý thì `endCourse`, rồi mở `RatingSheet`, rồi quay về Tủ thuốc.
- [ ] **Step 2: Viết `RatingSheet`:**
  - Tiêu đề "Nhóm <tên> có hiệu quả không?".
  - Lưới 2×5 nút số 1–10, mỗi nút ≥ 56pt. Nút đang chọn tô màu nhấn và có trait `.isSelected`.
  - Ô "Ghi chú (không bắt buộc)" nhiều dòng.
  - Nút "Lưu" gọi `rate`. Nút "Để sau" đóng sheet mà không chấm.
- [ ] **Step 3: Thêm thẻ trên Hôm nay.** Với mỗi đợt `!isOpen && rating == nil && !ratingDismissed`, hiện thẻ "Nhóm <tên> đã xong, mẹ chấm điểm nhé". Nút "Chấm điểm" mở `RatingSheet`; nút "Bỏ qua" gọi `dismissRating`.
- [ ] **Step 4: Gọi `closeFinishedCourses()`** khi `scenePhase` chuyển sang `.active`, trước `refresh`.
- [ ] **Step 5: Kiểm tra trên simulator.** Ở "Xoang" bấm "Hết bệnh" → đồng ý → chấm 7 kèm ghi chú → nhóm biến mất khỏi Tủ thuốc và Hôm nay. Ở "Bổ sung" bấm "Ngưng thuốc" → "Để sau" → Hôm nay hiện thẻ mời chấm điểm → "Bỏ qua" thì thẻ biến mất. Chụp màn hình.
- [ ] **Step 6: Commit:** `feat(ui): end group, rating sheet, rating prompt`.

---

### Task 5: Lịch sử — Nhóm đã dùng, tìm/lọc, chi tiết, Dùng lại

**Files:** Create `Medicine/UI/History/PastGroupsView.swift`, `PastGroupDetailView.swift`, `ReuseSheet.swift`. Modify `HistoryView.swift`.

**Interfaces:**
- Consumes: `allMedsSnapshot`, `RatingSheet`, `reuse`, `ReuseMath`.

- [ ] **Step 1: Sửa `HistoryView`.**
  - Thêm `Picker(.segmented)` với hai mục "Theo ngày" | "Nhóm đã dùng".
  - "Theo ngày" giữ màn hiện tại nhưng dựng từ `allMedsSnapshot()`, để thuốc của nhóm đã kết thúc vẫn hiện ở các ngày cũ. Thêm `@Query` cho `Course` để màn tự dựng lại khi dữ liệu đổi.
- [ ] **Step 2: Viết `PastGroupsView`** theo mục "Nhóm đã dùng" của spec:
  - `TextField` "Tìm theo tên hoặc ghi chú": không phân biệt hoa thường và dấu (`folding(options: [.caseInsensitive, .diacriticInsensitive])`), so với tên nhóm và ghi chú của mọi đợt.
  - Nút lọc "Tất cả" / "Hết bệnh" / "Ngưng thuốc", theo lý do của đợt gần nhất.
  - Chỉ liệt kê nhóm không còn đợt đang mở, xếp theo `endDate` mới nhất ở trên.
  - Thẻ nhóm: tên; dòng "d/M/yyyy – d/M/yyyy"; nhãn lý do (xanh `okGreen` / đỏ `danger`, có icon); "8/10" hoặc "Chưa chấm"; một dòng ghi chú.
- [ ] **Step 3: Viết `PastGroupDetailView`:**
  - Tên nhóm, dòng "Tạo ngày d/M/yyyy".
  - Danh sách các đợt, mới nhất ở trên. Mỗi đợt hiện ngày, lý do, điểm, ghi chú, và nút "Chấm điểm" (khi chưa chấm) hoặc "Sửa điểm" (khi đã chấm), cả hai mở `RatingSheet`.
  - Các thuốc của đợt gần nhất: ảnh, tên, `scheduleText`.
  - Nút chính "Dùng lại" mở `ReuseSheet`.
- [ ] **Step 4: Viết `ReuseSheet`** theo mục "Dùng lại" của spec:
  - Câu hỏi "Uống lại bao lâu?".
  - Lựa chọn "Theo số ngày" / "Theo số liều", và ô số có nút −/+: số ngày 1…60, mặc định 5; số liều 1…180, mặc định 10.
  - Lựa chọn "2 liều/ngày" / "3 liều/ngày".
  - Dòng tóm tắt tính bằng `ReuseMath`, ví dụ: "10 liều, uống đến hết ngày 21/10. Cần: Paracetamol 10 viên, Vitamin C 10 viên." Mốc bắt đầu là `DoseKey.firstStarting(atOrAfter: now)`.
  - Nút "Bắt đầu dùng lại": gọi `reuse`, chặn bấm hai lần, đóng sheet và chuyển sang tab Tủ thuốc.
- [ ] **Step 5: Kiểm tra trên simulator** với `-seedDemo`.
  - "Nhóm đã dùng" có "Thuốc cảm" (8/10, Hết bệnh) và "Đau lưng" (Chưa chấm, Ngưng thuốc).
  - Tìm "đỡ" thì ra "Thuốc cảm"; lọc "Ngưng thuốc" thì ra "Đau lưng".
  - "Theo ngày" vẫn hiện Paracetamol ở các ngày 12 → 8 ngày trước.
  - "Dùng lại" "Thuốc cảm" theo số ngày 5, 2 liều/ngày → dòng tóm tắt đúng → nhóm quay lại Tủ thuốc, mỗi thuốc "Còn 10 viên".
  - Chụp màn hình.
- [ ] **Step 6: Commit:** `feat(ui): past groups history, search and filter, reuse`.

---

## Kết thúc

- [ ] Chạy `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: toàn bộ PASS.
- [ ] Build sạch, không có cảnh báo mới.
- [ ] Đi qua checklist "Review Focus" trên simulator.
