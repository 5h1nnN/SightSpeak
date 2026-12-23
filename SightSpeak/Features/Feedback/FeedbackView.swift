import SwiftUI

struct InterviewResultView: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let session = model.session, let feedback = session.feedback {
                    VStack(alignment: .leading, spacing: 18) {
                        StateBadge(label: "\(session.mode.label) · 3/3 轮", color: .forest)
                            .accessibilityIdentifier("result-mode")
                        if session.mode == .live { LearningSaveStatus(model: model) }
                        InterviewFeedbackContent(task: session.task,
                                                 completed: CompletedInterview(answers: session.answers, feedback: feedback),
                                                 focusModel: session.mode == .live ? model : nil)
                    }
                    .padding(24)
                }
            }
            Button("完成练习") { model.finish() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("finish-practice")
                .bottomActionBar()
        }
        .navigationTitle("练习反馈")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct InterviewFeedbackContent: View {
    let task: SceneTask
    let completed: CompletedInterview
    var focusModel: PracticeViewModel? = nil

    private var feedback: InterviewFeedback { completed.feedback }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("总体反馈")
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
            Text(feedback.summary).font(.body)
                .accessibilityIdentifier("overall-summary")
            AdaptiveRow {
                MetricCard(title: "内容覆盖", value: "\(feedback.coverage)/\(task.goals.count)", valueID: "coverage-metric")
                MetricCard(title: "目标词使用", value: task.vocabulary.isEmpty ? "—" : "\(feedback.correctWords)/\(task.vocabulary.count)", valueID: "vocabulary-metric")
            }
            VStack(alignment: .leading, spacing: 10) {
                Label("示例回答", systemImage: "sparkles").font(.headline).foregroundStyle(Color.forest)
                Text(feedback.exampleAnswer)
                    .font(.system(.title3, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("example-answer")
            }
            .paperCard()

            if !task.vocabulary.isEmpty {
                Text("词汇诊断").font(.title3.bold())
                let ordered = task.vocabulary.sorted { lhs, rhs in
                    let left = feedback.vocabularyResults.first { $0.wordId == lhs.id }?.status.feedbackPriority ?? Int.max
                    let right = feedback.vocabularyResults.first { $0.wordId == rhs.id }?.status.feedbackPriority ?? Int.max
                    return left < right
                }
                ForEach(ordered) { word in
                    if let result = feedback.vocabularyResults.first(where: { $0.wordId == word.id }) {
                        VStack(alignment: .leading, spacing: 9) {
                            AdaptiveRow {
                                Text(word.lemma).font(.system(.title2, design: .serif).weight(.semibold))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                StateBadge(label: result.status.label, color: result.status.color)
                            }
                            Text(word.meaningZh).font(.subheadline)
                            Text(word.collocation).font(.subheadline.weight(.medium)).foregroundStyle(Color.forest)
                            if let hint = result.hint { Text(hint).font(.subheadline).foregroundStyle(Color.muted) }
                            DisclosureGroup("例句与依据") {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(word.example)
                                    if let evidence = result.evidence {
                                        Text("原回答：\(evidence)").foregroundStyle(Color.muted)
                                    }
                                    ForEach(task.observations.filter { word.observationIds.contains($0.id) }) {
                                        Text($0.description).foregroundStyle(Color.muted)
                                    }
                                }
                                .font(.subheadline).padding(.top, 8)
                            }
                            .font(.subheadline)
                            if let focusModel {
                                FocusWordButton(wordId: word.id, model: focusModel, library: focusModel.library)
                            }
                        }
                        .paperCard()
                    }
                }
            }
            if !feedback.suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("表达建议").font(.headline)
                    ForEach(Array(feedback.suggestions.enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.original).font(.subheadline).foregroundStyle(Color.muted)
                            Text(item.revision).font(.body.weight(.medium)).foregroundStyle(Color.forest)
                            Text(item.explanation).font(.subheadline)
                        }
                    }
                }.paperCard()
            }
            VStack(alignment: .leading, spacing: 12) {
                DisclosureGroup("我的三轮回答") {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(completed.answers) { answer in
                            if let goal = task.goals.first(where: { $0.id == answer.questionId }),
                               let result = feedback.goalResults.first(where: { $0.goalId == answer.questionId }) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(goal.hint).font(.headline)
                                    Text(answer.transcript)
                                        .accessibilityIdentifier("answer-\(answer.questionId)")
                                    StateBadge(label: result.status.label, color: result.status.color)
                                    if let hint = result.hint { Text(hint).font(.subheadline).foregroundStyle(Color.muted) }
                                    if let evidence = result.evidence {
                                        Text("依据：\(evidence)").font(.caption).foregroundStyle(Color.muted)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 12)
                }
                .accessibilityIdentifier("interview-answers")
            }
            .paperCard()
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var valueID: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
            Text(value).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(Color.forest)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(valueID ?? title)
            if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Color.muted) }
        }
        .paperCard(padding: 16)
    }
}

struct ComparisonMetrics: View {
    let comparison: PracticeComparison
    let coverageID: String
    let vocabularyID: String

    var body: some View {
        AdaptiveRow {
            MetricCard(title: "内容覆盖", value: "\(comparison.firstCoverage)/\(comparison.task.goals.count) → \(comparison.secondCoverage)/\(comparison.task.goals.count)", subtitle: deltaText(comparison.coverageChange), valueID: coverageID)
            MetricCard(title: "目标词使用", value: comparison.task.vocabulary.isEmpty ? "--" : "\(comparison.firstWordCount)/\(comparison.task.vocabulary.count) → \(comparison.secondWordCount)/\(comparison.task.vocabulary.count)", subtitle: comparison.task.vocabulary.isEmpty ? "暂无匹配词" : deltaText(comparison.wordChange), valueID: vocabularyID)
        }
    }

    private func deltaText(_ delta: Int) -> String {
        if delta > 0 { return "增加 \(delta) 项" }
        if delta < 0 { return "减少 \(-delta) 项" }
        return "与第一轮持平"
    }
}

struct RoundEvidence: View {
    let round: Int
    let evidence: String?
    let hint: String?

    var body: some View {
        if evidence != nil || hint != nil {
            VStack(alignment: .leading, spacing: 3) {
                Text("第 \(round) 轮").font(.caption.weight(.medium))
                if let evidence { Text(evidence).font(.caption) }
                if let hint { Text(hint).font(.caption) }
            }
            .foregroundStyle(Color.muted)
        }
    }
}

struct LearningSaveStatus: View {
    @ObservedObject var model: PracticeViewModel

    var body: some View {
        if model.pendingLearningCount > 0 {
            VStack(alignment: .leading, spacing: 8) {
                Label("记录保存失败", systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.semibold))
                Text("反馈已生成，可以重试本地保存。")
                    .font(.caption).foregroundStyle(Color.muted)
                Button("重试保存") { model.retryLearningSave() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("retry-learning-save")
            }
            .paperCard()
        } else {
            Label("已保存至练习历史", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.forest)
                .accessibilityIdentifier("learning-saved")
        }
    }
}

struct FocusWordButton: View {
    let wordId: String
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var library: LearningStore

    var body: some View {
        let saved = library.isFocused(wordId)
        Button {
            model.toggleFocusWord(wordId)
        } label: {
            Label(saved ? "已加入重点单词" : "加入重点单词", systemImage: saved ? "bookmark.fill" : "bookmark")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.forest)
                .frame(minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("focus-word-\(wordId)")
        .accessibilityHint(saved ? "从重点单词移除" : "收藏供日后复习")
        .disabled(model.pendingLearningCount > 0)
    }
}
