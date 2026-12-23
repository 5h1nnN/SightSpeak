import SwiftUI

struct LearningLibraryLinks: View {
    @ObservedObject var library: LearningStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("我的学习").font(.headline)
            AdaptiveRow {
                NavigationLink {
                    PracticeHistoryView(library: library)
                } label: {
                    entry("练习历史", icon: "clock.arrow.circlepath", count: library.history.count)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("history-entry")
                NavigationLink {
                    FocusVocabularyView(library: library)
                } label: {
                    entry("重点单词", icon: "bookmark", count: library.focusWords.count)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("focus-entry")
            }
            if library.unavailableMessage != nil {
                LibraryUnavailableView(library: library)
            }
        }
    }

    private func entry(_ title: String, icon: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon).foregroundStyle(Color.forest)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
            }
            Text(title).font(.subheadline.weight(.semibold))
            if library.unavailableMessage == nil {
                Text("\(count) 项").font(.caption).foregroundStyle(Color.muted)
            }
        }
        .paperCard(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

struct LibraryUnavailableView: View {
    @ObservedObject var library: LearningStore

    var body: some View {
        if let message = library.unavailableMessage {
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                Button("重新打开学习记录") { library.open() }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("reopen-learning-store")
            }
            .paperCard()
        }
    }
}

struct LearningLevelFilter: View {
    @Binding var level: CETLevel?
    let identifier: String

