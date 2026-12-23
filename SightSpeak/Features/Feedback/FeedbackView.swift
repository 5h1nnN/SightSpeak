import SwiftUI

struct FeedbackView: View {
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var audio: AudioPracticeService

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let session = model.session, let attempt = model.latestAttempt {
                    VStack(alignment: .leading, spacing: 18) {
                        StateBadge(label: "\(session.mode.label) · 第 1 轮反馈", color: .forest)
                            .accessibilityIdentifier("feedback-mode")
                        Text("第一轮诊断").font(.system(.largeTitle, design: .serif).weight(.semibold))
                        if session.mode == .live { LearningSaveStatus(model: model) }
                        AdaptiveRow {
                            MetricCard(title: "内容覆盖", value: "\(attempt.assessment.goalResults.filter { $0.status == .covered }.count)/\(session.task.goals.count)", valueID: "first-coverage-value")
                            MetricCard(title: "目标词使用", value: session.task.vocabulary.isEmpty ? "--" : "\(attempt.assessment.vocabularyResults.filter { $0.status == .used }.count)/\(session.task.vocabulary.count)", valueID: "first-vocabulary-value")
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            Text("你的回答").font(.headline)
                            Text(attempt.transcript).font(.body)
                                .accessibilityIdentifier("first-transcript")
                            AttemptPlaybackButton(attempt: attempt, audio: audio)
                        }.paperCard()
                        VStack(alignment: .leading, spacing: 14) {
                            Text("内容反馈").font(.headline)
                            ForEach(session.task.goals) { goal in
                                if let result = attempt.assessment.goalResults.first(where: { $0.goalId == goal.id }) {
                                    AdaptiveRow {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(goal.hint).font(.subheadline.weight(.semibold))
                                            if let evidence = result.evidence {
                                                Text("原回答：\(evidence)").font(.caption).foregroundStyle(Color.muted)
                                            }
                                            if let hint = result.hint { Text(hint).font(.caption).foregroundStyle(Color.muted) }
                                            if result.status != .covered {
                                                Text(goal.reference).font(.caption).foregroundStyle(Color.forest)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        StateBadge(label: result.status.label, color: result.status.color)
                                    }
                                }
                            }
                        }.paperCard()
                        Text("词汇诊断").font(.title3.bold())
                        if session.task.vocabulary.isEmpty { Text("本轮无匹配词汇").foregroundStyle(Color.muted) }
                        ForEach(orderedWords(session.task, assessment: attempt.assessment)) { word in
                            if let result = attempt.assessment.vocabularyResults.first(where: { $0.wordId == word.id }) {
                                VStack(alignment: .leading, spacing: 10) {
                                    AdaptiveRow {
                                        Text(word.lemma).font(.system(.title2, design: .serif).weight(.semibold))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        StateBadge(label: result.status.label, color: result.status.color)
                                    }
                                    Text(([word.partOfSpeech, word.levels.map { $0 == .cet4 ? "CET-4" : "CET-6" }.joined(separator: " / ")]
                                          .filter { !$0.isEmpty }).joined(separator: " · "))
                                        .font(.caption).foregroundStyle(Color.muted)
                                    Text(word.meaningZh).foregroundStyle(Color.muted)
                                    Text(word.collocation).font(.subheadline.weight(.semibold)).foregroundStyle(Color.forest)
                                    if let evidence = result.evidence { Text("原回答：\(evidence)").font(.caption).foregroundStyle(Color.muted) }
                                    if let hint = result.hint { Text(hint).font(.subheadline).foregroundStyle(Color.muted) }
                                    DisclosureGroup("例句与图片依据") {
                                        VStack(alignment: .leading, spacing: 8) {
                                            Text(word.example).font(.subheadline)
                                            ForEach(session.task.observations.filter { word.observationIds.contains($0.id) }) { observation in
                                                Text(observation.description).font(.caption).foregroundStyle(Color.muted)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 8)
                                    }
                                    .font(.subheadline)
                                    .accessibilityIdentifier("word-details-\(word.id)")
                                    if attempt.revealedWordIds.contains(word.id) { StateBadge(label: "首轮查看过提示", color: .muted) }
                                    Button {
                                        model.togglePracticeWord(word.id)
                                    } label: {
                                        Label(session.practiceWordIds.contains(word.id) ? "已选为重练词" : "想练这个词", systemImage: session.practiceWordIds.contains(word.id) ? "checkmark.circle.fill" : "plus.circle")
                                    }
                                    .buttonStyle(SecondaryButtonStyle())
                                    .accessibilityIdentifier("select-word-\(word.id)")
                                    .disabled(!session.practiceWordIds.contains(word.id) && session.practiceWordIds.count >= 2)
                                    if session.mode == .live {
                                        FocusWordButton(wordId: word.id, model: model, library: model.library)
                                    }
                                }
                                .paperCard()
                            }
                        }
                        if !attempt.assessment.suggestions.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("表达建议").font(.headline)
                                ForEach(Array(attempt.assessment.suggestions.enumerated()), id: \.offset) { _, suggestion in
                                    Text(suggestion.original).font(.subheadline).foregroundStyle(Color.muted)
                                    Text(suggestion.revision).font(.body.weight(.medium)).foregroundStyle(Color.forest)
                                    Text(suggestion.explanation).font(.subheadline)
                                }
                            }.paperCard()
                        }
                    }
                    .padding(24)
                }
            }
            if let session = model.session {
                VStack(spacing: 8) {
                    Text("已选择 \(session.practiceWordIds.count)/2 个重练词")
                        .font(.subheadline).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("selected-word-count")
                    Button("开始第二轮表达") { model.retryPractice() }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("retry-practice")
                }
                .bottomActionBar()
            }
        }
        .navigationTitle("练习反馈")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func orderedWords(_ task: SceneTask, assessment: Assessment) -> [SceneVocabulary] {
        let statuses = Dictionary(uniqueKeysWithValues: assessment.vocabularyResults.map { ($0.wordId, $0.status) })
        return task.vocabulary.sorted {
            (statuses[$0.id]?.feedbackPriority ?? Int.max) < (statuses[$1.id]?.feedbackPriority ?? Int.max)
        }
    }
}

