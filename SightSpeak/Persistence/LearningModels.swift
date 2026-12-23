import Foundation
import SwiftData

enum LearningDataError: LocalizedError {
    case unavailable, invalidSnapshot, unsupportedVersion

    var errorDescription: String? {
        switch self {
        case .unavailable: "本地学习记录暂时不可用，请重试。"
        case .invalidSnapshot: "练习记录与已保存的任务或轮次不一致。"
        case .unsupportedVersion: "此学习记录的格式暂不支持。"
        }
    }
}

/// Keep historical task and feedback formats independent of the live API's evolution.
private struct VersionedSnapshot<Value: Codable>: Codable {
    let version: Int
    let value: Value
}

enum LearningSnapshotCodec {
    static func encode<Value: Codable>(_ value: Value) throws -> Data {
        try JSONEncoder().encode(VersionedSnapshot(version: 1, value: value))
    }

    static func decode<Value: Codable>(_ type: Value.Type, from data: Data) throws -> Value {
        let snapshot = try JSONDecoder().decode(VersionedSnapshot<Value>.self, from: data)
        guard snapshot.version == 1 else { throw LearningDataError.unsupportedVersion }
        return snapshot.value
    }
}

struct SavedRound: Identifiable {
    var id: Int { round }
    let round: Int
    let assessedAt: Date
    let transcript: String
    let revealedWordIds: Set<String>
    let assessment: Assessment

    init(attempt: Attempt, assessedAt: Date = .now) {
        round = attempt.round
        self.assessedAt = assessedAt
        transcript = attempt.transcript
        revealedWordIds = attempt.revealedWordIds
        assessment = attempt.assessment
    }

    init(record: PracticeRoundRecord) throws {
        round = record.round
        assessedAt = record.assessedAt
        transcript = record.transcript
        revealedWordIds = Set(record.revealedWordIds)
        assessment = try LearningSnapshotCodec.decode(Assessment.self, from: record.assessmentData)
    }

    var attempt: Attempt {
        Attempt(round: round, transcript: transcript, revealedWordIds: revealedWordIds, assessment: assessment)
    }

    var coverage: Int { assessment.goalResults.filter { $0.status == .covered }.count }
    var correctWords: Int { assessment.vocabularyResults.filter { $0.status == .used }.count }
}

/// A value snapshot of an accepted round. No reference to the temporary audio or full photo.
struct AcceptedLearningRound {
    let sessionId: UUID
    let task: SceneTask
    let mode: PracticeMode
    let thumbnail: Data?
    let practiceWordIds: Set<String>
    let round: SavedRound

    init(session: PracticeSession, attempt: Attempt, thumbnail: Data?, assessedAt: Date = .now) {
        sessionId = session.id
        task = session.task
        mode = session.mode
        self.thumbnail = thumbnail
        practiceWordIds = session.practiceWordIds
        round = SavedRound(attempt: attempt, assessedAt: assessedAt)
    }

    var roundKey: String { "\(sessionId.uuidString):\(round.round)" }
}

struct SavedPractice: Identifiable {
    let id: UUID
    let task: SceneTask
    let firstSavedAt: Date
    let lastAssessedAt: Date
    let thumbnail: Data?
    let practiceWordIds: Set<String>
    let rounds: [SavedRound]

    init(record: PracticeRecord) throws {
        id = record.sessionId
        task = try LearningSnapshotCodec.decode(SceneTask.self, from: record.taskData)
        firstSavedAt = record.firstSavedAt
        lastAssessedAt = record.lastAssessedAt
        thumbnail = record.thumbnail
        practiceWordIds = Set(record.practiceWordIds)
        rounds = try record.rounds.sorted { $0.round < $1.round }.map(SavedRound.init(record:))
        guard record.mode == PracticeMode.live.rawValue, task.level.rawValue == record.level,
              task.vocabularyVersion == record.vocabularyVersion,
              (1...2).contains(rounds.count), rounds.map(\.round) == Array(1...rounds.count)
        else { throw LearningDataError.invalidSnapshot }
    }

