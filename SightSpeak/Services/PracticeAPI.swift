import Foundation

protocol SceneGenerating {
    func generateScene(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) async throws -> SceneTask
}

protocol AudioTranscribing {
    func transcribe(audioURL: URL) async throws -> String
}

protocol InterviewEvaluating {
    func evaluate(_ request: InterviewRequest) async throws -> InterviewFeedback
}

protocol AssessmentEvaluating {
    func assess(_ request: AssessmentRequest) async throws -> Assessment
}

struct PracticeRequestFailure: LocalizedError, Equatable {
    let code: String
    let message: String
    let retryable: Bool

    var errorDescription: String? { message }

    static let unavailable = PracticeRequestFailure(code: "NETWORK_UNAVAILABLE", message: "暂时无法连接 AI 服务，请稍后重试。", retryable: true)
    static let timeout = PracticeRequestFailure(code: "MODEL_TIMEOUT", message: "AI 分析超时，请重试。", retryable: true)
    static let invalidResponse = PracticeRequestFailure(code: "INVALID_RESPONSE", message: "AI 返回的任务无法读取，请重试。", retryable: true)
    static let invalidAssessment = PracticeRequestFailure(code: "INVALID_RESPONSE", message: "AI 返回的反馈与本轮回答不一致，请重试。", retryable: true)
    static let answerTooLong = PracticeRequestFailure(code: "ANSWER_TOO_LONG", message: "英文回答最多 4000 个字符，请缩短后再提交。", retryable: false)
    static let invalidAudio = PracticeRequestFailure(code: "INVALID_AUDIO", message: "请选择不超过 60 秒、8 MiB 的可播放音频。", retryable: false)
    static let transcriptionUnavailable = PracticeRequestFailure(code: "ASR_UNAVAILABLE", message: "暂时无法连接本机语音转写服务。", retryable: true)
    static let invalidImage = PracticeRequestFailure(code: "INVALID_IMAGE", message: "照片尚未准备好，请重新选择图片。", retryable: false)
}

private struct TranscriptionResponse: Decodable {
    let text: String
    let source: String
}

struct PracticeAPI: SceneGenerating, AssessmentEvaluating, InterviewEvaluating, AudioTranscribing {
    static let localBaseURL = URL(string: "http://127.0.0.1:8000")!
    private static let sceneTimeout: TimeInterval = 70
    private static let assessmentTimeout: TimeInterval = 50
    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = localBaseURL, session: URLSession? = nil) {
        self.baseURL = baseURL
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = Self.sceneTimeout
            configuration.timeoutIntervalForResource = 75
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.urlCache = nil
            configuration.httpCookieStorage = nil
            configuration.httpShouldSetCookies = false
            self.session = URLSession(configuration: configuration)
        }
    }

    func generateScene(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) async throws -> SceneTask {
        guard !image.isEmpty, image.count <= ImageProcessor.maxBytes else { throw PracticeRequestFailure.invalidImage }
        let request = makeRequest(image: image, level: level, sessionID: sessionID, requestID: requestID)
        let task: SceneTask = try await send(request, invalidResponse: .invalidResponse, tooLarge: .invalidImage)
        try task.validateLive(for: level)
        return task
    }

    func assess(_ assessmentRequest: AssessmentRequest) async throws -> Assessment {
        try assessmentRequest.validate()
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/assessments"), timeoutInterval: Self.assessmentTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(assessmentRequest)
        let assessment: Assessment = try await send(request, invalidResponse: .invalidAssessment, tooLarge: .answerTooLong)
        do {
            try assessment.validate(against: assessmentRequest.task, transcript: assessmentRequest.transcript)
        } catch {
            throw PracticeRequestFailure.invalidAssessment
        }
        return assessment
    }

    func evaluate(_ interview: InterviewRequest) async throws -> InterviewFeedback {
        try interview.validate()
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/interviews"), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(interview)
        let feedback: InterviewFeedback = try await send(request, invalidResponse: .invalidAssessment, tooLarge: .answerTooLong)
        do { try feedback.validate(against: interview) } catch { throw PracticeRequestFailure.invalidAssessment }
        return feedback
    }

    func transcribe(audioURL: URL) async throws -> String {
        let audio = try await Task.detached(priority: .userInitiated) {
            let handle = try FileHandle(forReadingFrom: audioURL)
            defer { try? handle.close() }
            let limit = 8 * 1024 * 1024
            let data = try handle.read(upToCount: limit + 1) ?? Data()
            guard !data.isEmpty, data.count <= limit else { throw PracticeRequestFailure.invalidAudio }
            return data
        }.value
        try Task.checkCancellation()
        let boundary = "SightSpeak-" + UUID().uuidString
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"recording.audio\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body.append(audio)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/transcriptions"), timeoutInterval: 50)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        do {
            let response: TranscriptionResponse = try await send(request, invalidResponse: .transcriptionUnavailable, tooLarge: .invalidAudio)
            let text = response.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response.source == "local_whisper", !text.isEmpty, text.unicodeScalars.count <= AssessmentRequest.maxTranscriptLength else {
                throw PracticeRequestFailure.transcriptionUnavailable
            }
            return text
        } catch let failure as PracticeRequestFailure {
            if failure.code == "NETWORK_UNAVAILABLE" { throw PracticeRequestFailure.transcriptionUnavailable }
            if failure.code == "MODEL_TIMEOUT" {
                throw PracticeRequestFailure(code: "ASR_TIMEOUT", message: "本机转写超时，请重试。", retryable: true)
            }
            throw failure
        }
    }

    private func send<T: Decodable>(_ request: URLRequest, invalidResponse: PracticeRequestFailure, tooLarge: PracticeRequestFailure) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            if error.code == .timedOut { throw PracticeRequestFailure.timeout }
            throw PracticeRequestFailure.unavailable
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 413 { throw tooLarge }
            if let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data), !apiError.message.isEmpty {
                throw PracticeRequestFailure(code: apiError.code, message: apiError.message, retryable: apiError.retryable)
            }
            if http.statusCode == 504 { throw PracticeRequestFailure.timeout }
            throw PracticeRequestFailure.unavailable
        }
        guard let decoded = try? JSONDecoder().decode(T.self, from: data) else { throw invalidResponse }
        return decoded
    }

    private func makeRequest(image: Data, level: CETLevel, sessionID: UUID, requestID: UUID) -> URLRequest {
        let boundary = "SightSpeak-" + UUID().uuidString
        var body = Data()
        func append(_ text: String) { body.append(contentsOf: text.utf8) }
        for (name, value) in [("level", level.rawValue), ("sessionId", sessionID.uuidString), ("requestId", requestID.uuidString)] {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"image\"; filename=\"scene.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n")
        body.append(image)
        append("\r\n--\(boundary)--\r\n")
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/scenes"), timeoutInterval: Self.sceneTimeout)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        return request
    }
}
