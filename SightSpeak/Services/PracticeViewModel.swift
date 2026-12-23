import Foundation
import SwiftUI

@MainActor
final class PracticeViewModel: ObservableObject {
    enum Step { case home, capture, preview, practice, result }
    private enum ExitDestination { case home, demo, restart }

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
    @Published private(set) var session: InterviewSession?
    @Published var transcript = ""
    @Published var error: String?
    @Published private(set) var loadingImage = false
    @Published private(set) var generatingScene = false
    @Published private(set) var sceneFailure: PracticeRequestFailure?
    @Published private(set) var submittingAssessment = false
    @Published private(set) var assessmentFailure: PracticeRequestFailure?
    @Published private(set) var scenario: DemoInterviewScenario?
    @Published private(set) var pendingLearningCount = 0
    @Published var confirmUnsavedExit = false

    let audio: AudioPracticeService
    let library: LearningStore
    private let demoService = DemoPracticeService()
    private let sceneService: any SceneGenerating
    private let interviewService: any InterviewEvaluating
    private var imageRequestID: UUID?
    private var imageTask: Task<Void, Never>?
    private var sceneRequestID: UUID?
    private var sceneTask: Task<Void, Never>?
    private var pendingSessionID: UUID?
    private var assessmentRequestID: UUID?
    private var assessmentTask: Task<Void, Never>?
    private var pendingInterview: AcceptedInterview?
    private var latestInterview: AcceptedInterview?
    private var exitDestination: ExitDestination?

    init(sceneService: any SceneGenerating = PracticeAPI(), interviewService: any InterviewEvaluating = PracticeAPI(),
         library: LearningStore? = nil, audio: AudioPracticeService? = nil) {
        self.sceneService = sceneService
        self.interviewService = interviewService
        self.library = library ?? LearningStore(inMemory: true)
        self.audio = audio ?? AudioPracticeService()
    }

    private static let bundledSampleImage = Bundle.main.url(forResource: "park-walkway", withExtension: "jpg")
        .flatMap { try? Data(contentsOf: $0) }

    var sampleImage: Data? { Self.bundledSampleImage }
    var currentRound: Int { min((session?.answers.count ?? 0) + 1, 3) }
    var currentQuestion: ExpressionGoal? {
        guard let session, session.answers.count < session.task.goals.count else { return nil }
        return session.task.goals[session.answers.count]
    }

    func openCapture() {
        guard step == .home else { return }
        step = .capture
    }

    func returnToCapture() {
        guard step == .preview || step == .capture else { return }
        finishImmediately()
        step = .capture
    }

    func chooseDemo() {
        requestExit(to: .demo)
    }

