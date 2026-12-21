import XCTest

final class PracticeFlowTests: XCTestCase {
    func testCET6TwoRoundDemo() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        XCTAssertTrue(app.buttons["level-CET6"].waitForExistence(timeout: 10))
        capture(app, named: "SightSpeak-home")
        tap(app.buttons["level-CET6"], in: app)
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["hint-0"], in: app)
        tap(app.buttons["sample-answer-1"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.staticTexts["词汇诊断"].waitForExistence(timeout: 5) || app.navigationBars["练习反馈"].exists)
        tap(app.buttons["retry-practice"], in: app)
        tap(app.buttons["sample-answer-2"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习结果"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["1/3 → 3/3"].exists)
        XCTAssertTrue(app.staticTexts["1/4 → 4/4"].exists)
        capture(app, named: "SightSpeak-result")
        tap(app.buttons["finish-practice"], in: app)
        XCTAssertTrue(app.buttons["start-demo"].waitForExistence(timeout: 5))
    }

    func testImportedPhotoPreview() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["choose-photo"], in: app)
        // The imported CC0 photograph has capture date 2012-01-29. Current
        // system PhotosPicker exposes its grid as accessibility images.
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "2012年1月29日", "Jan 29, 2012")).firstMatch
        if photo.waitForExistence(timeout: 5) {
            photo.tap()
        } else {
            print("PHOTO_PICKER_HIERARCHY: \(app.debugDescription)")
            XCTFail("Expected an imported photo in the Simulator library")
        }
        XCTAssertTrue(app.navigationBars["确认场景"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["照片已准备好"].exists)
        capture(app, named: "SightSpeak-photo-preview")
    }

    func testSpeechSampleReturnsTranscriptOrDisplaysRecovery() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        addUIInterruptionMonitor(withDescription: "Speech permission") { alert in
            for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["sample-answer-1"], in: app)
        app.swipeDown()
        tap(app.buttons["transcribe-audio"], in: app)
        // An interruption monitor is invoked on the next interaction. If speech
        // permission is already granted, the result arrives without a prompt.
        app.tap()
        let finished = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", "转写完成", "系统英语转写当前不可用", "转写未完成", "转写超时")).firstMatch
        XCTAssertTrue(finished.waitForExistence(timeout: 30))
        print("SPEECH_RESULT: \(finished.label)")
        capture(app, named: "SightSpeak-speech-result")
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<9 {
            if element.exists && element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "Missing: \(element)", file: file, line: line)
    }
}
