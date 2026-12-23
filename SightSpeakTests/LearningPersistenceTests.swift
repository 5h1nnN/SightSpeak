import XCTest
import SwiftData
@testable import SightSpeak

@MainActor
final class LearningPersistenceTests: XCTestCase {
    func testDiskReopensWithBothRoundsAndCascadeDeletes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "nested/Learning.store")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
        let scenario = try DemoPracticeService().scenario(level: .cet6)
        var session = PracticeSession(task: scenario.task, mode: .live)
        let first = scenario.answers[0]
        let firstAttempt = Attempt(round: 1, transcript: first.transcript,
                                   revealedWordIds: [scenario.task.vocabulary[0].id], assessment: first.assessment)
        let firstSnapshot = AcceptedLearningRound(session: session, attempt: firstAttempt, thumbnail: Data([1, 2, 3]))
        do {
            let store = LearningStore(url: url)
            XCTAssertNil(store.unavailableMessage)
            try store.save(firstSnapshot)
            try store.save(firstSnapshot)
            XCTAssertEqual(store.history.count, 1)
            XCTAssertEqual(store.history.first?.rounds.count, 1)
            XCTAssertEqual(store.focusWords.count, 3)
        }
        session.practiceWordIds = [scenario.task.vocabulary[0].id]
        let second = scenario.answers[1]
        let secondAttempt = Attempt(round: 2, transcript: second.transcript,
                                    assessment: second.assessment)
        do {
            let store = LearningStore(url: url)
            XCTAssertEqual(store.history.first?.rounds.first?.transcript, first.transcript)
            XCTAssertEqual(store.history.first?.thumbnail, Data([1, 2, 3]))
            try store.save(AcceptedLearningRound(session: session, attempt: secondAttempt, thumbnail: nil))
        }
        do {
            let store = LearningStore(url: url)
            let record = try XCTUnwrap(store.history.first)
            XCTAssertEqual(record.id, session.id)
            XCTAssertEqual(record.task, scenario.task)
            XCTAssertEqual(record.rounds.map(\.round), [1, 2])
            XCTAssertEqual(record.rounds[0].revealedWordIds, firstAttempt.revealedWordIds)
            XCTAssertEqual(record.practiceWordIds, session.practiceWordIds)
            XCTAssertEqual(record.comparison?.secondWordCount, 4)
            XCTAssertEqual(store.focusWords.count, 3)
            XCTAssertTrue(store.focusWords.allSatisfy { $0.status == .used })
            try store.deletePractice(session.id)
            XCTAssertTrue(store.history.isEmpty)
            XCTAssertEqual(store.focusWords.count, 3)
        }
        let container = try LearningStore.makeContainer(url: url)
        let context = ModelContext(container)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PracticeRecord>()), 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<PracticeRoundRecord>()), 0)
    }

    func testStoreOpenFailureCanRetry() throws {
        var canOpen = false
        let store = LearningStore {
            guard canOpen else { throw LearningDataError.unavailable }
            return try LearningStore.makeContainer(inMemory: true)
        }
        XCTAssertNotNil(store.unavailableMessage)
        XCTAssertTrue(store.history.isEmpty)
        canOpen = true
        store.open()
        XCTAssertNil(store.unavailableMessage)
    }

    func testOrphanRoundAndFailedSaveRollBack() throws {
        var failSave = true
        let store = LearningStore(makeContainer: { try LearningStore.makeContainer(inMemory: true) }, commit: { context in
            if failSave { throw LearningDataError.unavailable }
            try context.save()
        })
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let session = PracticeSession(task: scenario.task, mode: .live)
        let first = scenario.answers[0]
        let second = scenario.answers[1]
        let firstSnapshot = AcceptedLearningRound(session: session,
            attempt: Attempt(round: 1, transcript: first.transcript, assessment: first.assessment), thumbnail: nil)
        let secondSnapshot = AcceptedLearningRound(session: session,
            attempt: Attempt(round: 2, transcript: second.transcript, assessment: second.assessment), thumbnail: nil)
        XCTAssertThrowsError(try store.save(secondSnapshot))
        XCTAssertThrowsError(try store.save(firstSnapshot))
        XCTAssertTrue(store.history.isEmpty)
        failSave = false
        try store.save(firstSnapshot)
        failSave = true
        XCTAssertThrowsError(try store.save(secondSnapshot))
        XCTAssertEqual(store.history.first?.rounds.count, 1)
        XCTAssertTrue(store.focusWords.allSatisfy { $0.status == .missing })
        failSave = false
        try store.save(secondSnapshot)
        XCTAssertEqual(store.history.first?.rounds.count, 2)
    }

    func testFocusPoliciesDeduplicateAndPreserveHistoryIndependently() throws {
        let scenario = try DemoPracticeService().scenario(level: .cet6)
        let store = LearningStore(inMemory: true)
        let first = scenario.answers[0]
        let session = PracticeSession(task: scenario.task, mode: .live)
        // Test storage policy using synthetic valid status/evidence combinations.
        let results = first.assessment.vocabularyResults.map { value in
            if value.wordId == "cet:landscape" {
                return VocabularyResult(wordId: value.wordId, status: .misused,
                                        evidence: first.transcript, hint: "检查场景用法")
            }
            if value.wordId == "cet:distance" {
                return VocabularyResult(wordId: value.wordId, status: .uncertain,
                                        evidence: nil, hint: "待确认")
            }
            return value
        }
        let assessment = Assessment(goalResults: first.assessment.goalResults, vocabularyResults: results,
                                    suggestions: first.assessment.suggestions, retryPrompt: first.assessment.retryPrompt)
        let snapshot = AcceptedLearningRound(session: session,
            attempt: Attempt(round: 1, transcript: first.transcript, assessment: assessment), thumbnail: nil)
        try store.save(snapshot)
        XCTAssertEqual(Set(store.focusWords.map(\.id)), ["cet:pedestrian", "cet:landscape"])
        try store.addWord("cet:path", from: snapshot)
        try store.addWord("cet:distance", from: snapshot)
        XCTAssertEqual(store.focusWords.count, 4)
        XCTAssertEqual(store.focusWords.first { $0.id == "cet:distance" }?.status, .uncertain)
        try store.removeWord("cet:landscape")
        try store.save(snapshot)
        XCTAssertFalse(store.isFocused("cet:landscape"), "A repeated accepted event must not undo a removal")

        let updatedTask = SceneTask(id: scenario.task.id, level: scenario.task.level,
                                    vocabularyVersion: "test-v2", title: scenario.task.title,
                                    prompt: scenario.task.prompt, observations: scenario.task.observations,
                                    goals: scenario.task.goals, vocabulary: scenario.task.vocabulary)
        let secondSession = PracticeSession(task: updatedTask, mode: .live)
        try store.save(AcceptedLearningRound(session: secondSession,
            attempt: Attempt(round: 1, transcript: first.transcript, assessment: first.assessment), thumbnail: nil))
        XCTAssertEqual(store.focusWords.count, 4)
        XCTAssertEqual(store.history.count, 2)
        XCTAssertEqual(store.focusWords.first { $0.id == "cet:landscape" }?.status, .missing)
        XCTAssertEqual(store.focusWords.first { $0.id == "cet:landscape" }?.vocabularyVersion, "test-v2")
        XCTAssertEqual(store.history.first { $0.id == session.id }?.task.vocabularyVersion, scenario.task.vocabularyVersion)

        let cet4 = try DemoPracticeService().scenario(level: .cet4)
        let basic = cet4.answers[0]
        try store.save(AcceptedLearningRound(session: PracticeSession(task: cet4.task, mode: .live),
            attempt: Attempt(round: 1, transcript: basic.transcript, assessment: basic.assessment), thumbnail: nil))
        XCTAssertEqual(store.focusWords.filter { $0.id == "cet:distance" }.count, 1)
        XCTAssertEqual(store.focusWords.first { $0.id == "cet:distance" }?.status, .missing)
        XCTAssertEqual(store.focusWords.count, 6)
        try store.clearFocusWords()
        XCTAssertTrue(store.focusWords.isEmpty)
        XCTAssertEqual(store.history.count, 3)
        XCTAssertEqual(store.history.first { $0.id == session.id }?.task, scenario.task)
        try store.clearHistory()
        XCTAssertTrue(store.history.isEmpty)
    }

    func testDemoNeverCreatesLearningData() throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let store = LearningStore(inMemory: true)
        let snapshot = AcceptedLearningRound(session: PracticeSession(task: scenario.task, mode: .demo),
            attempt: Attempt(round: 1, transcript: scenario.answers[0].transcript,
                             assessment: scenario.answers[0].assessment), thumbnail: nil)
        try store.save(snapshot)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertTrue(store.focusWords.isEmpty)
        XCTAssertThrowsError(try store.addWord(scenario.task.vocabulary[0].id, from: snapshot))
    }


    func testLegacyAndThreeQuestionHistoryReopenTogether() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Learning.store")
        let legacy = try DemoPracticeService().scenario(level: .cet4)
        let old = PracticeSession(task: legacy.task, mode: .live)
        let interview = try DemoPracticeService().interviewScenario(level: .cet6)
        var session = InterviewSession(task: interview.task, mode: .live)
        session.answers = interview.answers
        let snapshot = AcceptedInterview(session: session, feedback: interview.feedback, thumbnail: nil)
        do {
            let store = LearningStore(url: url)
            let attempt = Attempt(round: 1, transcript: legacy.answers[0].transcript, assessment: legacy.answers[0].assessment)
            try store.save(AcceptedLearningRound(session: old, attempt: attempt, thumbnail: nil))
            try store.saveInterview(snapshot)
            try store.saveInterview(snapshot)
            XCTAssertEqual(store.history.count, 2)
        }
        do {
            let store = LearningStore(url: url)
            XCTAssertNil(store.unavailableMessage)
            let stored = try XCTUnwrap(store.history.first { $0.id == session.id })
            XCTAssertEqual(stored.interview?.answers, interview.answers)
            XCTAssertEqual(stored.interview?.feedback, interview.feedback)
            XCTAssertEqual(stored.roundLabel, "3/3 轮")
            XCTAssertEqual(store.history.first { $0.id == old.id }?.rounds.count, 1)
            XCTAssertTrue(store.isFocused("cet:pedestrian"))
            try store.deletePractice(session.id)
            XCTAssertEqual(store.history.count, 1)
            XCTAssertTrue(store.isFocused("cet:pedestrian"))
        }
    }

}
