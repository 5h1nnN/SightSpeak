import AVFoundation
import XCTest
@testable import SightSpeak

final class PracticeTests: XCTestCase {
    func testBothLevelsUseSharedValidFixturesAndCountChanges() throws {
        for level in CETLevel.allCases {
            let scenario = try DemoPracticeService().scenario(level: level)
            XCTAssertEqual(scenario.task.level, level)
            XCTAssertEqual(scenario.task.goals.count, 3)
            let answers = scenario.answers
            for answer in answers {
                try answer.assessment.validate(against: scenario.task, transcript: answer.transcript)
            }
            let first = Attempt(round: 1, transcript: answers[0].transcript, assessment: answers[0].assessment)
            let second = Attempt(round: 2, transcript: answers[1].transcript, assessment: answers[1].assessment)
            let result = PracticeComparison(task: scenario.task, first: first, second: second)
            XCTAssertEqual(result.firstCoverage, 1)
            XCTAssertEqual(result.secondCoverage, 3)
            XCTAssertEqual(result.firstWordCount, 1)
            XCTAssertEqual(result.secondWordCount, 4)
            XCTAssertEqual(result.newWords.count, 3)
            let regression = PracticeComparison(task: scenario.task, first: second, second: first)
            XCTAssertEqual(regression.coverageChange, -2)
            XCTAssertEqual(regression.wordChange, -3)
            XCTAssertTrue(regression.newWords.isEmpty)
        }
    }

    @MainActor
    func testDemoHasThreeQuestionsAndOnlyFinalFeedback() throws {
        for level in CETLevel.allCases {
            let model = PracticeViewModel()
            model.level = level
            model.chooseDemo()
            model.beginPractice()
            let scenario = try XCTUnwrap(model.scenario)
            let id = model.session?.id
            XCTAssertTrue(scenario.task.goals[0].hint.contains("picture"))
            for index in 0..<3 {
                XCTAssertEqual(model.currentRound, index + 1)
                XCTAssertEqual(model.currentQuestion?.id, scenario.task.goals[index].id)
                model.selectDemoAnswer()
                model.submit()
                if index < 2 {
                    XCTAssertEqual(model.step, .practice)
                    XCTAssertNil(model.session?.feedback)
                    XCTAssertTrue(model.transcript.isEmpty)
                }
            }
            XCTAssertEqual(model.step, .result)
            XCTAssertEqual(model.session?.id, id)
            XCTAssertEqual(model.session?.answers, scenario.answers)
            XCTAssertEqual(model.session?.feedback?.coverage, 3)
            XCTAssertFalse(model.session?.feedback?.exampleAnswer.isEmpty ?? true)
            XCTAssertTrue(model.library.history.isEmpty)
            model.finish()
            XCTAssertNil(model.session)
        }
    }

    func testDemoRejectsUnrecognizedOrBlankAnswers() throws {
        let service = DemoPracticeService()
        let scenario = try service.scenario(level: .cet4)
        XCTAssertThrowsError(try service.assess(transcript: "   ", scenario: scenario))
        XCTAssertThrowsError(try service.assess(transcript: "A different answer.", scenario: scenario))
    }

    @MainActor
    func testBundledAudioCanPlayInSimulator() async throws {
        let answer = try XCTUnwrap(DemoPracticeService().scenario(level: .cet4).answers.first)
        let url = try XCTUnwrap(answer.audioURL)
        let player = try AVAudioPlayer(contentsOf: url)
        XCTAssertGreaterThan(player.duration, 0.5)
        let audio = AudioPracticeService()
        audio.selectSample(url)
        await audio.togglePlayback()
        XCTAssertTrue(audio.isPlaying, audio.message ?? "Audio playback did not begin")
        audio.reset()
        XCTAssertFalse(audio.isPlaying)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Bundled audio must not be deleted")
    }

    @MainActor
    func testSimulatorRecordingCreatesAndCleansTemporaryAudio() async throws {
        let audio = AudioPracticeService()
        defer { audio.reset() }
        await audio.startRecording(limit: 2)
        guard audio.isRecording else { throw XCTSkip(audio.message ?? "Simulator microphone unavailable") }
        try await Task.sleep(for: .seconds(1))
        audio.stopRecording()
        let url = try XCTUnwrap(audio.audioURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: url).duration, 0)
        audio.reset()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

final class LocalProxyTests: XCTestCase {
    func testLocalProxyHealthWhenRunning() async throws {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:8000/health"))
        let (data, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["status"] as? String, "ok")
        XCTAssertEqual(Set(json.keys), ["status", "modelConfigured", "mode"])
    }
}
