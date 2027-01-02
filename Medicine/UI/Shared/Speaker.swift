import AVFoundation
import MedicineCore
import Observation

/// Đọc to bằng giọng có sẵn trong máy, không cần mạng.
@MainActor @Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    private(set) var speaking = false
    /// Máy không có giọng của thứ tiếng app đang hiện thì ẩn nút: giọng khác tiếng đọc tên thuốc và số viên sẽ gây hiểu nhầm.
    @ObservationIgnored let voice = AVSpeechSynthesisVoice(language: AppLanguage.isEnglish ? "en-US" : "vi-VN")
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Đang đọc thì dừng; không thì đọc `text`.
    func toggle(_ text: String) {
        if speaking { return stop() }
        // `.playback`: bấm nút là muốn nghe, kể cả khi máy gạt im lặng.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, options: .duckOthers)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { DoseService.log("audio session failed", error) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        speaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard speaking else { return }
        synthesizer.stopSpeaking(at: .immediate)
        ended()
    }

    private func ended() {
        speaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in if !self.synthesizer.isSpeaking { self.ended() } }
    }
}
