import AVFoundation
import Combine
import Foundation
import Speech

@MainActor
final class AudioPracticeService: NSObject, ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var audioURL: URL?
    @Published private(set) var isTranscribing = false
    @Published var message: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var ownedFile: URL?
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var recognitionID = UUID()
    private var recordingRequestID = UUID()

    func startRecording(limit: Int) async {
        guard !isRecording else { return }
        let requestID = UUID()
        recordingRequestID = requestID
        let allowed = await AVAudioApplication.requestRecordPermission()
        guard recordingRequestID == requestID else { return }
        guard allowed else {
            message = "麦克风不可用。你可以导入音频或手动输入英文回答。"
            return
        }
        reset()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            let newRecorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ])
            ownedFile = url
            guard newRecorder.record(forDuration: TimeInterval(limit)) else {
                throw CocoaError(.fileWriteUnknown)
            }
            recorder = newRecorder
            isRecording = true
            elapsed = 0
            startTimer()
        } catch {
            reset()
            message = "无法开始录音：\(error.localizedDescription)"
        }
    }

    func stopRecording() {
        guard let recorder else { return }
        recorder.stop()
        timer?.invalidate()
        timer = nil
        isRecording = false
        audioURL = recorder.url
        self.recorder = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func selectSample(_ url: URL?) {
        reset()
        audioURL = url
        if url == nil { message = "示范音频不可用，可使用文本回答。" }
    }

    func importAudio(from url: URL) {
        reset()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
            ownedFile = destination
            audioURL = destination
        } catch {
            message = "无法导入音频：\(error.localizedDescription)"
        }
    }

    func togglePlayback() {
        if isPlaying {
            player?.stop()
            isPlaying = false
            timer?.invalidate()
            timer = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return
        }
        guard !isRecording, let audioURL else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            player = try AVAudioPlayer(contentsOf: audioURL)
            isPlaying = player?.play() ?? false
            if isPlaying { startTimer() }
            else { message = "无法播放该音频。" }
        } catch {
            message = "无法播放音频：\(error.localizedDescription)"
        }
    }

    func transcribe(onResult: @escaping (String) -> Void) async {
        guard let audioURL, !isRecording, !isTranscribing else { return }
        if isPlaying { togglePlayback() }
        let id = UUID()
        recognitionID = id
        isTranscribing = true
        message = nil
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            guard let self, self.recognitionID == id, self.isTranscribing else { return }
            self.cancelTranscription(message: "转写超时。你可以重试或手动输入。")
        }
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard recognitionID == id else { return }
        guard status == .authorized,
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            isTranscribing = false
            message = "系统英语转写当前不可用。请手动确认英文文本。"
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
                    self.isTranscribing = false
                    self.recognitionTask = nil
                    self.speechRecognizer = nil
                    self.message = "转写完成，请确认英文文本。"
                    onResult(result.bestTranscription.formattedString)
                } else if let error {
                    self.isTranscribing = false
                    self.recognitionTask = nil
                    self.speechRecognizer = nil
                    self.message = "转写未完成：\(error.localizedDescription)。你可以手动输入。"
                }
            }
        }
    }

    func cancelTranscription(message: String = "已取消转写。你可以手动输入英文回答。") {
        recognitionID = UUID()
        recognitionTask?.cancel()
        recognitionTask = nil
        speechRecognizer = nil
        isTranscribing = false
        self.message = message
    }

    func reset() {
        recordingRequestID = UUID()
        recognitionID = UUID()
        recognitionTask?.cancel()
        recognitionTask = nil
        speechRecognizer = nil
        recorder?.stop()
        recorder = nil
        player?.stop()
        player = nil
        timer?.invalidate()
        timer = nil
        if let ownedFile { try? FileManager.default.removeItem(at: ownedFile) }
        ownedFile = nil
        audioURL = nil
        elapsed = 0
        isRecording = false
        isPlaying = false
        isTranscribing = false
        message = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.isRecording {
                    self.elapsed = self.recorder?.currentTime ?? 0
                    if self.recorder?.isRecording == false { self.stopRecording() }
                } else if self.isPlaying, self.player?.isPlaying == false {
                    self.isPlaying = false
                    self.timer?.invalidate()
                    self.timer = nil
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }
    }
}