    var body: some View {
        Picker("难度", selection: $level) {
            Text("全部等级").tag(nil as CETLevel?)
            ForEach(CETLevel.allCases) { level in
                Text(level.title).tag(Optional(level))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(identifier)
    }
}

private enum HistoryCompletion: String, CaseIterable, Identifiable {
    case all = "全部轮次"
    case partial = "已完成一轮"
    case complete = "已完成两轮"

    var id: String { rawValue }

    func includes(_ record: SavedPractice) -> Bool {
        switch self {
        case .all: true
        case .partial: !record.isComplete
        case .complete: record.isComplete
        }
    }
}

struct PracticeHistoryView: View {
    @ObservedObject var library: LearningStore
    @State private var level: CETLevel?
    @State private var completion: HistoryCompletion = .all
    @State private var confirmClear = false
    @State private var actionError = false

    private var filtered: [SavedPractice] {
        library.history.filter { record in
            (level == nil || record.task.level == level) && completion.includes(record)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if library.unavailableMessage != nil {
                    LibraryUnavailableView(library: library)
                } else {
                    AdaptiveRow {
                        LearningLevelFilter(level: $level, identifier: "history-level-filter")
                        Picker("完成轮次", selection: $completion) {
                            ForEach(HistoryCompletion.allCases) { value in
                                Text(value.rawValue).tag(value)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("history-round-filter")
                    }
                    Label("\(filtered.count) 条练习", systemImage: "list.bullet")
                        .font(.subheadline).foregroundStyle(Color.muted)
                        .accessibilityIdentifier("history-count")
                    if filtered.isEmpty {
                        ContentUnavailableView("暂无练习记录", systemImage: "clock",
                                               description: Text(library.history.isEmpty
                                                    ? "完成一次实时 AI 评价后，练习会自动记录在这里。"
                                                    : "当前筛选条件下没有练习。"))
                            .accessibilityIdentifier("history-empty")
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filtered) { record in
                                NavigationLink {
                                    PracticeHistoryDetailView(record: record, library: library)
                                } label: {
                                    HistoryRow(record: record)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("history-row-\(record.id.uuidString)")
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color.canvas.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .navigationTitle("练习历史")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空", role: .destructive) { confirmClear = true }
                    .disabled(library.history.isEmpty || library.unavailableMessage != nil)
                    .accessibilityIdentifier("clear-history")
            }
        }
        .confirmationDialog("清空所有练习历史？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空练习历史", role: .destructive) {
                do { try library.clearHistory() } catch { actionError = true }
            }
        } message: {
            Text("将删除历史中的场景、回答和评价。重点单词及其最近诊断引用会继续保留。")
        }
        .alert("删除失败，请重试。", isPresented: $actionError) {
            Button("知道了", role: .cancel) {}
        }
    }
}

private struct HistoryRow: View {
    let record: SavedPractice

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                SceneImage(data: record.thumbnail, height: 90)
                    .frame(maxWidth: 110)
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.task.title).font(.headline).foregroundStyle(Color.ink)
                    Text(record.task.level.title).font(.caption.weight(.semibold)).foregroundStyle(Color.forest)
                    Text(record.lastAssessedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(Color.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.muted)
            }
            StateBadge(label: "已完成 \(record.rounds.count)/2 轮", color: record.isComplete ? .forest : .brown)
            if let latest = record.rounds.last {
                let vocabulary = record.task.vocabulary.isEmpty ? "暂无匹配词" : "\(latest.correctWords)/\(record.task.vocabulary.count)"
                Text("内容覆盖 \(latest.coverage)/\(record.task.goals.count)  ·  目标词 \(vocabulary)")
                    .font(.caption).foregroundStyle(Color.muted)
            }
        }
        .paperCard()
        .accessibilityElement(children: .combine)
    }
}

struct PracticeHistoryDetailView: View {
    let record: SavedPractice
    @ObservedObject var library: LearningStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var actionError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AdaptiveRow {
                    StateBadge(label: "实时 AI · \(record.task.level.title)", color: .forest)
                    StateBadge(label: "已完成 \(record.rounds.count)/2 轮", color: record.isComplete ? .forest : .brown)
                }
                Text(record.task.title).font(.system(.largeTitle, design: .serif).weight(.semibold))
                    .accessibilityIdentifier("history-task-title")
                Text(record.lastAssessedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(Color.muted)
                SceneImage(data: record.thumbnail, height: 180, contentMode: .fit)
                VStack(alignment: .leading, spacing: 8) {
                    Text("英文任务").font(.headline)
                    Text(record.task.prompt)
                    Text("词库版本 \(record.task.vocabularyVersion)").font(.caption).foregroundStyle(Color.muted)
                    if !record.practiceWordIds.isEmpty {
                        let words = record.task.vocabulary.filter { record.practiceWordIds.contains($0.id) }
                        Text("重练词 \(words.map(\.lemma).joined(separator: "、"))").font(.subheadline)
                    }
                }.paperCard()
                if let comparison = record.comparison {
                    ComparisonMetrics(comparison: comparison, coverageID: "history-coverage", vocabularyID: "history-vocabulary")
                    VStack(alignment: .leading, spacing: 8) {
                        Text("新增正确使用词").font(.headline)
                        Text(comparison.newWords.isEmpty ? "本轮没有新增正确使用词" :
                                comparison.newWords.map(\.lemma).joined(separator: "、"))
                            .foregroundStyle(Color.forest)
                    }.paperCard()
                } else if let round = record.rounds.first {
                    AdaptiveRow {
                        MetricCard(title: "内容覆盖", value: "\(round.coverage)/\(record.task.goals.count)", valueID: "history-coverage")
                        MetricCard(title: "目标词使用", value: record.task.vocabulary.isEmpty ? "--" : "\(round.correctWords)/\(record.task.vocabulary.count)", valueID: "history-vocabulary")
                    }
                }
                ForEach(record.rounds) { round in
                    HistoryRoundView(task: record.task, round: round)
                }
            }
            .padding(24)
        }
        .background(Color.canvas.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .navigationTitle("历史详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("删除", role: .destructive) { confirmDelete = true }
                    .accessibilityIdentifier("delete-history")
            }
        }
        .confirmationDialog("删除这条练习记录？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除练习记录", role: .destructive) {
                do {
                    try library.deletePractice(record.id)
                    dismiss()
                } catch { actionError = true }
            }
        } message: {
            Text("将删除这条历史记录。重点单词及其最近诊断引用会继续保留。")
        }
        .alert("删除失败，请重试。", isPresented: $actionError) {
            Button("知道了", role: .cancel) {}
        }
    }
}

