import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import SightSpeak

final class SceneImageTests: XCTestCase {
    func testImageOrientationSizeAndMetadataAreNormalized() async throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 2000, height: 1000, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.3, green: 0.6, blue: 0.2, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let original = try XCTUnwrap(context.makeImage())
        let bytes = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, original, [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 31.0, kCGImagePropertyGPSLatitudeRef: "N"],
        ] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let prepared = try await ImageProcessor.prepare(bytes as Data)
        XCTAssertEqual(prepared.width, 640)
        XCTAssertEqual(prepared.height, 1280)
        XCTAssertLessThanOrEqual(prepared.data.count, 2 * 1024 * 1024)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(prepared.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(properties[kCGImagePropertyOrientation] as? Int ?? 1, 1)
        let thumbnail = try XCTUnwrap(prepared.historyThumbnail)
        XCTAssertLessThanOrEqual(thumbnail.count, 120 * 1024)
        let thumbSource = try XCTUnwrap(CGImageSourceCreateWithData(thumbnail as CFData, nil))
        let thumbProperties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(thumbSource, 0, nil) as? [CFString: Any])
        XCTAssertEqual(thumbProperties[kCGImagePropertyPixelHeight] as? Int, 320)
        XCTAssertNil(thumbProperties[kCGImagePropertyGPSDictionary])
        let camera = try await ImageProcessor.prepareCamera(original, orientation: .right)
        XCTAssertEqual(camera.width, 640)
        XCTAssertEqual(camera.height, 1280)
        XCTAssertLessThanOrEqual(camera.data.count, ImageProcessor.maxBytes)
    }

    func testUnreadableImageFails() async {
        do {
            _ = try await ImageProcessor.prepare(Data("invalid image".utf8))
            XCTFail("An invalid photo must not be accepted")
        } catch SceneImageError.unreadable {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}

private actor ControlledSceneService: SceneGenerating {
    struct Request {
        let sessionID: UUID
        let requestID: UUID
        let level: CETLevel
        let image: Data
    }
    private var requests: [Request] = []
    private var continuations: [UUID: CheckedContinuation<SceneTask, Error>] = [:]

    func generateScene(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) async throws -> SceneTask {
        requests.append(Request(sessionID: sessionID, requestID: requestID, level: level, image: image))
        // Deliberately allow a stale response even after the caller cancels.
        return try await withCheckedThrowingContinuation { continuations[requestID] = $0 }
    }

    func request(at index: Int) async throws -> Request {
        for _ in 0..<200 {
            if requests.indices.contains(index) { return requests[index] }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw PracticeRequestFailure.timeout
    }

    func complete(_ id: UUID, with result: Result<SceneTask, Error>) {
        continuations.removeValue(forKey: id)?.resume(with: result)
    }
}

final class SceneStateTests: XCTestCase {
    @MainActor
    func testRetryKeepsSessionAndRejectsCancelledResponse() async throws {
        let service = ControlledSceneService()
        let model = PracticeViewModel(sceneService: service)
        await model.chooseLiveSample().value
        let image = try XCTUnwrap(model.imageData)
        let first = try XCTUnwrap(model.beginPractice())
        let request = try await service.request(at: 0)
        XCTAssertEqual(request.image, image)
        XCTAssertTrue(model.generatingScene)
        model.cancelGeneration()
        XCTAssertEqual(model.step, .preview)
        XCTAssertEqual(model.imageData, image)
        let second = try XCTUnwrap(model.beginPractice())
        let retry = try await service.request(at: 1)
        XCTAssertEqual(request.sessionID, retry.sessionID)
        XCTAssertNotEqual(request.requestID, retry.requestID)
        let task = try DemoPracticeService().scenario(level: .cet4).task
        await service.complete(request.requestID, with: .success(task))
        await first.value
        XCTAssertNil(model.session)
        XCTAssertTrue(model.generatingScene)
        await service.complete(retry.requestID, with: .success(task))
        await second.value
        XCTAssertEqual(model.session?.id, retry.sessionID)
        XCTAssertEqual(model.session?.task, task)
        XCTAssertEqual(model.session?.mode, .live)
        XCTAssertEqual(model.imageData, image)
        model.reveal(task.vocabulary[0])
        XCTAssertEqual(model.revealedWordIds, [task.vocabulary[0].id])
        model.finish()
        XCTAssertNil(model.session)
        XCTAssertNil(model.imageData)
        XCTAssertNil(model.preparedImage)
        XCTAssertTrue(model.revealedWordIds.isEmpty)
    }

    @MainActor
    func testFailureAndReplacementPreservePreviewThenChangeSession() async throws {
        let service = ControlledSceneService()
        let model = PracticeViewModel(sceneService: service)
        await model.chooseLiveSample().value
        let image = try XCTUnwrap(model.imageData)
        let first = try XCTUnwrap(model.beginPractice())
        let request = try await service.request(at: 0)
        await service.complete(request.requestID, with: .failure(PracticeRequestFailure.unavailable))
        await first.value
        XCTAssertEqual(model.sceneFailure, .unavailable)
        XCTAssertEqual(model.step, .preview)
        XCTAssertEqual(model.imageData, image)
        await model.loadPhoto { Data("invalid".utf8) }.value
        XCTAssertNotNil(model.error)
        XCTAssertEqual(model.imageData, image)
        model.error = nil

        let retry = try XCTUnwrap(model.beginPractice())
        let oldRequest = try await service.request(at: 1)
        await model.chooseLiveSample().value
        model.level = .cet6
        let next = try XCTUnwrap(model.beginPractice())
        let newRequest = try await service.request(at: 2)
        XCTAssertNotEqual(oldRequest.sessionID, newRequest.sessionID)
        XCTAssertEqual(newRequest.level, .cet6)
        let oldTask = try DemoPracticeService().scenario(level: .cet4).task
        await service.complete(oldRequest.requestID, with: .success(oldTask))
        await retry.value
        XCTAssertNil(model.session)
        let task = try DemoPracticeService().scenario(level: .cet6).task
        let empty = SceneTask(id: task.id, level: task.level, vocabularyVersion: task.vocabularyVersion, title: task.title,
                              prompt: task.prompt, observations: task.observations, goals: task.goals, vocabulary: [])
        await service.complete(newRequest.requestID, with: .success(empty))
        await next.value
        XCTAssertEqual(model.session?.task, empty)
        XCTAssertTrue(model.revealedWordIds.isEmpty)
        XCTAssertEqual(model.step, .practice)
    }

    @MainActor
    func testFastReplacementIgnoresObsoletePhotoFailure() async throws {
        let model = PracticeViewModel()
        let previous = model.loadPhoto {
            try? await Task.sleep(for: .milliseconds(200))
            return Data("old invalid image".utf8)
        }
        await model.chooseLiveSample().value
        let image = try XCTUnwrap(model.preparedImage)
        await previous.value
        XCTAssertEqual(model.preparedImage, image)
        XCTAssertEqual(model.step, .preview)
        XCTAssertNil(model.error)
        XCTAssertFalse(model.loadingImage)
    }

    @MainActor
    func testCancelledPhotoImportCannotRestoreExitedPreview() async throws {
        let model = PracticeViewModel()
        let sample = try XCTUnwrap(model.sampleImage)
        let task = model.loadPhoto {
            try? await Task.sleep(for: .seconds(1))
            return sample
        }
        model.finish()
        await task.value
        XCTAssertEqual(model.step, .home)
        XCTAssertFalse(model.loadingImage)
        XCTAssertNil(model.imageData)
    }
}

private final class SceneURLProtocol: URLProtocol {
    static var response: ((URLRequest) throws -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let handler = try XCTUnwrap(Self.response)
            let (status, data) = try handler(request)
            let response = try XCTUnwrap(HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: status,
                                                       httpVersion: nil, headerFields: ["Content-Type": "application/json"]))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class SceneAPITests: XCTestCase {
    private func makeAPI() -> PracticeAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SceneURLProtocol.self]
        return PracticeAPI(session: URLSession(configuration: configuration))
    }

    override func tearDown() {
        SceneURLProtocol.response = nil
        super.tearDown()
    }

    func testRequestUsesMultipartAndDecodesFixedTask() async throws {
        let task = try DemoPracticeService().scenario(level: .cet6).task
        let sessionID = UUID()
        let requestID = UUID()
        let image = Data([0xff, 0xd8, 0xff, 0xd9])
        SceneURLProtocol.response = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.timeoutInterval, 70)
            XCTAssertEqual(request.url?.path, "/v1/scenes")
            XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    guard count > 0 else { break }
                    body.append(contentsOf: buffer.prefix(count))
                }
            }
            let text = String(decoding: body, as: UTF8.self)
            for field in ["name=\"level\"", "CET6", "name=\"sessionId\"", sessionID.uuidString,
                          "name=\"requestId\"", requestID.uuidString, "name=\"image\"", "Content-Type: image/jpeg"] {
                XCTAssertTrue(text.contains(field), "Missing multipart field: \(field)")
            }
            XCTAssertNotNil(body.range(of: image))
            return (200, try JSONEncoder().encode(task))
        }
        let response = try await makeAPI().generateScene(image: image, level: .cet6, sessionID: sessionID, requestID: requestID)
        XCTAssertEqual(response, task)
    }

    func testServerErrorAndWrongLevelAreRejected() async throws {
        let api = makeAPI()
        let task = try DemoPracticeService().scenario(level: .cet6).task
        SceneURLProtocol.response = { _ in
            (422, Data(#"{"code":"INVALID_IMAGE","message":"图片无法识别","retryable":false}"#.utf8))
        }
        do {
            _ = try await api.generateScene(image: Data([1]), level: .cet4, sessionID: UUID(), requestID: UUID())
            XCTFail("Expected an API error")
        } catch let error as PracticeRequestFailure {
            XCTAssertEqual(error.code, "INVALID_IMAGE")
            XCTAssertEqual(error.message, "图片无法识别")
            XCTAssertFalse(error.retryable)
        }
        SceneURLProtocol.response = { _ in (200, try JSONEncoder().encode(task)) }
        do {
            _ = try await api.generateScene(image: Data([1]), level: .cet4, sessionID: UUID(), requestID: UUID())
            XCTFail("Expected a level mismatch")
        } catch let error as PracticeRequestFailure {
            XCTAssertEqual(error, .invalidResponse)
        }
    }
    func testNetworkUnavailableMapsToRetryableFailure() async throws {
        SceneURLProtocol.response = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await makeAPI().generateScene(image: Data([1]), level: .cet4, sessionID: UUID(), requestID: UUID())
            XCTFail("Expected unavailable network")
        } catch let error as PracticeRequestFailure {
            XCTAssertEqual(error, .unavailable)
            XCTAssertTrue(error.retryable)
        }
    }

    func testAssessmentRequestContainsOriginalTaskSessionRoundAndConfirmedText() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet6)
        let answer = scenario.answers[1]
        let submitted = AssessmentRequest(sessionId: UUID(), requestId: UUID(), task: scenario.task, round: 2, transcript: answer.transcript)
        SceneURLProtocol.response = { request in
            XCTAssertEqual(request.url?.path, "/v1/assessments")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.timeoutInterval, 50)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            var body = request.httpBody ?? Data()
            if body.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    guard count > 0 else { break }
                    body.append(contentsOf: buffer.prefix(count))
                }
            }
            let decoded = try JSONDecoder().decode(AssessmentRequest.self, from: body)
            XCTAssertEqual(decoded.sessionId, submitted.sessionId)
            XCTAssertEqual(decoded.requestId, submitted.requestId)
            XCTAssertEqual(decoded.task, submitted.task)
            XCTAssertEqual(decoded.round, submitted.round)
            XCTAssertEqual(decoded.transcript, submitted.transcript)
            return (200, try JSONEncoder().encode(answer.assessment))
        }
        let result = try await makeAPI().assess(submitted)
        XCTAssertEqual(result, answer.assessment)
    }

    func testAssessmentRejectsUnrelatedEvidenceAndPreservesServerError() async throws {
        let scenario = try DemoPracticeService().scenario(level: .cet4)
        let request = AssessmentRequest(sessionId: UUID(), requestId: UUID(), task: scenario.task, round: 1, transcript: scenario.answers[0].transcript)
        SceneURLProtocol.response = { _ in (200, try JSONEncoder().encode(scenario.answers[1].assessment)) }
        do {
            _ = try await makeAPI().assess(request)
            XCTFail("Unrelated feedback must be rejected")
        } catch let error as PracticeRequestFailure {
            XCTAssertEqual(error, .invalidAssessment)
        }
        SceneURLProtocol.response = { _ in
            (409, Data(#"{"code":"VOCABULARY_VERSION_MISMATCH","message":"词库版本已更新，请重新生成练习任务。","retryable":false}"#.utf8))
        }
        do {
            _ = try await makeAPI().assess(request)
            XCTFail("Version errors must not be treated as successful feedback")
        } catch let error as PracticeRequestFailure {
            XCTAssertEqual(error.code, "VOCABULARY_VERSION_MISMATCH")
            XCTAssertFalse(error.retryable)
        }
    }

}
