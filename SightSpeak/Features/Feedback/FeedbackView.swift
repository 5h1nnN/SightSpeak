import SwiftUI

struct FeedbackView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            if let session = model.session, let attempt = model.latestAttempt {
                VStack(alignment: .leading, spacing: 18) {
                    StateBadge(label: "内置示范 · 第 1 轮反馈", color: .forest)
                    Text("发现新的表达可能").font(.system(.largeTitle, design: .serif).weight(.semibold))
                    HStack(spacing: 12) {
                        MetricCard(title: "内容覆盖", value: "\(attempt.assessment.goalResults.filter { $0.status == .covered }.count)/\(session.task.goals.count)")
                        MetricCard(title: "目标词使用", value: session.task.vocabulary.isEmpty ? "--" : "\(attempt.assessment.vocabularyResults.filter { $0.status == .used }.count)/\(session.task.vocabulary.count)")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("你的回答").font(.headline)
                        Text(attempt.transcript).font(.body)
                    }.paperCard()
                    VStack(alignment: .leading, spacing: 14) {
                        Text("内容反馈").font(.headline)
                        ForEach(session.task.goals) { goal in
                            if let result = attempt.assessment.goalResults.first(where: { $0.goalId == goal.id }) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(goal.hint).font(.subheadline.weight(.semibold))
                                        if let hint = result.hint { Text(hint).font(.caption).foregroundStyle(Color.muted) }
                                    }
                                    Spacer()
                                    StateBadge(label: result.status.label, color: result.status.color)
                                }
                            }
                        }
                    }.paperCard()
                    Text("词汇诊断").font(.title3.bold())
                    if session.task.vocabulary.isEmpty { Text("本轮无匹配词汇").foregroundStyle(Color.muted) }
                    ForEach(session.task.vocabulary) { word in
                        if let result = attempt.assessment.vocabularyResults.first(where: { $0.wordId == word.id }) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(word.lemma).font(.system(.title2, design: .serif).weight(.semibold))
                                    Spacer()
                                    StateBadge(label: result.status.label, color: result.status.color)
                                }
                                Text(word.meaningZh).foregroundStyle(Color.muted)
                                Text(word.collocation).font(.subheadline.weight(.semibold)).foregroundStyle(Color.forest)
                                Text(word.example).font(.subheadline)
                                if let evidence = result.evidence { Text("原回答：\(evidence)").font(.caption).foregroundStyle(Color.muted) }
                                if let hint = result.hint { Text(hint).font(.caption).foregroundStyle(Color.muted) }
                                if attempt.revealedWordIds.contains(word.id) { StateBadge(label: "首轮查看过提示", color: .muted) }
                                Button {
                                    model.togglePracticeWord(word.id)
                                } label: {
                                    Label(session.practiceWordIds.contains(word.id) ? "已选为重练词" : "想练这个词", systemImage: session.practiceWordIds.contains(word.id) ? "checkmark.circle.fill" : "plus.circle")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                                .disabled(!session.practiceWordIds.contains(word.id) && session.practiceWordIds.count >= 2)
                            }
                            .paperCard()
                        }
                    }
                    if !attempt.assessment.suggestions.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("表达建议").font(.headline)
                            ForEach(attempt.assessment.suggestions, id: \.original) { suggestion in
                                Text(suggestion.original).font(.subheadline).foregroundStyle(Color.muted)
                                Text(suggestion.revision).font(.body.weight(.medium)).foregroundStyle(Color.forest)
                                Text(suggestion.explanation).font(.subheadline)
                            }
                        }.paperCard()
                    }
                    Button("开始第二轮表达") { model.retryPractice() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("retry-practice")
                    Button("结束练习") { model.finish() }.buttonStyle(SecondaryButtonStyle())
                }
                .padding(24)
            }
        }
        .navigationTitle("练习反馈")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(Color.forest)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Color.muted) }
        }
        .paperCard(padding: 16)
    }
}

struct PracticeResultView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        ScrollView {
            if let comparison = model.comparison {
                VStack(alignment: .leading, spacing: 18) {
                    StateBadge(label: "内置示范 · 两轮完成", color: .forest)
                    Text("每一次开口，\n都有新的收获。")
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                    HStack(spacing: 12) {
                        MetricCard(title: "内容覆盖", value: "\(comparison.firstCoverage)/\(comparison.task.goals.count) → \(comparison.secondCoverage)/\(comparison.task.goals.count)", subtitle: deltaText(comparison.coverageChange))
                            .accessibilityIdentifier("coverage-metric")
                        MetricCard(title: "目标词使用", value: comparison.task.vocabulary.isEmpty ? "--" : "\(comparison.firstWordCount)/\(comparison.task.vocabulary.count) → \(comparison.secondWordCount)/\(comparison.task.vocabulary.count)", subtitle: comparison.task.vocabulary.isEmpty ? "暂无匹配词" : deltaText(comparison.wordChange))
                            .accessibilityIdentifier("vocabulary-metric")
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("新增正确使用词").font(.headline)
                        if comparison.newWords.isEmpty {
                            Text("本轮没有新增正确使用的目标词。").font(.subheadline).foregroundStyle(Color.muted)
                        } else {
                            ForEach(comparison.newWords) { word in
                                HStack {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.forest)
                                    Text(word.lemma).font(.headline)
                                    Spacer()
                                    Text(word.meaningZh).font(.subheadline).foregroundStyle(Color.muted)
                                }
                            }
                        }
                    }.paperCard()
                    VStack(alignment: .leading, spacing: 15) {
                        Text("内容目标对比").font(.headline)
                        ForEach(comparison.task.goals) { goal in
                            if let first = comparison.first.assessment.goalResults.first(where: { $0.goalId == goal.id }), let second = comparison.second.assessment.goalResults.first(where: { $0.goalId == goal.id }) {
                                Text(goal.hint).font(.subheadline.weight(.medium))
                                HStack {
                                    StateBadge(label: first.status.label, color: first.status.color)
                                    Image(systemName: "arrow.right").foregroundStyle(Color.muted)
                                    StateBadge(label: second.status.label, color: second.status.color)
                                }
                            }
                        }
                    }.paperCard()
                    VStack(alignment: .leading, spacing: 14) {
                        Text("词汇使用对比").font(.headline)
                        ForEach(comparison.task.vocabulary) { word in
                            if let first = comparison.first.assessment.vocabularyResults.first(where: { $0.wordId == word.id }), let second = comparison.second.assessment.vocabularyResults.first(where: { $0.wordId == word.id }) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(word.lemma).font(.headline)
                                        if comparison.first.revealedWordIds.contains(word.id) { Text("首轮借助提示").font(.caption).foregroundStyle(Color.muted) }
                                    }
                                    Spacer()
                                    StateBadge(label: first.status.label, color: first.status.color)
                                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(Color.muted)
                                    StateBadge(label: second.status.label, color: second.status.color)
                                }
                            }
                        }
                    }.paperCard()
                    VStack(alignment: .leading, spacing: 14) {
                        Text("两轮回答").font(.headline)
                        Text("第一次").font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                        Text(comparison.first.transcript)
                        Divider()
                        Text("第二次").font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                        Text(comparison.second.transcript)
                    }.paperCard()
                    Button("完成练习") { model.finish() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("finish-practice")
                }
                .padding(24)
            }
        }
        .navigationTitle("练习结果")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func deltaText(_ delta: Int) -> String {
        if delta > 0 { return "增加 \(delta) 项" }
        if delta < 0 { return "减少 \(-delta) 项" }
        return "与第一轮持平"
    }
}