private struct HistoryRoundView: View {
    let task: SceneTask
    let round: SavedRound

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("第 \(round.round) 轮回答").font(.title3.bold())
            Text(round.transcript)
                .accessibilityIdentifier("history-transcript-\(round.round)")
            Divider()
            DisclosureGroup("内容反馈") {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(task.goals) { goal in
                        if let result = round.assessment.goalResults.first(where: { $0.goalId == goal.id }) {
                            VStack(alignment: .leading, spacing: 6) {
                                AdaptiveRow {
                                    Text(goal.hint).font(.subheadline.weight(.medium))
                                    StateBadge(label: result.status.label, color: result.status.color)
                                }
                                RoundEvidence(round: round.round, evidence: result.evidence, hint: result.hint)
                                if result.status != .covered {
                                    Text(goal.reference).font(.caption).foregroundStyle(Color.forest)
                                }
                            }
                        }
                    }
                }.padding(.top, 8)
            }
            DisclosureGroup("词汇诊断") {
                VStack(alignment: .leading, spacing: 14) {
                    if task.vocabulary.isEmpty { Text("本轮无匹配词汇").foregroundStyle(Color.muted) }
                    ForEach(task.vocabulary) { word in
                        if let result = round.assessment.vocabularyResults.first(where: { $0.wordId == word.id }) {
                            VStack(alignment: .leading, spacing: 6) {
                                AdaptiveRow {
                                    Text(word.lemma).font(.headline)
                                        .accessibilityIdentifier("history-word-\(round.round)-\(word.id)")
                                    StateBadge(label: result.status.label, color: result.status.color)
                                }
                                WordCardText(word: word)
                                if round.revealedWordIds.contains(word.id) {
                                    StateBadge(label: "查看过提示", color: .muted)
                                }
                                RoundEvidence(round: round.round, evidence: result.evidence, hint: result.hint)
                                ForEach(task.observations.filter { word.observationIds.contains($0.id) }) { observation in
                                    Text(observation.description).font(.caption).foregroundStyle(Color.muted)
                                }
                            }
                            Divider()
                        }
                    }
                }.padding(.top, 8)
            }
            .accessibilityIdentifier("history-word-details-\(round.round)")
            DisclosureGroup("表达建议与重练提示") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(round.assessment.suggestions.enumerated()), id: \.offset) { _, suggestion in
                        Text(suggestion.original).font(.subheadline).foregroundStyle(Color.muted)
                        Text(suggestion.revision).font(.body.weight(.medium)).foregroundStyle(Color.forest)
                        Text(suggestion.explanation).font(.subheadline)
                    }
                    Text(round.assessment.retryPrompt).font(.subheadline).foregroundStyle(Color.muted)
                }.padding(.top, 8)
            }
        }
        .paperCard()
    }
}

struct FocusVocabularyView: View {
    @ObservedObject var library: LearningStore
    @State private var search = ""
    @State private var level: CETLevel?
    @State private var confirmClear = false
    @State private var actionError = false

