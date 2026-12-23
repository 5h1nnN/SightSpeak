import Foundation
import SwiftUI

@MainActor
final class PracticeViewModel: ObservableObject {
    enum Step { case home, preview, practice, feedback, result }

    @Published var level: CETLevel = .cet4 {
        didSet {
            if level != oldValue, step == .preview {
                cancelGeneration()
                pendingSessionID = isDemo ? nil : UUID()
            }
        }
    }
    @Published private(set) var step: Step = .home
    @Published private(set) var imageData: Data?
    @Published private(set) var preparedImage: PreparedSceneImage?
    @Published private(set) var isDemo = false
    @Published private(set) var session: PracticeSession?
    @Published private(set) var revealedWordIds: Set<String> = []
    @Published var transcript = ""
    @Published var error: String?
    @Published private(set) var loadingImage = false
    @Published private(set) var generatingScene = false
    @Published private(set) var sceneFailure: PracticeRequestFailure?
    @Published private(set) var submittingAssessment = false
    @Published private(set) var assessmentFailure: PracticeRequestFailure?
    @Published private(set) var currentRound = 1
    @Published private(set) var scenario: DemoScenario?

    let audio = AudioPracticeService()
    let library: LearningStore
    private let demoService = DemoPracticeService()
    private let sceneService: any SceneGenerating
    private let assessmentService: any AssessmentEvaluating
    private var imageRequestID: UUID?
    private var imageTask: Task<Void, Never>?
    private var sceneRequestID: UUID?
    private var sceneTask: Task<Void, Never>?
    private var pendingSessionID: UUID?
    private var assessmentRequestID: UUID?
    private var assessmentTask: Task<Void, Never>?
    private var retainedAudioFiles: Set<URL> = []

    init(sceneService: any SceneGenerating = PracticeAPI(), assessmentService: any AssessmentEvaluating = PracticeAPI(),
         library: LearningStore? = nil) {
        self.sceneService = sceneService
        self.assessmentService = assessmentService
        self.library = library ?? LearningStore(inMemory: true)
    }

    private static let bundledSampleImage = Bundle.main.url(forResource: "park-walkway", withExtension: "jpg")
        .flatMap { try? Data(contentsOf: $0) }

    var sampleImage: Data? { Self.bundledSampleImage }
    var comparison: PracticeComparison? {
        guard let session, session.attempts.count == 2 else { return nil }
        return PracticeComparison(task: session.task, first: session.attempts[0], second: session.attempts[1])
    }
    var latestAttempt: Attempt? { session?.attempts.last }

    func chooseDemo() {
        guard let sampleImage else { error = PracticeError.missingFixture.localizedDescription; return }
        finish()
        imageData = sampleImage
        isDemo = true
        step = .preview
    }

    @discardableResult
    func chooseLiveSample() -> Task<Void, Never> {
        loadPhoto { [sampleImage] in sampleImage }
    }

    /// Keep an existing preview until replacement succeeds. A cancelled or failed
    /// PhotosPicker import must not erase the previously confirmed image.
    @discardableResult
    func loadPhoto(_ load: @escaping () async throws -> Data?) -> Task<Void, Never> {
        loadPreparedImage {
            guard let original = try await load() else { throw SceneImageError.unreadable }
            try Task.checkCancellation()
            return try await ImageProcessor.prepare(original)
        }
    }

    @discardableResult
    func loadCameraPhoto(_ capture: CameraCapture) -> Task<Void, Never> {
        loadPreparedImage { try await ImageProcessor.prepareCamera(capture.pixels, orientation: capture.orientation) }
    }

    @discardableResult
    private func loadPreparedImage(_ load: @escaping () async throws -> PreparedSceneImage) -> Task<Void, Never> {
        cancelImageLoading()
        cancelGeneration()
        let requestID = UUID()
        imageRequestID = requestID
        loadingImage = true
        error = nil
        let task = Task { [weak self] in
            do {
                let prepared = try await load()
                try Task.checkCancellation()
                guard let self, self.imageRequestID == requestID else { return }
                self.clearPractice()
                self.imageData = prepared.data
                self.preparedImage = prepared
                self.isDemo = false
                self.pendingSessionID = UUID()
                self.step = .preview
            } catch is CancellationError {
                // Returning from an obsolete picker must not change the UI.
            } catch {
                guard let self, self.imageRequestID == requestID, !Task.isCancelled else { return }
                self.error = (error as? SceneImageError)?.localizedDescription ?? SceneImageError.unreadable.localizedDescription
            }
            if let self, self.imageRequestID == requestID {
                self.loadingImage = false
                self.imageRequestID = nil
                self.imageTask = nil
            }
        }
        imageTask = task
        return task
    }

