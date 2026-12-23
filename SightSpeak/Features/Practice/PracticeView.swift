import SwiftUI
import UniformTypeIdentifiers

struct ImageConfirmationView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StateBadge(label: model.level.title, color: .forest)
                Text("观察你的场景").font(.system(.largeTitle, design: .serif).weight(.semibold))
                SceneImage(data: model.imageData, height: 280, contentMode: .fit)
                    .equatable()
                if model.isDemo {
                    StateBadge(label: "内置示范 · 预设任务与反馈", color: .forest)
                    Text("练习将使用真实词库中的场景词汇与两段预设回答，展示两轮学习流程。")
                        .foregroundStyle(Color.muted)
                    Button("开始练习") { model.beginPractice() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("begin-practice")
                } else {
                    Text("照片已准备好").font(.headline)
                    Text("AI 将分析当前照片，并从对应等级的词库中寻找相关词汇。")
                        .foregroundStyle(Color.muted)
                    Text("获得有效评价后，场景缩略图、确认的回答与反馈会自动保存在本机，并积累重点单词。可在首页管理和删除。")
                        .font(.caption).foregroundStyle(Color.muted)
                    if model.generatingScene {
                        HStack {
                            ProgressView().tint(Color.forest)
                            Text("正在分析场景与查找词汇…").font(.subheadline)
                        }
                        Button("取消生成") { model.cancelGeneration() }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("cancel-scene")
                    } else {
                        if let failure = model.sceneFailure {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("暂时无法生成任务", systemImage: "exclamationmark.circle")
                                    .font(.headline)
                                Text(failure.message).font(.subheadline)
                            }
                            .foregroundStyle(Color.ink)
                            .paperCard()
                            .accessibilityIdentifier("scene-error")
                        }
                        if model.sceneFailure?.retryable != false {
                            Button(model.sceneFailure == nil ? "生成情景任务" : "重新生成") { model.beginPractice() }
                                .buttonStyle(PrimaryButtonStyle())
                                .accessibilityIdentifier("generate-scene")
                                .disabled(model.loadingImage)
                        }
                    }
                }
                if !model.isDemo, model.sceneFailure != nil {
                    Button("体验内置示范") { model.chooseDemo() }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("scene-demo-fallback")
                }
                ScenePhotoControls(model: model, replacing: true)
            }
            .padding(24)
        }
        .navigationTitle("确认场景")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ExpressionPracticeView: View {
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var audio: AudioPracticeService
    @State private var importingAudio = false
    @FocusState private var editing: Bool

    var body: some View {
        ScrollViewReader { scroll in
            VStack(spacing: 0) {
                ScrollView {
                    if let session = model.session {
                        VStack(alignment: .leading, spacing: 18) {
                            AdaptiveRow(spacing: 8) {
                                StateBadge(label: session.mode.label, color: .forest)
                                    .accessibilityIdentifier("scene-mode")
                                StateBadge(label: session.task.level.title, color: .forest)
                                    .accessibilityIdentifier("scene-level")
                                Text("第 \(model.currentRound) / 2 轮")
                                    .font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
                                    .accessibilityIdentifier("practice-round")
                            }
                            SceneImage(data: model.imageData, height: 190, contentMode: .fit)
                                .equatable()
                            VStack(alignment: .leading, spacing: 10) {
                                Text(session.task.title).font(.system(.title2, design: .serif).weight(.semibold))
                                    .accessibilityIdentifier("scene-task-title")
                                Text(session.task.prompt).font(.body.weight(.medium))
                                    .accessibilityIdentifier("task-prompt")
                                if session.mode == .live {
                                    DisclosureGroup("观察提示") {
                                        VStack(alignment: .leading, spacing: 8) {
                                            ForEach(session.task.goals) { goal in
                                                Text(goal.hint).font(.subheadline).foregroundStyle(Color.muted)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 8)
                                    }
                                }
                                if model.currentRound == 2, let attempt = model.latestAttempt {
                                    Text(attempt.assessment.retryPrompt).font(.subheadline).foregroundStyle(Color.muted)
                                    let selected = session.task.vocabulary.filter { session.practiceWordIds.contains($0.id) }
                                    if !selected.isEmpty {
                                        Text("试着使用：" + selected.map(\.lemma).joined(separator: " · "))
                                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.forest)
                                    }
                                }
                                Button {
                                    withAnimation { scroll.scrollTo("audio-section", anchor: .top) }
                                } label: {
                                    Label("去录音或输入英文", systemImage: "arrow.down")
                                }
                                .buttonStyle(SecondaryButtonStyle(verticalPadding: 9))
                                .accessibilityIdentifier("jump-to-audio")
                            }
                            .paperCard()
                            vocabularyHints(session.task)
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("开口练习").font(.headline)
                                        Text("最长 \(session.task.level.durationLimit) 秒")
                                            .font(.caption).foregroundStyle(Color.muted)
                                    }
                                    Spacer()
                                    Text(String(format: "%02d:%02d", Int(audio.elapsed) / 60, Int(audio.elapsed) % 60))
                                        .font(.system(.title3, design: .monospaced).weight(.medium))
                                        .foregroundStyle(audio.isRecording ? .red : Color.muted)
                                }
                                Button {
                                    if audio.isRecording { audio.stopRecording() }
                                    else {
                                        let round = model.currentRound
                                        Task {
                                            guard model.canEditRound(sessionID: session.id, round: round) else { return }
                                            if await audio.startRecording(limit: session.task.level.durationLimit) {
                                                model.clearTranscript(for: session.id, round: round)
                                            }
                                        }
                                    }
                                } label: {
                                    Label(audio.isRecording ? "停止录音" : audio.audioURL == nil ? "开始录音" : "重新录音",
                                          systemImage: audio.isRecording ? "stop.circle.fill" : "mic.fill")
                                }
                                .buttonStyle(PrimaryButtonStyle())
                                .accessibilityIdentifier("record-button")
                                .disabled(model.submittingAssessment || (!audio.isRecording && audio.isBusy))
                                AdaptiveRow {
                                    Button { importingAudio = true } label: { Label(audio.isImporting ? "正在导入…" : "导入音频", systemImage: "waveform") }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .accessibilityIdentifier("import-audio")
                                        .disabled(audio.isBusy || model.submittingAssessment)
                                    if audio.audioURL != nil {
                                        Button {
                                            let round = model.currentRound
                                            Task {
                                                guard model.canEditRound(sessionID: session.id, round: round) else { return }
                                                await audio.togglePlayback()
                                            }
                                        } label: {
                                            Label(audio.isPreparingPlayback ? "正在准备…" : audio.isPlaying ? "停止" : "回放", systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                                        }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .accessibilityIdentifier("play-audio")
                                        .disabled(audio.isBusy || model.submittingAssessment)
                                    }
                                }
                                if audio.audioURL != nil {
                                    #if targetEnvironment(simulator)
                                    Text("转写优先在当前 Mac 上使用本机语音模型处理录音。")
                                        .font(.caption).foregroundStyle(Color.muted)
                                    #endif
                                    if audio.isTranscribing {
                                        HStack {
                                            ProgressView().tint(Color.forest)
                                            Text("正在转写…").font(.subheadline)
                                            Spacer()
                                            Button("取消") { audio.cancelTranscription() }
                                                .accessibilityIdentifier("cancel-transcription")
                                        }
                                    } else {
                                        Button {
                                            let round = model.currentRound
                                            Task {
                                                guard model.canEditRound(sessionID: session.id, round: round) else { return }
                                                await audio.transcribe {
                                                    if model.canEditRound(sessionID: session.id, round: round) { model.transcript = $0 }
                                                }
                                            }
                                        } label: {
                                            Label("转写为英文", systemImage: "text.bubble")
                                        }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .disabled(audio.isBusy || model.submittingAssessment)
                                        .accessibilityIdentifier("transcribe-audio")
                                    }
                                }
                                if let message = audio.message {
                                    Text(message).font(.footnote).foregroundStyle(Color.muted)
                                        .accessibilityIdentifier("audio-message")
                                }
                                if audio.permissionDenied, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                    Link("打开系统设置", destination: settingsURL)
                                        .font(.subheadline.weight(.semibold))
                                        .accessibilityIdentifier("audio-settings")
                                }
                                if audio.isPreparingRecording {
                                    ProgressView("正在准备录音…").font(.caption)
                                }
                            }
                            .paperCard()
                            .id("audio-section")
                            VStack(alignment: .leading, spacing: 12) {
                                Text("确认英文回答").font(.headline)
                                Text(session.mode == .demo
                                     ? "选择下方示范回答并回放预录音频，或输入对应英文，体验预设反馈。"
                                     : "转写后请核对内容，也可直接输入英文。确认后将文本提交 AI 获取反馈。")
                                    .font(.footnote).foregroundStyle(Color.muted)
                                TextEditor(text: $model.transcript)
                                    .autocorrectionDisabled()
                                    .font(.body)
                                    .frame(minHeight: 144)
                                    .scrollContentBackground(.hidden)
                                    .padding(8)
                                    .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12))
                                    .focused($editing)
                                    .accessibilityIdentifier("transcript-editor")
                                    .disabled(model.submittingAssessment || audio.isTranscribing || audio.isRecording || audio.isPreparingRecording || audio.isImporting)
                                if let scenario = model.scenario {
                                    AdaptiveRow {
                                        ForEach(scenario.answers) { answer in
                                            Button("示例 \(answer.id)") {
                                                model.selectAnswer(answer)
                                                audio.selectSample(answer.audioURL)
                                                editing = false
                                            }
                                            .buttonStyle(SecondaryButtonStyle())
                                            .accessibilityIdentifier("sample-answer-\(answer.id)")
                                            .disabled(audio.isBusy || model.submittingAssessment)
                                        }
                                    }
                                }
                                if let failure = model.assessmentFailure {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Label("暂时无法获取反馈", systemImage: "exclamationmark.circle")
                                            .font(.headline)
                                        Text(failure.message).font(.subheadline)
                                        if !failure.retryable && failure.code != "ANSWER_TOO_LONG" {
                                            Button("重新生成任务") { model.restartScene() }
                                                .buttonStyle(SecondaryButtonStyle())
                                                .accessibilityIdentifier("regenerate-task")
                                        }
                                        Button("结束本次练习并体验示范") { model.chooseDemo() }
                                            .buttonStyle(SecondaryButtonStyle())
                                            .accessibilityIdentifier("assessment-demo-fallback")
                                    }
                                    .accessibilityIdentifier("assessment-error")
                                }
                            }
                            .paperCard()
                            .id("answer-section")
                        }
                        .padding(24)
                    }
                }
                if editing {
                    Button("完成输入") { editing = false }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("editor-done")
                        .bottomActionBar()
                } else {
                    submissionBar(scroll: scroll)
                }
            }
            .onChange(of: model.assessmentFailure) { _, failure in
                if failure != nil {
                    withAnimation { scroll.scrollTo("answer-section", anchor: .bottom) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("情景表达")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importingAudio, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                guard let sessionID = model.session?.id else { return }
                let round = model.currentRound
                Task {
                    guard model.canEditRound(sessionID: sessionID, round: round) else { return }
                    if await audio.importAudio(from: url) { model.clearTranscript(for: sessionID, round: round) }
                }
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    audio.message = "无法打开音频文件，请重新选择。"
                }
            }
        }
    }

    @ViewBuilder
    private func submissionBar(scroll: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if model.submittingAssessment {
                HStack {
                    ProgressView().tint(Color.forest)
                    Text("正在评价本轮回答与词汇…").font(.subheadline)
                }
                Button("取消评价") { model.cancelAssessment() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("cancel-assessment")
            } else if model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("确认英文回答") {
                    withAnimation { scroll.scrollTo("answer-section", anchor: .bottom) }
                    editing = true
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("jump-to-answer")
                .disabled(audio.isBusy)
            } else {
                Button(model.assessmentFailure?.retryable == true ? "重试评价" : model.currentRound == 1 ? "查看反馈" : "查看练习结果") {
                    editing = false
                    model.submit()
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("submit-answer")
                .disabled(audio.isBusy || model.assessmentFailure?.code == "VOCABULARY_VERSION_MISMATCH")
            }
        }
        .bottomActionBar()
    }

    private func vocabularyHints(_ task: SceneTask) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("词汇提示").font(.headline)
                Spacer()
                Text("已查看 \(model.revealedWordIds.count)/\(task.vocabulary.count)").font(.caption).foregroundStyle(Color.muted)
                    .accessibilityIdentifier("revealed-count")
            }
            if task.vocabulary.isEmpty {
                Text("本轮暂无匹配词汇，可直接描述图片。").font(.subheadline).foregroundStyle(Color.muted)
            } else {
                Text("遇到表达困难时，可以打开一张词卡。")
                    .font(.caption).foregroundStyle(Color.muted)
            }
            ForEach(Array(task.vocabulary.enumerated()), id: \.element.id) { index, word in
                if model.revealedWordIds.contains(word.id) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(word.lemma).font(.headline)
                            Spacer()
                            Text(word.levels.map { $0 == .cet4 ? "CET-4" : "CET-6" }.joined(separator: " / "))
                                .font(.caption).foregroundStyle(Color.muted)
                        }
                        if !word.partOfSpeech.isEmpty {
                            Text(word.partOfSpeech).font(.caption).foregroundStyle(Color.muted)
                        }
                        Text(word.meaningZh + " · " + word.collocation).font(.subheadline).foregroundStyle(Color.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color.leaf, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("revealed-word-\(index)")
                } else {
                    Button { model.reveal(word) } label: {
                        HStack {
                            Image(systemName: "lightbulb")
                            Text("查看词汇提示 \(index + 1)")
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle(verticalPadding: 8))
                    .accessibilityIdentifier("hint-\(index)")
                    .disabled(model.submittingAssessment)
                }
            }
        }
        .paperCard()
    }
}
