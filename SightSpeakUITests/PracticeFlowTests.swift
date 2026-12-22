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

    func testLiveTwoRoundPracticeFromThreePhotos() throws {
        let app = XCUIApplication()
        continueAfterFailure = false
        app.launch()
        let cases = [
            (name: "park", level: "CET6", chineseDate: "2012年1月29日", englishDate: "Jan 29, 2012",
             first: "People are walking along a path.",
             second: "Several pedestrians are strolling along the paved path. A wide meadow has green and dry brown grass. Low hills and a tree are near the hazy horizon, and a small kite flies in the sky. Some people walk their dogs, and a picnic table with benches stands near the edge of the grass."),
            (name: "study", level: "CET4", chineseDate: "2016年4月12日", englishDate: "Apr 12, 2016",
             first: "There is a computer on a table.",
             second: "An open laptop with a dark screen and a keyboard sits on a light wooden desk. A black desk lamp has a long thin arm and a cord. To the right are stacks of books, loose documents, rolled papers, notebooks and files in a holder. The wall behind the desk is plain and white."),
            (name: "food", level: "CET6", chineseDate: "2023年7月11日", englishDate: "Jul 11, 2023",
             first: "There is rice on a plate.",
             second: "Two portions of white rice with visible grains sit on a white plate. A mixture of meat, sliced onions, red tomato pieces and green pepper is in a reddish sauce between the portions. Another plate of rice and clear glasses are in the background. A person in a red patterned shirt sits behind the table."),
        ]
        for sample in cases {
            tap(app.buttons["level-\(sample.level)"], in: app)
            tap(app.buttons["choose-photo"], in: app)
            let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(
                NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", sample.chineseDate, sample.englishDate)
            ).firstMatch
            XCTAssertTrue(photo.waitForExistence(timeout: 8), "Missing \(sample.name) in simulator album")
            photo.tap()
            XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 15))
            XCTAssertTrue(generateLiveTask(in: app, level: sample.level))
            XCTAssertEqual(app.staticTexts["scene-mode"].label, "实时 AI")
            let title = app.staticTexts["scene-task-title"].label
            print("M5_SCENE \(sample.name): \(title)")
            tap(app.buttons["hint-0"], in: app)
            XCTAssertTrue(app.staticTexts["revealed-count"].label.hasPrefix("已查看 1/"))
            if sample.name == "park" {
                // Exercise the actual microphone and playback on the simulator.
                addUIInterruptionMonitor(withDescription: "Microphone permission") { alert in
                    for label in ["Allow", "OK", "允许", "好"] where alert.buttons[label].firstMatch.exists {
                        alert.buttons[label].firstMatch.tap()
                        return true
                    }
                    return false
                }
                tap(app.buttons["record-button"], in: app)
                let recording = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "record-button", "停止录音")).firstMatch
                if recording.waitForExistence(timeout: 5) {
                    Thread.sleep(forTimeInterval: 1)
                    recording.tap()
                    tap(app.buttons["play-audio"], in: app)
                    print("M5_AUDIO: simulator microphone recording and playback")
                } else {
                    app.tap()
                    if recording.waitForExistence(timeout: 5) {
                        Thread.sleep(forTimeInterval: 1)
                        recording.tap()
                        tap(app.buttons["play-audio"], in: app)
                        print("M5_AUDIO: simulator microphone recording and playback after permission")
                    } else {
                        print("M5_AUDIO_RECOVERY: \(app.staticTexts["audio-message"].label)")
                    }
                }
            }
            enterAnswer(sample.first, in: app)
            if sample.name == "park" {
                tap(app.buttons["submit-answer"], in: app)
                tap(app.buttons["cancel-assessment"], in: app)
                XCTAssertEqual(app.textViews["transcript-editor"].value as? String, sample.first)
                print("M5_CANCEL: confirmed text preserved")
            }
            XCTAssertTrue(evaluateAnswer(in: app, destination: "练习反馈", sample: sample.name, round: 1))
            XCTAssertEqual(app.staticTexts["feedback-mode"].label, "实时 AI · 第 1 轮反馈")
            let firstCoverage = app.staticTexts["first-coverage-value"].label
            let firstVocabulary = app.staticTexts["first-vocabulary-value"].label
            XCTAssertEqual(app.staticTexts["first-transcript"].label, sample.first)
            print("M5_FIRST \(sample.name): coverage=\(firstCoverage) vocabulary=\(firstVocabulary)")
            capture(app, named: "SightSpeak-M5-\(sample.name)-feedback")
            if sample.name == "park" {
                let selected = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "select-word-", "已选为重练词")).firstMatch
                if selected.exists {
                    let wordID = selected.identifier
                    tap(selected, in: app)
                    XCTAssertTrue(app.buttons[wordID].label.contains("想练这个词"))
                    tap(app.buttons[wordID], in: app)
                    XCTAssertTrue(app.buttons[wordID].label.contains("已选为重练词"))
                    capture(app, named: "SightSpeak-M5-park-word-feedback")
                }
            }
            tap(app.buttons["retry-practice"], in: app)
            XCTAssertTrue(app.navigationBars["情景表达"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["practice-round"].label, "第 2 / 2 轮")
            XCTAssertEqual(app.staticTexts["scene-task-title"].label, title)
            enterAnswer(sample.second, in: app)
            XCTAssertTrue(evaluateAnswer(in: app, destination: "练习结果", sample: sample.name, round: 2))
            XCTAssertEqual(app.staticTexts["result-mode"].label, "实时 AI · 两轮完成")
            let coverage = app.staticTexts["coverage-metric"].label
            let vocabulary = app.staticTexts["vocabulary-metric"].label
            XCTAssertTrue(coverage.hasPrefix(firstCoverage + " → "))
            XCTAssertTrue(vocabulary.hasPrefix(firstVocabulary + " → "))
            XCTAssertTrue(coverage.hasSuffix("/3"))
            print("M5_RESULT \(sample.name): coverage=\(coverage) vocabulary=\(vocabulary)")
            capture(app, named: "SightSpeak-M5-\(sample.name)-result")
            tap(app.buttons["exit-practice"], in: app)
            XCTAssertTrue(app.buttons["choose-photo"].waitForExistence(timeout: 5))
        }
    }

    private func enterAnswer(_ text: String, in app: XCUIApplication) {
        let editor = app.textViews["transcript-editor"]
        tap(editor, in: app)
        editor.typeText(text)
        XCTAssertEqual(editor.value as? String, text)
        let done = app.buttons["editor-done"]
        if done.exists && done.isHittable { done.tap() }
    }

    private func evaluateAnswer(in app: XCUIApplication, destination: String, sample: String, round: Int) -> Bool {
        for attempt in 1...2 {
            tap(app.buttons["submit-answer"], in: app)
            let deadline = Date().addingTimeInterval(55)
            while Date() < deadline {
                if app.navigationBars[destination].waitForExistence(timeout: 2) { return true }
                let retry = app.buttons["submit-answer"]
                if retry.exists && retry.label == "重试评价" {
                    print("M5_RETRY \(sample) round=\(round) attempt=\(attempt): \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
                    break
                }
                if app.buttons["regenerate-task"].exists { return false }
            }
            if !app.buttons["submit-answer"].exists { return false }
        }
        return false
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
        let finished = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@", "转写完成", "系统英语转写当前不可用", "转写未完成", "转写超时", "语音识别权限未开启", "转写未识别")).firstMatch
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
