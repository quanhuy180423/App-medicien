# App nhắc uống thuốc — Kế hoạch triển khai

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** App iOS offline giúp mẹ uống đúng thuốc, đúng cữ, không uống trùng. Chuông AlarmKit theo cữ, xác nhận ghi giờ thật, tự tính thuốc đủ đến ngày nào.

**Architecture:** Toàn bộ luật nghiệp vụ (cữ, trạng thái, tồn kho, cảnh báo khoảng cách, kế hoạch báo thức) nằm trong Swift package cục bộ `MedicineCore`. Package này chỉ có kiểu giá trị và được test bằng `swift test` trên macOS. App target giữ SwiftData, AlarmKit, App Intents, Vision và SwiftUI. Mỗi khi dữ liệu đổi, app dựng một `Snapshot` (dữ liệu thuần) rồi hỏi core: hiển thị gì, báo thức nào cần đặt.

**Tech Stack:** Swift 6.3, SwiftUI, SwiftData, AlarmKit, AppIntents (`LiveActivityIntent`), UserNotifications, Vision (`GenerateForegroundInstanceMaskRequest`), PhotosUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-10-16-v3-giao-dien-con-lai.md` (thắng tất cả) + `docs/superpowers/specs/2026-10-16-nhac-uong-thuoc-giao-dien-design.md` + `docs/2026-10-15-medication-reminder-design.md`. Người thực thi đọc cả hai. Bản nháp tham chiếu bố cục: `Medicine/SpikeScreens.swift`.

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

> **Thay đổi 2026-10-16:** Các Task 9–12 cũ (Tủ thuốc theo đơn, Lịch sử theo đơn, Tạo đơn, Đếm viên) được thay bằng Task 9–14 dưới đây. Lý do: bản thiết kế v3 và các quyết định của người dùng ghi trong `docs/superpowers/specs/2026-10-16-v3-giao-dien-con-lai.md`. Từ Task 9 trở đi, tài liệu đó là spec bắt buộc.

### Task 9: Lõi v3 (số viên theo cữ, Bỏ qua, chuỗi nhắc lại, uống trễ, tỉ lệ 7 ngày)

**Files:** Modify `Packages/MedicineCore/Sources/MedicineCore/{Plan,Board,Alarms}.swift` và các test của chúng. Create `Tests/MedicineCoreTests/V3Tests.swift`.

**Interfaces:**
- Produces:
  - `MedPlan`:
    - Bỏ `pillsPerDose` và `slots` lưu trữ. Thay bằng `doses: [Slot: Int]`, chỉ những cữ có giá trị ≥ 1 mới được tính.
    - Thêm `var slots: Set<Slot>` (tính từ `doses`).
    - Thêm `func pills(at slot: Slot) -> Int`.
    - Helper test đổi thành `med(start:doses:total:spacing:)`. Để các test cũ đổi ít nhất, giữ thêm một overload `med(start:slots:ppd:total:spacing:)` dựng `doses` từ các tham số đó.
  - `public struct ReminderRule: Hashable, Codable, Sendable { interval: TimeInterval; maxRings: Int; static let standard = ReminderRule(interval: 600, maxRings: 3) }`.
  - `Snapshot` thêm hai trường: `skips: Set<DoseKey>` và `reminder: ReminderRule`. Init có giá trị mặc định là `[]` và `.standard`, để các call site cũ vẫn biên dịch được.
  - `DoseStatus` thêm `case skipped`. Thứ tự xét trạng thái khi `t == 0`: `notYet` → `skipped` (nếu key thuộc `skips`) → `missed` → `snoozed` → `due`.
  - `isOpenish` không tính `.skipped`. `featured` bỏ qua cữ `.skipped`. `alarmOccurrences` không đặt báo thức cho `.skipped`.
  - `func ringTimes(of key: DoseKey) -> [Date]`: chuỗi reo theo spec v3, dùng bản ghi hoãn mới nhất `snoozes[key]` (lúc hoãn là `until - interval`).
  - `func ringNumber(of key: DoseKey, now: Date) -> Int`: số phần tử của `ringTimes` có giá trị `≤ now`. Trả 0 khi `now` còn trước giờ cữ.
  - `alarmOccurrences` dựng các lần reo từ `ringTimes`, chỉ giữ những lần sau `now` và trước `cutoff`, chỉ cho cữ có trạng thái `.notYet`, `.due` hoặc `.snoozed`. Kind:
    - phần tử đầu tiên, khi không có hoãn: `.main`;
    - phần tử đầu tiên sau lúc hoãn: `.snooze`;
    - các phần tử còn lại: `.followUp(n)`.
    - ID vẫn tính bằng `alarmID`. `followUpCount` bị bỏ, thay bằng `reminder.maxRings`. `snoozeInterval` bị bỏ, thay bằng `reminder.interval`.
  - `func isLate(_ intake: Intake) -> Bool`: `takenAt ≥ key.start + reminder.interval`.
  - `func adherence(days: Int, now: Date) -> (taken: Int, total: Int)`: xét các key có thuốc từ hôm nay − (days − 1) tới hôm nay. Trạng thái `.taken`, `.partial`, `.skipped` và `.missed` tính vào `total`. Chỉ `.taken` tính vào `taken`.
  - Quy tắc `lastCoveredKey` và `remaining` dùng `pills(at:)` cho từng cữ.
- [ ] **Step 1: Viết test thất bại** (`V3Tests.swift`).

```swift
@Test func perSlotDosesCoverage()     // doses [.sang:1, .toi:2], total 6, now oct(16,7,0) → covers 16s(1) 16t(2) 17s(1) 17t(2) → lastCoveredKey == key(17,.toi)
@Test func skippedStatusSilencesAlarms() // skips = [key(16,.trua)], now oct(16,12,5) → status .skipped; featured != key(16,.trua); alarmOccurrences không có key(16,.trua)
@Test func ringChainNoSnooze()        // ReminderRule(600,3): ringTimes(key(16,.trua)) == [12:00, 12:10, 12:20]; ringNumber tại 12:15 == 2; tại 11:59 == 0
@Test func ringChainWithSnooze()      // snoozes[key(16,.trua)] = oct(16,12,11) (hoãn lúc 12:01) → ringTimes == [12:00, 12:11, 12:21]
@Test func ringChainCapsAfterLateSnooze() // hoãn lúc 12:21 (until 12:31) sau 3 lần reo → ringTimes == [12:00, 12:10, 12:20]; không có occurrence nào sau oct(16,12,21)
@Test func expiredSnoozeKeepsChain()  // snoozes until 12:11, now 12:12 → occurrences cho trua == [12:21] (cùng ID như khi lập lúc 12:05)
@Test func lateIntake()               // uống lúc 12:09 → isLate false; 12:10 → true
@Test func adherenceSevenDays()       // A sang+toi start 10; mỗi ngày 10..15 uống cả hai cữ, trừ 13 toi; now oct(16,9,0) với 16 sang đã uống → (taken: 12, total: 13)
```

- [ ] **Step 2: Chạy và xem test thất bại.** Lệnh: `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: lỗi biên dịch.
- [ ] **Step 3: Sửa core** cho đúng các interface ở trên, và cập nhật các test cũ cho chạy được với `doses` và `ReminderRule`. Test cũ nào giả định có 3 follow-up thì sửa lại theo chuỗi `maxRings` = 3, tức gồm cả lần reo đầu, và ghi vào report.
- [ ] **Step 4: Chạy toàn bộ test.** Lệnh như Step 2. Kết quả mong đợi: PASS hết.
- [ ] **Step 5: Commit:** `feat(core): per-slot doses, skip status, reminder chain, late intakes, adherence`.