struct AttemptPlaybackButton: View {
    let attempt: Attempt
    @ObservedObject var audio: AudioPracticeService

    var body: some View {
        if let url = attempt.audioURL {
            Button {
                if audio.audioURL != url { audio.selectSample(url) }
                Task {
                    guard audio.audioURL == url else { return }
                    await audio.togglePlayback()
                }
            } label: {
                Label(audio.audioURL == url && audio.isPreparingPlayback ? "正在准备…" : audio.audioURL == url && audio.isPlaying ? "停止回放" : "回放第 \(attempt.round) 轮音频",
                      systemImage: audio.audioURL == url && audio.isPlaying ? "stop.fill" : "play.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
            .accessibilityIdentifier("play-round-\(attempt.round)")
            .disabled(audio.isPreparingPlayback)
            if audio.audioURL == url, let message = audio.message {
                Text(message).font(.footnote).foregroundStyle(Color.muted)
            }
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

struct PracticeResultView: View {
    @ObservedObject var model: PracticeViewModel
    @ObservedObject var audio: AudioPracticeService

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                if let comparison = model.comparison, let session = model.session {
                    VStack(alignment: .leading, spacing: 18) {
                        StateBadge(label: "\(session.mode.label) · 两轮完成", color: .forest)
                            .accessibilityIdentifier("result-mode")
                        Text("两轮表达对比")
                            .font(.system(.largeTitle, design: .serif).weight(.semibold))
                        if session.mode == .live { LearningSaveStatus(model: model) }
                        ComparisonMetrics(comparison: comparison, coverageID: "coverage-metric", vocabularyID: "vocabulary-metric")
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
                                    DisclosureGroup("查看两轮依据") {
                                        VStack(alignment: .leading, spacing: 8) {
                                            RoundEvidence(round: 1, evidence: first.evidence, hint: first.hint)
                                            RoundEvidence(round: 2, evidence: second.evidence, hint: second.hint)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 6)
                                    }
                                    .font(.subheadline)
                                    .accessibilityIdentifier("goal-evidence-\(goal.id)")
                                    Divider()
                                }
                            }
                        }.paperCard()
                        VStack(alignment: .leading, spacing: 14) {
                            Text("词汇使用对比").font(.headline)
                            if comparison.task.vocabulary.isEmpty { Text("本轮无匹配词汇").foregroundStyle(Color.muted) }
                            ForEach(comparison.task.vocabulary) { word in
                                if let first = comparison.first.assessment.vocabularyResults.first(where: { $0.wordId == word.id }), let second = comparison.second.assessment.vocabularyResults.first(where: { $0.wordId == word.id }) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(word.lemma).font(.headline)
                                            Spacer()
                                            if comparison.first.revealedWordIds.contains(word.id) {
                                                Text("首轮查看过提示").font(.caption).foregroundStyle(Color.muted)
                                            }
                                        }
                                        Text(word.meaningZh).font(.subheadline).foregroundStyle(Color.muted)
                                        HStack {
                                            StateBadge(label: first.status.label, color: first.status.color)
                                            Image(systemName: "arrow.right").foregroundStyle(Color.muted)
                                            StateBadge(label: second.status.label, color: second.status.color)
                                        }
                                        DisclosureGroup("查看两轮依据") {
                                            VStack(alignment: .leading, spacing: 8) {
                                                RoundEvidence(round: 1, evidence: first.evidence, hint: first.hint)
                                                RoundEvidence(round: 2, evidence: second.evidence, hint: second.hint)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.top, 6)
                                        }
                                        .font(.subheadline)
                                        .accessibilityIdentifier("word-evidence-\(word.id)")
                                        if session.mode == .live {
                                            FocusWordButton(wordId: word.id, model: model, library: model.library)
                                        }
                                    }
                                    Divider()
                                }
                            }
                        }.paperCard()
                        VStack(alignment: .leading, spacing: 14) {
                            Text("两轮回答").font(.headline)
                            Text("第一次").font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                            Text(comparison.first.transcript)
                            AttemptPlaybackButton(attempt: comparison.first, audio: audio)
                            Divider()
                            Text("第二次").font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                            Text(comparison.second.transcript)
                            AttemptPlaybackButton(attempt: comparison.second, audio: audio)
                        }.paperCard()
                        if !comparison.second.assessment.suggestions.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("第二轮表达建议").font(.headline)
                                ForEach(Array(comparison.second.assessment.suggestions.enumerated()), id: \.offset) { _, suggestion in
                                    Text(suggestion.original).font(.subheadline).foregroundStyle(Color.muted)
                                    Text(suggestion.revision).font(.body.weight(.medium)).foregroundStyle(Color.forest)
                                    Text(suggestion.explanation).font(.subheadline)
                                }
                            }.paperCard()
                        }
                    }
                    .padding(24)
                }
            }
            Button("完成练习") { model.finish() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("finish-practice")
                .bottomActionBar()
        }
        .navigationTitle("练习结果")
        .navigationBarTitleDisplayMode(.inline)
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
                Text("本轮反馈已获得，可以继续练习或重试本地保存。")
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
