import XCTest
import SwiftData
@testable import SightSpeak

@MainActor
final class LearningPersistenceTests: XCTestCase {
    func testDiskReopensWithBothRoundsAndCascadeDeletes() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Learning.store")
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
            try store.deletePractice(session.id)
            XCTAssertTrue(store.history.isEmpty)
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
        try store.save(secondSnapshot)
        XCTAssertEqual(store.history.first?.rounds.count, 2)
    }
}