---

### Task 10: Nối lõi v3 vào app (dữ liệu, service, báo thức)

**Files:** Modify `Medicine/Data/{Models,AppSettings,DoseService,DemoSeed}.swift`, `Medicine/Alarms/*.swift` và mọi call site trong `Medicine/UI` có dùng `pillsPerDose` hoặc `slotsRaw`.

**Interfaces:**
- Produces:
  - `Medication`: thay `pillsPerDose` và `slotsRaw` bằng `slotDoses: [String: Int]`, khoá là `Slot.rawValue`. `plan(calendar:)` dựng `MedPlan.doses` từ trường này và kẹp mỗi giá trị trong khoảng 0…6. Thêm `scheduleText: String`, ví dụ "Trưa 1 viên, tối 1 viên": chữ đầu viết hoa, xếp theo thứ tự cữ.
  - `@Model SkipRecord { dayID: String; slotRaw: String; at: Date }`, được thêm vào `AppModel.container`.
  - `AppSettings` thêm `reminder: ReminderRule = .standard`. Decode bằng `decodeIfPresent` để settings đã lưu từ trước vẫn đọc được.
  - `DoseService`:
    - `snapshot` điền `skips` và `reminder`.
    - Thêm `skip(_ key:)`: chỉ chạy khi cữ đang `.due` hoặc `.snoozed`; xoá các snooze của cữ rồi gọi `didChange`.
    - Thêm `unskip(_ key:)`.
    - `confirm` ghi `pills = med.plan().pills(at: key.slot)`.
    - `snooze` dùng `reminder.interval`.
  - `DoseService.defaultPrescription() -> Prescription`: lấy đơn duy nhất, hoặc tạo đơn tên "Tủ thuốc" nếu chưa có.
  - `DemoSeed` dùng `slotDoses`, thêm một lần uống trễ hôm qua lúc 12:20 và một cữ bỏ qua hôm kia.
  - `AlarmScheduler` và các intent dùng `reminder` từ snapshot.
