import SwiftUI

struct ImageConfirmationView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    StateBadge(label: model.level.title, color: .brand)
                    if model.isDemo { StateBadge(label: "内置示范", color: .muted) }
                }
                SceneImage(data: model.imageData, height: 340, contentMode: .fit).equatable()
                if model.generatingScene {
                    HStack {
                        ProgressView().tint(Color.brand)
                        Text("正在准备问题…").font(.subheadline)
                        Spacer()
                        Button("取消") { model.cancelGeneration() }
                            .accessibilityIdentifier("cancel-scene")
                    }
                    .paperCard()
                } else {
                    if let failure = model.sceneFailure {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("暂时无法生成问题", systemImage: "exclamationmark.circle").font(.headline)
                            Text(failure.message).font(.subheadline)
                        }
                        .paperCard()
                        .accessibilityIdentifier("scene-error")
                    }
                    if model.sceneFailure?.retryable != false {
                        Button(model.isDemo ? "开始示范" : model.sceneFailure == nil ? "开始练习" : "重新生成") {
                            model.beginPractice()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier(model.isDemo ? "begin-practice" : "generate-scene")
                        .disabled(model.loadingImage)
                    }
                    if !model.isDemo, model.sceneFailure != nil {
                        Button("体验内置示范") { model.chooseDemo() }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("scene-demo-fallback")
                    }
                    if !model.isDemo {
                        Text("照片用于 AI 出题，评价将保存在本机。")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }
                ScenePhotoControls(model: model, replacing: true)
            }
            .padding(24)
        }
        .navigationTitle("确认照片")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct ExpressionPracticeView: View {
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var audio: AudioPracticeService
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let session = model.session, let question = model.currentQuestion {
                    VStack(alignment: .leading, spacing: 24) {
                        HStack {
                            Text("第 \(model.currentRound) / 3 轮")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
                                .accessibilityIdentifier("practice-round")
                            Spacer()
                            StateBadge(label: session.mode.label, color: .brand)
                                .accessibilityIdentifier("scene-mode")
                        }
                        HStack(spacing: 5) {
                            ForEach(1...3, id: \.self) { round in
                                Capsule()
                                    .fill(round <= model.currentRound ? Color.brand : Color.brandSoft)
                                    .frame(height: 4)
                            }
                        }
                        .accessibilityHidden(true)
                        SceneImage(data: model.imageData, height: 240, contentMode: .fit).equatable()
                        Text(question.hint)
                            .font(.system(.title, design: .serif).weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("current-question")
                        if let failure = model.assessmentFailure {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(failure.message).font(.subheadline)
                                if !failure.retryable {
                                    Button("重新开始") { model.restartScene() }
                                        .buttonStyle(SecondaryButtonStyle())
                                        .accessibilityIdentifier("regenerate-task")
                                }
                                Button("体验内置示范") { model.chooseDemo() }
                                    .font(.subheadline.weight(.medium))
                                    .accessibilityIdentifier("assessment-demo-fallback")
                            }
                            .paperCard()
                        }
                    }
                    .padding(24)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            composer
        }
        .navigationTitle("情景练习")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onChange(of: model.currentRound) { _, _ in editing = false }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.submittingAssessment {
                HStack {
                    ProgressView().tint(Color.brand)
                    Text("正在生成反馈…").font(.subheadline)
                    Spacer()
                    Button("取消") { model.cancelAssessment() }.accessibilityIdentifier("cancel-assessment")
                }
            } else if audio.isRecording {
                HStack(spacing: 8) {
                    Circle().fill(Color.red).frame(width: 9, height: 9)
                    Text("录音中 · \(Int(audio.elapsed)) 秒").font(.caption.weight(.medium))
                    Spacer()
                }
            } else if audio.isTranscribing {
                HStack {
                    ProgressView().tint(Color.brand)
                    Text("正在转写…").font(.subheadline)
                    Spacer()
                    Button("取消") { audio.cancelTranscription() }.accessibilityIdentifier("cancel-transcription")
                }
            } else if audio.isPreparingRecording {
                ProgressView("正在准备录音…").font(.caption)
            } else {
                if let message = audio.message, !message.hasPrefix("转写完成") {
                    Text(message).font(.caption).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("audio-message")
                }
                HStack {
                    if audio.audioURL != nil {
                        Button {
                            Task { await audio.togglePlayback() }
                        } label: {
                            Label(audio.isPlaying ? "停止" : "回放", systemImage: audio.isPlaying ? "stop.fill" : "play.fill")
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityIdentifier("play-audio")
                        .disabled(audio.isBusy)
                        if let message = audio.message, !message.hasPrefix("转写完成") {
                            Button("重试转写") { Task { await model.transcribeCurrentRecording() } }
                                .font(.caption.weight(.medium))
                                .accessibilityIdentifier("retry-transcription")
                        }
                    }
                    if audio.permissionDenied, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Link("设置", destination: settings).font(.caption.weight(.medium))
                    }
                    Spacer()
                    if model.scenario != nil {
                        Button("填入示范回答") {
                            model.selectDemoAnswer()
                            editing = false
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityIdentifier("demo-answer")
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    editing = false
                    Task { await model.toggleRecording() }
                } label: {
                    Image(systemName: audio.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 46, height: 46)
                        .foregroundStyle(audio.isRecording ? .white : Color.brand)
                        .background(audio.isRecording ? Color.red : Color.brandSoft, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(audio.isRecording ? "停止录音并转写" : "开始录音")
                .accessibilityIdentifier("record-button")
                .disabled(model.submittingAssessment || (!audio.isRecording && audio.isBusy))

                TextField("输入英文回答", text: $model.transcript, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Color.canvas, in: RoundedRectangle(cornerRadius: 18))
                    .focused($editing)
                    .autocorrectionDisabled()
                    .disabled(audio.isBusy || model.submittingAssessment)
                    .accessibilityIdentifier("transcript-editor")

                Button {
                    editing = false
                    model.submit()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 20, weight: .bold))
                        .frame(width: 46, height: 46)
                        .foregroundStyle(.white)
                        .background(canSend ? Color.brand : Color.muted.opacity(0.5), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("发送回答")
                .accessibilityIdentifier("submit-answer")
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider() }
    }

    private var canSend: Bool {
        !model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !audio.isBusy && !model.submittingAssessment
            && model.assessmentFailure?.code != "VOCABULARY_VERSION_MISMATCH"
    }
}
