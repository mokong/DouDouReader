import SwiftUI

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
}

struct BookDetailSheet: View {
    var draft: BookDetailDraft
    var catalog: (any IncrementalBookCatalog)?
    var onRead: (OnlineTOC?, Int) -> Void
    var onAddToShelf: ((OnlineTOC?) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var toc: OnlineTOC?
    @State private var loading = true
    @State private var errorText: String?
    @State private var descending = false
    @State private var addedToShelf = false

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
                            coverURL: toc?.coverURL.isEmpty == false ? (toc?.coverURL ?? draft.coverURL) : draft.coverURL
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            Text(toc?.title.isEmpty == false ? (toc?.title ?? draft.title) : draft.title)
                                .font(.title3.weight(.semibold))
                            Text(metaLine)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if !draft.latestChapter.isEmpty {
                                Text(draft.latestChapter)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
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
                                onAddToShelf(toc)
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
                            onRead(toc, 0)
                        } label: {
                            Text("开始阅读")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(loading || ascendingChapters.isEmpty)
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
                                    onRead(toc, item.index)
                                } label: {
                                    HStack {
                                        Text(item.chapter.title)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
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

    private var metaLine: String {
        let author = (toc?.author.isEmpty == false ? toc?.author : draft.author) ?? draft.author
        return [author, draft.category, draft.status]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func loadTOC() async {
        guard let catalog else {
            loading = false
            errorText = "这个书源不能按章阅读"
            return
        }
        do {
            toc = try await catalog.fetchTOC(bookID: draft.bookID)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
