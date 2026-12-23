import Foundation

struct DemoAnswer: Codable, Identifiable {
    let id: String
    let transcript: String
    let audioResource: String
    let assessment: Assessment

    var audioURL: URL? {
        Bundle.main.url(forResource: audioResource, withExtension: "m4a")
    }
}

struct DemoScenario: Codable {
    let task: SceneTask
    let answers: [DemoAnswer]
}

struct DemoPracticeService {
    func scenario(level: CETLevel) throws -> DemoScenario {
        let name = level == .cet4 ? "demo-cet4" : "demo-cet6"
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            throw PracticeError.missingFixture
        }
        return try JSONDecoder().decode(DemoScenario.self, from: Data(contentsOf: url))
    }

    func assess(transcript: String, scenario: DemoScenario) throws -> Assessment {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PracticeError.blankAnswer }
        guard let answer = scenario.answers.first(where: { $0.transcript == trimmed }) else {
            throw PracticeError.unsupportedDemoAnswer
        }
        try answer.assessment.validate(against: scenario.task, transcript: trimmed)
        return answer.assessment
    }
}

/// The three scripted answers are used only in the explicitly marked demo.
struct DemoInterviewScenario {
    let task: SceneTask
    let answers: [InterviewAnswer]
    let feedback: InterviewFeedback
    let sampleAudioURL: URL?
}

extension DemoPracticeService {
    func interviewScenario(level: CETLevel) throws -> DemoInterviewScenario {
        let source = try scenario(level: level)
        let original = source.task
        let questions = ["What can you see in this picture?", "What is around the path?", "What can you see in the distance?"]
        let goals = zip(original.goals, questions).map {
            ExpressionGoal(id: $0.0.id, hint: $0.1, reference: $0.0.reference)
        }
        let task = SceneTask(id: original.id, level: level, vocabularyVersion: original.vocabularyVersion,
                             title: original.title, prompt: questions[0], observations: original.observations,
                             goals: goals, vocabulary: original.vocabulary)
        let texts = level == .cet4
            ? [source.answers[0].transcript, "A path runs through a meadow.", "Hills in the distance create beautiful scenery."]
            : [source.answers[0].transcript, "The path crosses the grassy landscape.", "Hills are visible in the distance."]
        let answers = zip(goals, texts).map { InterviewAnswer(questionId: $0.0.id, transcript: $0.1) }
        let goalResults = zip(goals, texts).map {
            GoalResult(goalId: $0.0.id, status: .covered, evidence: $0.1, hint: nil)
        }
        let completed = source.answers[1].assessment
        let vocabularyResults = completed.vocabularyResults.map { result in
            if result.wordId == "cet:pedestrian" {
                return VocabularyResult(wordId: result.wordId, status: .equivalent,
                                        evidence: "people walking", hint: "可尝试用 pedestrians 表达步行的人。")
            }
            return result
        }
        let feedback = InterviewFeedback(goalResults: goalResults, vocabularyResults: vocabularyResults,
                                         suggestions: [], summary: level == .cet4
                                            ? "描述清楚，三个问题都已回答。"
                                            : "内容覆盖完整，可以用 pedestrians 拓展用词。",
                                         exampleAnswer: source.answers[1].transcript)
        try feedback.validate(against: InterviewRequest(sessionId: UUID(), requestId: UUID(), task: task, answers: answers))
        return DemoInterviewScenario(task: task, answers: answers, feedback: feedback,
                                     sampleAudioURL: source.answers[0].audioURL)
    }
}
