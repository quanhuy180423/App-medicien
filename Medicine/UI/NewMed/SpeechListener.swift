import AVFoundation
import MedicineCore
import Speech

/// Nghe tiếng Việt bằng bộ nhận giọng của iOS, chỉ chạy trên máy: lời nói về thuốc không được gửi đi đâu.
@Observable
final class SpeechListener {
    enum Problem {
        case denied, unavailable, failed

        var text: String {
            switch self {
            case .denied: "App chưa được phép dùng micro và nhận giọng nói. Hãy bật trong Cài đặt, hoặc gõ chữ bên dưới."
            case .unavailable: "Máy này chưa nghe được tiếng Việt. Hãy gõ chữ bên dưới."
            case .failed: "Chưa nghe được gì. Hãy nói lại gần máy hơn, hoặc gõ chữ bên dưới."
            }
        }
    }

    enum State { case idle, starting, listening, finishing }

    private(set) var state = State.idle
    private(set) var problem: Problem?
    private(set) var text = ""

    private var dictation = Dictation()
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// Tăng mỗi lượt nghe: kết quả tới trễ của lượt cũ không được ghi vào lượt mới.
    private var session = 0

    func start() {
        guard state == .idle else { return }
        session += 1
        let id = session
        (state, problem, text, dictation) = (.starting, nil, "", Dictation())
        Task {
            guard await Self.allowed() else { return fail(.denied, id) }
            // Đã đóng màn trong lúc iOS hỏi quyền.
            guard id == session else { return }
            do { try listen(id) } catch { fail(.failed, id) }
        }
    }

    /// "Nói xong": ngừng thu, đợi bộ nhận giọng chốt câu cuối.
    func finish() {
        guard state == .listening else { return }
        state = .finishing
        stopAudio()
        let id = session
        Task {
            try? await Task.sleep(for: .seconds(3))
            if id == session, state == .finishing { end() }
        }
    }

    /// Đóng màn hoặc app xuống nền: bỏ lượt nghe, giữ chữ đã có.
    func cancel() {
        guard state != .idle else { return }
        session += 1
        end()
    }

    private func listen(_ id: Int) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN")), recognizer.supportsOnDeviceRecognition
        else { return fail(.unavailable, id) }
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audio.setActive(true)
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        self.engine = engine
        self.request = request
        // Không có micro thì định dạng rỗng và `installTap` sẽ văng app.
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return fail(.failed, id) }
        Self.tap(engine.inputNode, format: format, into: request)
        engine.prepare()
        try engine.start()
        state = .listening
        task = Self.recognize(recognizer, request) { text, ends, over in
            Task { @MainActor in self.receive(text, ends: ends, over: over, id) }
        }
    }

    private func receive(_ new: String?, ends: Bool, over: Bool, _ id: Int) {
        guard id == session, state == .listening || state == .finishing else { return }
        if let new {
            dictation.update(new, endsUtterance: ends)
            text = dictation.text
        }
        if over { end() }
    }

    private func fail(_ problem: Problem, _ id: Int) {
        guard id == session else { return }
        end()
        self.problem = problem
    }

    private func end() {
        if text.isEmpty, state == .listening || state == .finishing { problem = .failed }
        stopAudio()
        task?.cancel()
        (task, request, state) = (nil, nil, .idle)
    }

    private func stopAudio() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        request?.endAudio()
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // Các khối dưới đây được iOS gọi ngoài luồng chính nên không được thuộc MainActor.

    private nonisolated static func allowed() async -> Bool {
        let speech = await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) } }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private nonisolated static func tap(_ node: AVAudioInputNode, format: AVAudioFormat, into request: SFSpeechAudioBufferRecognitionRequest) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
    }

    private nonisolated static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              onResult: @escaping @Sendable (String?, _ ends: Bool, _ over: Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onResult(result?.bestTranscription.formattedString, result?.speechRecognitionMetadata != nil, error != nil || result?.isFinal == true)
        }
    }
}
