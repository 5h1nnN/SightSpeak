import SwiftUI

@main
struct SightSpeakApp: App {
    @StateObject private var model = PracticeViewModel(library: LearningStore.appStore())
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Group {
                    switch model.step {
                    case .home: HomeView(model: model, library: model.library)
                    case .capture: CapturePage(model: model)
                    case .preview: ImageConfirmationView(model: model)
                    case .practice: ExpressionPracticeView(model: model, audio: model.audio)
                    case .result: InterviewResultView(model: model)
                    }
                }
                .background(Color.canvas.ignoresSafeArea())
                .foregroundStyle(Color.ink)
                .toolbar {
                    if model.step != .home {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(model.step == .capture || model.step == .preview ? "返回" : "退出练习") {
                                if model.step == .preview { model.returnToCapture() }
                                else { model.finish() }
                            }
                                .font(.subheadline.weight(.medium))
                                .accessibilityIdentifier("exit-practice")
                        }
                    }
                }
            }
            .tint(Color.forest)
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { model.audio.interrupt() }
            }
            .confirmationDialog("还有练习记录尚未保存", isPresented: $model.confirmUnsavedExit, titleVisibility: .visible) {
                Button("重试保存并离开") { model.retrySaveAndExit() }
                Button("舍弃未保存的记录", role: .destructive) { model.discardUnsavedAndExit() }
                Button("继续练习", role: .cancel) { model.cancelUnsavedExit() }
            } message: {
                Text("可先重试保存本次完整练习。")
            }
            .alert("提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("知道了") { model.error = nil }
            } message: {
                Text(model.error ?? "")
            }
        }
    }
}
