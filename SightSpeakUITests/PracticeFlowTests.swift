import XCTest

final class PracticeFlowTests: XCTestCase {
    private let libraryID = "D7E3E256-630B-4FBE-913D-E553A20BEEB6"

    private func app(persistent: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if persistent { app.launchEnvironment["SIGHTSPEAK_LIBRARY_TEST_ID"] = libraryID }
        else { app.launchEnvironment["SIGHTSPEAK_LIBRARY_MEMORY"] = "1" }
        return app
    }

    func testHomeNavigationAndCapturePage() {
        let app = app()
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["capture-entry"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["history-entry"].isHittable)
        XCTAssertTrue(app.buttons["focus-entry"].isHittable)
        XCTAssertFalse(app.buttons["choose-photo"].exists)
        capture(app, "Interview-home")
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "0 条练习")
        back("练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertEqual(app.staticTexts["focus-count"].label, "0 个单词")
        back("重点单词", in: app)
        tap(app.buttons["capture-entry"], in: app)
        XCTAssertTrue(app.navigationBars["拍摄"].exists)
        XCTAssertTrue(app.buttons["choose-photo"].exists)
        XCTAssertTrue(app.buttons["level-CET4"].exists)
        capture(app, "Interview-capture")
        tap(app.buttons["exit-practice"], in: app)
        XCTAssertTrue(app.buttons["capture-entry"].exists)
    }

