import XCTest
@testable import SightSpeak

private struct ImmediateTranscriber: AudioTranscribing {
    func transcribe(audioURL: URL) async throws -> String {
        "A person is walking."
    }
}

private actor DeferredTranscriber: AudioTranscribing {
    private var continuation: CheckedContinuation<String, Never>?

    func transcribe(audioURL: URL) async throws -> String {
        await withCheckedContinuation { continuation = $0 }
    }

    func waitForRequest() async throws {
        for _ in 0..<100 {
            if continuation != nil { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw PracticeRequestFailure.timeout
    }

    func complete() {
        continuation?.resume(returning: "Obsolete text.")
        continuation = nil
    }
}

@MainActor
final class LocalTranscriptionTests: XCTestCase {
    func testSimulatorTranscriptionReturnsTextAndKeepsRecording() async throws {
        let audio = AudioPracticeService(transcriber: ImmediateTranscriber())
        let sample = try XCTUnwrap(DemoPracticeService().scenario(level: .cet4).answers.first?.audioURL)
        audio.selectSample(sample)
        var result: String?
        await audio.transcribe { result = $0 }
        for _ in 0..<100 {
            if !audio.isTranscribing { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(result, "A person is walking.")
        XCTAssertEqual(audio.audioURL, sample)
        XCTAssertTrue(audio.message?.contains("本机识别") == true)
    }

    func testCancelledTranscriptionCannotUpdateNewRecording() async throws {
        let service = DeferredTranscriber()
        let audio = AudioPracticeService(transcriber: service)
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        audio.selectSample(scenario.answers[0].audioURL)
        var result: String?
        await audio.transcribe { result = $0 }
        try await service.waitForRequest()
        audio.selectSample(scenario.answers[1].audioURL)
        await service.complete()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(result)
        XCTAssertEqual(audio.audioURL, scenario.answers[1].audioURL)
        XCTAssertFalse(audio.isTranscribing)
    }

    func testActualProxyTranscribesBundledRecording() async throws {
        let sample = try XCTUnwrap(DemoPracticeService().scenario(level: .cet4).answers.first?.audioURL)
        let result = try await PracticeAPI().transcribe(audioURL: sample)
        XCTAssertEqual(result, "There are people walking along a path.")
    }
}
