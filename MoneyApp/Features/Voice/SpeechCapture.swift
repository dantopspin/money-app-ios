import AVFoundation
import Observation
import Speech

/// Live speech-to-text with Apple's recogniser, on device when supported.
/// Audio and recognition callbacks run off the main actor, so they're created
/// in `nonisolated` helpers and hop back with `Task { @MainActor in }`.
@MainActor
@Observable
final class SpeechCapture {
    enum Status: Equatable {
        case idle
        case listening
        case denied
        case unavailable
        case interrupted
        case unrecognized
        case failed(String)
    }

    private(set) var transcript = ""
    private(set) var status: Status = .idle
    /// Monotonic counter incremented when a live session emits recognized text.
    private(set) var transcriptRevision = 0
    /// 0...1, for the mic animation.
    private(set) var level: Double = 0

    private let engine = AVAudioEngine()
    @ObservationIgnored private var sessionID: UUID?
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    private let recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var sessionActive = false
    @ObservationIgnored private var audioObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var finalizationTask: Task<Void, Never>?

    /// The language chosen in Settings → Voice language, or the phone's language.
    static var preferredLocale: Locale {
        let saved = UserDefaults.standard.string(forKey: VoiceLanguage.storageKey) ?? ""
        return saved.isEmpty ? .current : Locale(identifier: saved)
    }

    init(locale: Locale = SpeechCapture.preferredLocale) {
        recognizer = SFSpeechRecognizer(locale: locale)
    }

    var isListening: Bool { status == .listening }

    func toggle() async {
        if sessionID != nil {
            stop()
        } else {
            await start()
        }
    }

    func start() async {
        guard sessionID == nil else { return }
        let id = UUID()
        sessionID = id
        guard let recognizer, recognizer.isAvailable else {
            sessionID = nil
            status = .unavailable
            return
        }
        let speechAllowed = await SpeechCapture.requestSpeechPermission()
        guard sessionID == id else { return }
        guard speechAllowed else {
            sessionID = nil
            status = .denied
            return
        }
        let micAllowed = await AVAudioApplication.requestRecordPermission()
        guard sessionID == id else { return }
        guard micAllowed else {
            sessionID = nil
            status = .denied
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            sessionActive = true
            observeAudioChanges(id: id)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            self.request = request

            try SpeechCapture.installTap(on: engine.inputNode, request: request) { [weak self] level in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.level = level
                }
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()

            transcript = ""
            status = .listening
            task = SpeechCapture.recognize(with: recognizer, request: request) { [weak self] text, isFinal, failed in
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.handle(text: text, isFinal: isFinal, failed: failed)
                }
            }
        } catch {
            status = .failed(error.localizedDescription)
            teardown()
        }
    }

    /// Ends audio capture and gives the recognizer a short window to flush trailing words.
    func stop() {
        guard status == .listening else {
            teardown()
            return
        }
        let activeSession = sessionID
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        level = 0
        request?.endAudio()
        finalizationTask?.cancel()
        finalizationTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(900)) } catch { return }
            guard let self, self.sessionID == activeSession else { return }
            self.teardown()
            if self.status == .listening { self.status = .idle }
        }
    }

    /// Aborts recognition immediately (used when dismissing the sheet).
    func cancel() {
        teardown()
        if status == .listening {
            status = .idle
        }
    }

    /// Ends active recognition due to an audio interruption or route loss, preserving
    /// any text already captured while surfacing an accurate status to the user.
    func interrupt() {
        let wasListening = status == .listening
        teardown()
        if wasListening {
            status = .interrupted
        }
    }

    /// Testable entry point for recognition callbacks; ignores callbacks whose session token is stale.
    func receiveRecognition(session: UUID, text: String?, isFinal: Bool, failed: Bool) {
        guard sessionID == session else { return }
        handle(text: text, isFinal: isFinal, failed: failed)
    }

    private func handle(text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty {
            transcript = text
            transcriptRevision &+= 1
        }
        if isFinal || failed {
            teardown()
            if status == .listening {
                status = failed && transcript.isEmpty ? .unrecognized : .idle
            }
        }
    }

    private func observeAudioChanges(id: UUID) {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        let inactiveNotification: Notification.Name
        if #available(iOS 27.0, *) {
            inactiveNotification = AVAudioSession.didBecomeInactiveNotification
        } else {
            inactiveNotification = AVAudioSession.interruptionNotification
        }
        audioObservers = [inactiveNotification, AVAudioSession.routeChangeNotification].map { name in
            center.addObserver(forName: name, object: session, queue: nil) { [weak self] notification in
                if name == AVAudioSession.routeChangeNotification {
                    guard let reason = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                          reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue || reason == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue else { return }
                } else if name == AVAudioSession.interruptionNotification {
                    guard let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          type == AVAudioSession.InterruptionType.began.rawValue else { return }
                }
                Task { @MainActor in
                    guard let self, self.sessionID == id else { return }
                    self.interrupt()
                }
            }
        }
    }

    private func teardown() {
        finalizationTask?.cancel()
        finalizationTask = nil
        sessionID = nil
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        task?.cancel()
        task = nil
        request = nil
        level = 0
        for observer in audioObservers { NotificationCenter.default.removeObserver(observer) }
        audioObservers.removeAll()
        if sessionActive {
            sessionActive = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: Off-main helpers

    private nonisolated static func requestSpeechPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func installTap(
        on input: AVAudioInputNode,
        request: SFSpeechAudioBufferRecognitionRequest,
        onLevel: @escaping @Sendable (Double) -> Void
    ) throws {
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate.isFinite, format.sampleRate > 0, format.channelCount > 0 else {
            throw CocoaError(.featureUnsupported)
        }
        // The iOS 27 tap takes 100–400 ms buffers; 100 ms keeps the level meter lively.
        let frames = AVAudioFrameCount(max(4_800, format.sampleRate * 0.1))
        // The request is only appended to from the audio thread while it's live.
        nonisolated(unsafe) let request = request
        if #available(iOS 27.0, *) {
            try input.installAudioTap(onBus: 0, bufferSize: frames, format: format) { buffer, _ in
                // The tap hands over a read-only buffer; the recogniser takes a mutable copy.
                let copy = AVAudioPCMBuffer(copying: buffer)
                request.append(copy)
                onLevel(SpeechCapture.rmsLevel(of: copy))
            }
        } else {
            input.installTap(onBus: 0, bufferSize: frames, format: format) { buffer, _ in
                request.append(buffer)
                onLevel(SpeechCapture.rmsLevel(of: buffer))
            }
        }
    }

    private nonisolated static func recognize(
        with recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onUpdate: @escaping @Sendable (String?, Bool, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            onUpdate(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }

    private nonisolated static func rmsLevel(of buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) {
            sum += channel[index] * channel[index]
        }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return Double(min(1, rms * 12))
    }
}