    func testThreeRoundDemoDisplaysOnlyCurrentQuestion() {
        let app = app()
        continueAfterFailure = false
        app.launch()
        startDemo(app, level: "CET6")
        var questions = Set<String>()
        for round in 1...3 {
            XCTAssertEqual(app.staticTexts["practice-round"].label, "第 \(round) / 3 轮")
            XCTAssertTrue(questions.insert(app.staticTexts["current-question"].label).inserted)
            XCTAssertFalse(app.staticTexts["scene-task-title"].exists)
            XCTAssertFalse(app.buttons["import-audio"].exists)
            XCTAssertTrue(app.buttons["record-button"].exists)
            capture(app, "Interview-demo-round-\(round)")
            tap(app.buttons["demo-answer"], in: app)
            tap(app.buttons["submit-answer"], in: app)
            if round < 3 {
                XCTAssertTrue(app.navigationBars["情景练习"].exists)
                XCTAssertFalse(app.staticTexts["overall-summary"].exists)
            }
        }
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts["coverage-metric"].label, "3/3")
        XCTAssertEqual(app.staticTexts["vocabulary-metric"].label, "3/4")
        XCTAssertTrue(app.staticTexts["example-answer"].exists)
        capture(app, "Interview-demo-feedback")
        tap(app.buttons["finish-practice"], in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "0 条练习")
    }

    func testImportAndCancelGeneration() {
        let app = app()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["capture-entry"], in: app)
        choosePhoto("2012年1月29日", "Jan 29, 2012", in: app)
        XCTAssertTrue(app.navigationBars["确认照片"].waitForExistence(timeout: 10))
        capture(app, "Interview-photo-confirmation")
        tap(app.buttons["generate-scene"], in: app)
        tap(app.buttons["cancel-scene"], in: app)
        XCTAssertTrue(app.navigationBars["确认照片"].exists)
        tap(app.buttons["replace-photo"], in: app)
        selectPhoto("2016年4月12日", "Apr 12, 2016", in: app)
        XCTAssertTrue(app.navigationBars["确认照片"].waitForExistence(timeout: 10))
        tap(app.buttons["exit-practice"], in: app)
        XCTAssertTrue(app.navigationBars["拍摄"].exists)
    }

    func testCameraCancelReturnsToCapturePage() throws {
        let app = app()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["capture-entry"], in: app)
        let camera = app.buttons["capture-photo"]
        guard camera.exists else { throw XCTSkip("Camera unavailable on this simulator.") }
        addUIInterruptionMonitor(withDescription: "Camera permission") { alert in
            for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
                return true
            }
            return false
        }
        tap(camera, in: app)
        app.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Cancel", "取消")).firstMatch
        if cancel.waitForExistence(timeout: 8) {
            cancel.tap()
            XCTAssertTrue(app.navigationBars["拍摄"].waitForExistence(timeout: 8))
        } else {
            XCTAssertTrue(app.alerts.firstMatch.exists || app.navigationBars["拍摄"].exists)
        }
    }

    func testAutomaticRecordingTranscriptionAndComposer() throws {
        let app = app()
        continueAfterFailure = false
        app.launch()
        startDemo(app, level: "CET4")
        let editor = input(app)
        tap(editor, in: app)
        dismissKeyboardTutorial(in: app)
        editor.typeText("A park with people.")
        XCTAssertTrue(app.buttons["submit-answer"].isHittable)
        capture(app, "Interview-keyboard")
        addUIInterruptionMonitor(withDescription: "Microphone permission") { alert in
            for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
                return true
            }
            return false
        }
        tap(app.buttons["record-button"], in: app)
        let stop = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "record-button", "停止录音")).firstMatch
        if !stop.waitForExistence(timeout: 5) { app.tap() }
        guard stop.waitForExistence(timeout: 5) else {
            XCTAssertTrue(app.staticTexts["audio-message"].exists)
            throw XCTSkip("Microphone unavailable on simulator")
        }
        Thread.sleep(forTimeInterval: 1)
        stop.tap()
        // The stop action starts recognition directly; no additional transcription button.
        XCTAssertFalse(app.buttons["transcribe-audio"].exists)
        let replay = app.buttons["play-audio"]
        XCTAssertTrue(replay.waitForExistence(timeout: 55))
        XCTAssertTrue(replay.isEnabled)
        capture(app, "Interview-auto-transcription")
        tap(app.buttons["demo-answer"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertEqual(app.staticTexts["practice-round"].label, "第 2 / 3 轮")
    }

    func testLiveThreeQuestionPracticeAndHistory() throws {
        let app = app(persistent: true)
        continueAfterFailure = false
        app.launch()
        // Reset only the isolated acceptance store.
        tap(app.buttons["history-entry"], in: app)
        if app.buttons["clear-history"].isEnabled {
            tap(app.buttons["clear-history"], in: app)
            tap(app.buttons["清空练习历史"], in: app)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "history-count", "0 条练习")).firstMatch.waitForExistence(timeout: 8))
        }
        back("练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        if app.buttons["clear-focus"].isEnabled {
            tap(app.buttons["clear-focus"], in: app)
            tap(app.buttons["清空重点单词"], in: app)
        }
        back("重点单词", in: app)

        let cases: [(name: String, level: String, dateZH: String, dateEN: String, texts: [String])] = [
            ("park", "CET6", "2012年1月29日", "Jan 29, 2012", [
                "I can see several people walking along a path in a large park.",
                "The paved path crosses a wide grassy meadow and some pedestrians are strolling with dogs.",
                "Low hills are visible in the distance under a hazy sky, and a picnic table stands near the grass."
            ]),
            ("study", "CET4", "2016年4月12日", "Apr 12, 2016", [
                "There is a laptop, a lamp and some books on a wooden desk.",
                "The open laptop has a dark screen and a keyboard. A black lamp stands to its left.",
                "Stacks of books and loose documents are beside the computer near a plain white wall."
            ]),
            ("food", "CET6", "2023年7月11日", "Jul 11, 2023", [
                "A person is sitting behind a plate of rice and vegetables.",
                "There are two portions of white rice with a mixture of sliced onions, tomatoes and pepper in a sauce.",
                "A person in a red patterned shirt is behind the table, with another plate and clear glasses nearby."
            ]),
        ]
        for sample in cases {
            tap(app.buttons["capture-entry"], in: app)
            tap(app.buttons["level-\(sample.level)"], in: app)
            choosePhoto(sample.dateZH, sample.dateEN, in: app)
            XCTAssertTrue(generate(app))
            var questions = Set<String>()
            for (index, text) in sample.texts.enumerated() {
                XCTAssertEqual(app.staticTexts["practice-round"].label, "第 \(index + 1) / 3 轮")
                let question = app.staticTexts["current-question"].label
                XCTAssertTrue(questions.insert(question).inserted)
                print("INTERVIEW_QUESTION \(sample.name) \(index + 1): \(question)")
                enter(text, in: app)
                if index < 2 {
                    tap(app.buttons["submit-answer"], in: app)
                    XCTAssertTrue(app.navigationBars["情景练习"].exists)
                    XCTAssertFalse(app.staticTexts["overall-summary"].exists)
                } else {
                    XCTAssertTrue(evaluate(app))
                }
            }
            let coverage = app.staticTexts["coverage-metric"].label
            let words = app.staticTexts["vocabulary-metric"].label
            XCTAssertFalse(app.staticTexts["example-answer"].label.isEmpty)
            XCTAssertTrue(app.staticTexts["learning-saved"].exists)
            print("INTERVIEW_RESULT \(sample.name): coverage=\(coverage) words=\(words)")
            capture(app, "Interview-\(sample.name)-feedback")
            if sample.name == "park" {
                let bookmark = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "focus-word-")).firstMatch
                if bookmark.exists && !bookmark.label.contains("已加入") { tap(bookmark, in: app) }
            }
            tap(app.buttons["finish-practice"], in: app)
            XCTAssertTrue(app.buttons["recent-practice"].waitForExistence(timeout: 5))
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["recent-practice"].waitForExistence(timeout: 8))
        capture(app, "Interview-home-recent")
        tap(app.buttons["recent-practice"], in: app)
        XCTAssertTrue(app.staticTexts["example-answer"].exists)
        back("历史详情", in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "3 条练习")
        capture(app, "Interview-history")
        back("练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertNotEqual(app.staticTexts["focus-count"].label, "0 个单词")
        capture(app, "Interview-words")
    }

    @MainActor
    func testOfflineSavedHistoryAndSceneRecovery() async throws {
        let request = URLRequest(url: URL(string: "http://127.0.0.1:8000/health")!, timeoutInterval: 2)
        if (try? await URLSession.shared.data(for: request)) != nil {
            throw XCTSkip("Stop local proxy after the live interview test.")
        }
        let app = app(persistent: true)
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["recent-practice"].waitForExistence(timeout: 8))
        tap(app.buttons["recent-practice"], in: app)
        XCTAssertTrue(app.staticTexts["example-answer"].exists)
        back("历史详情", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertNotEqual(app.staticTexts["focus-count"].label, "0 个单词")
        back("重点单词", in: app)
        tap(app.buttons["capture-entry"], in: app)
        tap(app.buttons["start-live-sample"], in: app)
        tap(app.buttons["generate-scene"], in: app)
        XCTAssertTrue(app.buttons["scene-demo-fallback"].waitForExistence(timeout: 12))
        tap(app.buttons["scene-demo-fallback"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        XCTAssertEqual(app.staticTexts["scene-mode"].label, "内置示范")
        capture(app, "Interview-offline-demo")
    }

    private func startDemo(_ app: XCUIApplication, level: String) {
        tap(app.buttons["capture-entry"], in: app)
        tap(app.buttons["level-\(level)"], in: app)
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        XCTAssertTrue(app.navigationBars["情景练习"].waitForExistence(timeout: 5))
    }

    private func choosePhoto(_ dateZH: String, _ dateEN: String, in app: XCUIApplication) {
        tap(app.buttons["choose-photo"], in: app)
        selectPhoto(dateZH, dateEN, in: app)
    }

    private func selectPhoto(_ dateZH: String, _ dateEN: String, in app: XCUIApplication) {
        let photo = app.images.matching(identifier: "PXGGridLayout-Info")
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", dateZH, dateEN)).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20))
        photo.tap()
        XCTAssertTrue(app.navigationBars["确认照片"].waitForExistence(timeout: 15))
    }

    private func input(_ app: XCUIApplication) -> XCUIElement {
        let multiline = app.textViews["transcript-editor"]
        return multiline.exists ? multiline : app.textFields["transcript-editor"]
    }

    private func enter(_ text: String, in app: XCUIApplication) {
        let editor = input(app)
        tap(editor, in: app)
        dismissKeyboardTutorial(in: app)
        editor.typeText(text)
        XCTAssertEqual(editor.value as? String, text)
        XCTAssertTrue(app.buttons["submit-answer"].isHittable)
    }

    private func dismissKeyboardTutorial(in app: XCUIApplication) {
        let tutorial = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Continue", "继续")).firstMatch
        if tutorial.exists && tutorial.isHittable { tutorial.tap() }
    }

    private func generate(_ app: XCUIApplication) -> Bool {
        for _ in 0..<2 {
            tap(app.buttons["generate-scene"], in: app)
            let deadline = Date().addingTimeInterval(75)
            while Date() < deadline {
                if app.navigationBars["情景练习"].waitForExistence(timeout: 2) { return true }
                if app.buttons["generate-scene"].exists && app.staticTexts["scene-error"].exists { break }
            }
        }
        return false
    }

    private func evaluate(_ app: XCUIApplication) -> Bool {
        for _ in 0..<2 {
            tap(app.buttons["submit-answer"], in: app)
            let deadline = Date().addingTimeInterval(65)
            while Date() < deadline {
                if app.navigationBars["练习反馈"].waitForExistence(timeout: 2) { return true }
                if app.buttons["submit-answer"].isEnabled && !app.buttons["cancel-assessment"].exists { break }
            }
        }
        return false
    }

    private func back(_ title: String, in app: XCUIApplication) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.buttons.firstMatch.tap()
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        Thread.sleep(forTimeInterval: 0.4)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<15 {
            if element.exists && element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        XCTFail("Missing: \(element)", file: file, line: line)
    }
}
