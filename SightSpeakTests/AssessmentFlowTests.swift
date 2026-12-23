import AVFoundation
import XCTest
@testable import SightSpeak

private struct FixedSceneService: SceneGenerating {
    let task: SceneTask
    func generateScene(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) async throws -> SceneTask { task }
}

private actor ControlledInterviewService: InterviewEvaluating {
    private var requests: [InterviewRequest] = []
    private var continuations: [UUID: CheckedContinuation<InterviewFeedback, Error>] = [:]

    func evaluate(_ request: InterviewRequest) async throws -> InterviewFeedback {
        requests.append(request)
        return try await withCheckedThrowingContinuation { continuations[request.requestId] = $0 }
    }

    func request(at index: Int) async throws -> InterviewRequest {
        for _ in 0..<200 {
            if requests.indices.contains(index) { return requests[index] }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw PracticeRequestFailure.timeout
    }

    func count() -> Int { requests.count }

    func complete(_ request: InterviewRequest, with result: Result<InterviewFeedback, Error>) {
        continuations.removeValue(forKey: request.requestId)?.resume(with: result)
    }
}

private struct RecordingTranscriber: AudioTranscribing {
    func transcribe(audioURL: URL) async throws -> String { "People are walking along a path." }
}

@MainActor
final class InterviewStateTests: XCTestCase {
    private func prepare(_ model: PracticeViewModel) async throws {
        await model.chooseLiveSample().value
        await (try XCTUnwrap(model.beginPractice())).value
    }

    func testFinalRequestContainsThreeFixedAnswersAndRetryPreservesDraft() async throws {
        let scenario = try DemoPracticeService().interviewScenario(level: .cet4)
        let service = ControlledInterviewService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), interviewService: service)
        try await prepare(model)
        let sessionID = try XCTUnwrap(model.session?.id)
        for answer in scenario.answers.prefix(2) {
            model.transcript = answer.transcript
            XCTAssertNil(model.submit())
        }
        let count = await service.count()
        XCTAssertEqual(count, 0)
        XCTAssertEqual(model.currentRound, 3)
        XCTAssertNil(model.session?.feedback)
        XCTAssertTrue(model.library.history.isEmpty)
        model.transcript = scenario.answers[2].transcript
        let first = try XCTUnwrap(model.submit())
        let original = try await service.request(at: 0)
        XCTAssertEqual(original.answers, scenario.answers)
        XCTAssertEqual(original.sessionId, sessionID)
        XCTAssertEqual(original.task, scenario.task)
        XCTAssertNil(model.submit())
        model.cancelAssessment()
        XCTAssertEqual(model.transcript, scenario.answers[2].transcript)
        XCTAssertEqual(model.session?.answers.count, 2)
        let retry = try XCTUnwrap(model.submit())
        let renewed = try await service.request(at: 1)
        XCTAssertNotEqual(renewed.requestId, original.requestId)
        await service.complete(original, with: .success(scenario.feedback))
        await first.value
        XCTAssertTrue(model.submittingAssessment)
        XCTAssertTrue(model.library.history.isEmpty)
        await service.complete(renewed, with: .failure(PracticeRequestFailure.unavailable))
        await retry.value
        XCTAssertEqual(model.assessmentFailure, .unavailable)
        XCTAssertEqual(model.transcript, scenario.answers[2].transcript)
        let again = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 2)
        await service.complete(request, with: .success(scenario.feedback))
        await again.value
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.session?.feedback, scenario.feedback)
        XCTAssertEqual(model.library.history.first?.interview?.answers, scenario.answers)
        XCTAssertEqual(model.library.history.count, 1)
        model.finish()
        XCTAssertEqual(model.step, .home)
        XCTAssertNil(model.session)
    }

    func testInvalidAndCancelledFeedbackNeverPersist() async throws {
        let scenario = try DemoPracticeService().interviewScenario(level: .cet4)
        let service = ControlledInterviewService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), interviewService: service)
        try await prepare(model)
        model.transcript = " "
        XCTAssertNil(model.submit())
        model.transcript = String(repeating: "a", count: 4001)
        XCTAssertNil(model.submit())
        for answer in scenario.answers.prefix(2) {
            model.transcript = answer.transcript
            model.submit()
        }
        model.transcript = scenario.answers[2].transcript
        let submission = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 0)
        let invalid = InterviewFeedback(goalResults: [], vocabularyResults: [], suggestions: [],
                                        summary: "incomplete", exampleAnswer: "Example.")
        await service.complete(request, with: .success(invalid))
        await submission.value
        XCTAssertEqual(model.assessmentFailure, .invalidAssessment)
        XCTAssertTrue(model.library.history.isEmpty)
        let retry = try XCTUnwrap(model.submit())
        let pending = try await service.request(at: 1)
        model.finish()
        await service.complete(pending, with: .success(scenario.feedback))
        await retry.value
        XCTAssertEqual(model.step, .home)
        XCTAssertTrue(model.library.history.isEmpty)
    }

    func testStorageFailureRetainsCompleteInterviewForLocalRetry() async throws {
        var canSave = false
        let store = LearningStore(makeContainer: { try LearningStore.makeContainer(inMemory: true) }, commit: { context in
            guard canSave else { throw LearningDataError.unavailable }
            try context.save()
        })
        let scenario = try DemoPracticeService().interviewScenario(level: .cet4)
        let service = ControlledInterviewService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), interviewService: service, library: store)
        try await prepare(model)
        for answer in scenario.answers.prefix(2) {
            model.transcript = answer.transcript
            model.submit()
        }
        model.transcript = scenario.answers[2].transcript
        let submission = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 0)
        await service.complete(request, with: .success(scenario.feedback))
        await submission.value
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.pendingLearningCount, 1)
        XCTAssertTrue(store.history.isEmpty)
        model.finish()
        XCTAssertTrue(model.confirmUnsavedExit)
        model.cancelUnsavedExit()
        canSave = true
        model.retryLearningSave()
        XCTAssertEqual(model.pendingLearningCount, 0)
        XCTAssertEqual(store.history.first?.interview?.answers.count, 3)
        model.toggleFocusWord("cet:path")
        XCTAssertTrue(store.isFocused("cet:path"))
        model.finish()
        XCTAssertEqual(model.step, .home)
    }

    func testAutomaticTranscriptionAfterStoppingRecording() async throws {
        let scenario = try DemoPracticeService().interviewScenario(level: .cet4)
        let audio = AudioPracticeService(transcriber: RecordingTranscriber())
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), audio: audio)
        try await prepare(model)
        await model.toggleRecording()
        guard audio.isRecording else { throw XCTSkip(audio.message ?? "Simulator microphone unavailable") }
        try await Task.sleep(for: .milliseconds(350))
        await model.toggleRecording()
        for _ in 0..<100 {
            if model.transcript == "People are walking along a path." { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.transcript, "People are walking along a path.")
        let recording = try XCTUnwrap(audio.audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recording.path))
        model.submit()
        XCTAssertEqual(model.currentRound, 2)
        XCTAssertNil(audio.audioURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: recording.path))
        model.finish()
    }
}

