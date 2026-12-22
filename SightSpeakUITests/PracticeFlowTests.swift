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

    func testLiveTaskFromTwoImportedPhotos() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        for (level, chineseDate, englishDate) in [
            ("CET6", "2012年1月29日", "Jan 29, 2012"),
            ("CET4", "2016年4月12日", "Apr 12, 2016"),
        ] {
            tap(app.buttons["level-\(level)"], in: app)
            tap(app.buttons["choose-photo"], in: app)
            let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(
                NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", chineseDate, englishDate)
            ).firstMatch
            guard photo.waitForExistence(timeout: 8) else {
                print("PHOTO_PICKER_HIERARCHY: \(app.debugDescription)")
                XCTFail("Missing sample photo: \(englishDate)")
                return
            }
            photo.tap()
            XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 15))
            XCTAssertTrue(generateLiveTask(in: app, level: level), app.debugDescription)
            XCTAssertEqual(app.staticTexts["scene-mode"].label, "实时 AI")
            XCTAssertTrue(app.staticTexts["scene-level"].label.contains(level == "CET6" ? "CET-6" : "CET-4"))
            let title = app.staticTexts["scene-task-title"]
            XCTAssertTrue(title.exists)
            print("LIVE_TASK \(level): \(title.label)")
            capture(app, named: "SightSpeak-M4-\(level)-task")
            tap(app.buttons["hint-0"], in: app)
            XCTAssertTrue(app.staticTexts["revealed-count"].label.hasPrefix("已查看 1/"))
            capture(app, named: "SightSpeak-M4-\(level)-word")
            tap(app.buttons["exit-practice"], in: app)
            XCTAssertTrue(app.buttons["choose-photo"].waitForExistence(timeout: 5))
        }
    }

    func testCancelLiveGenerationAndReplacePhoto() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-live-sample"], in: app)
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        tap(app.buttons["generate-scene"], in: app)
        tap(app.buttons["cancel-scene"], in: app)
        XCTAssertTrue(app.buttons["generate-scene"].exists)
        tap(app.buttons["replace-photo"], in: app)
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(
            NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "2023年7月11日", "Jul 11, 2023")
        ).firstMatch
        guard photo.waitForExistence(timeout: 8) else {
            print("PHOTO_PICKER_HIERARCHY: \(app.debugDescription)")
            XCTFail("Missing replacement photo")
            return
        }
        photo.tap()
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        capture(app, named: "SightSpeak-M4-replaced-photo")
        tap(app.buttons["exit-practice"], in: app)
        XCTAssertTrue(app.buttons["choose-photo"].waitForExistence(timeout: 5))
    }

    func testCameraEntryReturnsToPreviewWhenCancelled() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-live-sample"], in: app)
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        let camera = app.buttons["capture-photo"]
        guard camera.exists else {
            print("CAMERA_RESULT: runtime reports no camera; album and sample remain available")
            XCTAssertTrue(app.buttons["replace-photo"].exists)
            return
        }
        addUIInterruptionMonitor(withDescription: "Camera permission") { alert in
            for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
                return true
            }
            return false
        }
        tap(camera, in: app)
        let cancel = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label IN %@", "DismissButton", ["Dismiss", "Cancel", "取消", "关闭"])).firstMatch
        if !cancel.waitForExistence(timeout: 5), !app.alerts.firstMatch.exists {
            app.tap()
        }
        if app.alerts.firstMatch.exists {
            let alert = app.alerts.firstMatch
            print("CAMERA_RESULT: \(alert.label) \(alert.staticTexts.allElementsBoundByIndex.map(\.label))")
            tap(alert.buttons["知道了"], in: app)
        } else {
            guard cancel.waitForExistence(timeout: 10) else {
                print("CAMERA_HIERARCHY: \(app.debugDescription)")
                XCTFail("Camera interface did not provide a cancel action")
                return
            }
            XCTAssertTrue(app.buttons["PhotoCapture"].exists || app.buttons["Take Picture"].exists || app.buttons["拍照"].exists)
            cancel.tap()
            print("CAMERA_RESULT: camera interface opened with shutter and cancelled")
        }
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["generate-scene"].exists)
    }

    func testSpeechSampleReturnsTranscriptOrDisplaysRecovery() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        addUIInterruptionMonitor(withDescription: "Speech permission") { alert in
            for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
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

    private func generateLiveTask(in app: XCUIApplication, level: String) -> Bool {
        for attempt in 1...2 {
            tap(app.buttons["generate-scene"], in: app)
            let deadline = Date().addingTimeInterval(80)
            while Date() < deadline {
                if app.navigationBars["情景表达"].waitForExistence(timeout: 2) { return true }
                if app.buttons["generate-scene"].exists {
                    print("LIVE_RETRY \(level) attempt \(attempt): \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
                    capture(app, named: "SightSpeak-M4-\(level)-retry")
                    break
                }
                if app.staticTexts["暂时无法生成任务"].exists { return false }
            }
            if !app.buttons["generate-scene"].exists { return false }
        }
        return false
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
