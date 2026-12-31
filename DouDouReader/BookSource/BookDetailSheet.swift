import SwiftUI

/// 搜索/详情中同一本书的候选书源条目，支持详情页原地切源。
struct BookCandidateSource: Identifiable, Equatable {
    var id: String { "\(sourceID)\n\(bookID)" }
    var sourceID: String
    var sourceName: String
    var bookID: String
    var latestChapter: String
    var coverURL: String
}

/// 打开网络书之前先看详情和目录，确认后再读第一章。
struct BookDetailDraft: Identifiable, Equatable {
    var id: String { bookID }
    var title: String
    var author: String
    var summary: String
    var category: String
    var status: String
    var coverURL: String
    var bookID: String
    var sourceID: String
    var latestChapter: String
    var alternateSources: [BookCandidateSource] = []
}

struct BookDetailSheet: View {
    var draft: BookDetailDraft
    var catalog: (any IncrementalBookCatalog)?
    var catalogProvider: ((String) -> (any IncrementalBookCatalog)?)? = nil
    var onRead: (OnlineTOC?, Int, String, String) async -> String?
    var onAddToShelf: ((OnlineTOC?, String, String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var toc: OnlineTOC?
    @State private var loading = true
    @State private var errorText: String?
    @State private var descending = false
    @State private var addedToShelf = false
    @State private var openingIndex: Int?
    @State private var openError: String?
    @State private var activeSourceID: String
    @State private var activeBookID: String

    init(
        draft: BookDetailDraft,
        catalog: (any IncrementalBookCatalog)?,
        catalogProvider: ((String) -> (any IncrementalBookCatalog)?)? = nil,
        onRead: @escaping (OnlineTOC?, Int, String, String) async -> String?,
        onAddToShelf: ((OnlineTOC?, String, String) -> Void)? = nil
    ) {
        self.draft = draft
        self.catalog = catalog
        self.catalogProvider = catalogProvider
        self.onRead = onRead
        self.onAddToShelf = onAddToShelf
        self._activeSourceID = State(initialValue: draft.sourceID)
        self._activeBookID = State(initialValue: draft.bookID)
    }

    private var ascendingChapters: [RemoteChapterRef] {
        guard let toc else { return [] }
        return RemoteChapterList.normalizedAscending(toc.chapters)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 14) {
                        NovelCoverView(
                            title: draft.title,
                            author: draft.author,
                            badge: draft.category.isEmpty ? "详情" : draft.category,
                            category: draft.category,
                            coverURL: resolvedCoverURL
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            Text(toc?.title.isEmpty == false ? (toc?.title ?? draft.title) : draft.title)
                                .font(.title3.weight(.semibold))
                            Text(metaLine)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !resolvedLatestChapter.isEmpty {
                                Text(resolvedLatestChapter)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if draft.alternateSources.count > 1 {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("已匹配 \(draft.alternateSources.count) 个书源")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(draft.alternateSources) { candidate in
                                        let isCurrent = candidate.sourceID == activeSourceID && candidate.bookID == activeBookID
                                        Button {
                                            guard !isCurrent else { return }
                                            activeSourceID = candidate.sourceID
                                            activeBookID = candidate.bookID
                                            Task { await loadTOC() }
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(candidate.sourceName)
                                                    .font(.caption.weight(isCurrent ? .semibold : .medium))
                                                    .lineLimit(1)
                                                if !candidate.latestChapter.isEmpty {
                                                    Text(candidate.latestChapter)
                                                        .font(.caption2)
                                                        .lineLimit(1)
                                                        .opacity(0.85)
                                                }
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .foregroundStyle(isCurrent ? Color.white : Color.primary)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isCurrent ? Color.accentColor : Color.secondary.opacity(0.12))
                                            )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    if !draft.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(draft.summary)
                            .font(.body)
                            .foregroundStyle(.primary)
                    }

                    HStack(spacing: 12) {
                        if let onAddToShelf {
                            Button {
                                addedToShelf = true
                                onAddToShelf(toc, activeSourceID, activeBookID)
                            } label: {
                                Text(addedToShelf ? "已在书架" : "加入书架")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .disabled(loading || ascendingChapters.isEmpty || addedToShelf)
                        }

                        Button {
                            triggerRead(index: 0)
                        } label: {
                            HStack(spacing: 8) {
                                if openingIndex == 0 {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(openingIndex == 0 ? "正在打开..." : "开始阅读")
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(loading || ascendingChapters.isEmpty || openingIndex != nil)
                    }

                    if let openError {
                        Text(openError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    if loading {
                        ProgressView("正在读取目录...")
                    } else if let errorText {
                        Text(errorText)
                            .foregroundStyle(.secondary)
                    } else if !ascendingChapters.isEmpty {
                        HStack {
                            Text("目录 \(ascendingChapters.count) 章")
                                .font(.headline)
                            Spacer()
                            Button {
                                descending.toggle()
                            } label: {
                                Label(descending ? "倒序" : "正序", systemImage: "arrow.up.arrow.down")
                                    .font(.subheadline)
                            }
                            .buttonStyle(.plain)
                        }

                        let entries = ascendingChapters.enumerated().map { (index: $0.offset, chapter: $0.element) }
                        let displayed = descending ? Array(entries.reversed()) : entries
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(displayed, id: \.index) { item in
                                Button {
                                    triggerRead(index: item.index)
                                } label: {
                                    HStack {
                                        Text(item.chapter.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        if openingIndex == item.index {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else {
                                            Image(systemName: "chevron.right")
                                                .font(.caption2)
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(openingIndex != nil)
                                Divider()
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("书籍详情")
            #if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task { await loadTOC() }
        }
    }

    private var activeCandidate: BookCandidateSource? {
        draft.alternateSources.first { $0.sourceID == activeSourceID && $0.bookID == activeBookID }
    }

    private var resolvedCoverURL: String {
        if let tocCover = toc?.coverURL, !tocCover.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return tocCover
        }
        if let candidateCover = activeCandidate?.coverURL, !candidateCover.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return candidateCover
        }
        return draft.coverURL
    }

    private var resolvedLatestChapter: String {
        if !ascendingChapters.isEmpty {
            let picked = LatestChapterLabel.pick(ascendingChapters)
            if !picked.isEmpty { return picked }
        }
        if let candidateLatest = activeCandidate?.latestChapter, !candidateLatest.isEmpty {
            return candidateLatest
        }
        return draft.latestChapter
    }

    private func triggerRead(index: Int) {
        guard openingIndex == nil else { return }
        openingIndex = index
        openError = nil
        let targetSourceID = activeSourceID
        let targetBookID = activeBookID
        Task {
            let err = await onRead(toc, index, targetSourceID, targetBookID)
            if let err, !err.isEmpty {
                openError = err
            }
            openingIndex = nil
        }
    }

    private var metaLine: String {
        let author = (toc?.author.isEmpty == false ? toc?.author : draft.author) ?? draft.author
        return [author, draft.category, draft.status]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func loadTOC() async {
        let targetSourceID = activeSourceID
        let targetBookID = activeBookID
        loading = true
        errorText = nil
        let resolvedCatalog = catalogProvider?(targetSourceID) ?? catalog
        guard let resolvedCatalog else {
            loading = false
            errorText = "这个书源不能按章阅读"
            return
        }
        do {
            let loaded = try await resolvedCatalog.fetchTOC(bookID: targetBookID)
            guard targetSourceID == activeSourceID, targetBookID == activeBookID else { return }
            toc = loaded
            errorText = nil
        } catch {
            guard targetSourceID == activeSourceID, targetBookID == activeBookID else { return }
            toc = nil
            errorText = error.localizedDescription
        }
        loading = false
    }
}
