import SwiftUI

struct HomeView: View {
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var library: LearningStore

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack(spacing: 12) {
                        Image(systemName: "viewfinder")
                            .font(.system(size: 25, weight: .medium))
                            .foregroundStyle(Color.paper)
                            .frame(width: 48, height: 48)
                            .background(Color.brand, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("目之所言").font(.system(.title2, design: .serif).weight(.bold))
                            Text("SightSpeak").font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        Text(model.level == .cet4 ? "CET-4" : "CET-6")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.brandSoft, in: Capsule())
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("最近练习").font(.title3.bold())
                        if library.unavailableMessage != nil {
                            LibraryUnavailableView(library: library)
                        } else if let record = library.history.first {
                            NavigationLink {
                                PracticeHistoryDetailView(record: record, library: library)
                            } label: {
                                RecentPracticeCard(record: record)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("recent-practice")
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                SceneImage(data: model.sampleImage, height: 220).equatable()
                                Text("还没有练习记录")
                                    .font(.system(.title2, design: .serif).weight(.semibold))
                                Text("拍下一个场景，开始第一次英语表达。")
                                    .font(.subheadline).foregroundStyle(Color.muted)
                                Button("开始练习") { model.openCapture() }
                                    .buttonStyle(PrimaryButtonStyle())
                                    .accessibilityIdentifier("new-practice")
                            }
                            .paperCard(padding: 14)
                            .accessibilityIdentifier("recent-empty")
                        }
                    }
                }
                .padding(24)
            }
            HStack(alignment: .bottom, spacing: 0) {
                NavigationLink {
                    PracticeHistoryView(library: library)
                } label: {
                    tabLabel("历史", icon: "clock.arrow.circlepath")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("history-entry")

                Button { model.openCapture() } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 25, weight: .semibold))
                            .frame(width: 58, height: 58)
                            .foregroundStyle(.white)
                            .background(Color.brand, in: Circle())
                        Text("拍摄").font(.caption.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("capture-entry")

                NavigationLink {
                    FocusVocabularyView(library: library)
                } label: {
                    tabLabel("单词", icon: "bookmark")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("focus-entry")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(Color.paper.ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Divider() }
        }
        .navigationBarHidden(true)
    }

    private func tabLabel(_ title: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 23, weight: .medium))
            Text(title).font(.caption.weight(.medium))
        }
        .foregroundStyle(Color.brand)
        .frame(maxWidth: .infinity, minHeight: 50)
        .contentShape(Rectangle())
    }
}

private struct RecentPracticeCard: View {
    let record: SavedPractice

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SceneImage(data: record.thumbnail, height: 210).equatable()
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.task.title)
                        .font(.system(.title2, design: .serif).weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(record.task.level.title + " · " + record.roundLabel)
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.brand)
                    Text(record.lastAssessedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
            }
            Text("内容 \(record.latestCoverage)/\(record.task.goals.count)    目标词 \(record.task.vocabulary.isEmpty ? "—" : "\(record.latestWordCount)/\(record.task.vocabulary.count)")")
                .font(.subheadline).foregroundStyle(Color.muted)
        }
        .paperCard()
        .foregroundStyle(Color.ink)
    }
}

struct CapturePage: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("练习难度").font(.headline)
                    AdaptiveRow {
                        ForEach(CETLevel.allCases) { level in
                            Button {
                                model.level = level
                            } label: {
                                HStack {
                                    Text(level == .cet4 ? "CET-4" : "CET-6")
                                        .font(.system(.title2, design: .rounded).weight(.semibold))
                                    Spacer()
                                    if model.level == level { Image(systemName: "checkmark.circle.fill") }
                                }
                                .padding(16)
                                .foregroundStyle(model.level == level ? Color.paper : Color.brand)
                                .background(model.level == level ? Color.brand : Color.paper,
                                            in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("level-\(level.rawValue)")
                            .accessibilityAddTraits(model.level == level ? .isSelected : [])
                        }
                    }
                }
                VStack(spacing: 12) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 58, weight: .light))
                        .foregroundStyle(Color.brand)
                    Text("选择一个场景").font(.headline)
                }
                .frame(maxWidth: .infinity, minHeight: 176)
                .background(Color.brandSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 24))
                ScenePhotoControls(model: model, replacing: false)
                VStack(alignment: .leading, spacing: 12) {
                    Text("试练场景").font(.headline)
                    SceneImage(data: model.sampleImage, height: 136).equatable()
                    AdaptiveRow {
                        Button("实时练习") { model.chooseLiveSample() }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("start-live-sample")
                        Button("内置示范") { model.chooseDemo() }
                            .buttonStyle(SecondaryButtonStyle())
                            .accessibilityIdentifier("start-demo")
                    }
                }
                .paperCard(padding: 14)
            }
            .padding(24)
        }
        .navigationTitle("拍摄")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
