import Foundation
import MedicineCore
import Observation
import SwiftData

/// Động cơ đồng bộ: đẩy hàng đợi rồi kéo phần mới về, chỉ khi có phiên còn hạn. Chưa đăng nhập, "Dùng tiếp trên máy này"
/// hay hết phiên thì vẫn ghi và xếp hàng như thường, chỉ không gọi mạng. Báo thức và ghi liều không bao giờ chờ ở đây.
/// Trạng thái quan sát được cho Cài đặt (T-10): `phase`, `pendingCount`, `lastSyncedAt`; gọi `syncNow()` cho "Đồng bộ ngay".
@Observable
final class SyncEngine {
    static let shared = SyncEngine()
    static let slotTimesDirtyKey = "sync.slotTimesDirty"

    private enum Key {
        static let initialDone = "sync.initialDone"
        static let historyToken = "sync.historyToken"
        static let cursor = "sync.cursor"
        static let lastSyncedAt = "sync.lastSyncedAt"
        static let accountID = "sync.accountID"
        /// Ngẫu nhiên, một lần cho mỗi máy; `reset()` không xoá.
        static let deviceID = "sync.deviceID"
    }

    enum Phase: Equatable { case idle, syncing, failed }

    /// `failed`: lần gần nhất chưa đồng bộ được (mạng, 5xx, 401); dữ liệu trên máy còn nguyên.
    private(set) var phase: Phase = .idle
    /// Số bản ghi (kể cả giờ cữ) chờ đẩy; tính lại từ lịch sử kho nên còn đúng sau khi tắt app (AC-31).
    private(set) var pendingCount = 0
    private(set) var lastSyncedAt = UserDefaults.standard.object(forKey: Key.lastSyncedAt) as? Date
    @ObservationIgnored private var running = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var paused = false
    private var defaults: UserDefaults { .standard }

    /// Sau mỗi lần ghi, vào foreground, vừa đăng nhập: nỗ lực tốt nhất, không chờ.
    func requestSync() {
        Task { await syncNow() }
    }