    private func startDemo() {
        guard let sampleImage else { error = PracticeError.missingFixture.localizedDescription; return }
        finishImmediately()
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
                let scenario = try demoService.interviewScenario(level: level)
                self.scenario = scenario
                session = InterviewSession(task: scenario.task, mode: .demo)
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
                self.session = InterviewSession(id: sessionID, task: task, mode: .live)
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

    func selectDemoAnswer() {
        guard step == .practice, !submittingAssessment, let scenario, session?.mode == .demo else { return }
        let index = currentRound - 1
        guard scenario.answers.indices.contains(index) else { return }
        transcript = scenario.answers[index].transcript
        if index == 0 { audio.selectSample(scenario.sampleAudioURL) }
        error = nil
    }

    func toggleRecording() async {
        guard let session, canEditRound(sessionID: session.id, round: currentRound) else { return }
        if audio.isRecording {
            audio.stopRecording()
            return
        }
        let id = session.id
        let round = currentRound
        _ = await audio.startRecording(limit: session.task.level.durationLimit) { [weak self] in
            Task { @MainActor in
                guard let self, self.canEditRound(sessionID: id, round: round) else { return }
                await self.transcribeCurrentRecording()
            }
        }
    }

    func transcribeCurrentRecording() async {
        guard let session, canEditRound(sessionID: session.id, round: currentRound) else { return }
        let id = session.id
        let round = currentRound
        await audio.transcribe { [weak self] text in
            guard let self, self.canEditRound(sessionID: id, round: round) else { return }
            self.transcript = text
        }
    }

    @discardableResult
    func submit() -> Task<Void, Never>? {
        guard step == .practice, !submittingAssessment, !audio.isBusy,
              assessmentFailure?.code != "VOCABULARY_VERSION_MISMATCH",
              var session, let question = currentQuestion else { return nil }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { error = PracticeError.blankAnswer.localizedDescription; return nil }
        guard text.unicodeScalars.count <= AssessmentRequest.maxTranscriptLength else {
            error = PracticeError.answerTooLong.localizedDescription
            return nil
        }
        if session.mode == .demo {
            guard let scenario, scenario.answers[session.answers.count].transcript == text else {
                error = "示范练习请使用本轮的示范回答。"
                return nil
            }
        }
        let answer = InterviewAnswer(questionId: question.id, transcript: text)
        session.answers.append(answer)
        audio.stopPlayback()
        error = nil
        assessmentFailure = nil
        if session.answers.count < 3 {
            self.session = session
            transcript = ""
            audio.reset()
            return nil
        }

        let request = InterviewRequest(sessionId: session.id, requestId: UUID(), task: session.task, answers: session.answers)
        do { try request.validate() } catch {
            self.error = error.localizedDescription
            return nil
        }
        if session.mode == .demo {
            do {
                guard let feedback = scenario?.feedback else { throw PracticeError.missingFixture }
                try acceptFeedback(feedback, for: request)
            } catch { self.error = error.localizedDescription }
            return nil
        }

        assessmentRequestID = request.requestId
        submittingAssessment = true
        let task = Task { [weak self, interviewService] in
            do {
                let result = try await interviewService.evaluate(request)
                try Task.checkCancellation()
                guard let self, self.isCurrentAssessment(request) else { return }
                try self.acceptFeedback(result, for: request)
            } catch is CancellationError {
                // Preserve the first two answers and the current editable third answer.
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

    private func isCurrentAssessment(_ request: InterviewRequest) -> Bool {
        assessmentRequestID == request.requestId && step == .practice && session?.id == request.sessionId
            && session?.answers == Array(request.answers.prefix(2))
    }

    private func acceptFeedback(_ feedback: InterviewFeedback, for request: InterviewRequest) throws {
        guard var session, session.id == request.sessionId, session.answers == Array(request.answers.prefix(2)) else { return }
        try feedback.validate(against: request)
        session.answers = request.answers
        session.feedback = feedback
        self.session = session
        transcript = ""
        audio.reset()
        assessmentFailure = nil
        step = .result
        if session.mode == .live {
            let snapshot = AcceptedInterview(session: session, feedback: feedback, thumbnail: preparedImage?.historyThumbnail)
            latestInterview = snapshot
            pendingInterview = snapshot
            pendingLearningCount = 1
            retryLearningSave()
        }
    }

    func retryLearningSave() {
        if library.unavailableMessage != nil { library.open() }
        guard let snapshot = pendingInterview else { return }
        do {
            try library.saveInterview(snapshot)
            pendingInterview = nil
            pendingLearningCount = 0
        } catch {
            pendingLearningCount = 1
        }
    }

    func toggleFocusWord(_ wordId: String) {
        guard step == .result, let snapshot = latestInterview else { return }
        retryLearningSave()
        guard pendingInterview == nil else {
            error = "请先重试保存练习记录，再管理重点单词。"
            return
        }
        do {
            if library.isFocused(wordId) { try library.removeWord(wordId) }
            else { try library.addWord(wordId, from: snapshot) }
        } catch {
            self.error = "更新重点单词失败，请重试。"
        }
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
        requestExit(to: .restart)
    }

    private func restartImmediately() {
        clearPractice()
        pendingSessionID = UUID()
        step = .preview
    }

    func canEditRound(sessionID: UUID, round: Int) -> Bool {
        step == .practice && session?.id == sessionID && currentRound == round && !submittingAssessment
    }

    func finish() {
        requestExit(to: .home)
    }

    private func requestExit(to destination: ExitDestination) {
        guard pendingInterview == nil else {
            exitDestination = destination
            confirmUnsavedExit = true
            return
        }
        performExit(to: destination)
    }

    func retrySaveAndExit() {
        retryLearningSave()
        guard let destination = exitDestination else { return }
        if pendingInterview == nil { performExit(to: destination) }
        else { error = "记录保存仍未成功。请重试或确认舍弃未保存的记录。" }
    }

    func discardUnsavedAndExit() {
        guard let destination = exitDestination else { return }
        performExit(to: destination)
    }

    func cancelUnsavedExit() {
        exitDestination = nil
        confirmUnsavedExit = false
    }

    private func performExit(to destination: ExitDestination) {
        exitDestination = nil
        confirmUnsavedExit = false
        switch destination {
        case .home: finishImmediately()
        case .demo: startDemo()
        case .restart: restartImmediately()
        }
    }

    private func finishImmediately() {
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
        pendingInterview = nil
        pendingLearningCount = 0
        latestInterview = nil
        session = nil
        scenario = nil
        transcript = ""
        error = nil
    }
}
