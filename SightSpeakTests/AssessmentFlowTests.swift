import AVFoundation
import XCTest
@testable import SightSpeak

private struct FixedSceneService: SceneGenerating {
    let task: SceneTask

    func generateScene(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) async throws -> SceneTask {
        task
    }
}

private actor ControlledAssessmentService: AssessmentEvaluating {
    private var requests: [AssessmentRequest] = []
    private var continuations: [UUID: CheckedContinuation<Assessment, Error>] = [:]

    func assess(_ request: AssessmentRequest) async throws -> Assessment {
        requests.append(request)
        // Let a cancelled request complete to exercise the client's identity checks.
        return try await withCheckedThrowingContinuation { continuations[request.requestId] = $0 }
    }

    func request(at index: Int) async throws -> AssessmentRequest {
        for _ in 0..<200 {
            if requests.indices.contains(index) { return requests[index] }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw PracticeRequestFailure.timeout
    }

    func complete(_ request: AssessmentRequest, with result: Result<Assessment, Error>) {
        continuations.removeValue(forKey: request.requestId)?.resume(with: result)
    }
}

final class AssessmentStateTests: XCTestCase {
    @MainActor
    func testLiveTwoRoundsCancellationRetryAndAudioOwnership() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), assessmentService: service)
        await model.chooseLiveSample().value
        let generation = try XCTUnwrap(model.beginPractice())
        await generation.value
        let sessionID = try XCTUnwrap(model.session?.id)
        let image = try XCTUnwrap(model.imageData)
        let firstWord = try XCTUnwrap(scenario.task.vocabulary.first)
        model.reveal(firstWord)
        let first = scenario.answers[0]
        let imported = await model.audio.importAudio(from: try XCTUnwrap(first.audioURL))
        XCTAssertTrue(imported)
        let audioURL = try XCTUnwrap(model.audio.audioURL)
        model.transcript = "  " + first.transcript + "  "

        let cancelled = try XCTUnwrap(model.submit())
        let original = try await service.request(at: 0)
        XCTAssertTrue(model.submittingAssessment)
        XCTAssertNil(model.submit(), "Duplicate submissions must be ignored")
        XCTAssertEqual(original.sessionId, sessionID)
        XCTAssertEqual(original.task, scenario.task)
        XCTAssertEqual(original.round, 1)
        XCTAssertEqual(original.transcript, first.transcript)
        model.cancelAssessment()
        XCTAssertEqual(model.audio.audioURL, audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path))
        XCTAssertEqual(model.transcript, "  " + first.transcript + "  ")

        let retry = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 1)
        XCTAssertNotEqual(request.requestId, original.requestId)
        XCTAssertEqual(request.sessionId, sessionID)
        await service.complete(original, with: .success(first.assessment))
        await cancelled.value
        XCTAssertTrue(model.submittingAssessment)
        XCTAssertTrue(model.session?.attempts.isEmpty == true)
        XCTAssertTrue(model.library.history.isEmpty)
        await service.complete(request, with: .success(first.assessment))
        await retry.value
        XCTAssertEqual(model.step, .feedback)
        XCTAssertEqual(model.library.history.first?.rounds.count, 1)
        XCTAssertEqual(model.library.history.first?.id, sessionID)
        XCTAssertEqual(model.library.focusWords.count, 3)
        XCTAssertEqual(model.session?.attempts.first?.revealedWordIds, [firstWord.id])
        XCTAssertEqual(model.session?.attempts.first?.audioURL, audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path))
        XCTAssertNil(model.audio.audioURL)
        let selected = try XCTUnwrap(model.session?.practiceWordIds)
        XCTAssertEqual(selected.count, 2)
        let removed = try XCTUnwrap(selected.first)
        model.togglePracticeWord(removed)
        XCTAssertFalse(model.session?.practiceWordIds.contains(removed) == true)
        model.togglePracticeWord(removed)
        model.retryPractice()
        XCTAssertEqual(model.currentRound, 2)
        XCTAssertEqual(model.revealedWordIds, selected)
        XCTAssertEqual(model.imageData, image)
        XCTAssertEqual(model.session?.id, sessionID)
        XCTAssertTrue(model.transcript.isEmpty)

        let second = scenario.answers[1]
        model.transcript = second.transcript
        let failed = try XCTUnwrap(model.submit())
        let failedRequest = try await service.request(at: 2)
        await service.complete(failedRequest, with: .failure(PracticeRequestFailure.unavailable))
        await failed.value
        XCTAssertEqual(model.step, .practice)
        XCTAssertEqual(model.transcript, second.transcript)
        XCTAssertEqual(model.assessmentFailure, .unavailable)
        XCTAssertEqual(model.session?.attempts.count, 1)
        let again = try XCTUnwrap(model.submit())
        let secondRequest = try await service.request(at: 3)
        XCTAssertEqual(secondRequest.task, original.task)
        XCTAssertEqual(secondRequest.sessionId, sessionID)
        XCTAssertEqual(secondRequest.round, 2)
        XCTAssertNotEqual(secondRequest.requestId, failedRequest.requestId)
        await service.complete(secondRequest, with: .success(second.assessment))
        await again.value
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.comparison?.firstCoverage, 1)
        XCTAssertEqual(model.comparison?.secondCoverage, 3)
        XCTAssertEqual(model.comparison?.firstWordCount, 1)
        XCTAssertEqual(model.comparison?.secondWordCount, 4)
        XCTAssertEqual(model.comparison?.newWords.count, 3)
        XCTAssertEqual(model.library.history.count, 1)
        XCTAssertEqual(model.library.history.first?.comparison?.secondWordCount, 4)
        XCTAssertTrue(model.library.focusWords.allSatisfy { $0.status == .used })
        model.finish()
        XCTAssertNil(model.imageData)
        XCTAssertNil(model.session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: audioURL.path))
    }

    @MainActor
    func testAssessmentNetworkFailureCanSwitchToIndependentDemo() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), assessmentService: service)
        await model.chooseLiveSample().value
        let generation = try XCTUnwrap(model.beginPractice())
        await generation.value
        let originalSession = model.session?.id
        let sample = try XCTUnwrap(scenario.answers[0].audioURL)
        let imported = await model.audio.importAudio(from: sample)
        XCTAssertTrue(imported)
        let temporary = try XCTUnwrap(model.audio.audioURL)
        model.transcript = scenario.answers[0].transcript
        let submission = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 0)
        await service.complete(request, with: .failure(PracticeRequestFailure.unavailable))
        await submission.value
        XCTAssertEqual(model.assessmentFailure, .unavailable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: temporary.path))
        model.chooseDemo()
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporary.path))
        XCTAssertNil(model.session)
        XCTAssertTrue(model.transcript.isEmpty)
        model.beginPractice()
        XCTAssertEqual(model.session?.mode, .demo)
        XCTAssertNotEqual(model.session?.id, originalSession)
        model.selectAnswer(scenario.answers[0])
        model.submit()
        XCTAssertEqual(model.step, .feedback)
        model.finish()
    }

    @MainActor
    func testEmptyVocabularySupportsBothContentRounds() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let original = scenario.task
        let empty = SceneTask(id: original.id, level: original.level, vocabularyVersion: original.vocabularyVersion,
                              title: original.title, prompt: original.prompt, observations: original.observations,
                              goals: original.goals, vocabulary: [])
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: empty), assessmentService: service)
        await model.chooseLiveSample().value
        let generation = try XCTUnwrap(model.beginPractice())
        await generation.value
        for (index, answer) in scenario.answers.enumerated() {
            model.transcript = answer.transcript
            let submission = try XCTUnwrap(model.submit())
            let request = try await service.request(at: index)
            let value = Assessment(goalResults: answer.assessment.goalResults, vocabularyResults: [],
                                   suggestions: answer.assessment.suggestions, retryPrompt: answer.assessment.retryPrompt)
            await service.complete(request, with: .success(value))
            await submission.value
            if index == 0 {
                XCTAssertEqual(model.step, .feedback)
                XCTAssertTrue(model.session?.practiceWordIds.isEmpty == true)
                model.retryPractice()
            }
        }
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.comparison?.firstCoverage, 1)
        XCTAssertEqual(model.comparison?.secondCoverage, 3)
        XCTAssertEqual(model.comparison?.firstWordCount, 0)
        XCTAssertEqual(model.comparison?.secondWordCount, 0)
        XCTAssertTrue(model.comparison?.newWords.isEmpty == true)
        model.finish()
    }

    @MainActor
    func testVersionConflictCanRegenerateWithoutChangingPhoto() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), assessmentService: service)
        await model.chooseLiveSample().value
        let generation = try XCTUnwrap(model.beginPractice())
        await generation.value
        let originalID = model.session?.id
        let originalImage = model.imageData
        model.transcript = scenario.answers[0].transcript
        let submission = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 0)
        let conflict = PracticeRequestFailure(code: "VOCABULARY_VERSION_MISMATCH", message: "词库版本已更新", retryable: false)
        await service.complete(request, with: .failure(conflict))
        await submission.value
        XCTAssertEqual(model.assessmentFailure, conflict)
        XCTAssertEqual(model.transcript, scenario.answers[0].transcript)
        XCTAssertNil(model.submit())
        model.restartScene()
        XCTAssertEqual(model.step, .preview)
        XCTAssertEqual(model.imageData, originalImage)
        XCTAssertNil(model.session)
        let restarted = try XCTUnwrap(model.beginPractice())
        await restarted.value
        XCTAssertNotEqual(model.session?.id, originalID)
        XCTAssertEqual(model.currentRound, 1)
        XCTAssertTrue(model.transcript.isEmpty)
    }

    @MainActor
    func testInvalidAssessmentAndExitIgnoreOldResponse() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet6)
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), assessmentService: service)
        model.level = .cet6
        await model.chooseLiveSample().value
        let generation = try XCTUnwrap(model.beginPractice())
        await generation.value
        model.transcript = "  "
        XCTAssertNil(model.submit())
        XCTAssertNotNil(model.error)
        model.error = nil
        model.transcript = String(repeating: "a", count: 4001)
        XCTAssertNil(model.submit())
        XCTAssertNotNil(model.error)
        model.error = nil
        model.transcript = scenario.answers[0].transcript
        let requestTask = try XCTUnwrap(model.submit())
        let request = try await service.request(at: 0)
        await service.complete(request, with: .success(scenario.answers[1].assessment))
        await requestTask.value
        XCTAssertEqual(model.assessmentFailure, .invalidAssessment)
        XCTAssertEqual(model.step, .practice)
        XCTAssertTrue(model.session?.attempts.isEmpty == true)

        let retry = try XCTUnwrap(model.submit())
        let pending = try await service.request(at: 1)
        model.finish()
        await service.complete(pending, with: .success(scenario.answers[0].assessment))
        await retry.value
        XCTAssertEqual(model.step, .home)
        XCTAssertNil(model.session)
        XCTAssertFalse(model.submittingAssessment)
        XCTAssertTrue(model.library.history.isEmpty)
        XCTAssertTrue(model.library.focusWords.isEmpty)
    }

    @MainActor
    func testStorageFailureRetainsAcceptedRoundsAndRetriesWithoutModel() async throws {
        var canSave = false
        let store = LearningStore(makeContainer: { try LearningStore.makeContainer(inMemory: true) }, commit: { context in
            guard canSave else { throw LearningDataError.unavailable }
            try context.save()
        })
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let service = ControlledAssessmentService()
        let model = PracticeViewModel(sceneService: FixedSceneService(task: scenario.task), assessmentService: service, library: store)
        await model.chooseLiveSample().value
        await (try XCTUnwrap(model.beginPractice())).value
        for (index, answer) in scenario.answers.enumerated() {
            model.transcript = answer.transcript
            let submission = try XCTUnwrap(model.submit())
            let request = try await service.request(at: index)
            await service.complete(request, with: .success(answer.assessment))
            await submission.value
            XCTAssertEqual(model.pendingLearningCount, index + 1)
            XCTAssertTrue(store.history.isEmpty)
            XCTAssertTrue(store.focusWords.isEmpty)
            if index == 0 {
                model.finish()
                XCTAssertTrue(model.confirmUnsavedExit)
                XCTAssertEqual(model.step, .feedback)
                model.cancelUnsavedExit()
                model.retryPractice()
            }
        }
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.comparison?.secondWordCount, 4)
        canSave = true
        model.retryLearningSave()
        XCTAssertEqual(model.pendingLearningCount, 0)
        XCTAssertEqual(store.history.count, 1)
        XCTAssertEqual(store.history.first?.rounds.count, 2)
        XCTAssertEqual(store.focusWords.count, 3)
        XCTAssertTrue(store.focusWords.allSatisfy { $0.status == .used })
        model.toggleFocusWord("cet:path")
        XCTAssertTrue(store.isFocused("cet:path"))
        model.toggleFocusWord("cet:path")
        XCTAssertFalse(store.isFocused("cet:path"))
        model.finish()
        XCTAssertEqual(model.step, .home)
        XCTAssertEqual(store.history.count, 1)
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
