import Foundation

struct InterviewAnswer: Codable, Equatable, Identifiable {
    let questionId: String
    let transcript: String
    var id: String { questionId }
}

struct InterviewRequest: Codable {
    let sessionId: UUID
    let requestId: UUID
    let task: SceneTask
    let answers: [InterviewAnswer]

    var transcript: String { answers.map(\.transcript).joined(separator: "\n---\n") }

    func validate() throws {
        guard answers.count == 3, answers.map(\.questionId) == task.goals.map(\.id) else {
            throw PracticeError.invalidAssessment
        }
        for answer in answers {
            guard !answer.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PracticeError.blankAnswer }
            guard answer.transcript.unicodeScalars.count <= AssessmentRequest.maxTranscriptLength else { throw PracticeError.answerTooLong }
        }
    }
}

struct InterviewFeedback: Codable, Equatable {
    let goalResults: [GoalResult]
    let vocabularyResults: [VocabularyResult]
    let suggestions: [LanguageSuggestion]
    let summary: String
    let exampleAnswer: String

    var coverage: Int { goalResults.filter { $0.status == .covered }.count }
    var correctWords: Int { vocabularyResults.filter { $0.status == .used }.count }

    func validate(against request: InterviewRequest) throws {
        try request.validate()
        guard !exampleAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              exampleAnswer.unicodeScalars.count <= 1600 else { throw PracticeError.invalidAssessment }
        let diagnostics = Assessment(goalResults: goalResults, vocabularyResults: vocabularyResults,
                                     suggestions: suggestions, retryPrompt: summary)
        try diagnostics.validate(against: request.task, transcript: request.transcript)
        let evidence = goalResults.compactMap(\.evidence) + vocabularyResults.compactMap(\.evidence) + suggestions.map(\.original)
        guard evidence.allSatisfy({ evidence in request.answers.contains { $0.transcript.contains(evidence) } }) else {
            throw PracticeError.invalidAssessment
        }
    }
}

struct InterviewSession: Identifiable {
    let id: UUID
    let task: SceneTask
    let mode: PracticeMode
    var answers: [InterviewAnswer] = []
    var feedback: InterviewFeedback?

    init(id: UUID = UUID(), task: SceneTask, mode: PracticeMode) {
        self.id = id
        self.task = task
        self.mode = mode
    }
}

struct CompletedInterview: Equatable {
    let answers: [InterviewAnswer]
    let feedback: InterviewFeedback
}