final class AudioSessionTests: XCTestCase {
    @MainActor
    func testLeavingDuringPlaybackPreparationDoesNotRestoreAudio() async throws {
        let sample = try XCTUnwrap(DemoPracticeService().scenario(level: .cet4).answers.first?.audioURL)
        let audio = AudioPracticeService()
        audio.selectSample(sample)
        let preparation = Task { await audio.togglePlayback() }
        await Task.yield()
        audio.reset()
        await preparation.value
        XCTAssertFalse(audio.isPlaying)
        XCTAssertFalse(audio.isPreparingPlayback)
        XCTAssertNil(audio.audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sample.path))
    }

    @MainActor
    func testTimedRecordingAndReplacementOnSimulator() async throws {
        let audio = AudioPracticeService()
        defer { audio.reset() }
        let started = await audio.startRecording(limit: 1)
        guard started else { throw XCTSkip(audio.message ?? "Simulator microphone unavailable") }
        for _ in 0..<20 {
            if !audio.isRecording { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertFalse(audio.isRecording)
        let first = try XCTUnwrap(audio.audioURL)
        let duration = try AVAudioPlayer(contentsOf: first).duration
        XCTAssertGreaterThan(duration, 0)
        XCTAssertLessThanOrEqual(duration, 1.25)
        let restarted = await audio.startRecording(limit: 2)
        XCTAssertTrue(restarted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        try await Task.sleep(for: .milliseconds(300))
        audio.interrupt()
        XCTAssertFalse(audio.isRecording)
        let second = try XCTUnwrap(audio.audioURL)
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    @MainActor
    func testImportPlaybackInterruptionAndInvalidReplacement() async throws {
        let sample = try XCTUnwrap(DemoPracticeService().scenario(level: .cet4).answers.first?.audioURL)
        let audio = AudioPracticeService()
        defer { audio.reset() }
        let imported = await audio.importAudio(from: sample)
        XCTAssertTrue(imported)
        let copy = try XCTUnwrap(audio.audioURL)
        XCTAssertNotEqual(copy, sample)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        await audio.togglePlayback()
        XCTAssertTrue(audio.isPlaying)
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification,
                                        object: AVAudioSession.sharedInstance(),
                                        userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        for _ in 0..<20 {
            if !audio.isPlaying { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(audio.isPlaying)
        XCTAssertEqual(audio.audioURL, copy)
        let invalidFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        try Data("invalid audio".utf8).write(to: invalidFile)
        defer { try? FileManager.default.removeItem(at: invalidFile) }
        let replaced = await audio.importAudio(from: invalidFile)
        XCTAssertFalse(replaced)
        XCTAssertEqual(audio.audioURL, copy)
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        audio.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sample.path))
    }
}
