import Foundation
import SwiftUI

@MainActor
final class PracticeViewModel: ObservableObject {
    enum Step { case home, preview, practice, feedback, result }

    @Published var level: CETLevel = .cet4
    @Published private(set) var step: Step = .home
    @Published private(set) var imageData: Data?
    @Published private(set) var isDemo = false
    @Published private(set) var session: PracticeSession?
    @Published private(set) var revealedWordIds: Set<String> = []
    @Published var transcript = ""
    @Published var error: String?
    @Published private(set) var loadingImage = false
    @Published private(set) var currentRound = 1
    @Published private(set) var scenario: DemoScenario?

    private let demoService = DemoPracticeService()
    private var imageRequestID = UUID()

    var sampleImage: Data? {
        Bundle.main.url(forResource: "park-walkway", withExtension: "jpg").flatMap { try? Data(contentsOf: $0) }
    }
    var comparison: PracticeComparison? {
        guard let session, session.attempts.count == 2 else { return nil }
        return PracticeComparison(task: session.task, first: session.attempts[0], second: session.attempts[1])
    }
    var latestAttempt: Attempt? { session?.attempts.last }

    func chooseDemo() {
        resetSession()
        guard let sampleImage else { error = PracticeError.missingFixture.localizedDescription; return }
        imageData = sampleImage
        isDemo = true
        step = .preview
    }

    func loadPhoto(_ load: () async throws -> Data?) async {
        resetSession()
        let requestID = UUID()
        imageRequestID = requestID
        loadingImage = true
        do {
            let data = try await load()
            guard imageRequestID == requestID else { return }
            guard let data, UIImage(data: data) != nil else { throw PracticeError.missingFixture }
            imageData = data
            isDemo = false
            step = .preview
        } catch {
            guard imageRequestID == requestID else { return }
            self.error = "无法读取图片。请选择另一张照片。"
        }
        if imageRequestID == requestID { loadingImage = false }
    }

    func beginPractice() {
        guard isDemo else { error = PracticeError.liveUnavailable.localizedDescription; return }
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
    }

    func reveal(_ word: SceneVocabulary) {
        revealedWordIds.insert(word.id)
    }

    func selectAnswer(_ answer: DemoAnswer) {
        transcript = answer.transcript
        error = nil
    }

    func submit() {
        guard step == .practice, var session, let scenario else { return }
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
        guard var session else { return }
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
        resetSession()
        isDemo = false
        imageData = nil
        step = .home
    }

    private func resetSession() {
        imageRequestID = UUID()
        loadingImage = false
        session = nil
        scenario = nil
        transcript = ""
        revealedWordIds = []
        error = nil
        currentRound = 1
    }
}
