import Foundation
import SwiftData
import Combine

@MainActor
final class LearningStore: ObservableObject {
    @Published private(set) var history: [SavedPractice] = []
    @Published private(set) var focusWords: [SavedFocusWord] = []
    @Published private(set) var unavailableMessage: String?

    private let makeContainer: () throws -> ModelContainer
    private let commit: (ModelContext) throws -> Void
    private var container: ModelContainer?
    private var context: ModelContext?

    init(makeContainer: @escaping () throws -> ModelContainer,
         commit: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.makeContainer = makeContainer
        self.commit = commit
        open()
    }

    convenience init(inMemory: Bool = false, url: URL? = nil) {
        self.init { try Self.makeContainer(inMemory: inMemory, url: url) }
    }

    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: LearningSchemaV1.self)
        let configuration: ModelConfiguration
        if let url {
            configuration = ModelConfiguration("Learning", schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("Learning", schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        }
        if !configuration.isStoredInMemoryOnly {
            try FileManager.default.createDirectory(at: configuration.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    static func appStore() -> LearningStore {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["SIGHTSPEAK_LIBRARY_MEMORY"] == "1" {
            return LearningStore(inMemory: true)
        }
        if let name = environment["SIGHTSPEAK_LIBRARY_TEST_ID"], let id = UUID(uuidString: name) {
            let url = FileManager.default.temporaryDirectory.appending(path: "Learning-\(id.uuidString).store")
            return LearningStore(url: url)
        }
        #endif
        return LearningStore()
    }

    /// A failed open never discards an existing database or falls back to a temporary store.
    func open() {
        do {
            if context == nil {
                let container = try makeContainer()
                let context = ModelContext(container)
                context.autosaveEnabled = false
                self.container = container
                self.context = context
            }
            try reload()
            unavailableMessage = nil
        } catch {
            unavailableMessage = "本地学习记录暂时不可用，请重试。"
        }
    }

    private func requireContext() throws -> ModelContext {
        guard let context, unavailableMessage == nil else { throw LearningDataError.unavailable }
        return context
    }

    func isFocused(_ wordId: String) -> Bool {
        focusWords.contains { $0.id == wordId }
    }

    func save(_ snapshot: AcceptedLearningRound) throws {
        guard snapshot.mode == .live else { return }
        let context = try requireContext()
        try snapshot.round.assessment.validate(against: snapshot.task, transcript: snapshot.round.transcript)
        let sessionId = snapshot.sessionId
        let roundKey = snapshot.roundKey
        if let existing = try context.fetch(FetchDescriptor<PracticeRoundRecord>(predicate: #Predicate { $0.roundKey == roundKey })).first {
            let old = try SavedRound(record: existing)
            guard old.transcript == snapshot.round.transcript, old.assessment == snapshot.round.assessment,
                  old.revealedWordIds == snapshot.round.revealedWordIds,
                  let practice = existing.practice,
                  try LearningSnapshotCodec.decode(SceneTask.self, from: practice.taskData) == snapshot.task
            else { throw LearningDataError.invalidSnapshot }
            return
        }
        let record = try context.fetch(FetchDescriptor<PracticeRecord>(predicate: #Predicate { $0.sessionId == sessionId })).first
        try transaction(in: context) {
            let practice: PracticeRecord
            if let record {
                guard snapshot.round.round == 2, record.rounds.map(\.round) == [1],
                      try LearningSnapshotCodec.decode(SceneTask.self, from: record.taskData) == snapshot.task
                else { throw LearningDataError.invalidSnapshot }
                practice = record
            } else {
                guard snapshot.round.round == 1 else { throw LearningDataError.invalidSnapshot }
                practice = try PracticeRecord(snapshot)
                context.insert(practice)
            }
            let round = try PracticeRoundRecord(snapshot)
            context.insert(round)
            practice.rounds.append(round)
            practice.lastAssessedAt = snapshot.round.assessedAt
            practice.practiceWordIds = snapshot.practiceWordIds.sorted()
            for result in snapshot.round.assessment.vocabularyResults {
                guard let word = snapshot.task.vocabulary.first(where: { $0.id == result.wordId }) else {
                    throw LearningDataError.invalidSnapshot
                }
                let automatic = [VocabularyStatus.missing, .misused, .equivalent].contains(result.status)
                try updateFocus(word: word, result: result, task: snapshot.task, assessedAt: snapshot.round.assessedAt, insertIfAbsent: automatic, in: context)
            }
        }
    }

    func addWord(_ wordId: String, from snapshot: AcceptedLearningRound) throws {
        let context = try requireContext()
        let roundKey = snapshot.roundKey
        guard snapshot.mode == .live,
              let word = snapshot.task.vocabulary.first(where: { $0.id == wordId }),
              let result = snapshot.round.assessment.vocabularyResults.first(where: { $0.wordId == wordId }),
              try context.fetchCount(FetchDescriptor<PracticeRoundRecord>(predicate: #Predicate { $0.roundKey == roundKey })) == 1
        else { throw LearningDataError.invalidSnapshot }
        try transaction(in: context) {
            try updateFocus(word: word, result: result, task: snapshot.task, assessedAt: snapshot.round.assessedAt, insertIfAbsent: true, in: context)
        }
    }

    private func updateFocus(word: SceneVocabulary, result: VocabularyResult, task: SceneTask, assessedAt: Date,
                             insertIfAbsent: Bool, in context: ModelContext) throws {
        let wordId = word.id
        if let existing = try context.fetch(FetchDescriptor<FocusWord>(predicate: #Predicate { $0.wordId == wordId })).first {
            try existing.update(word: word, result: result, task: task, assessedAt: assessedAt)
        } else if insertIfAbsent {
            context.insert(try FocusWord(word: word, result: result, task: task, assessedAt: assessedAt))
        }
    }

    func saveInterview(_ snapshot: AcceptedInterview) throws {
        guard snapshot.mode == .live else { return }
        let context = try requireContext()
        try snapshot.completed.feedback.validate(against: snapshot.request)
        let sessionId = snapshot.sessionId
        if let existing = try context.fetch(FetchDescriptor<PracticeRecord>(predicate: #Predicate { $0.sessionId == sessionId })).first {
            let stored = try SavedPractice(record: existing)
            guard stored.task == snapshot.task, stored.interview == snapshot.completed else {
                throw LearningDataError.invalidSnapshot
            }
            return
        }
        try transaction(in: context) {
            let practice = try PracticeRecord(snapshot)
            context.insert(practice)
            for (index, answer) in snapshot.completed.answers.enumerated() {
                let round = try PracticeRoundRecord(snapshot, answer: answer, index: index)
                context.insert(round)
                practice.rounds.append(round)
            }
            for result in snapshot.completed.feedback.vocabularyResults {
                guard let word = snapshot.task.vocabulary.first(where: { $0.id == result.wordId }) else {
                    throw LearningDataError.invalidSnapshot
                }
                let automatic = [VocabularyStatus.missing, .misused, .equivalent].contains(result.status)
                try updateFocus(word: word, result: result, task: snapshot.task, assessedAt: snapshot.assessedAt,
                                insertIfAbsent: automatic, in: context)
            }
        }
    }

    func addWord(_ wordId: String, from snapshot: AcceptedInterview) throws {
        let context = try requireContext()
        guard snapshot.mode == .live,
              let word = snapshot.task.vocabulary.first(where: { $0.id == wordId }),
              let result = snapshot.completed.feedback.vocabularyResults.first(where: { $0.wordId == wordId }),
              let saved = history.first(where: { $0.id == snapshot.sessionId }),
              saved.task == snapshot.task, saved.interview == snapshot.completed
        else { throw LearningDataError.invalidSnapshot }
        try transaction(in: context) {
            try updateFocus(word: word, result: result, task: snapshot.task, assessedAt: snapshot.assessedAt,
                            insertIfAbsent: true, in: context)
        }
    }

    func deletePractice(_ sessionId: UUID) throws {
        let context = try requireContext()
        try transaction(in: context) {
            if let record = try context.fetch(FetchDescriptor<PracticeRecord>(predicate: #Predicate { $0.sessionId == sessionId })).first {
                context.delete(record)
            }
        }
    }

    func clearHistory() throws {
        let context = try requireContext()
        try transaction(in: context) {
            for record in try context.fetch(FetchDescriptor<PracticeRecord>()) { context.delete(record) }
        }
    }

    func removeWord(_ wordId: String) throws {
        let context = try requireContext()
        try transaction(in: context) {
            if let word = try context.fetch(FetchDescriptor<FocusWord>(predicate: #Predicate { $0.wordId == wordId })).first {
                context.delete(word)
            }
        }
    }

    func clearFocusWords() throws {
        let context = try requireContext()
        try transaction(in: context) {
            for word in try context.fetch(FetchDescriptor<FocusWord>()) { context.delete(word) }
        }
    }

    private func transaction(in context: ModelContext, _ changes: () throws -> Void) throws {
        do {
            try changes()
            try commit(context)
        } catch {
            context.rollback()
            throw error
        }
        do {
            try reload()
        } catch {
            unavailableMessage = "学习记录已保存，但暂时无法读取，请重试。"
            throw error
        }
    }

    private func reload() throws {
        guard let context else { throw LearningDataError.unavailable }
        let records = try context.fetch(FetchDescriptor<PracticeRecord>(sortBy: [SortDescriptor(\.lastAssessedAt, order: .reverse)]))
        let words = try context.fetch(FetchDescriptor<FocusWord>(sortBy: [SortDescriptor(\.lastAssessedAt, order: .reverse), SortDescriptor(\.wordId)]))
        let loadedHistory = try records.map(SavedPractice.init(record:))
        let loadedWords = try words.map(SavedFocusWord.init(record:))
        history = loadedHistory
        focusWords = loadedWords
    }
}
