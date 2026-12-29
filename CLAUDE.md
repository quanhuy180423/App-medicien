# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Medicine is an offline iOS 26 app (SwiftUI + SwiftData + AlarmKit) that reminds an elderly user to take medication by "slot" (Sáng/Trưa/Tối) and prevents double-dosing. All user-facing text is Vietnamese; code comments are Vietnamese too, so keep new comments and UI strings in Vietnamese. No accounts, server or network. Design docs live in `docs/` (`docs/2026-10-15-medication-reminder-design.md` is the product spec; `docs/superpowers/specs|plans` hold per-feature specs and plans, also in Vietnamese).

## Commands

- Core logic tests (fast, no simulator): `cd Packages/MedicineCore && swift test`
  - Single suite or test: `swift test --filter PillBlobsTests` (Swift Testing, `import Testing`; filter by suite or test function name).
- App build/run: Xcode project `Medicine.xcodeproj`, scheme `Medicine` (the `MedicineCore` scheme also exists). There is no app-level test target. Prefer the XcodeBuildMCP tools; call `session_show_defaults` first.
- Demo data: launch a Debug build with the argument `-seedDemo`. This wipes all SwiftData models and reseeds (`Medicine/Data/DemoSeed.swift`); it is compiled out of Release.
- No linter is configured.

## Architecture

Two parts: a pure Swift package and the app target that depends on it.

**`Packages/MedicineCore`** (local SPM package, Swift 6.2, iOS/macOS 26): all scheduling and dose-status logic as pure value types with no SwiftData/UIKit, so it is unit-testable with `swift test`. The central type is `Snapshot` (meds + intakes + snoozes + skips + slot times + calendar + reminder settings). Everything is derived from it: `status(of: DoseKey, now:)` returns a `DoseStatus` (`notYet/due/snoozed/taken/partial/skipped/missed`), plus `keys(on:)`, `featured(now:)`, course/plan math, alarm planning (`Alarms.swift`) and pill counting from pixels (`PillBlobs.swift`, tested against PNGs in `Tests/.../Fixtures`). `DoseKey` = (`DayStamp`, `Slot`). Time is always passed in (`now:`, `calendar`), never read from the clock, so tests stay deterministic. Put new business rules here, not in views.

**`Medicine/` (app target, Swift 5 mode)**:
- `Data/Models.swift`: SwiftData `@Model`s. A `Prescription` ("nhóm thuốc") owns `Medication`s and `Course`s (đợt dùng; a group can be reused as a new course, and only meds of an open course are scheduled). Dose records are `IntakeRecord`, `DoseSnooze`, `SkipRecord`, keyed by `dayID` + `slotRaw` strings. `AppModel.container` is the single shared `ModelContainer`, also used by App Intents.
- `Data/DoseService.swift`: `@MainActor` bridge between SwiftData and core. It loads a `Snapshot` (`snapshot()` swallows read errors and shows an empty store; `loadSnapshot()` throws and is what alarm scheduling uses so a read failure stops it rather than cancelling alarms), and performs mutations (`confirm`, `snooze`, undo, course end) then `refreshReminders()`. Views call this rather than mutating models directly.
- `Alarms/`: `AlarmScheduler` (AlarmKit, one alarm per slot with meds, not per med), `LowStockNotifier` (UserNotifications), `DoseIntents.swift` (`LiveActivityIntent`s behind the alarm's "Đã uống" and "Hoãn" buttons; they run without opening the app, build their own `ModelContext(AppModel.container)`, and skip meds that have a spacing warning so the lock screen cannot cause a double-dose).
- `Data/AppSettings.swift`: slot times, snooze and low-stock settings, loaded via `AppSettings.load()`.
- `UI/`: SwiftUI by feature (Today, Cabinet, History, NewMed, Dose, Settings, Shared). `AppRouter`/`AppTab` handle navigation (e.g. alarm to dose screen). `Theme.swift` holds colors and sizes. UI targets an elderly user: large text and buttons, no icon-only buttons, Dynamic Type support.

Entry point `MedicineApp.swift` requests AlarmKit and notification authorization, then calls `refreshReminders()` on launch. `Config/Info.plist` holds the AlarmKit and camera usage strings.

## Conventions

- Shortcuts with a known limit are marked with a `ponytail:` comment explaining the limit; grep for it before changing nearby code.
- Because double-dosing is the failure that matters most, when a rule is ambiguous prefer showing a warning or leaving the choice to the user over silently rescheduling.
