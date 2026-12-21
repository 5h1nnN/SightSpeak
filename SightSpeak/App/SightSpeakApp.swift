import SwiftUI

@main
struct SightSpeakApp: App {
    @StateObject private var model = PracticeViewModel()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                Group {
                    switch model.step {
                    case .home: HomeView(model: model)
                    case .preview: ImageConfirmationView(model: model)
                    case .practice: ExpressionPracticeView(model: model)
                    case .feedback: FeedbackView(model: model)
                    case .result: PracticeResultView(model: model)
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
            .alert("提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("知道了") { model.error = nil }
            } message: {
                Text(model.error ?? "")
            }
        }
    }
}
