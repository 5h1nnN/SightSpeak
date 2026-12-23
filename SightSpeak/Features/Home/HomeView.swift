import SwiftUI

struct HomeView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 12) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 25, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .frame(width: 48, height: 48)
                        .background(Color.forest, in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("目之所言").font(.system(.title2, design: .serif).weight(.bold))
                        Text("SightSpeak").font(.caption.weight(.medium)).tracking(1.5).foregroundStyle(Color.muted)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("让所见，成为所言。")
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    Text("用身边的场景积累词汇，练习把想法说出来。")
                        .font(.subheadline)
                        .foregroundStyle(Color.muted)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("我的练习难度").font(.headline)
                    AdaptiveRow {
                        ForEach(CETLevel.allCases) { level in
                            Button {
                                model.level = level
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(level == .cet4 ? "CET-4" : "CET-6")
                                            .font(.system(.title2, design: .rounded).weight(.bold))
                                        Spacer()
                                        if model.level == level { Image(systemName: "checkmark.circle.fill") }
                                    }
                                    Text(level == .cet4 ? "基础表达" : "进阶词汇")
                                        .font(.subheadline)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                                .foregroundStyle(model.level == level ? Color.paper : Color.ink)
                                .background(model.level == level ? Color.forest : Color.paper, in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("level-\(level.rawValue)")
                            .accessibilityAddTraits(model.level == level ? .isSelected : [])
                        }
                    }
                }
                ScenePhotoControls(model: model, replacing: false)
                LearningLibraryLinks(library: model.library)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("内置场景").font(.headline)
                        Spacer()
                        StateBadge(label: "公园", color: .forest)
                    }
                    SceneImage(data: model.sampleImage, height: 148)
                        .equatable()
                    Text("A walk in the park")
                        .font(.system(.title2, design: .serif).weight(.semibold))
                    Text("沿小路行走的人、草地和远山。")
                        .font(.subheadline).foregroundStyle(Color.muted)
                    Button("使用这张图实时练习") { model.chooseLiveSample() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("start-live-sample")
                    Button { model.chooseDemo() } label: {
                        HStack { Text("开始示范练习"); Spacer(); Image(systemName: "arrow.right") }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("start-demo")
                }
                .paperCard()
            }
            .padding(24)
        }
        .navigationBarHidden(true)
    }
}
