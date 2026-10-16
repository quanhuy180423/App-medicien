# App nhắc uống thuốc — Kế hoạch triển khai

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** App iOS offline giúp mẹ uống đúng thuốc, đúng cữ, không uống trùng. Chuông AlarmKit theo cữ, xác nhận ghi giờ thật, tự tính thuốc đủ đến ngày nào.

**Architecture:** Toàn bộ luật nghiệp vụ (cữ, trạng thái, tồn kho, cảnh báo khoảng cách, kế hoạch báo thức) nằm trong Swift package cục bộ `MedicineCore`. Package này chỉ có kiểu giá trị và được test bằng `swift test` trên macOS. App target giữ SwiftData, AlarmKit, App Intents, Vision và SwiftUI. Mỗi khi dữ liệu đổi, app dựng một `Snapshot` (dữ liệu thuần) rồi hỏi core: hiển thị gì, báo thức nào cần đặt.

**Tech Stack:** Swift 6.3, SwiftUI, SwiftData, AlarmKit, AppIntents (`LiveActivityIntent`), UserNotifications, Vision (`GenerateForegroundInstanceMaskRequest`), PhotosUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-16-nhac-uong-thuoc-giao-dien-design.md` (thắng khi khác) + `docs/2026-10-15-medication-reminder-design.md`. Người thực thi đọc cả hai. Bản nháp tham chiếu bố cục: `Medicine/SpikeScreens.swift`.

## Global Constraints

- Tối thiểu iOS **26.0**. Đổi `IPHONEOS_DEPLOYMENT_TARGET` từ 26.5 xuống 26.0 ở cả hai cấu hình project.
- Hoàn toàn offline: không mạng, không tài khoản, không thư viện bên thứ ba.
- Mọi chữ hiển thị là tiếng Việt. Định dạng ngày giờ dùng `Locale(identifier: "vi_VN")`, giờ dạng `H:mm` ("8:05", "18:30").
- Giờ cữ mặc định: Sáng 8:00, Trưa 12:00, Tối 18:30, sửa được. Hoãn = 10 phút. Báo sắp hết khi còn đủ ≤ 3 ngày, sửa được. Khoảng cách tối thiểu mặc định 4 giờ.
- Mỗi cữ **một** báo thức chung cho mọi thuốc, gộp qua các đơn.
- Không dùng App Group hay app extension. Intent chạy trong tiến trình app, nên dùng được cả với Apple ID miễn phí lẫn tài khoản trả phí. Việc cài lên máy mẹ chưa chốt và không thuộc kế hoạch này.
- Giao diện:
  - Màu và token lấy đúng bảng "Ngôn ngữ thị giác" trong spec.
  - Nút chính hình capsule, cao 68pt; nút phụ chỉ có chữ, cao ≥ 56pt.
  - Không có nút chỉ có biểu tượng. Trạng thái luôn có biểu tượng, chữ và màu.
- Cỡ chữ dùng text style để có Dynamic Type: `.largeTitle` cho tiêu đề màn, `.title` cho tên cữ trên thẻ nổi bật, `.title2` cho nội dung và nút, `.title3` cho chữ phụ. *(Quyết định của người viết kế hoạch: lệch ±2pt so với spec để đổi lấy Dynamic Type.)*
- Calendar dùng trong app là `Calendar.current`. Test dùng Gregorian với múi giờ `Asia/Ho_Chi_Minh`.
- Chỉ làm **cách 1** chia lịch (số viên mỗi cữ → ngày hết). Không làm cách 2.

## Review Focus

1. **App mở qua nửa đêm**: Hôm nay tự sang ngày mới. Cữ tối hôm trước thành "Bỏ lỡ", thẻ nổi bật là Sáng hôm sau. Test ở Task 3 (`dayRollover`) và kiểm tay ở Task 6.
2. **Một cữ được xác nhận hai lần** (nút trên màn hình khoá rồi lại bấm trong app, hoặc bấm đúp): không trừ viên hai lần. Test ở Task 3 (`recordFiltersAlreadyTaken`). `DoseService.confirm` ở Task 5 bắt buộc đi qua hàm này.
3. **Đổi giờ cữ sau khi đã có ghi nhận**: trạng thái các cữ đã qua giữ nguyên, báo thức đặt lại theo giờ mới. Test ở Task 3 (`pastStatusIgnoresNewTimes`) và Task 4 (`occurrencesUseCurrentTimes`).
4. **Còn ít hơn một liều**: thuốc không còn được xếp lịch, không đặt báo thức, Hôm nay báo hết thuốc. Test ở Task 2 (`notEnoughForFullDose`) và Task 4 (`noAlarmsWhenOutOfStock`).
5. **Từ chối quyền báo thức hoặc thông báo**: Hôm nay hiện thẻ cảnh báo "Chưa bật chuông báo thức" kèm nút "Mở Cài đặt". App không im lặng bỏ qua. Kiểm tay ở Task 8.

---

## File Structure

```
Packages/MedicineCore/                 # Swift package, test bằng `swift test`
  Package.swift
  Sources/MedicineCore/
    Time.swift            # Slot, TimeOfDay, SlotTimes, DayStamp, DoseKey
    Plan.swift            # MedPlan, Spacing, Intake, Snapshot (+ tồn kho, xếp lịch)
    Board.swift           # DoseStatus, trạng thái, thẻ nổi bật, cảnh báo khoảng cách
    Alarms.swift          # AlarmOccurrence, kế hoạch báo thức, ID cố định, ngày báo sắp hết
  Tests/MedicineCoreTests/
    TestSupport.swift  PlanTests.swift  BoardTests.swift  AlarmTests.swift
Config/Info.plist                      # các khoá quyền (nằm ngoài thư mục đồng bộ của Xcode)
Medicine/
  MedicineApp.swift                    # sửa: container, router, xin quyền
  Data/        Models.swift  AppSettings.swift  DoseService.swift  DemoSeed.swift
  Alarms/      AlarmScheduler.swift  DoseIntents.swift  LowStockNotifier.swift
  UI/          Theme.swift  RootView.swift  AppRouter.swift
  UI/Today/    TodayView.swift
  UI/Dose/     DoseAlarmView.swift  DoseDoneView.swift
  UI/Cabinet/  CabinetView.swift  PrescriptionDetailView.swift  MedicationDetailView.swift  SettingsView.swift
  UI/History/  HistoryView.swift
  UI/NewRx/    NewRxFlow.swift  PillCountView.swift  PillCounter.swift