    func cancelImageLoading() {
        imageRequestID = nil
        imageTask?.cancel()
        imageTask = nil
        loadingImage = false
    }

    @discardableResult
    func beginPractice() -> Task<Void, Never>? {
        guard step == .preview, !loadingImage, !generatingScene else { return nil }
        if isDemo {
            do {
                let scenario = try demoService.scenario(level: level)
                self.scenario = scenario
                session = PracticeSession(task: scenario.task, mode: .demo)
                currentRound = 1
                revealedWordIds = []
                transcript = ""
                error = nil
                step = .practice
            } catch { self.error = error.localizedDescription }
            return nil
        }
        guard let image = preparedImage, let sessionID = pendingSessionID else {
            sceneFailure = .invalidImage
            return nil
        }
        let requestID = UUID()
        let requestedLevel = level
        sceneRequestID = requestID
        generatingScene = true
        sceneFailure = nil
        let task = Task { [weak self, sceneService] in
            do {
                let task = try await sceneService.generateScene(image: image.data, level: requestedLevel, sessionID: sessionID, requestID: requestID)
                try Task.checkCancellation()
                guard let self, self.isCurrentScene(requestID, sessionID: sessionID, level: requestedLevel) else { return }
                try task.validateLive(for: requestedLevel)
                self.session = PracticeSession(id: sessionID, task: task, mode: .live)
                self.step = .practice
            } catch is CancellationError {
                // Cancellation is a navigation action, not a failed exercise.
            } catch {
                guard let self, self.isCurrentScene(requestID, sessionID: sessionID, level: requestedLevel), !Task.isCancelled else { return }
                self.sceneFailure = (error as? PracticeRequestFailure) ?? .unavailable
            }
            if let self, self.sceneRequestID == requestID {
                self.generatingScene = false
                self.sceneRequestID = nil
                self.sceneTask = nil
            }
        }
        sceneTask = task
        return task
    }

    private func isCurrentScene(_ requestID: UUID, sessionID: UUID, level: CETLevel) -> Bool {
        sceneRequestID == requestID && pendingSessionID == sessionID && self.level == level && step == .preview && !isDemo
    }

    func cancelGeneration() {
        sceneRequestID = nil
        sceneTask?.cancel()
        sceneTask = nil
        generatingScene = false
        sceneFailure = nil
    }

    func reveal(_ word: SceneVocabulary) {
        guard step == .practice, !submittingAssessment, session?.task.vocabulary.contains(where: { $0.id == word.id }) == true else { return }
        revealedWordIds.insert(word.id)
    }

    func selectAnswer(_ answer: DemoAnswer) {
        guard step == .practice, !submittingAssessment, session?.mode == .demo else { return }
        transcript = answer.transcript
        error = nil
    }

    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard step == .practice, !submittingAssessment, !audio.isBusy,
              assessmentFailure?.code != "VOCABULARY_VERSION_MISMATCH",
              let session, session.attempts.count == currentRound - 1 else { return nil }
        let confirmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = AssessmentRequest(sessionId: session.id, requestId: UUID(), task: session.task, round: currentRound, transcript: confirmed)
        do { try request.validate() } catch {
            self.error = error.localizedDescription
            return nil
        }
        let revealed = revealedWordIds
        audio.stopPlayback()
        error = nil
        assessmentFailure = nil
        if session.mode == .demo {
            do {
                guard let scenario else { throw PracticeError.missingFixture }
                let assessment = try demoService.assess(transcript: confirmed, scenario: scenario)
                try acceptAssessment(assessment, for: request, revealed: revealed)
            } catch { self.error = error.localizedDescription }
            return nil
        }