    /// Ngừng đồng bộ (lúc xoá tài khoản): chờ lượt đang chạy xong rồi mới trả về.
    func pause() async {
        paused = true
        while running { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func resume() {
        paused = false
        requestSync()
    }

    /// Quên mốc "đã đẩy" và con trỏ kéo: lần sau đẩy lại toàn bộ dữ liệu máy. Không xoá dữ liệu, không sinh bia mộ.
    func reset() {
        [Key.initialDone, Key.historyToken, Key.cursor, Key.lastSyncedAt, Key.accountID].forEach(defaults.removeObject)
        lastSyncedAt = nil
        phase = .idle
    }

    /// Đăng nhập vào tài khoản khác tài khoản đã đẩy (tài khoản cũ bị xoá ở máy khác, Q-33) thì đẩy lại từ đầu.
    /// ponytail: máy đăng nhập từ bản cũ chưa lưu id nên chỉ được nhận biết từ lần đăng nhập sau.
    func adopt(accountID: String?) {
        guard let accountID else { return }
        if let old = defaults.string(forKey: Key.accountID), old != accountID { reset() }
        defaults.set(accountID, forKey: Key.accountID)
    }

    /// Một lần đồng bộ; đang chạy thì hẹn chạy thêm một lượt sau đó thay vì chạy song song.
    func syncNow() async {
        refreshPending()
        guard !paused, AccountStore.shared.mode == .signedIn, SessionKeychain.read() != nil else { return }
        guard !running else { again = true; return }
        running = true
        var result = Phase.idle
        repeat {
            again = false
            // Đọc lại mỗi lượt: có thể vừa đăng xuất rồi đăng nhập lại trong lúc lượt trước chạy.
            guard let token = SessionKeychain.read() else { phase = .idle; break }
            let api = SyncAPI(baseURL: AccountConfig.baseURL, token: token)
            phase = .syncing
            result = await runOnce(api)
            phase = result
            refreshPending()
            // Trong vòng lặp: liều ghi lúc đang báo mốc vẫn được đẩy ở lượt sau.
            if result == .idle && !paused { await checkpoint(api) }
        } while again && !paused && result == .idle
        running = false
    }

    /// Nỗ lực tốt nhất: lỗi không đổi trạng thái đồng bộ. Không đếm được thì không gửi, kẻo server tưởng đã đẩy hết
    /// và người thân thấy "Chưa ghi uống" cho liều còn nằm trên máy này.
    private func checkpoint(_ api: SyncAPI) async {
        do {
            let main = AppModel.container.mainContext
            if main.hasChanges { try main.save() }
            let context = Self.context()
            let pending = try pendingTotal(context)
            // Chỉ liều do CHÍNH máy này ghi: máy phụ đồng bộ không được làm mới giờ cập nhật của người thân.
            let lastDose = try context.fetch(FetchDescriptor<IntakeRecord>()).filter { $0.fromSync != true }.map(\.takenAt).max()
            let deviceID = defaults.string(forKey: Key.deviceID) ?? UUID().uuidString
            defaults.set(deviceID, forKey: Key.deviceID)
            try await api.checkpoint(deviceID: deviceID, timeZone: TimeZone.current.identifier, pendingChanges: pending, lastDoseAt: lastDose)
        } catch { DoseService.log("checkpoint failed", error) }
    }

    func refreshPending() {
        do { pendingCount = try pendingTotal(Self.context()) } catch { DoseService.log("pending count failed", error) }
    }

    private func pendingTotal(_ context: ModelContext) throws -> Int {
        let pending = try outbox(context, withToken: false)
        return Set(pending.refs).count + (pending.pushTimes ? 1 : 0)
    }

    /// Context riêng (như App Intent) để không đụng model giao diện đang giữ; mọi lần ghi của nó là áp dụng từ server,
    /// nên mang tác giả `sync` và không bị đẩy lại.
    private static func context() -> ModelContext {
        let context = ModelContext(AppModel.container)
        context.autosaveEnabled = false
        context.author = SyncStore.author
        return context
    }

    private func runOnce(_ api: SyncAPI) async -> Phase {
        let main = AppModel.container.mainContext
        do {
            // Thay đổi giao diện chưa lưu được lưu dưới tên người dùng để vào hàng đợi lần này.
            if main.hasChanges { try main.save() }
            let context = Self.context()
            let pending = try outbox(context, withToken: true)
            var changes = try Sync.outgoing(touched: pending.refs, current: pending.records.data)
            let times = AppSettings.load().times
            if pending.pushTimes { changes.append(SyncChange(kind: .slotTimes, id: "slot_times", data: try JSONValue(encoding: times))) }
            // Lỗi giữa chừng: chưa lưu token nên lần sau đẩy lại cả hàng đợi; server idempotent theo id.
            try await Sync.push(changes, via: api)
            commit(token: pending.last, pushedTimes: pending.pushTimes ? times : nil)

            let pulled = try await Sync.pullAll(from: defaults.string(forKey: Key.cursor), via: api)
            // Áp dụng trên chính context của giao diện (đang ở luồng chính, không chờ giữa chừng) để quan hệ và các
            // @Query của view cập nhật đúng: xoá bằng context khác để lại model đã xoá trong `course.meds` của giao diện,
            // và view đọc nó thì văng app.
            // Từ đây tới hết `apply` không chờ: thao tác làm trong lúc gọi mạng giữ nguyên, lượt sau đẩy đi.
            if main.hasChanges { try main.save() }
            let pendingNow = Set(try outbox(Self.context(), withToken: false).refs)
            let incoming = Sync.applicable(pulled.changes, pending: pendingNow)
            if incoming.count < pulled.changes.count { again = true }
            if !incoming.isEmpty { try apply(incoming, main) }
            // Con trỏ lưu sau khi đã áp dụng xong; tắt app giữa chừng thì kéo lại, áp dụng lại vô hại.
            defaults.set(pulled.cursor, forKey: Key.cursor)
            lastSyncedAt = .now
            defaults.set(lastSyncedAt, forKey: Key.lastSyncedAt)
            if !incoming.isEmpty { await DoseService(context: main).refreshReminders() }
            return .idle
        } catch SyncError.unauthorized {
            // 401 của token cũ không được làm hỏng phiên vừa đăng nhập lại.
            if SessionKeychain.read() == api.token { AccountStore.shared.sessionRejected() }
            return .failed
        } catch {
            DoseService.log("sync failed", error)
            return .failed
        }
    }

    private struct Outbox {
        var records: LocalRecords
        var refs: [SyncRef]
        var last: DefaultHistoryToken?
        var pushTimes: Bool
    }

    /// Lần đầu (người dùng cũ, máy mới): mọi bản ghi đang có. Sau đó: bản ghi đổi trong lịch sử kho sau token đã đẩy.
    /// Giờ cữ không nằm trong SwiftData nên dùng cờ riêng; lần đầu chỉ đẩy khi đã đổi khỏi mặc định, để máy mới
    /// không đè giờ cữ của máy cũ (AC-34).
    private func outbox(_ context: ModelContext, withToken: Bool) throws -> Outbox {
        let records = try LocalRecords(context)
        let dirtyTimes = defaults.bool(forKey: Self.slotTimesDirtyKey)
        guard defaults.bool(forKey: Key.initialDone) else {
            // Token đọc trước khi chụp: thay đổi xen giữa bị đẩy hai lần (vô hại), không bao giờ bị sót.
            let token = withToken ? try SyncStore.latestToken(context) : nil
            return Outbox(records: records, refs: records.refs, last: token,
                          pushTimes: dirtyTimes || AppSettings.load().times != .standard)
        }
        let saved = defaults.data(forKey: Key.historyToken).flatMap { try? JSONDecoder().decode(DefaultHistoryToken.self, from: $0) }
        let (refs, last) = try SyncStore.touched(context, after: saved, records: records)
        return Outbox(records: records, refs: refs, last: last, pushTimes: dirtyTimes)
    }

    private func commit(token: DefaultHistoryToken?, pushedTimes: SlotTimes?) {
        if let token, let data = try? JSONEncoder().encode(token) { defaults.set(data, forKey: Key.historyToken) }
        defaults.set(true, forKey: Key.initialDone)
        if let pushedTimes, AppSettings.load().times == pushedTimes { defaults.set(false, forKey: Self.slotTimesDirtyKey) }
    }

    /// Ghi với tác giả `sync` để lần sau không đẩy lại chính thay đổi vừa kéo về. Chạy liền một mạch ở luồng chính
    /// nên không có thay đổi giao diện nào xen vào giữa lúc đổi tác giả.
    func apply(_ changes: [SyncChange], _ context: ModelContext) throws {
        // Thay đổi của người dùng chưa lưu thì lưu trước dưới tên người dùng, để không mang tác giả `sync` và bị bỏ khỏi hàng đợi.
        if context.hasChanges { try context.save() }
        let previous = context.author
        context.author = SyncStore.author
        defer { context.author = previous }
        do {
            try SyncStore.apply(changes, to: context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        // Giờ cữ sửa trên máy này mà chưa đẩy được thì giữ bản của máy này (sẽ đẩy ở lần sau và thắng).
        if let change = changes.last(where: { $0.kind == .slotTimes }), !defaults.bool(forKey: Self.slotTimesDirtyKey),
           let times = try? change.data?.decode(SlotTimes.self), times.isOrdered {
            var settings = AppSettings.load()
            settings.times = times
            settings.save(fromSync: true)
        }
    }
}
