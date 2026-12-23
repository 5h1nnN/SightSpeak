import XCTest

final class PracticeFlowTests: XCTestCase {
    func testCET6TwoRoundDemo() throws {
        let app = makeApp()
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
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["choose-photo"], in: app)
        // The imported CC0 photograph has capture date 2012-01-29. Current
        // system PhotosPicker exposes its grid as accessibility images.
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "2012年1月29日", "Jan 29, 2012")).firstMatch
        if photo.waitForExistence(timeout: 20) {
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
        let app = makeApp()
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
            guard photo.waitForExistence(timeout: 20) else {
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
        let app = makeApp()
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
            XCTAssertTrue(photo.waitForExistence(timeout: 20), "Missing \(sample.name) in simulator album")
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
                    Thread.sleep(forTimeInterval: 0.3)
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
        dismissKeyboardTutorial(in: app)
        editor.typeText(text)
        XCTAssertEqual(editor.value as? String, text)
        let done = app.buttons["editor-done"]
        if done.exists && done.isHittable { done.tap() }
    }

    private func dismissKeyboardTutorial(in app: XCUIApplication) {
        // A freshly booted simulator may show the system QuickPath tutorial.
        let tutorial = app.buttons.matching(NSPredicate(format: "label == %@ OR label == %@", "Continue", "继续")).firstMatch
        if tutorial.exists && tutorial.isHittable { tutorial.tap() }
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
        let app = makeApp()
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
        guard photo.waitForExistence(timeout: 20) else {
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

    func testAdaptiveLayoutAndLongAnswer() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["level-CET6"], in: app)
        capture(app, named: "SightSpeak-M6-adaptive-home")
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        XCTAssertTrue(app.buttons["jump-to-answer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["jump-to-answer"].isHittable)
        capture(app, named: "SightSpeak-M6-adaptive-practice")
        tap(app.buttons["jump-to-answer"], in: app)
        let editor = app.textViews["transcript-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        dismissKeyboardTutorial(in: app)
        let text = "Several pedestrians are walking along a path surrounded by a wide meadow. The distant landscape includes low hills, a pale sky and a kite. People are enjoying the open space with their dogs, and a picnic table stands near the grassy field."
        editor.typeText(text)
        XCTAssertEqual(editor.value as? String, text)
        XCTAssertTrue(app.buttons["editor-done"].isHittable)
        capture(app, named: "SightSpeak-M6-adaptive-keyboard")
        tap(app.buttons["editor-done"], in: app)
        XCTAssertTrue(app.buttons["submit-answer"].isHittable)
        tap(app.buttons["sample-answer-1"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["retry-practice"].isHittable)
        XCTAssertEqual(app.staticTexts["first-coverage-value"].label, "1/3")
        capture(app, named: "SightSpeak-M6-adaptive-feedback")
        tap(app.buttons["retry-practice"], in: app)
        tap(app.buttons["sample-answer-2"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习结果"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["coverage-metric"].label, "1/3 → 3/3")
        XCTAssertEqual(app.staticTexts["vocabulary-metric"].label, "1/4 → 4/4")
        XCTAssertTrue(app.buttons["finish-practice"].isHittable)
        capture(app, named: "SightSpeak-M6-adaptive-result")
        tap(app.buttons["finish-practice"], in: app)
        XCTAssertTrue(app.buttons["choose-photo"].waitForExistence(timeout: 5))
    }

    func testFeedbackDetailsAreExpandable() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["level-CET6"], in: app)
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["sample-answer-1"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 5))
        let detail = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "word-details-cet:landscape", "例句与图片依据")).firstMatch
        tap(detail, in: app)
        XCTAssertTrue(app.staticTexts["The path crosses the grassy landscape."].exists)
        capture(app, named: "SightSpeak-M6-expanded-word")
        tap(app.buttons["retry-practice"], in: app)
        tap(app.buttons["sample-answer-2"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习结果"].waitForExistence(timeout: 5))
        let goal = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", "goal-evidence-g1", "查看两轮依据")).firstMatch
        tap(goal, in: app)
        XCTAssertTrue(app.staticTexts["There are people walking along a path."].exists)
        capture(app, named: "SightSpeak-M6-expanded-evidence")
    }

    func testMediaPermissionRecovery() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        addUIInterruptionMonitor(withDescription: "Deny media permission") { alert in
            for label in ["Don't Allow", "Don’t Allow", "不允许", "拒绝"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
                return true
            }
            return false
        }
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["record-button"], in: app)
        let recording = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "record-button", "停止录音")).firstMatch
        let audioMessage = app.staticTexts["audio-message"]
        if !recording.exists && !audioMessage.waitForExistence(timeout: 3) { app.tap() }
        if recording.exists {
            recording.tap()
            print("M6_MIC: previously granted, recorded and stopped")
        } else {
            XCTAssertTrue(audioMessage.waitForExistence(timeout: 10))
            XCTAssertTrue(audioMessage.label.contains("麦克风权限未开启"))
            XCTAssertTrue(app.links["audio-settings"].exists || app.buttons["audio-settings"].exists)
            print("M6_MIC_DENIED: \(audioMessage.label)")
            capture(app, named: "SightSpeak-M6-microphone-denied")
        }
        enterAnswer("There are people walking along a path.", in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 5))
        tap(app.buttons["retry-practice"], in: app)
        tap(app.buttons["sample-answer-2"], in: app)
        app.swipeDown()
        tap(app.buttons["transcribe-audio"], in: app)
        if !audioMessage.waitForExistence(timeout: 3) { app.tap() }
        XCTAssertTrue(audioMessage.waitForExistence(timeout: 30))
        print("M6_SPEECH: \(audioMessage.label)")
        capture(app, named: "SightSpeak-M6-speech-recovery")
        if app.staticTexts["audio-message"].label.contains("语音识别权限未开启") {
            XCTAssertTrue(app.links["audio-settings"].exists || app.buttons["audio-settings"].exists)
        }
        // Restore the authored English sample if system recognition changed it.
        app.swipeUp()
        tap(app.buttons["sample-answer-2"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习结果"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testOfflineSceneFallback() async throws {
        let request = URLRequest(url: URL(string: "http://127.0.0.1:8000/health")!, timeoutInterval: 1)
        if let (_, response) = try? await URLSession.shared.data(for: request),
           (response as? HTTPURLResponse)?.statusCode == 200 {
            throw XCTSkip("Run this test separately with the local model proxy stopped.")
        }
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-live-sample"], in: app)
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        tap(app.buttons["generate-scene"], in: app)
        XCTAssertTrue(app.staticTexts["暂时无法生成任务"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["generate-scene"].exists)
        capture(app, named: "SightSpeak-M6-offline-error")
        tap(app.buttons["scene-demo-fallback"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        XCTAssertEqual(app.staticTexts["scene-mode"].label, "内置示范")
        tap(app.buttons["sample-answer-1"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["feedback-mode"].label, "内置示范 · 第 1 轮反馈")
        capture(app, named: "SightSpeak-M6-offline-demo")
    }

    func testCameraPermissionFallback() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-live-sample"], in: app)
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 10))
        let camera = app.buttons["capture-photo"]
        guard camera.exists else {
            XCTAssertTrue(app.buttons["replace-photo"].exists)
            print("M6_CAMERA_UNAVAILABLE: album and sample remain usable")
            return
        }
        addUIInterruptionMonitor(withDescription: "Deny camera permission") { alert in
            for label in ["Don't Allow", "Don’t Allow", "不允许", "拒绝"] where alert.buttons[label].firstMatch.exists {
                alert.buttons[label].firstMatch.tap()
                return true
            }
            return false
        }
        tap(camera, in: app)
        let dismiss = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label IN %@", "DismissButton", ["Dismiss", "Cancel", "取消", "关闭"])).firstMatch
        if !dismiss.exists && !app.alerts.firstMatch.waitForExistence(timeout: 3) { app.tap() }
        if app.alerts.firstMatch.waitForExistence(timeout: 4) {
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.staticTexts.allElementsBoundByIndex.map(\.label).joined().contains("相机权限未开启"))
            print("M6_CAMERA_DENIED: album fallback available")
            tap(alert.buttons["知道了"], in: app)
        } else {
            XCTAssertTrue(dismiss.waitForExistence(timeout: 7))
            dismiss.tap()
            print("M6_CAMERA: previously granted, camera cancelled")
        }
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["replace-photo"].exists)
    }

    func testCameraEntryReturnsToPreviewWhenCancelled() throws {
        let app = makeApp()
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
        let app = makeApp()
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


    func testLocalSpeechTranscriptionUpdatesEditedAnswer() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["sample-answer-1"], in: app)
        let editor = app.textViews["transcript-editor"]
        tap(editor, in: app)
        dismissKeyboardTutorial(in: app)
        editor.typeText(" edited")
        XCTAssertNotEqual(editor.value as? String, "There are people walking along a path.")
        let done = app.buttons["editor-done"]
        if done.exists && done.isHittable { done.tap() }
        app.swipeDown()
        tap(app.buttons["transcribe-audio"], in: app)
        let message = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "转写完成（本机识别）")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 55), app.debugDescription)
        XCTAssertEqual(editor.value as? String, "There are people walking along a path.")
        capture(app, named: "SightSpeak-local-transcription")
    }

    private let libraryTestID = "15F805B5-0A49-4063-8332-5682B79B6A71"

    private func makeApp(persistedLibrary: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if persistedLibrary {
            app.launchEnvironment["SIGHTSPEAK_LIBRARY_TEST_ID"] = libraryTestID
        } else {
            app.launchEnvironment["SIGHTSPEAK_LIBRARY_MEMORY"] = "1"
        }
        return app
    }

    func testLibraryEmptyAndDemoIsolation() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["history-entry"], in: app)
        XCTAssertTrue(app.navigationBars["练习历史"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["history-count"].label.contains("0"))
        capture(app, named: "M61-empty-history")
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertTrue(app.navigationBars["重点单词"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["focus-count"].label.contains("0"))
        capture(app, named: "M61-empty-focus")
        back(from: "重点单词", in: app)
        tap(app.buttons["start-demo"], in: app)
        tap(app.buttons["begin-practice"], in: app)
        tap(app.buttons["sample-answer-1"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        XCTAssertTrue(app.navigationBars["练习反馈"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["learning-saved"].exists)
        tap(app.buttons["retry-practice"], in: app)
        tap(app.buttons["sample-answer-2"], in: app)
        tap(app.buttons["submit-answer"], in: app)
        tap(app.buttons["finish-practice"], in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertTrue(app.staticTexts["history-count"].label.contains("0"))
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertTrue(app.staticTexts["focus-count"].label.contains("0"))
    }

    func testLiveHistoryAndFocusPersistAfterRelaunch() throws {
        let app = makeApp(persistedLibrary: true)
        continueAfterFailure = false
        app.launch()
        // This fixed, isolated test store may contain data from a previous run.
        tap(app.buttons["history-entry"], in: app)
        if app.buttons["clear-history"].isEnabled {
            tap(app.buttons["clear-history"], in: app)
            tap(app.buttons["清空练习历史"], in: app)
        }
        XCTAssertTrue(app.staticTexts["history-count"].label.contains("0"))
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        if app.buttons["clear-focus"].isEnabled {
            tap(app.buttons["clear-focus"], in: app)
            tap(app.buttons["清空重点单词"], in: app)
        }
        back(from: "重点单词", in: app)
        app.swipeDown()

        tap(app.buttons["level-CET4"], in: app)
        chooseLibraryPhoto(chineseDate: "2016年4月12日", englishDate: "Apr 12, 2016", in: app)
        XCTAssertTrue(generateLiveTask(in: app, level: "CET4"))
        let studyTitle = app.staticTexts["scene-task-title"].label
        tap(app.buttons["hint-0"], in: app)
        let studyAnswer = "There is a computer on a table."
        enterAnswer(studyAnswer, in: app)
        XCTAssertTrue(evaluateAnswer(in: app, destination: "练习反馈", sample: "M61-study", round: 1))
        let studyCoverage = app.staticTexts["first-coverage-value"].label
        let studyVocabulary = app.staticTexts["first-vocabulary-value"].label
        XCTAssertTrue(app.staticTexts["learning-saved"].exists)
        let focusButton = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "focus-word-")).firstMatch
        XCTAssertTrue(focusButton.exists)
        let previousLabel = focusButton.label
        tap(focusButton, in: app)
        XCTAssertNotEqual(focusButton.label, previousLabel)
        tap(focusButton, in: app)
        XCTAssertEqual(focusButton.label, previousLabel)
        capture(app, named: "M61-focus-feedback")
        tap(app.buttons["exit-practice"], in: app)
        app.terminate()
        app.launch()
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-row-")).firstMatch
        tap(first, in: app)
        XCTAssertEqual(app.staticTexts["history-task-title"].label, studyTitle)
        XCTAssertEqual(app.staticTexts["history-coverage"].label, studyCoverage)
        XCTAssertEqual(app.staticTexts["history-vocabulary"].label, studyVocabulary)
        XCTAssertEqual(app.staticTexts["history-transcript-1"].label, studyAnswer)
        XCTAssertFalse(app.staticTexts["history-transcript-2"].exists)
        capture(app, named: "M61-partial-history")
        print("M61_PARTIAL study title=\(studyTitle) coverage=\(studyCoverage) vocabulary=\(studyVocabulary)")
        back(from: "历史详情", in: app)
        back(from: "练习历史", in: app)
        app.swipeDown()

        tap(app.buttons["level-CET6"], in: app)
        chooseLibraryPhoto(chineseDate: "2012年1月29日", englishDate: "Jan 29, 2012", in: app)
        XCTAssertTrue(generateLiveTask(in: app, level: "CET6"))
        let parkTitle = app.staticTexts["scene-task-title"].label
        let firstAnswer = "People are walking along a path."
        enterAnswer(firstAnswer, in: app)
        XCTAssertTrue(evaluateAnswer(in: app, destination: "练习反馈", sample: "M61-park", round: 1))
        XCTAssertTrue(app.staticTexts["learning-saved"].exists)
        tap(app.buttons["retry-practice"], in: app)
        let secondAnswer = "Several pedestrians are strolling along the paved path. A wide meadow has green and dry brown grass. Low hills and a tree are near the hazy horizon. Some people walk their dogs, and a picnic table with benches stands near the edge of the grass."
        enterAnswer(secondAnswer, in: app)
        XCTAssertTrue(evaluateAnswer(in: app, destination: "练习结果", sample: "M61-park", round: 2))
        XCTAssertTrue(app.staticTexts["learning-saved"].exists)
        let parkCoverage = app.staticTexts["coverage-metric"].label
        let parkVocabulary = app.staticTexts["vocabulary-metric"].label
        capture(app, named: "M61-live-result")
        tap(app.buttons["finish-practice"], in: app)
        app.terminate()
        app.launch()
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "2 条练习")
        capture(app, named: "M61-history-list")
        let latest = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-row-")).firstMatch
        tap(latest, in: app)
        XCTAssertEqual(app.staticTexts["history-task-title"].label, parkTitle)
        XCTAssertEqual(app.staticTexts["history-coverage"].label, parkCoverage)
        XCTAssertEqual(app.staticTexts["history-vocabulary"].label, parkVocabulary)
        XCTAssertEqual(app.staticTexts["history-transcript-1"].label, firstAnswer)
        XCTAssertEqual(app.staticTexts["history-transcript-2"].label, secondAnswer)
        capture(app, named: "M61-complete-history")
        print("M61_COMPLETE park title=\(parkTitle) coverage=\(parkCoverage) vocabulary=\(parkVocabulary)")
        back(from: "历史详情", in: app)
        tap(app.buttons["history-round-filter"], in: app)
        tap(app.buttons["已完成一轮"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertNotEqual(app.staticTexts["focus-count"].label, "0 个单词")
        capture(app, named: "M61-focus-list")
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "focus-row-")).firstMatch
        tap(item, in: app)
        capture(app, named: "M61-focus-detail")
    }

    /// Run after the online test with the actual local proxy stopped.
    @MainActor
    func testSavedLibraryOfflineAndIndependentDeletion() async throws {
        let health = URLRequest(url: URL(string: "http://127.0.0.1:8000/health")!, timeoutInterval: 3)
        if let (_, response) = try? await URLSession.shared.data(for: health),
           (response as? HTTPURLResponse)?.statusCode == 200 {
            throw XCTSkip("Stop the local model proxy for this offline acceptance.")
        }
        let app = makeApp(persistedLibrary: true)
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["focus-entry"], in: app)
        let originalFocusCount = app.staticTexts["focus-count"].label
        XCTAssertNotEqual(originalFocusCount, "0 个单词")
        back(from: "重点单词", in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "2 条练习")
        capture(app, named: "M61-offline-history-list")
        tap(app.buttons["history-level-filter"], in: app)
        tap(app.buttons["CET-4 四级"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        tap(app.buttons["history-level-filter"], in: app)
        tap(app.buttons["CET-6 六级"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-row-")).firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["history-transcript-2"].exists)
        capture(app, named: "M61-offline-history")
        let details = app.buttons["history-word-details-2"]
        tap(details, in: app)
        app.swipeUp()
        capture(app, named: "M61-offline-round-details")
        let wordStatus = app.staticTexts.matching(NSPredicate(format: "label IN %@", ["正确使用", "同义表达", "尚未使用", "用法需改进", "待确认"])).firstMatch
        XCTAssertTrue(wordStatus.waitForExistence(timeout: 5), app.debugDescription)
        tap(app.buttons["delete-history"], in: app)
        tap(app.buttons["删除练习记录"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "0 条练习")
        tap(app.buttons["history-level-filter"], in: app)
        tap(app.buttons["全部等级"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertEqual(app.staticTexts["focus-count"].label, originalFocusCount)
        tap(app.buttons["focus-level-filter"], in: app)
        tap(app.buttons["CET-4 四级"], in: app)
        XCTAssertNotEqual(app.staticTexts["focus-count"].label, "0 个单词")
        tap(app.buttons["focus-level-filter"], in: app)
        tap(app.buttons["全部等级"], in: app)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "focus-row-")).firstMatch
        let rowIdentifier = row.identifier
        let lemma = rowIdentifier.components(separatedBy: ":").last ?? ""
        XCTAssertFalse(lemma.isEmpty)
        let search = app.searchFields.firstMatch
        tap(search, in: app)
        search.typeText(lemma)
        XCTAssertTrue(app.buttons[rowIdentifier].waitForExistence(timeout: 5))
        capture(app, named: "M61-offline-focus-search")
        tap(app.buttons[rowIdentifier], in: app)
        tap(app.buttons["remove-focus-word"], in: app)
        tap(app.buttons["移除"], in: app)
        XCTAssertFalse(app.buttons[rowIdentifier].exists)
        // Reopening the app also verifies that the removal survived a process restart.
        app.terminate()
        app.launch()
        tap(app.buttons["focus-entry"], in: app)
        let originalCount = try XCTUnwrap(Int(originalFocusCount.split(separator: " ").first.map(String.init) ?? ""))
        XCTAssertEqual(app.staticTexts["focus-count"].label, "\(originalCount - 1) 个单词")
        back(from: "重点单词", in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        tap(app.buttons["clear-history"], in: app)
        tap(app.buttons["清空练习历史"], in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "history-count", "0 条练习")).firstMatch.waitForExistence(timeout: 8))
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertEqual(app.staticTexts["focus-count"].label, "\(originalCount - 1) 个单词")
        tap(app.buttons["clear-focus"], in: app)
        tap(app.buttons["清空重点单词"], in: app)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "identifier == %@ AND label == %@", "focus-count", "0 个单词")).firstMatch.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "0 条练习")
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertEqual(app.staticTexts["focus-count"].label, "0 个单词")
    }

    /// Exercise the actual saved-record layout at the current simulator text size.
    func testAdaptiveLearningLibrary() throws {
        let app = makeApp()
        continueAfterFailure = false
        app.launch()
        tap(app.buttons["start-live-sample"], in: app)
        XCTAssertTrue(generateLiveTask(in: app, level: "CET4"))
        enterAnswer("There is a wide park with people walking on a path under the sky.", in: app)
        XCTAssertTrue(evaluateAnswer(in: app, destination: "练习反馈", sample: "M61-adaptive", round: 1))
        XCTAssertTrue(app.staticTexts["learning-saved"].exists)
        tap(app.buttons["exit-practice"], in: app)
        tap(app.buttons["history-entry"], in: app)
        XCTAssertEqual(app.staticTexts["history-count"].label, "1 条练习")
        capture(app, named: "M61-adaptive-history-list")
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "history-row-")).firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["history-coverage"].exists)
        capture(app, named: "M61-adaptive-history-detail")
        back(from: "历史详情", in: app)
        back(from: "练习历史", in: app)
        tap(app.buttons["focus-entry"], in: app)
        XCTAssertNotEqual(app.staticTexts["focus-count"].label, "0 个单词")
        capture(app, named: "M61-adaptive-focus-list")
        tap(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "focus-row-")).firstMatch, in: app)
        XCTAssertTrue(app.staticTexts["focus-detail-word"].exists)
        capture(app, named: "M61-adaptive-focus-detail")
    }

    private func chooseLibraryPhoto(chineseDate: String, englishDate: String, in app: XCUIApplication) {
        tap(app.buttons["choose-photo"], in: app)
        let photo = app.images.matching(identifier: "PXGGridLayout-Info").matching(
            NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", chineseDate, englishDate)
        ).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 20))
        photo.tap()
        XCTAssertTrue(app.staticTexts["照片已准备好"].waitForExistence(timeout: 15))
    }

    private func back(from title: String, in app: XCUIApplication) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.buttons.firstMatch.tap()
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
        // Allow the system navigation transition to settle before recording evidence.
        Thread.sleep(forTimeInterval: 0.4)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<18 {
            if element.exists && element.isHittable { element.tap(); return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "Missing: \(element)", file: file, line: line)
    }
}