        assessmentRequestID = request.requestId
        submittingAssessment = true
        let task = Task { [weak self, assessmentService] in
            do {
                let assessment = try await assessmentService.assess(request)
                try Task.checkCancellation()
                guard let self, self.isCurrentAssessment(request) else { return }
                try self.acceptAssessment(assessment, for: request, revealed: revealed)
            } catch is CancellationError {
                // Cancellation preserves the input and recording for a retry.
            } catch {
                guard let self, self.isCurrentAssessment(request), !Task.isCancelled else { return }
                self.assessmentFailure = (error as? PracticeRequestFailure) ?? .invalidAssessment
            }
            if let self, self.assessmentRequestID == request.requestId {
                self.assessmentRequestID = nil
                self.assessmentTask = nil
                self.submittingAssessment = false
            }
        }
        assessmentTask = task
        return task
    }

    private func isCurrentAssessment(_ request: AssessmentRequest) -> Bool {
        assessmentRequestID == request.requestId && step == .practice
            && session?.id == request.sessionId && currentRound == request.round
            && session?.attempts.count == request.round - 1
    }

    private func acceptAssessment(_ assessment: Assessment, for request: AssessmentRequest, revealed: Set<String>) throws {
        guard var session, session.id == request.sessionId, currentRound == request.round,
              session.attempts.count == request.round - 1 else { return }
        try assessment.validate(against: session.task, transcript: request.transcript)
        let recording = audio.takeCompletedAudio()
        if recording == nil { audio.reset() }
        if let recording, recording.isTemporary { retainedAudioFiles.insert(recording.url) }
        session.attempts.append(Attempt(round: request.round, audioURL: recording?.url,
                                        transcript: request.transcript, revealedWordIds: revealed, assessment: assessment))
        transcript = request.transcript
        if request.round == 1 {
            let suggested = assessment.vocabularyResults
                .filter { [.missing, .equivalent, .misused].contains($0.status) }
                .sorted { $0.status.feedbackPriority < $1.status.feedbackPriority }
            session.practiceWordIds = Set(suggested.prefix(2).map(\.wordId))
        }
        self.session = session
        assessmentFailure = nil
        step = request.round == 1 ? .feedback : .result
    }

    func cancelAssessment() {
        assessmentRequestID = nil
        assessmentTask?.cancel()
        assessmentTask = nil
        submittingAssessment = false
        assessmentFailure = nil
    }

    func restartScene() {
        guard step == .practice, session?.mode == .live, preparedImage != nil else { return }
        clearPractice()
        pendingSessionID = UUID()
        step = .preview
    }

    func canEditRound(sessionID: UUID, round: Int) -> Bool {
        step == .practice && session?.id == sessionID && currentRound == round && !submittingAssessment
    }

    func clearTranscript(for sessionID: UUID, round: Int) {
        guard canEditRound(sessionID: sessionID, round: round) else { return }
        transcript = ""
        assessmentFailure = nil
    }

    func togglePracticeWord(_ id: String) {
        guard step == .feedback, var session, session.task.vocabulary.contains(where: { $0.id == id }) else { return }
        if session.practiceWordIds.contains(id) { session.practiceWordIds.remove(id) }
        else if session.practiceWordIds.count < 2 { session.practiceWordIds.insert(id) }
        self.session = session
    }

    func retryPractice() {
        guard step == .feedback, session?.attempts.count == 1 else { return }
        audio.reset()
        currentRound = 2
        transcript = ""
        revealedWordIds = session?.practiceWordIds ?? []
        error = nil
        step = .practice
    }

    func finish() {
        cancelImageLoading()
        cancelGeneration()
        clearPractice()
        isDemo = false
        imageData = nil
        preparedImage = nil
        pendingSessionID = nil
        step = .home
    }

    private func clearPractice() {
        cancelAssessment()
        audio.reset()
        for url in retainedAudioFiles { try? FileManager.default.removeItem(at: url) }
        retainedAudioFiles = []
        session = nil
        scenario = nil
        transcript = ""
        revealedWordIds = []
        error = nil
        currentRound = 1
    }
}