    var comparison: PracticeComparison? {
        guard rounds.count == 2 else { return nil }
        return PracticeComparison(task: task, first: rounds[0].attempt, second: rounds[1].attempt)
    }

    var isComplete: Bool { rounds.count == 2 }
}

struct SavedFocusWord: Identifiable {
    var id: String { word.wordId }
    let word: SceneVocabulary
    let vocabularyVersion: String
    let addedAt: Date
    let lastAssessedAt: Date
    let status: VocabularyStatus
    let sceneTitle: String
    let hint: String?
    let evidence: String?

    init(record: FocusWord) throws {
        word = try LearningSnapshotCodec.decode(SceneVocabulary.self, from: record.wordData)
        guard word.wordId == record.wordId, let status = VocabularyStatus(rawValue: record.status)
        else { throw LearningDataError.invalidSnapshot }
        self.status = status
        vocabularyVersion = record.vocabularyVersion
        addedAt = record.addedAt
        lastAssessedAt = record.lastAssessedAt
        sceneTitle = record.sceneTitle
        hint = record.hint
        evidence = record.evidence
    }
}

@Model
final class PracticeRecord {
    @Attribute(.unique) var sessionId: UUID
    var firstSavedAt: Date
    var lastAssessedAt: Date
    var level: String
    var sceneTitle: String
    var mode: String
    var vocabularyVersion: String
    var taskData: Data
    var thumbnail: Data?
    var practiceWordIds: [String]
    @Relationship(deleteRule: .cascade, inverse: \PracticeRoundRecord.practice)
    var rounds: [PracticeRoundRecord] = []

    init(_ snapshot: AcceptedLearningRound) throws {
        sessionId = snapshot.sessionId
        firstSavedAt = .now
        lastAssessedAt = snapshot.round.assessedAt
        level = snapshot.task.level.rawValue
        sceneTitle = snapshot.task.title
        mode = snapshot.mode.rawValue
        vocabularyVersion = snapshot.task.vocabularyVersion
        taskData = try LearningSnapshotCodec.encode(snapshot.task)
        thumbnail = snapshot.thumbnail
        practiceWordIds = snapshot.practiceWordIds.sorted()
    }
}

@Model
final class PracticeRoundRecord {
    @Attribute(.unique) var roundKey: String
    var round: Int
    var assessedAt: Date
    var transcript: String
    var revealedWordIds: [String]
    var assessmentData: Data
    var practice: PracticeRecord?

    init(_ snapshot: AcceptedLearningRound) throws {
        roundKey = snapshot.roundKey
        round = snapshot.round.round
        assessedAt = snapshot.round.assessedAt
        transcript = snapshot.round.transcript
        revealedWordIds = snapshot.round.revealedWordIds.sorted()
        assessmentData = try LearningSnapshotCodec.encode(snapshot.round.assessment)
    }
}

@Model
final class FocusWord {
    @Attribute(.unique) var wordId: String
    var wordData: Data
    var vocabularyVersion: String
    var addedAt: Date
    var lastAssessedAt: Date
    var status: String
    var sceneTitle: String
    var hint: String?
    var evidence: String?

    init(word: SceneVocabulary, result: VocabularyResult, task: SceneTask, assessedAt: Date) throws {
        wordId = word.wordId
        wordData = try LearningSnapshotCodec.encode(word)
        vocabularyVersion = task.vocabularyVersion
        addedAt = .now
        lastAssessedAt = assessedAt
        status = result.status.rawValue
        sceneTitle = task.title
        hint = result.hint
        evidence = result.evidence
    }

    func update(word: SceneVocabulary, result: VocabularyResult, task: SceneTask, assessedAt: Date) throws {
        guard assessedAt >= lastAssessedAt else { return }
        wordData = try LearningSnapshotCodec.encode(word)
        vocabularyVersion = task.vocabularyVersion
        lastAssessedAt = assessedAt
        status = result.status.rawValue
        sceneTitle = task.title
        hint = result.hint
        evidence = result.evidence
    }
}

enum LearningSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [PracticeRecord.self, PracticeRoundRecord.self, FocusWord.self] }
}
