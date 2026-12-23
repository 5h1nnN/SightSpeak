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
                    case .home: HomeView(model: model)
                    case .preview: ImageConfirmationView(model: model)
                    case .practice: ExpressionPracticeView(model: model, audio: model.audio)
                    case .feedback: FeedbackView(model: model, audio: model.audio)
                    case .result: PracticeResultView(model: model, audio: model.audio)
                    }
                }
                .background(Color.canvas.ignoresSafeArea())
                .foregroundStyle(Color.ink)
                .toolbar {
                    if model.step != .home {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("退出练习") { model.finish() }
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
            .alert("提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("知道了") { model.error = nil }
            } message: {
                Text(model.error ?? "")
            }
        }
    }
}
