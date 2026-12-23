import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class AudioPracticeService: NSObject, ObservableObject {
    struct CompletedAudio {
        let url: URL
        let isTemporary: Bool
    }

    @Published private(set) var isRecording = false
    @Published private(set) var isPreparingRecording = false
    @Published private(set) var isPlaying = false
    @Published private(set) var isPreparingPlayback = false
    @Published private(set) var isImporting = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var audioURL: URL?
    @Published private(set) var isTranscribing = false
    @Published var message: String?
    @Published private(set) var permissionDenied = false

    private var recorder: AVAudioRecorder?
    private var recordingCompletion: (() -> Void)?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var ownedFile: URL?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionTimeout: Task<Void, Never>?
    private var localRecognitionTask: Task<Void, Never>?
    private let transcriber: any AudioTranscribing
    private var recognitionID = UUID()
    private var recordingRequestID = UUID()
    private var importID = UUID()
    private var playbackRequestID = UUID()
    private var sessionMayBeActive = false
    private static let sessionQueue = DispatchQueue(label: "SightSpeak.audio-session")
    private var interruptionObserver: NSObjectProtocol?

    init(transcriber: any AudioTranscribing = PracticeAPI()) {
        self.transcriber = transcriber
        super.init()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.interrupt() }
        }
    }

    deinit {
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
    }

    var isBusy: Bool { isRecording || isPreparingRecording || isPreparingPlayback || isImporting || isTranscribing }

    @discardableResult
    func startRecording(limit: Int, onFinished: (() -> Void)? = nil) async -> Bool {
        guard !isBusy else { return false }
        let requestID = UUID()
        recordingRequestID = requestID
        isPreparingRecording = true
        permissionDenied = false
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard recordingRequestID == requestID, !Task.isCancelled else {
            if recordingRequestID == requestID { isPreparingRecording = false }
            return false
        }
        guard allowed else {
            isPreparingRecording = false
            permissionDenied = true
            message = "麦克风权限未开启。可以在设置中开启、导入音频或手动输入英文回答。"
            return false
        }

        stopPlayback()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        do {
            try await activateSession(category: .playAndRecord, options: [.defaultToSpeaker])
            guard recordingRequestID == requestID, !Task.isCancelled else {
                if recordingRequestID == requestID {
                    isPreparingRecording = false
                    deactivateSession()
                }
                return false
            }
            isPreparingRecording = false
            let newRecorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            guard newRecorder.record(forDuration: TimeInterval(limit)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            if let ownedFile { try? FileManager.default.removeItem(at: ownedFile) }
            ownedFile = url
            audioURL = nil
            message = nil
            recorder = newRecorder
            recordingCompletion = onFinished
            isRecording = true
            elapsed = 0
            startTimer()
            return true
        } catch {
            try? FileManager.default.removeItem(at: url)
            guard recordingRequestID == requestID else { return false }
            isPreparingRecording = false
            deactivateSession()
            message = "无法开始录音：\(error.localizedDescription)"
            return false
        }
    }

    func stopRecording(notifyCompletion: Bool = true) {
        guard let recorder else { return }
        let completion = recordingCompletion
        recordingCompletion = nil
        elapsed = max(elapsed, recorder.currentTime)
        recorder.stop()
        stopTimer()
        isRecording = false
        audioURL = recorder.url
        self.recorder = nil
        deactivateSession()
        if notifyCompletion { completion?() }
    }

    func selectSample(_ url: URL?) {
        reset()
        audioURL = url
        if url == nil { message = "示范音频不可用，可使用文本回答。" }
    }

    /// Import into an app-owned temporary file without discarding the current
    /// recording until the replacement is valid and ready.
    @discardableResult
    func importAudio(from url: URL) async -> Bool {
        guard !isBusy else { return false }
        stopPlayback()
        let id = UUID()
        importID = id
        isImporting = true
        permissionDenied = false
        message = nil
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        do {
            try await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try FileManager.default.copyItem(at: url, to: destination)
                let file = try AVAudioFile(forReading: destination)
                guard file.length > 0 else { throw CocoaError(.fileReadCorruptFile) }
            }.value
            guard importID == id, !Task.isCancelled else {
                try? FileManager.default.removeItem(at: destination)
                if importID == id { isImporting = false }
                return false
            }
            reset()
            ownedFile = destination
            audioURL = destination
            message = "音频已导入，可回放或转写。"
            return true
        } catch {
            try? FileManager.default.removeItem(at: destination)
            guard importID == id else { return false }
            isImporting = false
            message = "无法导入音频，请选择可播放的音频文件。"
            return false
        }
    }

    func togglePlayback() async {
        if isPlaying {
            stopPlayback()
            return
        }
        guard !isBusy, let audioURL else { return }
        let id = UUID()
        playbackRequestID = id
        isPreparingPlayback = true
        do {
            try await activateSession(category: .playback)
            guard playbackRequestID == id, !Task.isCancelled else {
                if playbackRequestID == id { stopPlayback() }
                return
            }
            player = try AVAudioPlayer(contentsOf: audioURL)
            isPreparingPlayback = false
            isPlaying = player?.play() ?? false
            if isPlaying {
                startTimer()
            } else {
                stopPlayback()
                message = "无法播放该音频。"
            }
        } catch {
            guard playbackRequestID == id else { return }
            stopPlayback()
            message = "无法播放音频：\(error.localizedDescription)"
        }
    }

    func stopPlayback() {
        guard player != nil || isPlaying || isPreparingPlayback else { return }
        playbackRequestID = UUID()
        player?.stop()
        player = nil
        isPlaying = false
        isPreparingPlayback = false
        stopTimer()
        deactivateSession()
    }

    func transcribe(onResult: @escaping (String) -> Void) async {
        guard let audioURL, !isBusy else { return }
        stopPlayback()
        let id = UUID()
        recognitionID = id
        isTranscribing = true
        permissionDenied = false
        message = nil

        #if targetEnvironment(simulator)
        // Simulator system speech can report availability yet fail to initialize.
        // The local Mac proxy performs inference without sending audio upstream.
        startLocalTranscription(audioURL: audioURL, id: id, onResult: onResult)
        #else
        await startSystemTranscription(audioURL: audioURL, id: id, localFailure: nil, onResult: onResult)
        #endif
    }

    private func startLocalTranscription(audioURL: URL, id: UUID, onResult: @escaping (String) -> Void) {
        message = "正在使用本机语音模型转写…"
        localRecognitionTask = Task { [weak self, transcriber] in
            do {
                let text = try await transcriber.transcribe(audioURL: audioURL)
                try Task.checkCancellation()
                guard let self, self.recognitionID == id else { return }
                self.clearRecognition()
                self.message = "转写完成（本机识别），请确认英文文本。"
                onResult(text)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.recognitionID == id, !Task.isCancelled else { return }
                let failure = (error as? PracticeRequestFailure) ?? .transcriptionUnavailable
                if ["NO_SPEECH", "INVALID_AUDIO"].contains(failure.code) {
                    self.cancelTranscription(message: "转写未完成：\(failure.message)")
                    return
                }
                self.message = "本机转写暂不可用，正在尝试系统识别…"
                await self.startSystemTranscription(audioURL: audioURL, id: id, localFailure: failure.message, onResult: onResult)
            }
        }
    }

    private func startSystemTranscription(audioURL: URL, id: UUID, localFailure: String?,
                                          onResult: @escaping (String) -> Void) async {
        func failureMessage(_ reason: String) -> String {
            [localFailure, reason, "你可以重试或手动输入英文回答。"].compactMap { $0 }.joined(separator: " ")
        }
        recognitionTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.recognitionID == id, self.isTranscribing else { return }
            self.cancelTranscription(message: "转写超时。 " + failureMessage("系统语音识别未及时响应。"))
        }
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard recognitionID == id, !Task.isCancelled else { return }
        guard status == .authorized else {
            permissionDenied = true
            cancelTranscription(message: "语音识别权限未开启。 " + failureMessage("可在设置中开启系统语音识别。"))
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            cancelTranscription(message: "系统英语转写当前不可用。 " + failureMessage(""))
            return
        }
        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        speechRecognizer = recognizer
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.recognitionID == id else { return }
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.clearRecognition()
                    self.message = text.isEmpty ? "转写未识别到英文，请重试或手动输入。" : "转写完成，请确认英文文本。"
                    if !text.isEmpty { onResult(text) }
                } else if let error {
                    let native = error as NSError
                    let reason = native.domain == "kLSRErrorDomain" && native.code == 300
                        ? "系统英语识别器初始化失败。" : "系统转写未完成：\(error.localizedDescription)。"
                    self.cancelTranscription(message: "转写未完成。 " + failureMessage(reason))
                }
            }
        }
    }

    func cancelTranscription(message: String = "已取消转写。你可以手动输入英文回答。") {
        clearRecognition()
        self.message = message
    }

    private func clearRecognition() {
        recognitionID = UUID()
        localRecognitionTask?.cancel()
        localRecognitionTask = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        speechRecognizer = nil
        recognitionTimeout?.cancel()
        recognitionTimeout = nil
        isTranscribing = false
    }

    /// Conversation navigation and system audio interruptions preserve a
    /// completed recording, while stopping microphone/playback/recognition.
    func interrupt() {
        if isPreparingRecording {
            recordingRequestID = UUID()
            isPreparingRecording = false
            if !isPlaying { deactivateSession() }
        }
        if isRecording {
            stopRecording(notifyCompletion: false)
            message = "录音已中断，已有录音可回放或重新录制。"
        } else if isPlaying || isPreparingPlayback {
            stopPlayback()
            message = "回放已中断，可以重新播放。"
        }
        if isTranscribing { cancelTranscription(message: "转写已中断，你可以重试或手动输入。") }
    }

    /// On a successful submission, transfer ownership of the round's audio to
    /// the session. A failed or cancelled request keeps the original recording.
    func takeCompletedAudio() -> CompletedAudio? {
        guard let audioURL, !isBusy else { return nil }
        let completed = CompletedAudio(url: audioURL, isTemporary: ownedFile == audioURL)
        if completed.isTemporary { ownedFile = nil }
        reset()
        return completed
    }

    func reset() {
        recordingRequestID = UUID()
        importID = UUID()
        playbackRequestID = UUID()
        clearRecognition()
        recorder?.stop()
        recorder = nil
        recordingCompletion = nil
        player?.stop()
        player = nil
        stopTimer()
        if let ownedFile { try? FileManager.default.removeItem(at: ownedFile) }
        ownedFile = nil
        audioURL = nil
        elapsed = 0
        isRecording = false
        isPreparingRecording = false
        isPlaying = false
        isPreparingPlayback = false
        isImporting = false
        permissionDenied = false
        message = nil
        deactivateSession()
    }

    private func activateSession(category: AVAudioSession.Category, options: AVAudioSession.CategoryOptions = []) async throws {
        // Serialize activation/deactivation off the UI thread on every supported iOS version.
        // Reset queues deactivation after any pending activation, and request IDs
        // prevent an obsolete completion from starting a recorder or player.
        sessionMayBeActive = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Self.sessionQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(category, mode: .default, options: options)
                    try session.setActive(true)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func deactivateSession() {
        guard sessionMayBeActive else { return }
        sessionMayBeActive = false
        Self.sessionQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isRecording {
                    self.elapsed = max(self.elapsed, self.recorder?.currentTime ?? 0)
                    if self.recorder?.isRecording == false { self.stopRecording() }
                } else if self.isPlaying, self.player?.isPlaying == false {
                    self.stopPlayback()
                }
            }
        }
    }
}
