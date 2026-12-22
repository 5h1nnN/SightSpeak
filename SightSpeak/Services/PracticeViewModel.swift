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
    @Published private(set) var sceneFailure: SceneRequestFailure?
    @Published private(set) var currentRound = 1
    @Published private(set) var scenario: DemoScenario?

    private let demoService = DemoPracticeService()
    private let sceneService: any SceneGenerating
    private var imageRequestID: UUID?
    private var imageTask: Task<Void, Never>?
    private var sceneRequestID: UUID?
    private var sceneTask: Task<Void, Never>?
    private var pendingSessionID: UUID?

    init(sceneService: any SceneGenerating = SceneAPI()) {
        self.sceneService = sceneService
    }

    var sampleImage: Data? {
        Bundle.main.url(forResource: "park-walkway", withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
    }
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
                self.sceneFailure = (error as? SceneRequestFailure) ?? .unavailable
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
        guard step == .practice, session?.task.vocabulary.contains(where: { $0.id == word.id }) == true else { return }
        revealedWordIds.insert(word.id)
    }

    func selectAnswer(_ answer: DemoAnswer) {
        guard session?.mode == .demo else { return }
        transcript = answer.transcript
        error = nil
    }

    func submit() {
        guard step == .practice, var session else { return }
        guard session.mode == .demo, let scenario else {
            error = PracticeError.liveUnavailable.localizedDescription
            return
        }
        guard session.attempts.count == currentRound - 1 else { return }
        do {
            let confirmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            let assessment = try demoService.assess(transcript: confirmed, scenario: scenario)
            session.attempts.append(Attempt(round: currentRound, transcript: confirmed, revealedWordIds: revealedWordIds, assessment: assessment))
            self.session = session
            error = nil
            if currentRound == 1 {
                let suggested = assessment.vocabularyResults.filter { $0.status == .missing || $0.status == .equivalent || $0.status == .misused }
                self.session?.practiceWordIds = Set(suggested.prefix(2).map(\.wordId))
                step = .feedback
            } else {
                step = .result
            }
        } catch { self.error = error.localizedDescription }
    }

    func togglePracticeWord(_ id: String) {
        guard var session, session.task.vocabulary.contains(where: { $0.id == id }) else { return }
        if session.practiceWordIds.contains(id) { session.practiceWordIds.remove(id) }
        else if session.practiceWordIds.count < 2 { session.practiceWordIds.insert(id) }
        self.session = session
    }

    func retryPractice() {
        guard step == .feedback, session?.attempts.count == 1 else { return }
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
        session = nil
        scenario = nil
        transcript = ""
        revealedWordIds = []
        error = nil
        currentRound = 1
    }
}