    private var filtered: [SavedFocusWord] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.focusWords.filter { item in
            (level.map { item.word.levels.contains($0) } ?? true) &&
            (query.isEmpty || item.word.lemma.localizedCaseInsensitiveContains(query) || item.word.meaningZh.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if library.unavailableMessage != nil {
                    LibraryUnavailableView(library: library)
                } else {
                    AdaptiveRow {
                        LearningLevelFilter(level: $level, identifier: "focus-level-filter")
                        Text("\(filtered.count) 个单词").font(.subheadline).foregroundStyle(Color.muted)
                            .accessibilityIdentifier("focus-count")
                    }
                    if filtered.isEmpty {
                        ContentUnavailableView("暂无重点单词", systemImage: "bookmark",
                                               description: Text(library.focusWords.isEmpty
                                                    ? "实时练习中的遗漏、误用与同义表达词会自动加入，也可手动收藏。"
                                                    : "试试其他关键词或等级。"))
                            .accessibilityIdentifier("focus-empty")
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filtered) { item in
                                NavigationLink {
                                    FocusVocabularyDetailView(item: item, library: library)
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        AdaptiveRow {
                                            Text(item.word.lemma).font(.system(.title2, design: .serif).weight(.semibold))
                                                .foregroundStyle(Color.ink)
                                            StateBadge(label: item.status.label, color: item.status.color)
                                        }
                                        Text(item.word.meaningZh).font(.subheadline).foregroundStyle(Color.muted)
                                        Text(item.word.levels.map { $0.title }.joined(separator: " / "))
                                            .font(.caption).foregroundStyle(Color.forest)
                                        Text(item.sceneTitle).font(.caption).foregroundStyle(Color.muted)
                                        Text(item.lastAssessedAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundStyle(Color.muted)
                                    }
                                    .paperCard()
                                    .accessibilityElement(children: .combine)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("focus-row-\(item.id)")
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color.canvas.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .navigationTitle("重点单词")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索单词或中文释义")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空", role: .destructive) { confirmClear = true }
                    .disabled(library.focusWords.isEmpty || library.unavailableMessage != nil)
                    .accessibilityIdentifier("clear-focus")
            }
        }
        .confirmationDialog("清空所有重点单词？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空重点单词", role: .destructive) {
                do { try library.clearFocusWords() } catch { actionError = true }
            }
        } message: {
            Text("练习历史中的评价依然可以查看。")
        }
        .alert("删除失败，请重试。", isPresented: $actionError) {
            Button("知道了", role: .cancel) {}
        }
    }
}

private struct FocusVocabularyDetailView: View {
    let item: SavedFocusWord
    @ObservedObject var library: LearningStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false
    @State private var actionError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(item.word.lemma).font(.system(.largeTitle, design: .serif).weight(.semibold))
                        .accessibilityIdentifier("focus-detail-word")
                    WordCardText(word: item.word)
                    Text("词库版本 \(item.vocabularyVersion)").font(.caption).foregroundStyle(Color.muted)
                }.paperCard()
                VStack(alignment: .leading, spacing: 12) {
                    Text("最近练习").font(.headline)
                    StateBadge(label: item.status.label, color: item.status.color)
                    Text(item.sceneTitle).font(.headline)
                    Text(item.lastAssessedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(Color.muted)
                    if let evidence = item.evidence { Text("原回答：\(evidence)").font(.subheadline) }
                    if let hint = item.hint { Text(hint).font(.subheadline).foregroundStyle(Color.muted) }
                }.paperCard()
                Button("移除重点单词", role: .destructive) { confirmRemove = true }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("remove-focus-word")
            }
            .padding(24)
        }
        .background(Color.canvas.ignoresSafeArea())
        .foregroundStyle(Color.ink)
        .navigationTitle("单词详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("移除 \(item.word.lemma)？", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                do {
                    try library.removeWord(item.id)
                    dismiss()
                } catch { actionError = true }
            }
        } message: {
            Text("历史评价仍可查看。后续练习若再次诊断出词汇缺口，可以重新加入。")
        }
        .alert("移除失败，请重试。", isPresented: $actionError) {
            Button("知道了", role: .cancel) {}
        }
    }
}

/// Consistent details for saved scene vocabulary.
private struct WordCardText: View {
    let word: SceneVocabulary

    var body: some View {
        Text(([word.partOfSpeech, word.levels.map { $0.title }.joined(separator: " / ")]
            .filter { !$0.isEmpty }).joined(separator: " · "))
            .font(.caption).foregroundStyle(Color.muted)
        Text(word.meaningZh).foregroundStyle(Color.ink)
        Text(word.collocation).font(.subheadline.weight(.semibold)).foregroundStyle(Color.forest)
        Text(word.example).font(.subheadline)
    }
}
