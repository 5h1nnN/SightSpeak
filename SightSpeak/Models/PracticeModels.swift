import Foundation

enum CETLevel: String, Codable, CaseIterable, Identifiable {
    case cet4 = "CET4"
    case cet6 = "CET6"

    var id: String { rawValue }
    var title: String { self == .cet4 ? "CET-4 四级" : "CET-6 六级" }
    var durationLimit: Int { self == .cet4 ? 30 : 45 }
}

struct SceneObservation: Codable, Identifiable, Equatable {
    let id: String
    let description: String
}

struct ExpressionGoal: Codable, Identifiable, Equatable {
    let id: String
    let hint: String
    let reference: String
}

struct SceneVocabulary: Codable, Identifiable, Equatable {
    let wordId: String
    let lemma: String
    let partOfSpeech: String
    let meaningZh: String
    let levels: [CETLevel]
    let observationIds: [String]
    let collocation: String
    let example: String

    var id: String { wordId }
}

struct SceneTask: Codable, Identifiable, Equatable {
    let id: String
    let level: CETLevel
    let vocabularyVersion: String
    let title: String
    let prompt: String
    let observations: [SceneObservation]
    let goals: [ExpressionGoal]
    let vocabulary: [SceneVocabulary]

    func validateLive(for expectedLevel: CETLevel) throws {
        let observationIDs = Set(observations.map(\.id))
        let goalIDs = Set(goals.map(\.id))
        let wordIDs = Set(vocabulary.map(\.id))
        guard level == expectedLevel, !id.isEmpty, !vocabularyVersion.isEmpty,
              !title.isEmpty, !prompt.isEmpty, !observations.isEmpty,
              observationIDs.count == observations.count,
              observations.allSatisfy({ !$0.id.isEmpty && !$0.description.isEmpty }),
              goals.count == 3, goalIDs.count == 3,
              goals.allSatisfy({ !$0.id.isEmpty && !$0.hint.isEmpty && !$0.reference.isEmpty }),
              vocabulary.count <= 5, wordIDs.count == vocabulary.count,
              vocabulary.allSatisfy({ word in
                  !word.id.isEmpty && !word.lemma.isEmpty && !word.meaningZh.isEmpty && !word.collocation.isEmpty
                      && !word.levels.isEmpty && !word.observationIds.isEmpty
                      && Set(word.observationIds).isSubset(of: observationIDs)
                      && (expectedLevel == .cet6 || word.levels.contains(.cet4))
              }) else { throw PracticeRequestFailure.invalidResponse }
    }
}

enum GoalStatus: String, Codable, CaseIterable {
    case covered, missing, uncertain

    var label: String {
        switch self {
        case .covered: "已表达"
        case .missing: "待补充"
        case .uncertain: "待确认"
        }
    }
}

enum VocabularyStatus: String, Codable, CaseIterable {
    case used, equivalent, missing, misused, uncertain

    var feedbackPriority: Int {
        switch self {
        case .missing: 0
        case .misused: 1
        case .equivalent: 2
        case .uncertain: 3
        case .used: 4
        }
    }

    var label: String {
        switch self {
        case .used: "正确使用"
        case .equivalent: "同义表达"
        case .missing: "尚未使用"
        case .misused: "用法需改进"
        case .uncertain: "待确认"
        }
    }
}

struct GoalResult: Codable, Identifiable, Equatable {
    let goalId: String
    let status: GoalStatus
    let evidence: String?
    let hint: String?
    var id: String { goalId }
}

struct VocabularyResult: Codable, Identifiable, Equatable {
    let wordId: String
    let status: VocabularyStatus
    let evidence: String?
    let hint: String?
    var id: String { wordId }
}

struct LanguageSuggestion: Codable, Equatable {
    let original: String
    let revision: String
    let explanation: String
}

struct Assessment: Codable, Equatable {
    let goalResults: [GoalResult]
    let vocabularyResults: [VocabularyResult]
    let suggestions: [LanguageSuggestion]
    let retryPrompt: String