- [ ] **Step 1: Sửa code** theo các interface ở trên.
- [ ] **Step 2: Kiểm tra build.** Build app với 0 cảnh báo, rồi chạy `swift test`.
- [ ] **Step 3: Kiểm tra trên simulator.** Chạy với `-seedDemo`: Hôm nay phải hiện đúng như trước. Thêm một self-test DEBUG tạm để kiểm tra ba việc, rồi xoá trước khi commit:
  - `skip` làm cữ chuyển sang `.skipped` và không còn báo thức nào của cữ đó trong `AlarmManager.shared.alarms`;
  - `unskip` đưa cữ về trạng thái trước đó;
  - liều ghi theo từng cữ, ví dụ cữ Tối của thuốc xoang ghi 2 viên.
- [ ] **Step 4: Commit:** `feat(data): wire v3 core into data, service and alarms`.

---

### Task 11: Hôm nay và Báo thức theo v3, màn Reo lại, tab có chấm báo

**Files:** Modify `Medicine/UI/Today/TodayView.swift`, `UI/Theme.swift`, `UI/RootView.swift`, `UI/Dose/DoseAlarmView.swift`. Create `UI/Settings/SettingsView.swift`. Chuyển màn Cài đặt vào thư mục này; nếu chưa có thì tạo mới.

**Interfaces:**
- Consumes: Task 9–10 (`ringNumber`, `.skipped`, `skip/unskip`, `reminder`).
- Produces: `SettingsView`, được Hôm nay mở bằng `NavigationLink` hoặc sheet.

- [ ] **Step 1: Sửa Hôm nay** theo mục "Hôm nay" của spec v3:
  - Nút "Cài đặt" ở góc trên bên phải.
  - Thẻ nổi bật chỉ một ảnh.
  - `StatusLabel` thêm biến thể nhãn ngắn cho dòng trong bảng, theo đúng bảng trong spec v3. Biến thể dài vẫn dùng cho thẻ nổi bật.
  - Dòng "Bỏ qua" có hộp hoàn tác "Bấm nhầm, chưa bỏ qua".
  - Tab Tủ thuốc có chấm `#C77700` khi có thuốc sắp hết. Dùng badge của SwiftUI hoặc overlay, miễn là thấy được.