```

Xoá `Medicine/ContentView.swift` và `Medicine/SpikeScreens.swift` ở Task 6.

---

### Task 1: Package MedicineCore, mô hình thời gian, nối vào app

**Files:**
- Create: `Packages/MedicineCore/Package.swift`, `Sources/MedicineCore/Time.swift`, `Tests/MedicineCoreTests/TestSupport.swift`, `Tests/MedicineCoreTests/TimeTests.swift`
- Create: `Config/Info.plist`
- Modify: `Medicine.xcodeproj/project.pbxproj`

**Interfaces:**
- Produces:
  - `public enum Slot: String, CaseIterable, Codable, Sendable, Comparable { case sang, trua, toi }`. Thứ tự so sánh theo `allCases`. Có `var title: String` lần lượt là "Sáng" / "Trưa" / "Tối".
  - `public struct TimeOfDay: Hashable, Codable, Sendable { public var hour: Int; public var minute: Int }`, có `var text: String`, ví dụ "8:05".
  - `public struct SlotTimes: Hashable, Codable, Sendable { sang, trua, toi: TimeOfDay }`, có `static let standard` (8:00 / 12:00 / 18:30) và `subscript(_ slot: Slot) -> TimeOfDay`.
  - `public struct DayStamp: Hashable, Comparable, Codable, Sendable { year, month, day: Int }` với các thành viên:
    - `init(_ date: Date, calendar: Calendar)`
    - `init?(id: String)`
    - `var id: String` (dạng "2026-10-16")
    - `func date(at: TimeOfDay, calendar: Calendar) -> Date`
    - `func adding(days: Int, calendar: Calendar) -> DayStamp`
    - `func days(until other: DayStamp, calendar: Calendar) -> Int`
  - `public struct DoseKey: Hashable, Comparable, Codable, Sendable { day: DayStamp; slot: Slot }`. So sánh theo ngày trước, rồi tới cữ. Có hai hàm:
    - `func start(times: SlotTimes, calendar: Calendar) -> Date`
    - `func cutoff(times: SlotTimes, calendar: Calendar) -> Date`: Sáng/Trưa → giờ cữ Tối cùng ngày. Tối → 0:00 ngày hôm sau.
  - Test support: `let vnCal: Calendar`, `func oct(_ day: Int, _ h: Int, _ m: Int) -> Date` (tháng 10/2026 theo `vnCal`), `func key(_ day: Int, _ slot: Slot) -> DoseKey`.

- [ ] **Step 1: Viết test thất bại** trong `TimeTests.swift`:

```swift
@Test func dayStampRoundTrip() {
    let d = DayStamp(oct(16, 23, 59), calendar: vnCal)
    #expect(d.id == "2026-10-16")
    #expect(DayStamp(id: "2026-10-16") == d)
    #expect(DayStamp(id: "16/10") == nil)
    #expect(d.adding(days: 16, calendar: vnCal).id == "2026-11-01")
}
@Test func cutoffs() {
    #expect(key(16, .sang).cutoff(times: .standard, calendar: vnCal) == oct(16, 18, 30))
    #expect(key(16, .trua).cutoff(times: .standard, calendar: vnCal) == oct(16, 18, 30))
    #expect(key(16, .toi).cutoff(times: .standard, calendar: vnCal) == oct(17, 0, 0))
    #expect(key(16, .trua).start(times: .standard, calendar: vnCal) == oct(16, 12, 0))
}
@Test func keyOrdering() { #expect(key(16, .toi) < key(17, .sang)); #expect(key(16, .sang) < key(16, .trua)) }
@Test func timeText() { #expect(TimeOfDay(hour: 8, minute: 5).text == "8:05"); #expect(SlotTimes.standard.toi.text == "18:30") }
```

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: lỗi biên dịch, chưa có `DayStamp`.
- [ ] **Step 3: Tạo package và `Time.swift`.** `Package.swift` dùng swift-tools-version 6.2, platforms `.iOS(.v26), .macOS(.v26)`, một library product `MedicineCore`, một test target `MedicineCoreTests`.
- [ ] **Step 4: Chạy lại test.** Lệnh như Step 2. Kết quả mong đợi: PASS.
- [ ] **Step 5: Nối package vào app.** Sửa `project.pbxproj`:
  - Thêm `XCLocalSwiftPackageReference` với `relativePath = Packages/MedicineCore` và đưa nó vào `packageReferences` của PBXProject.
  - Thêm `XCSwiftPackageProductDependency` với `productName = MedicineCore` và đưa vào `packageProductDependencies` của target Medicine.
  - Thêm một `PBXBuildFile` có `productRef` trỏ tới dependency đó vào phase Frameworks.
  - Đổi cả hai dòng `IPHONEOS_DEPLOYMENT_TARGET = 26.5;` thành `26.0`.
  - Tạo `Config/Info.plist` chứa `NSAlarmKitUsageDescription` = "Để chuông reo đúng giờ uống thuốc, kể cả khi máy để im lặng." và `NSCameraUsageDescription` = "Để chụp vỉ thuốc và đếm số viên.". Trong cả hai cấu hình target, đặt `INFOPLIST_FILE = Config/Info.plist` và giữ `GENERATE_INFOPLIST_FILE = YES`.
  - Thêm `import MedicineCore` vào `MedicineApp.swift`.
- [ ] **Step 6: Kiểm tra build.** Lệnh: `xcodebuild -project Medicine.xcodeproj -scheme Medicine -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' build`. Kết quả mong đợi: `** BUILD SUCCEEDED **`.
- [ ] **Step 7: Commit:** `feat(core): add MedicineCore package with time model`.

---

### Task 2: Kế hoạch thuốc, tồn kho, xếp lịch

**Files:** Create `Sources/MedicineCore/Plan.swift`, `Tests/MedicineCoreTests/PlanTests.swift`

**Interfaces:**
- Consumes: kiểu từ Task 1.
- Produces:
  - `public enum Spacing: Hashable, Codable, Sendable { case warn(minHours: Double), off; static let standard = Spacing.warn(minHours: 4) }`
  - `public struct MedPlan: Identifiable, Hashable, Sendable { id: UUID; startDay: DayStamp; slots: Set<Slot>; pillsPerDose: Int; totalPills: Int; spacing: Spacing }`. `totalPills` là số viên ban đầu cộng mọi lần mua thêm.
  - `public struct Intake: Hashable, Sendable { medID: UUID; key: DoseKey; takenAt: Date; pills: Int }`
  - `public struct Snapshot: Sendable { meds: [MedPlan]; intakes: [Intake]; snoozes: [DoseKey: Date]; times: SlotTimes; calendar: Calendar }`, với các hàm:
    - `func remaining(_ med: MedPlan) -> Int`: lấy `totalPills` trừ tổng `pills` các lần uống của thuốc đó.
    - `func lastCoveredKey(_ med: MedPlan, now: Date) -> DoseKey?`
    - `func lastCoveredDay(_ med: MedPlan, now: Date) -> DayStamp?`
    - `func daysCovered(_ med: MedPlan, now: Date) -> Int`: đếm số ngày từ hôm nay tới `lastCoveredDay`, tính cả hai đầu. Trả 0 khi không còn liều nào.
    - `func isScheduled(_ med: MedPlan, at key: DoseKey, now: Date) -> Bool`

Thuật toán `lastCoveredKey`:
- Bắt đầu với số viên còn lại.
- Duyệt lần lượt các `DoseKey` từ hôm nay trở đi (tối đa 3650 ngày), chỉ lấy những cữ thoả cả bốn điều kiện: `slot ∈ med.slots`, `day ≥ startDay`, `cutoff > now`, và thuốc này chưa có ghi nhận ở cữ đó.
- Mỗi cữ như vậy, nếu còn đủ `pillsPerDose` viên thì trừ đi và ghi nhớ cữ đó. Nếu không đủ thì dừng.

Quy tắc `isScheduled`:
- Trả `false` khi cữ không thuộc thuốc hoặc trước `startDay`.
- Trả `true` khi đã có ghi nhận ở cữ đó.
- Với cữ đã đóng (`cutoff ≤ now`), trả `true` khi `remaining ≥ pillsPerDose`, hoặc khi cữ không muộn hơn lần uống cuối cùng.
- Với cữ còn mở hoặc chưa tới, trả `true` khi `key ≤ lastCoveredKey`.

- [ ] **Step 1: Viết test thất bại.** Thêm helper `med(start:slots:ppd:total:spacing:) -> MedPlan` vào `TestSupport.swift`; Task 3 và Task 4 dùng lại helper này.

```swift
@Test func remainingSubtractsIntakes()      // total 30, hai lần uống 1 viên → 28
@Test func coversForward() {                // sang+toi, ppd 1, total 4, start 16, now oct(16,7,0) → lastCoveredKey == key(17,.toi); daysCovered == 2
@Test func missedDosePushesEnd()            // như trên nhưng now oct(16,19,0), không ghi nhận → key(18,.sang)
@Test func notEnoughForFullDose()           // ppd 2, total 3, chỉ toi, now oct(16,7,0) → key(16,.toi); total 1 → nil, daysCovered == 0
@Test func futureStart()                    // start 20, now oct(16,7,0) → lastCoveredKey?.day == DayStamp 2026-10-20
@Test func pastScheduling() {               // start 14, total 30, uống 14 sang; now oct(16,10,0)
    // isScheduled(key(15,.toi)) == true; isScheduled(key(13,.sang)) == false; isScheduled(key(16,.trua)) == false (không thuộc cữ của thuốc)
}
@Test func finishedMed()                    // total 2, ppd 1, uống 14 sang + 14 toi → remaining 0; isScheduled(key(15,.sang)) == false; lastCoveredKey == nil
```

Mỗi test viết đầy đủ các `#expect` với đúng giá trị ghi ở comment.

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore --filter PlanTests`. Kết quả mong đợi: lỗi biên dịch.
- [ ] **Step 3: Viết `Plan.swift`** theo đúng các signature ở trên.
- [ ] **Step 4: Chạy lại test.** Lệnh như Step 2. Kết quả mong đợi: PASS.
- [ ] **Step 5: Commit:** `feat(core): stock and scheduling rules`.

---

### Task 3: Trạng thái cữ, thẻ nổi bật, cảnh báo khoảng cách

**Files:** Create `Sources/MedicineCore/Board.swift`, `Tests/MedicineCoreTests/BoardTests.swift`

**Interfaces:**
- Consumes: `Snapshot`, `DoseKey` và các kiểu còn lại từ Task 1–2.
- Produces:
  - `public enum DoseStatus: Hashable, Sendable { case notYet, due, snoozed(until: Date), taken(at: Date), partial(taken: Int, of: Int), missed }`, có `var isOpenish: Bool`. Giá trị `true` ứng với `.due`, `.snoozed` và `.partial`.
  - Các hàm trong `extension Snapshot`:
    - `func scheduledMeds(at key: DoseKey, now: Date) -> [MedPlan]`
    - `func keys(on day: DayStamp, now: Date) -> [DoseKey]`: chỉ trả các cữ có thuốc, xếp theo thứ tự cữ.
    - `func status(of key: DoseKey, now: Date) -> DoseStatus?`: trả `nil` khi cữ không có thuốc.
    - `func featured(now: Date) -> DoseKey?`
    - `func spacingWarnings(at key: DoseKey, now: Date) -> [UUID: Date]`: ánh xạ ID thuốc sang giờ của lần uống trước đó.
    - `func lockScreenMedIDs(at key: DoseKey, now: Date) -> [UUID]`
    - `func medIDsToRecord(_ requested: [UUID], at key: DoseKey) -> [UUID]`

Quy tắc `status`:
- Gọi `n` là số thuốc được xếp vào cữ, `t` là số thuốc đã có ghi nhận ở cữ đó.
- `t == n` → `.taken(at:)`, dùng `takenAt` muộn nhất.
- `0 < t < n` → `.partial(taken: t, of: n)`.
- `t == 0`:
  - trước `start` → `.notYet`;
  - từ `cutoff` trở đi → `.missed`;
  - có `snoozes[key]` lớn hơn `now` → `.snoozed`;
  - còn lại → `.due`.

Quy tắc `featured`:
- Trả cữ hôm nay sớm nhất có `isOpenish` và chưa tới `cutoff`.
- Nếu không có, trả cữ `.notYet` đầu tiên của hôm nay.
- Nếu vẫn không có, trả `nil`.

Quy tắc `spacingWarnings`:
- Áp dụng cho mỗi thuốc được xếp vào cữ, có `spacing == .warn(h)` và chưa có ghi nhận ở cữ này.
- Tìm lần uống muộn nhất của thuốc đó ở một cữ trước cữ này. Cảnh báo khi `now - takenAt < h giờ`.

Quy tắc hai hàm còn lại:
- `lockScreenMedIDs`: lấy các thuốc được xếp vào cữ, bỏ những thuốc đã uống và những thuốc đang bị cảnh báo.
- `medIDsToRecord`: bỏ các ID đã có ghi nhận ở cữ đó.

- [ ] **Step 1: Viết test thất bại.** Dùng thuốc A (sang+trua) và B (trua), ppd 1, total 30, start 16.

```swift
@Test func statusTimeline() {
    // key(16,.trua): oct(16,11,59) → .notYet; oct(16,12,5) → .due; snoozes[key]=oct(16,12,15) tại oct(16,12,5) → .snoozed(until: oct(16,12,15)); tại oct(16,12,16) → .due
}
@Test func takenAndPartial()          // A uống 12:01, B uống 12:03 → .taken(at: oct(16,12,3)); chỉ A → .partial(taken: 1, of: 2)
@Test func morningOpenUntilEvening()  // key(16,.sang) không ghi nhận: tại oct(16,12,40) → .due; tại oct(16,18,31) → .missed
@Test func eveningMissedAfterMidnight() // thuốc C chỉ toi: key(16,.toi) tại oct(17,0,1) → .missed
@Test func featuredPicksEarliestOpen() {
    // tại oct(16,12,5): sang chưa uống → key(16,.sang); sang đã uống → key(16,.trua)
    // sang+trua đã uống → key(16,.toi) nếu có thuốc tối, ngược lại nil
}
@Test func dayRollover()              // tại oct(17,0,1) → featured == key(17,.sang), status .notYet
@Test func spacingWarnsAndDefaultsOff() {
    // A uống ở key(16,.sang) lúc oct(16,12,40); tại oct(16,13,0): spacingWarnings(key(16,.trua))[A.id] == oct(16,12,40)
    // tại oct(16,16,41) → rỗng; A.spacing = .off → rỗng
    // lockScreenMedIDs(key(16,.trua), now: oct(16,13,0)) == [B.id]
}
@Test func recordFiltersAlreadyTaken() // A đã có ghi nhận ở key(16,.trua) → medIDsToRecord([A.id, B.id], at: key(16,.trua)) == [B.id]
@Test func pastStatusIgnoresNewTimes() // sang uống 8:05; đổi times.sang thành 9:30 → status(key(16,.sang)) vẫn là .taken(at: oct(16,8,5))
@Test func keysOnlyScheduledSlots()   // chỉ có C (toi) → keys(on: 16) == [key(16,.toi)]
```

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore --filter BoardTests`. Kết quả mong đợi: lỗi biên dịch.
- [ ] **Step 3: Viết `Board.swift`.**
- [ ] **Step 4: Chạy toàn bộ test.** Lệnh: `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: PASS hết.
- [ ] **Step 5: Commit:** `feat(core): dose status, featured dose, spacing warnings`.

---

### Task 4: Kế hoạch báo thức và ngày báo sắp hết

**Files:** Create `Sources/MedicineCore/Alarms.swift`, `Tests/MedicineCoreTests/AlarmTests.swift`

**Interfaces:**
- Consumes: Task 1–3.
- Produces:
  - `public struct AlarmOccurrence: Hashable, Sendable { id: UUID; key: DoseKey; fireDate: Date; kind: Kind }`, với `enum Kind: Hashable, Sendable { case main, followUp(Int), snooze }`.
  - `public let snoozeInterval: TimeInterval = 600` và `public let followUpCount = 3`.
  - `extension DoseKey`:
    - `func alarmID(_ kind: AlarmOccurrence.Kind, fireDate: Date) -> UUID`: UUID tính từ MD5 (CryptoKit `Insecure.MD5`) của chuỗi `"\(day.id)|\(slot.rawValue)|\(kind)|\(Int(fireDate.timeIntervalSince1970))"`. Cùng đầu vào luôn ra cùng UUID.
    - `static func resolve(alarmID: UUID, fireDate: Date, times: SlotTimes, calendar: Calendar) -> DoseKey?`: thử cữ của ngày chứa `fireDate` và ngày trước đó, với mọi kind.
  - `extension Snapshot`:
    - `func alarmOccurrences(now: Date, horizonDays: Int = 3) -> [AlarmOccurrence]`: xét các ngày từ hôm nay tới hôm nay cộng `horizonDays - 1`, trả kết quả xếp theo `fireDate`.
    - `func lowStockNotifyDate(_ med: MedPlan, now: Date, thresholdDays: Int, at: TimeOfDay = .init(hour: 9, minute: 0)) -> Date?`

Quy tắc `alarmOccurrences`:
- Chỉ xét những cữ có thuốc và có status `.notYet`, `.due` hoặc `.snoozed`. Cữ `.taken`, `.partial` và `.missed` không có báo thức.
- Mốc reo là `snoozes[key]` nếu có (kind `.snooze`), nếu không thì là `start` (kind `.main`).
- Sau mốc đó thêm `followUp(1...3)`, lần lượt cách nhau `snoozeInterval`.
- Chỉ giữ những lần reo có `fireDate > now` và `fireDate < cutoff`.

Quy tắc `lowStockNotifyDate`: lấy `lastCoveredDay - (thresholdDays - 1)` ngày, lúc `at`. Trả `nil` nếu mốc này `≤ now` hoặc thuốc không còn liều nào.

- [ ] **Step 1: Viết test thất bại.** Dùng thuốc A (sang+toi), ppd 1, total 30, start 16.

```swift
@Test func mainAndFollowUps()          // now oct(16,7,0), horizonDays 1 → fireDates [8:00, 8:10, 8:20, 8:30, 18:30, 18:40, 18:50, 19:00]; kinds [.main, .followUp(1), .followUp(2), .followUp(3), ...]
@Test func pastFiresDropped()          // now oct(16,8,12) → các mốc đầu là 8:20, 8:30, rồi 18:30
@Test func snoozeReplacesMain()        // snoozes[key(16,.sang)] = oct(16,8,15), now oct(16,8,5) → sang: [8:15 .snooze, 8:25, 8:35, 8:45]
@Test func takenAndPartialSilent()     // sang đã uống → không còn lần reo nào cho key(16,.sang)
@Test func followUpsStopAtCutoff()     // times.toi = 23:45 → toi: [23:45, 23:55], không có 0:05
@Test func noAlarmsWhenOutOfStock()    // total 1, đã uống sang 16 → alarmOccurrences(now: oct(16,9,0)) rỗng
@Test func occurrencesUseCurrentTimes() // times.toi = 20:00 → mốc toi đầu tiên là oct(16,20,0)
@Test func idsStableAndResolvable() {
    // gọi alarmOccurrences hai lần ra cùng danh sách ID; các ID khác nhau từng đôi một
    // với mọi occ: DoseKey.resolve(alarmID: occ.id, fireDate: occ.fireDate, times: .standard, calendar: vnCal) == occ.key
}
@Test func lowStockDate()              // total 6, now oct(16,7,0) → lastCoveredDay 18/10; threshold 3 → oct(16,9,0); now oct(16,10,0) → nil
```

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore --filter AlarmTests`. Kết quả mong đợi: lỗi biên dịch.
- [ ] **Step 3: Viết `Alarms.swift`.** Thêm comment `ponytail:` ghi rằng 3 ngày × 3 cữ × 4 lần reo là tối đa 36 báo thức. Nếu AlarmKit giới hạn thấp hơn số đó thì giảm `horizonDays`.
- [ ] **Step 4: Chạy toàn bộ test.** Lệnh: `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: PASS hết.
- [ ] **Step 5: Commit:** `feat(core): alarm plan and low-stock date`.

---

### Task 5: SwiftData, cài đặt, DoseService

**Files:** Create `Medicine/Data/Models.swift`, `AppSettings.swift`, `DoseService.swift`, `DemoSeed.swift`. Modify `Medicine/MedicineApp.swift`.

**Interfaces:**
- Consumes: `Snapshot`, `MedPlan`, `Intake`, `DoseKey`, `Spacing`, `medIDsToRecord`.
- Produces:
  - Các `@Model`:
    - `Prescription { name: String; startDate: Date; createdAt: Date; @Relationship(deleteRule: .cascade) meds: [Medication] }`
    - `Medication { id: UUID; name: String?; @Attribute(.externalStorage) photo: Data?; pillsPerDose: Int; slotsRaw: [String]; totalPills: Int; startDate: Date; spacingMinHours: Double?; prescription: Prescription? }`
    - `IntakeRecord { medID: UUID; dayID: String; slotRaw: String; takenAt: Date; pills: Int }`
    - `DoseSnooze { dayID: String; slotRaw: String; until: Date }`
  - Ý nghĩa của `spacingMinHours`: `nil` ứng với `Spacing.off`, mặc định là 4.
  - `Medication.plan(calendar:) -> MedPlan` và `Medication.displayName(index: Int) -> String`. Khi tên rỗng thì trả `"Thuốc \(index + 1)"`.
  - `enum AppModel { static let container: ModelContainer }`: container dùng chung cho UI và intent.
  - `struct AppSettings: Codable { var times: SlotTimes = .standard; var lowStockDays = 3 }`, đọc và ghi qua `static func load() -> AppSettings` / `func save()`. Lưu dạng JSON trong `UserDefaults.standard`, khoá `"appSettings"`.
  - `@MainActor final class DoseService`:
    - `init(context: ModelContext)`
    - `func snapshot(meds: [Medication]? = nil) -> Snapshot`
    - `func confirm(_ key: DoseKey, medIDs: [UUID], at: Date = .now)`
    - `func undo(_ key: DoseKey)`
    - `func snooze(_ key: DoseKey, from: Date = .now)`
    - `func restock(_ med: Medication, pills: Int)`
    - `func didChange()`: lưu dữ liệu rồi gọi `AlarmScheduler.refresh`, vốn là no-op cho tới Task 8.
  - Hành vi của các hàm ghi:
    - `confirm` chỉ chèn những ID mà `snapshot().medIDsToRecord` trả về, mỗi ID một `IntakeRecord` với `pills = pillsPerDose`, rồi xoá `DoseSnooze` của cữ đó.
    - `undo` xoá mọi `IntakeRecord` của cữ đó.
    - `snooze` ghi `until = from + snoozeInterval`, thay bản ghi cũ nếu có.
  - `DemoSeed.seedIfRequested(context:)`: chỉ chạy khi có launch argument `-seedDemo`. Hàm xoá dữ liệu cũ rồi tạo hai đơn giống trong bản nháp: "Đơn bao tử" (Omeprazol: sang+toi; Metformin: sang+trua+toi; Canxi D3: trua, chỉ còn 2 viên) và "Đơn xoang" (Thuốc xoang: sang+toi, 2 viên mỗi cữ), cùng một lần uống Sáng hôm nay lúc 8:05.

- [ ] **Step 1: Viết models, settings, service, seed.** Gắn `.modelContainer(AppModel.container)` vào `WindowGroup`. Gọi `DemoSeed` trong `.task` ở cấp App.
- [ ] **Step 2: Kiểm tra build.** Lệnh build ở Task 1 Step 6. Kết quả mong đợi: BUILD SUCCEEDED.
- [ ] **Step 3: Commit:** `feat(data): SwiftData models and DoseService`.

---

### Task 6: Theme, thanh tab, màn Hôm nay

**Files:**
- Create: `Medicine/UI/Theme.swift`, `RootView.swift`, `AppRouter.swift`, `UI/Today/TodayView.swift`
- Delete: `Medicine/SpikeScreens.swift`, `Medicine/ContentView.swift`
- Modify: `MedicineApp.swift`

**Interfaces:**
- Consumes: `DoseService`, `Snapshot.featured/keys/status/daysCovered/lastCoveredDay`, các model ở Task 5.
- Produces:
  - `Theme.swift`:
    - `extension Color` với các token `bg, ink, ink2, accent, accentPressed, okGreen, okGreenBg, waitAmber, divider`, giá trị lấy theo spec.
    - `BigButton(title:icon:action:)` và `LinkButton(title:action:)`.
    - `Card { }`.
    - `MedPhoto(data: Data?, label: String)`: hiện ảnh nếu có, nếu không thì hiện ô màu kèm `pills.fill` và nhãn.
    - `StatusLabel(status: DoseStatus, slot: Slot)`, map như sau:
      - `.taken` → "Đã uống lúc H:mm", xanh, `checkmark.circle`
      - `.due` → "Đến giờ uống", accent, `bell`
      - `.snoozed` → "Nhắc lại lúc H:mm", hổ phách, `clock`
      - `.partial` → "Đã uống t trên n loại", hổ phách, `circle.lefthalf.filled`
      - `.missed` → "Bỏ lỡ", ink2 đậm, `xmark.circle`
      - `.notYet` → giờ cữ, ink2, `circle`
  - `@Observable final class AppRouter { var presentedDose: DoseKey? }`.
  - `RootView`: TabView gồm "Hôm nay" (`calendar`), "Tủ thuốc" (`cross.case`), "Lịch sử" (`clock`), tint accent, `.environment(\.locale, Locale(identifier: "vi_VN"))`. Màn trình bày `presentedDose` qua `fullScreenCover`, mở `DoseAlarmView` (Task 7; tới lúc đó dùng một view placeholder).

- [ ] **Step 1: Viết `TodayView`** theo mục "Màn Hôm nay" trong spec:
  - Dùng `TimelineView(.everyMinute)` để `now` luôn mới, kể cả khi qua nửa đêm.
  - Thẻ nổi bật lấy từ `featured(now:)`:
    - Ảnh các thuốc xếp cạnh nhau, tối đa 3 ảnh; nếu nhiều hơn thì cuộn ngang.
    - Dòng "Tiếp theo · N loại thuốc", dòng "Trưa · 12:00" và `StatusLabel`.
    - Nút "Uống ngay" khi status là `.due` hoặc `.snoozed`, "Uống nốt" khi `.partial`. Nút này đặt `router.presentedDose`.
  - Khi `featured == nil` và hôm nay có cữ: thẻ "Hôm nay đã uống xong", kèm cữ đầu tiên của ngày mai.
  - Thẻ cảnh báo cho mỗi thuốc có `daysCovered ≤ lowStockDays`:
    - Còn liều: "<tên> chỉ còn đủ N ngày" và dòng "Đủ đến ngày d tháng M. Mua thêm rồi chụp để cộng vào."
    - Hết liều: "<tên> đã hết thuốc".
    - Chạm thẻ thì mở chi tiết thuốc. Phần này nối vào Task 9; tới lúc đó chưa làm gì.
  - Bảng các cữ hôm nay theo `keys(on:)`.
  - Khi chưa có đơn nào: chữ "Chưa có đơn thuốc nào" và `BigButton("Thêm đơn thuốc")`. Nút này nối vào Task 11; tới lúc đó chưa làm gì.
- [ ] **Step 2: Chuyển điểm vào app** sang `RootView`, rồi xoá file bản nháp và `ContentView`.
- [ ] **Step 3: Kiểm tra trên simulator.**
  - Build với launch argument `-seedDemo` qua `xcrun simctl launch <udid> huytrinh.Medicine -seedDemo`, rồi chụp màn hình.
  - Mong đợi: thẻ nổi bật hiện cữ còn mở sớm nhất, có ô cảnh báo Canxi D3 và bảng Sáng / Trưa / Tối, trong đó Sáng hiện "Đã uống lúc 8:05".
  - Đổi giờ simulator không tiện, nên kiểm tra việc qua nửa đêm bằng test `dayRollover` ở core cộng với việc dùng `TimelineView`.
- [ ] **Step 4: Commit:** `feat(ui): theme, tabs and Today screen`.

---

### Task 7: Màn Báo thức trong app và màn Đã uống

**Files:** Create `Medicine/UI/Dose/DoseAlarmView.swift`, `DoseDoneView.swift`

**Interfaces:**
- Consumes: `DoseService.confirm/undo/snooze`, `Snapshot.scheduledMeds/spacingWarnings`, `AppRouter`.
- Produces: `DoseAlarmView(key: DoseKey)`, dùng để trình bày `router.presentedDose`.

- [ ] **Step 1: Viết `DoseAlarmView`** theo mục "Báo thức" và "Uống trễ" trong spec:
  - Phần đầu gồm "Đến giờ uống thuốc", "Cữ trưa · 12:00" và "Uống N loại dưới đây".
  - Danh sách thuốc chỉ gồm những thuốc chưa uống của cữ.
  - Mỗi thuốc một thẻ, gồm ảnh 170pt, tên, "1 viên" và ô tích. Chạm thẻ để đổi tích; thẻ bỏ tích mờ 40%.
  - Mặc định tích hết, trừ thuốc có trong `spacingWarnings`. Thẻ đó bỏ tích sẵn và hiện dòng hổ phách "Mới uống lúc 12:40".
  - Nút chính:
    - "Đã uống cả N loại" khi tích hết, "Đã uống K loại đã chọn" khi có thuốc bỏ tích.
    - Khoá khi không tích thuốc nào.
    - Khi bấm: gọi `confirm` rồi chuyển sang `DoseDoneView`.
  - Nút phụ "Nhắc lại sau 10 phút": gọi `snooze` rồi đóng màn.
- [ ] **Step 2: Viết `DoseDoneView`:**
  - Vòng tròn tích 132pt, dòng "Đã uống lúc H:mm" và dòng "Cữ trưa: Metformin 1 viên, Canxi D3 1 viên".
  - Ô "Cữ tiếp theo" hiện cữ chưa tới kế tiếp, có thể là cữ đầu của ngày mai.
  - Nút "Xong" đóng màn. Nút "Bấm nhầm, chưa uống" gọi `undo` rồi quay về màn Báo thức.
- [ ] **Step 3: Thêm hoàn tác cho dòng cữ trên Hôm nay.** Chạm dòng cữ đã uống thì mở một confirmationDialog có nút "Bấm nhầm, chưa uống", nút này gọi `undo`.
- [ ] **Step 4: Kiểm tra trên simulator.** Chạy với `-seedDemo`, rồi bấm lần lượt:
  - "Uống ngay" → bỏ tích Canxi → nút đổi thành "Đã uống 1 loại đã chọn".
  - Xác nhận → màn Đã uống → "Xong" → cữ trưa hiện "Đã uống 1 trên 2 loại", thẻ có nút "Uống nốt".
  - "Uống nốt" → màn Báo thức chỉ còn Canxi.
  - "Bấm nhầm" → cữ trở lại "Đến giờ uống".
  - Chụp màn hình từng bước.
- [ ] **Step 5: Commit:** `feat(ui): in-app dose alarm and done screens`.

---

### Task 8: AlarmKit, intent trên màn hình khoá, thông báo sắp hết

**Files:**
- Create: `Medicine/Alarms/AlarmScheduler.swift`, `DoseIntents.swift`, `LowStockNotifier.swift`
- Modify: `DoseService.didChange`, `MedicineApp.swift`, `TodayView.swift` (thẻ quyền)

**Interfaces:**
- Consumes: `Snapshot.alarmOccurrences`, `DoseKey.resolve`, `lockScreenMedIDs`, `lowStockNotifyDate`, `DoseService`.
- Produces:
  - `struct DoseAlarmMetadata: AlarmMetadata { dayID: String; slotRaw: String }`
  - `enum AlarmScheduler`, có ba hàm:
    - `static func refresh(_ snapshot: Snapshot, now: Date = .now) async`: huỷ mọi báo thức trong `AlarmManager.shared.alarms` không có trong kế hoạch, rồi đặt những cái còn thiếu bằng `.alarm(schedule: .fixed(fireDate))` với ID lấy từ `occ.id`.
    - `static func alertingDose(snapshot:) -> DoseKey?`: tìm alarm đang ở state `.alerting` có schedule `.fixed(d)`, rồi `resolve`.
    - `static func requestAuthorization() async -> Bool`
  - `struct MarkTakenIntent: LiveActivityIntent { @Parameter dayID: String; @Parameter slotRaw: String }`. `perform()` mở `ModelContext(AppModel.container)`, gọi `DoseService.confirm(key, medIDs: snapshot.lockScreenMedIDs(at: key, now: .now))`, rồi `refresh`.
  - `struct SnoozeIntent: LiveActivityIntent`: cùng tham số, `perform()` gọi `DoseService.snooze(key)` rồi `refresh`.
  - `LowStockNotifier.refresh(snapshot:thresholdDays:names:)`: thay mọi request có định danh `"lowstock-<medID>"` bằng request lịch theo `lowStockNotifyDate`. Nội dung: "Sắp hết thuốc" / "<tên> còn đủ <threshold> ngày. Nhớ mua thêm.".

- [ ] **Step 1: Viết cấu hình báo thức.**
  - Title là `"Cữ trưa · 12:00 — uống N loại thuốc"`.
  - `secondaryButton = AlarmButton(text: "Đã uống", textColor: .white, systemImageName: "checkmark")`, `secondaryButtonBehavior: .custom`, `secondaryIntent: MarkTakenIntent(...)`.
  - `stopIntent: SnoozeIntent(...)`: nút Dừng của hệ thống được coi là **Hoãn**, nên chỉ có nút "Đã uống" mới ghi nhận uống.
  - Với `#available(iOS 26.1, *)` dùng `Alert(title:secondaryButton:secondaryButtonBehavior:)`. Ngược lại dùng init cũ có `stopButton: AlarmButton(text: "Hoãn", textColor: .white, systemImageName: "clock")`.
  - `tintColor: .accent`.
- [ ] **Step 2: Nối các sự kiện.**
  - `DoseService.didChange` gọi `AlarmScheduler.refresh` và `LowStockNotifier.refresh`.
  - Khi app chuyển sang `.active`: gọi `refresh`. Nếu `alertingDose` khác `nil` thì đặt `router.presentedDose`.
  - Ở lần chạy đầu: xin quyền AlarmKit và thông báo (`.alert, .sound`).
- [ ] **Step 3: Thêm thẻ quyền trên Hôm nay.** Khi `AlarmManager.shared.authorizationState != .authorized`, hiện thẻ hổ phách "Chưa bật chuông báo thức", dòng "Không có chuông, app không nhắc được mẹ uống thuốc." và `BigButton("Mở Cài đặt")`, nút này mở `UIApplication.openSettingsURLString`.
- [ ] **Step 4: Kiểm tra trên simulator.**
  - Thêm launch argument tạm `-alarmIn60s` trong `DemoSeed`, đặt giờ cữ Trưa bằng `now + 1 phút`.
  - Chờ báo thức hiện ra, bấm "Đã uống" trên banner hoặc màn hình khoá.
  - Mở app: cữ trưa phải hiện "Đã uống lúc …", và `AlarmManager.shared.alarms` không còn follow-up nào của cữ đó. Ghi kiểm tra này vào log debug.
  - Lặp lại với nút Dừng: phải có báo thức mới sau 10 phút.
  - Lặp lại sau khi từ chối quyền: thẻ "Chưa bật chuông báo thức" phải hiện.
  - Xoá `-alarmIn60s` sau khi kiểm tra.
- [ ] **Step 5: Commit:** `feat(alarms): AlarmKit scheduling, lock-screen intents, low-stock notifications`.

---

### Task 9: Tủ thuốc, chi tiết đơn, chi tiết thuốc, Cài đặt

**Files:** Create `Medicine/UI/Cabinet/CabinetView.swift`, `PrescriptionDetailView.swift`, `MedicationDetailView.swift`, `SettingsView.swift`

**Interfaces:**
- Consumes: models, `DoseService.restock/didChange`, `Snapshot.remaining/lastCoveredDay/daysCovered`, `AppSettings`. Dùng `PillCountView` ở Task 12 cho "Mua thêm"; tới lúc đó dùng một Stepper nhập tay.
- Produces: `MedicationDetailView(med:)`. Thẻ cảnh báo trên Hôm nay ở Task 6 sẽ điều hướng tới view này.

- [ ] **Step 1: Viết `CabinetView`** theo mục "Tủ thuốc" trong spec:
  - Thẻ đơn hiện tên, dòng "Bắt đầu d tháng M · N loại thuốc" và hàng ảnh 64pt.
  - Cuối danh sách có `BigButton("Thêm đơn thuốc")`, nối vào Task 11.
  - Thanh điều hướng có nút chữ "Cài đặt".
- [ ] **Step 2: Viết `PrescriptionDetailView`:**
  - Mỗi thuốc một thẻ: ảnh 160pt, tên, dòng "1 viên mỗi cữ · Sáng, Tối", dòng "Còn 26 viên · đủ đến ngày 29 tháng 10". Dòng này màu hổ phách khi sắp hết.
  - Nút "Thêm thuốc vào đơn" (Task 11) và nút "Xoá đơn thuốc", có hộp xác nhận. Xoá xong thì gọi `didChange`.
- [ ] **Step 3: Viết `MedicationDetailView`:**
  - Ảnh, số viên còn, cữ và liều, ngày đủ thuốc.
  - "Mua thêm thuốc" → nhập số viên → `restock`.
  - Picker "Khi uống gần nhau" có hai lựa chọn: "Cảnh báo" (kèm Stepper "Cách ít nhất N giờ", từ 1 đến 12, mặc định 4) và "Không cảnh báo".
  - Mười lần uống gần nhất: "Thứ Năm 15/10 · Sáng · 12:20".
  - "Sửa": tên, cữ, số viên mỗi cữ.
  - "Xoá thuốc", có hộp xác nhận.
- [ ] **Step 4: Viết `SettingsView`:**
  - Ba `DatePicker(.hourAndMinute)` cho giờ Sáng, Trưa, Tối.
  - Stepper "Báo sắp hết khi còn đủ N ngày", từ 1 đến 10.
  - Mỗi thay đổi đều `save()` rồi gọi `didChange`.
- [ ] **Step 5: Kiểm tra trên simulator.** Chạy với `-seedDemo`. Mở Tủ thuốc → Đơn bao tử → Canxi D3 → Mua thêm 30 viên. Thẻ cảnh báo trên Hôm nay phải biến mất. Đổi giờ Tối thành 19:00: Hôm nay hiện "Tối · 19:00". Chụp màn hình.
- [ ] **Step 6: Commit:** `feat(ui): cabinet, prescription and medication detail, settings`.

---

### Task 10: Lịch sử

**Files:** Create `Medicine/UI/History/HistoryView.swift`

**Interfaces:**
- Consumes: `DoseService.snapshot(meds:)` với danh sách thuốc của một đơn, `keys(on:)`, `status(of:)`, `lastCoveredDay`.

- [ ] **Step 1: Viết `HistoryView`** theo mục "Lịch sử" trong spec:
  - Chọn đơn: segmented khi có ≤ 3 đơn, `Picker(.menu)` khi nhiều hơn.
  - Các ngày chạy từ `max(ngày bắt đầu đơn, hôm nay - 14)` tới `lastCoveredDay` muộn nhất trong các thuốc của đơn.
  - Tiêu đề ngày: "Hôm nay, 16 tháng 10", hoặc "Thứ Năm, 15 tháng 10" cho các ngày khác.
  - Mỗi dòng là một cữ kèm `StatusLabel`.
  - Lúc mở màn, cuộn tới hôm nay bằng `ScrollViewReader`.
  - Chạm dòng cữ đã uống thì mở confirmationDialog có nút "Bấm nhầm, chưa uống", gọi `undo`, giống Hôm nay.
- [ ] **Step 2: Kiểm tra trên simulator.** Chạy với `-seedDemo`, mở Lịch sử. Hôm nay phải có Sáng "Đã uống lúc 8:05", các ngày sắp tới hiện giờ cữ, và chọn được đơn xoang. Chụp màn hình.
- [ ] **Step 3: Commit:** `feat(ui): history by prescription`.

---

### Task 11: Luồng tạo đơn (nhập tay và chọn ảnh)

**Files:** Create `Medicine/UI/NewRx/NewRxFlow.swift`

**Interfaces:**
- Consumes: models, `DoseService.didChange`, `Snapshot.lastCoveredDay` (cho màn xem lại, dùng một `MedPlan` tạm).
- Produces:
  - `NewRxFlow(prescription: Prescription?)`: `nil` thì tạo đơn mới, có đơn thì thêm thuốc vào đơn đó.
  - Bước đếm viên là một chỗ trống gọi `PillCountView(photos: [Data], onDone: (Int) -> Void)`. Tới Task 12, bước này chỉ là một Stepper.

- [ ] **Step 1: Viết các bước** trong `NavigationStack(path:)`. Mỗi bước có một câu hỏi và một `BigButton("Tiếp")`.
  1. **Tên đơn và ngày bắt đầu** (bỏ qua khi thêm vào đơn có sẵn):
     - Ô nhập có placeholder "Ví dụ: Đơn bao tử". Để trống thì đặt "Đơn thuốc ngày d/M".
     - "Bắt đầu từ": DatePicker kiểu ngày, mặc định hôm nay.
  2. **"Chụp ảnh vỉ thuốc"**:
     - "Chụp ảnh": dùng `UIImagePickerController` với `.camera`, ẩn khi không có camera.
     - "Chọn ảnh có sẵn": `PhotosPicker`.
     - "Không chụp, nhập tay".
  3. **"Có bao nhiêu viên?"**: `PillCountView` hoặc Stepper lớn, có nút +/− cao 60pt.
     - Có lựa chọn "Thuốc gói 7 viên": khi bật thì nhập số gói và tổng = số gói × 7.
     - Tổng phải ≥ 1.
  4. **"Tên thuốc (không bắt buộc)"**: ô nhập, kèm `LinkButton("Bỏ qua")`.
  5. **"Uống cữ nào, mỗi cữ mấy viên?"**:
     - Ba dòng tích lớn "Sáng · 8:00", "Trưa · 12:00", "Tối · 18:30", lấy giờ từ `AppSettings`.
     - Stepper số viên mỗi cữ, mặc định 1.
     - Cần chọn ít nhất một cữ.
  6. **Xem lại**:
     - Ảnh, tên, dòng "1 viên mỗi cữ · Sáng, Tối".
     - Dòng "Tổng 30 viên · đủ 15 ngày, đến ngày 31 tháng 10", dùng ngày bắt đầu làm `now` khi đơn bắt đầu ở tương lai.
     - Nút "Lưu và thêm thuốc khác" quay lại bước 2. Nút "Lưu, xong đơn này" đóng luồng.
     - Mỗi lần lưu đều gọi `didChange`.
     - `Medication.startDate` lấy ngày bắt đầu của đơn khi tạo đơn mới. Khi thêm thuốc vào đơn có sẵn, lấy `max(hôm nay, ngày bắt đầu đơn)`.
- [ ] **Step 2: Nối các nút đã để trống.** Nút "Thêm đơn thuốc" ở Hôm nay (trạng thái trống) và ở Tủ thuốc, cùng nút "Thêm thuốc vào đơn", giờ mở `NewRxFlow`.
- [ ] **Step 3: Kiểm tra trên simulator.** Xoá app để không còn dữ liệu, mở lại. Tạo đơn "Đơn thử", nhập tay 20 viên, chọn Sáng và Tối, mỗi cữ 1 viên. Màn xem lại phải ghi "đủ 10 ngày". Lưu xong, Hôm nay hiện cữ và Tủ thuốc có đơn. Chụp màn hình.
- [ ] **Step 4: Commit:** `feat(ui): new prescription flow`.

---

### Task 12: Đếm viên từ ảnh

**Files:** Create `Medicine/UI/NewRx/PillCounter.swift`, `PillCountView.swift`. Modify `NewRxFlow.swift` (bước 3) và `MedicationDetailView.swift` (Mua thêm).

**Interfaces:**
- Produces:
  - `enum PillCounter { static func detect(in image: CGImage) async throws -> [CGRect] }`. Kết quả là các hộp đã chuẩn hoá về 0…1, gốc toạ độ ở góc trên bên trái.
  - `PillCountView(photos: [Data], onDone: (Int) -> Void)`.

- [ ] **Step 1: Viết `PillCounter`.**
  - Dùng Vision `GenerateForegroundInstanceMaskRequest`. Số viên là `observation.allInstances.count`.
  - Hộp bao của từng instance tính bằng cách quét `instanceMask` (giá trị điểm ảnh là số thứ tự instance).
  - Không có observation thì trả `[]`.
  - Thêm comment `ponytail:`: vỉ thuốc chưa tách thường bị đếm thành 1, mẹ sửa bằng nút +/−. Nếu sai nhiều thì đổi sang một mô hình Core ML riêng.
- [ ] **Step 2: Viết `PillCountView`.**
  - Mỗi ảnh hiển thị với vòng tròn accent đánh dấu từng hộp đếm được, kèm dòng "App đếm được N viên".
  - Có tổng cộng dồn của mọi ảnh, sửa bằng nút "−" và "+" cao 60pt có chữ.
  - Nút `LinkButton("Chụp thêm vỉ khác")` thêm ảnh và cộng dồn.
  - Đếm lỗi thì hiện "Không đếm được, mẹ nhập số viên nhé" và để tổng bằng 0 cho mẹ nhập.
  - `BigButton("Đúng rồi, tiếp")` gọi `onDone`.
- [ ] **Step 3: Nối vào hai chỗ.** Dùng ở bước 3 của `NewRxFlow` khi có ảnh, và ở "Mua thêm thuốc" (chụp rồi cộng vào `restock`).
- [ ] **Step 4: Kiểm tra trên simulator.**
  - Kéo một ảnh có vài viên thuốc rời vào app Ảnh của simulator (`xcrun simctl addmedia <udid> <ảnh>`).
  - Tạo đơn, chọn ảnh đó. Phải có các vòng đánh dấu, số đếm sửa được, và tổng chảy sang màn xem lại.
  - Chụp màn hình. Số đếm có lệch thì vẫn chấp nhận, miễn sửa được.
- [ ] **Step 5: Commit:** `feat(photo): on-device pill counting with manual correction`.

---

## Kết thúc

- [ ] Chạy `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: toàn bộ PASS.
- [ ] Build sạch, không có cảnh báo mới.
- [ ] Đi qua checklist "Review Focus" trên simulator.