    func validate(against task: SceneTask, transcript: String) throws {
        guard goalResults.count == task.goals.count,
              Set(goalResults.map(\.goalId)) == Set(task.goals.map(\.id)),
              vocabularyResults.count == task.vocabulary.count,
              Set(vocabularyResults.map(\.wordId)) == Set(task.vocabulary.map(\.wordId)),
              suggestions.count <= 2,
              !retryPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              retryPrompt.unicodeScalars.count <= 500,
              suggestions.allSatisfy({ !$0.revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { throw PracticeError.invalidAssessment }

        let evidence = goalResults.compactMap(\.evidence) + vocabularyResults.compactMap(\.evidence) + suggestions.map(\.original)
        guard evidence.allSatisfy({ !$0.isEmpty && transcript.contains($0) }) else {
            throw PracticeError.invalidAssessment
        }
        func hasText(_ text: String?) -> Bool {
            !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        guard goalResults.allSatisfy({ result in
                  if result.status == .covered { return hasText(result.evidence) }
                  return hasText(result.hint) && (result.status != .missing || result.evidence == nil)
              }),
              vocabularyResults.allSatisfy({ result in
                  let requiresEvidence = [VocabularyStatus.used, .equivalent, .misused].contains(result.status)
                  return (!requiresEvidence || hasText(result.evidence))
                      && (result.status != .missing || result.evidence == nil)
                      && (result.status == .used || hasText(result.hint))
              }) else { throw PracticeError.invalidAssessment }
    }
}

struct AssessmentRequest: Codable {
    let sessionId: UUID
    let requestId: UUID
    let task: SceneTask
    let round: Int
    let transcript: String

    static let maxTranscriptLength = 4000

    func validate() throws {
        guard round == 1 || round == 2 else { throw PracticeError.invalidAssessment }
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PracticeError.blankAnswer }
        guard transcript.unicodeScalars.count <= Self.maxTranscriptLength else { throw PracticeError.answerTooLong }
    }
}

struct APIErrorResponse: Codable {
    let code: String
    let message: String
    let retryable: Bool
}

struct Attempt: Identifiable, Equatable {
    let id: UUID
    let round: Int
    let audioURL: URL?
    let transcript: String
    let revealedWordIds: Set<String>
    let assessment: Assessment

    init(round: Int, audioURL: URL? = nil, transcript: String, revealedWordIds: Set<String> = [], assessment: Assessment) {
        id = UUID()
        self.round = round
        self.audioURL = audioURL
        self.transcript = transcript
        self.revealedWordIds = revealedWordIds
        self.assessment = assessment
    }
}

enum PracticeMode: String, Codable {
    case demo, live
    var label: String { self == .demo ? "内置示范" : "实时 AI" }
}

struct PracticeSession: Identifiable {
    let id: UUID
    let task: SceneTask
    let mode: PracticeMode
    var attempts: [Attempt] = []
    var practiceWordIds: Set<String> = []

    init(id: UUID = UUID(), task: SceneTask, mode: PracticeMode) {
        self.id = id
        self.task = task
        self.mode = mode
    }
}

struct PracticeComparison {
    let task: SceneTask
    let first: Attempt
    let second: Attempt

    var firstCoverage: Int { first.assessment.goalResults.filter { $0.status == .covered }.count }
    var secondCoverage: Int { second.assessment.goalResults.filter { $0.status == .covered }.count }
    var coverageChange: Int { secondCoverage - firstCoverage }
    var firstWordCount: Int { usedWords(first).count }
    var secondWordCount: Int { usedWords(second).count }
    var wordChange: Int { secondWordCount - firstWordCount }
    var newWords: [SceneVocabulary] {
        let ids = usedWords(second).subtracting(usedWords(first))
        return task.vocabulary.filter { ids.contains($0.id) }
    }

    private func usedWords(_ attempt: Attempt) -> Set<String> {
        Set(attempt.assessment.vocabularyResults.filter { $0.status == .used }.map(\.wordId))
    }
}

enum PracticeError: LocalizedError {
    case missingFixture, invalidAssessment, unsupportedDemoAnswer, blankAnswer, answerTooLong

    var errorDescription: String? {
        switch self {
        case .missingFixture: "示例资源无法读取，请重新开始。"
        case .invalidAssessment: "反馈数据与本轮任务不一致，请重试。"
        case .unsupportedDemoAnswer: "内置示范仅支持两段预设回答。请选择示例一或示例二后提交。"
        case .blankAnswer: "请输入或确认英文回答后再提交。"
        case .answerTooLong: "英文回答最多 4000 个字符，请缩短后再提交。"
        }
    }
}