- [ ] **Step 2: Thêm biến thể Reo lại** vào `DoseAlarmView`, dùng khi `ringNumber ≥ 2`. Bố cục và chữ theo spec v3. Ở lần nhắc cuối (`ringNumber ≥ maxRings`), nút phụ là "Bỏ qua cữ này": gọi `skip` rồi đóng màn.
- [ ] **Step 3: Viết `SettingsView`** theo mục "Cài đặt" của spec v3. Mỗi thay đổi đều `save()` rồi gọi `didChange`.
- [ ] **Step 4: Kiểm tra trên simulator** với `-seedDemo`. Chụp màn hình các trạng thái sau:
  - Hôm nay với nhãn ngắn và nút Cài đặt;
  - màn Reo lại ở lần 2 và ở lần cuối; được phép dùng launch argument DEBUG tạm để giả thời gian, nhớ xoá trước khi commit;
  - Bỏ qua → dòng cữ hiện "Bỏ qua";
  - màn Cài đặt.
- [ ] **Step 5: Commit:** `feat(ui): v3 Today, re-alarm variant, settings`.

---

### Task 12: Tủ thuốc phẳng, chi tiết thuốc, "Đã mua thêm"

**Files:** Create `Medicine/UI/Cabinet/CabinetView.swift`, `MedicationDetailView.swift`. Modify `RootView.swift` để thay placeholder của tab.

**Interfaces:**
- Consumes: `Medication.scheduleText`, `Snapshot.remaining/daysCovered/lastCoveredDay`, `DoseService.restock/didChange`, `AppSettings.lowStockDays`.
- Produces:
  - `MedicationDetailView(med:)`. Thẻ sắp hết trên Hôm nay chạm vào sẽ mở view này.
  - Một chỗ nối "Đã mua thêm" vào `PillCountView`. Task 13 sẽ tạo `PillCountView`; tới lúc đó dùng Stepper nhập tay.
- [ ] **Step 1: Viết `CabinetView`** theo mục "Tủ thuốc (phẳng)" của spec v3. Nút "+ Thêm thuốc" để trống cho Task 13. Thuốc xếp theo `shownName`.
- [ ] **Step 2: Viết `MedicationDetailView`:**
  - Ảnh, số viên còn, lịch uống, dòng "Đủ đến ngày d tháng M".
  - Picker "Khi uống gần nhau": "Cảnh báo" kèm Stepper "Cách ít nhất N giờ" (1–12), hoặc "Không cảnh báo".
  - Mười lần uống gần nhất, ví dụ "Thứ Năm 15/10 · Sáng · 12:20".
  - "Sửa": tên, và số viên từng cữ bằng cùng thành phần +/− ở bước 2 của Task 13. Nếu Task 13 chưa có thì dựng thành phần đó ngay ở đây, đặt trong `UI/Shared/SlotDosePicker.swift` để Task 13 dùng lại.
  - "Xoá thuốc", có hộp xác nhận.
- [ ] **Step 3: Nối thẻ sắp hết trên Hôm nay** vào `MedicationDetailView`.
- [ ] **Step 4: Kiểm tra trên simulator** với `-seedDemo`. Tủ thuốc phải có thẻ Canxi sắp hết; bấm "Đã mua thêm" rồi nhập 30 viên thì hộp sắp hết biến mất và chấm trên tab cũng biến mất. Mở chi tiết thuốc. Chụp màn hình.
- [ ] **Step 5: Commit:** `feat(ui): flat cabinet, medication detail, restock`.

---

### Task 13: Thêm thuốc 2 bước (ảnh, đếm tay, chọn cữ)

**Files:** Create `Medicine/UI/NewMed/NewMedFlow.swift`, `PillCountView.swift`, và `UI/Shared/SlotDosePicker.swift` nếu Task 12 chưa tạo. Modify `CabinetView.swift`, `TodayView.swift` (nút trạng thái trống) và `MedicationDetailView.swift` ("Đã mua thêm").

**Interfaces:**
- Produces:
  - `PillCountView(mode: .new | .restock, onDone: (photos: [Data], count: Int) -> Void)`.
  - `NewMedFlow()`: lưu một `Medication` vào `DoseService.defaultPrescription()`, `startDate` = hôm nay.
