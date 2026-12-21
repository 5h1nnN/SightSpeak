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
