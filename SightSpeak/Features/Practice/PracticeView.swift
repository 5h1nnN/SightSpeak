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
                ScenePhotoControls(model: model, replacing: true)
                if !model.isDemo, model.sceneFailure != nil {
                    Button("体验内置示范") { model.chooseDemo() }
                        .buttonStyle(SecondaryButtonStyle())
                }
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
        ScrollView {
            if let session = model.session {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        StateBadge(label: session.mode.label, color: .forest)
                            .accessibilityIdentifier("scene-mode")
                        StateBadge(label: session.task.level.title, color: .forest)
                            .accessibilityIdentifier("scene-level")
                        Spacer()
                        Text("第 \(model.currentRound) / 2 轮")
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
                            .accessibilityIdentifier("practice-round")
                    }
                    SceneImage(data: model.imageData, height: 190, contentMode: .fit)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(session.task.title).font(.system(.title2, design: .serif).weight(.semibold))
                            .accessibilityIdentifier("scene-task-title")
                        Text(session.task.prompt).font(.body.weight(.medium))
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
                    }
                    .paperCard()
                    vocabularyHints(session.task)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("开口练习").font(.headline)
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
                        HStack {
                            Button { importingAudio = true } label: { Label(audio.isImporting ? "正在导入…" : "导入音频", systemImage: "waveform") }
                                .buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("import-audio")
                                .disabled(audio.isBusy || model.submittingAssessment)
                            if audio.audioURL != nil {
                                Button { audio.togglePlayback() } label: {
                                    Label(audio.isPlaying ? "停止" : "回放", systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("play-audio")
                                .disabled(audio.isBusy || model.submittingAssessment)
                            }
                        }
                        if audio.audioURL != nil {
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
                        if audio.isPreparingRecording {
                            ProgressView("正在请求录音权限…").font(.caption)
                        }
                    }
                    .paperCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("确认英文回答").font(.headline)
                        Text("转写后请核对内容，也可直接输入英文。确认后将文本提交 AI 获取反馈。")
                            .font(.footnote).foregroundStyle(Color.muted)
                        TextEditor(text: $model.transcript)
                            .autocorrectionDisabled()
                            .font(.body)
                            .frame(minHeight: 106)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(Color.canvas, in: RoundedRectangle(cornerRadius: 12))
                            .focused($editing)
                            .accessibilityIdentifier("transcript-editor")
                            .disabled(model.submittingAssessment || audio.isTranscribing || audio.isRecording || audio.isPreparingRecording || audio.isImporting)
                        if let scenario = model.scenario {
                            Text("选择一段示范回答，可回放预录音频。")
                                .font(.caption).foregroundStyle(Color.muted)
                            HStack {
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
                        if model.submittingAssessment {
                            HStack {
                                ProgressView().tint(Color.forest)
                                Text("正在评价本轮回答与词汇…").font(.subheadline)
                            }
                            Button("取消评价") { model.cancelAssessment() }
                                .buttonStyle(SecondaryButtonStyle())
                                .accessibilityIdentifier("cancel-assessment")
                        } else {
                            if let failure = model.assessmentFailure {
                                VStack(alignment: .leading, spacing: 8) {
                                    Label("暂时无法获取反馈", systemImage: "exclamationmark.circle")
                                        .font(.headline)
                                    Text(failure.message).font(.subheadline)
                                }
                                .accessibilityIdentifier("assessment-error")
                                if !failure.retryable && failure.code != "ANSWER_TOO_LONG" {
                                    Button("重新生成任务") { model.restartScene() }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .accessibilityIdentifier("regenerate-task")
                                }
                            }
                            Button(model.assessmentFailure?.retryable == true ? "重试评价" : model.currentRound == 1 ? "查看反馈" : "查看练习结果") {
                                editing = false
                                model.submit()
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("submit-answer")
                            .disabled(audio.isBusy || model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      || model.assessmentFailure?.code == "VOCABULARY_VERSION_MISMATCH")
                        }
                    }
                    .paperCard()
                }
                .padding(24)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("情景表达")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { editing = false }
                    .accessibilityIdentifier("editor-done")
            }
        }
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
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("hint-\(index)")
                    .disabled(model.submittingAssessment)
                }
            }
        }
        .paperCard()
    }
}