- [ ] **Step 1: Viết `PillCountView`** theo Bước 1 của mục "Thêm thuốc: 2 bước" trong spec v3:
  - Hỏi nguồn ảnh: `UIImagePickerController` với `.camera`, ẩn khi không có camera; `PhotosPicker`; hoặc nhập tay.
  - Ảnh 320pt kèm nhãn "Đếm được N viên". Tới Task 14, N luôn là 0 và nhãn ghi "Mẹ nhập số viên nhé".
  - Tên thuốc, ẩn ở chế độ restock.
  - Số viên với nút −/+, cộng thêm "Chụp thêm vỉ khác" và công tắc "Thuốc gói 7 viên".
  - "Tiếp tục" / "Chụp lại".
  - Ảnh lưu dạng JPEG đã thu nhỏ, cạnh dài 1200px, chất lượng 0.8, để giảm chi phí giải mã sau này.
- [ ] **Step 2: Viết Bước 2** bằng `SlotDosePicker`:
  - Dòng tóm tắt theo đúng câu trong spec v3, với Y = `Int(N / X)` lấy phần nguyên.
  - Nút "Lưu thuốc" khoá khi chưa chọn cữ. Bấm vào thì lưu, gọi `didChange`, rồi đóng luồng về Tủ thuốc.
- [ ] **Step 3: Nối các nút.** "+ Thêm thuốc" ở Tủ thuốc, nút trống "Thêm thuốc" ở Hôm nay (đổi chữ từ "Thêm đơn thuốc"), và "Đã mua thêm" ở chế độ restock, nút này gọi `restock(med, pills:)`.
- [ ] **Step 4: Kiểm tra trên simulator.**
  - Xoá app để không còn dữ liệu.
  - Thêm thuốc: nhập tay 30 viên; chọn Sáng 1 và Tối 1. Dòng tóm tắt phải là "Mỗi ngày 2 viên. 30 viên đủ khoảng 15 ngày.".
  - Lưu xong, Tủ thuốc có thuốc đó và Hôm nay hiện cữ.
  - Thêm một ảnh qua `xcrun simctl addmedia` rồi chọn nó.
  - Chụp màn hình.
- [ ] **Step 5: Commit:** `feat(ui): two-step add medication flow`.

---

### Task 14: Đếm viên trên máy (Vision)

**Files:** Create `Medicine/UI/NewMed/PillCounter.swift`. Modify `PillCountView.swift`.

**Interfaces:**
- Produces: `enum PillCounter { static func detect(in image: CGImage) async throws -> [CGRect] }`. Các hộp chuẩn hoá về 0…1, gốc toạ độ ở góc trên bên trái.

- [ ] **Step 1: Viết `PillCounter`.**
  - Dùng Vision `GenerateForegroundInstanceMaskRequest`. Số viên là `observation.allInstances.count`.
  - Hộp của từng instance tính bằng cách quét `instanceMask`.
  - Không có observation thì trả `[]`.
  - Thêm comment `ponytail:`: vỉ thuốc chưa tách thường bị đếm thành 1, mẹ sửa bằng +/−. Nếu sai nhiều thì đổi sang một mô hình Core ML riêng.
- [ ] **Step 2: Nối vào `PillCountView`.**
  - Vẽ vòng tròn accent cho từng hộp, nhãn "Đếm được N viên".
  - Mỗi ảnh có số đếm riêng; tổng mặc định là tổng các số đếm, mẹ sửa bằng +/−.
  - Đếm lỗi thì hiện "Không đếm được, mẹ nhập số viên nhé" và để tổng bằng 0.
- [ ] **Step 3: Kiểm tra trên simulator.** `xcrun simctl addmedia` một ảnh có vài viên thuốc rời, chọn ảnh đó. Phải có các vòng đánh dấu, số đếm sửa được, và tổng chảy sang Bước 2. Chụp màn hình. Số đếm có lệch thì vẫn chấp nhận, miễn sửa được.
- [ ] **Step 5: Commit:** `feat(photo): on-device pill counting with manual correction`.

---

## Kết thúc

- [ ] Chạy `swift test --package-path Packages/MedicineCore`. Kết quả mong đợi: toàn bộ PASS.
- [ ] Build sạch, không có cảnh báo mới.
- [ ] Đi qua checklist "Review Focus" trên simulator.
