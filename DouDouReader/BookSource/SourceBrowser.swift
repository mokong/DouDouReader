import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS) || os(visionOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - 主浏览界面（参考截图 1：可用书源发现与检索）

struct SourceBrowserView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SourceRecord.addedAt) private var sources: [SourceRecord]
    var onOpen: (UUID) -> Void

    // 当前选中的书源。切换后发现、搜索、下载都只走这一条。
    @State private var selectedSiteID = UserDefaults.standard.string(forKey: BookSourceLibrary.selectionKey) ?? ""
    @State private var selectedChannel = ""
    @State private var filterSelections: [String: String] = [:]
    @State private var selectedSort: String = "newstime"
    @State private var showSwitchSheet = false
    @State private var showSourceManager = false
    @State private var pendingDetail: BookDetailDraft?

    // 搜索与发现
    @State private var query = ""
    @State private var searchResults: [CatalogBook] = []
    @State private var discoverBooks: [CatalogBook] = []
    @State private var searching = false
    @State private var discoverLoading = false
    @State private var discoverGeneration = 0
    @State private var discoverPage = 1
    @State private var loadingMore = false
    @State private var hasMoreDiscover = false
    @State private var addingID: String?
    @State private var status = ""
    @State private var errorText: String?
    @State private var discoverError: String?
    @State private var didPreview = false

    var body: some View {
        VStack(spacing: 0) {
            searchBarHeader

            // 一级频道分类（男频, 女频, 出版书籍...）
            channelTabBar

            // 二级多维属性筛选器（分类、字数、状态、免费/VIP、品质、更新、排序）
            filterDimensionsView

            Divider()

            // 书籍列表流
            bookStreamView
        }
        .background(ShelfInk.paper.ignoresSafeArea())
        #if os(iOS) || os(visionOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .toolbar {
            #if os(iOS) || os(visionOS)
            ToolbarItem(placement: .topBarTrailing) {
                sourceManagerButton
            }
            #else
            ToolbarItem(placement: .primaryAction) {
                sourceManagerButton
            }
            #endif
            ToolbarItem(placement: .principal) {
                Button {
                    showSwitchSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedEntry?.name ?? "未选择书源")
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(0)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .fixedSize()
                            .layoutPriority(1)
                    }
                    .foregroundStyle(ShelfInk.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换书源")
                .accessibilityHint("打开书源选择")
            }
        }
        #if os(iOS) || os(visionOS)
        .toolbarBackground(ShelfInk.paper, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        #endif
        .tint(ShelfInk.accent)
        .sheet(isPresented: $showSwitchSheet) {
            SwitchSiteSheet(selectedID: $selectedSiteID) { item in
                updateSite(item)
            }
        }
        .sheet(isPresented: $showSourceManager) {
            NavigationStack {
                SourceManagerView()
            }
        }
        .sheet(item: $pendingDetail) { draft in
            BookDetailSheet(
                draft: draft,
                catalog: activeCatalog as? any IncrementalBookCatalog,
                onRead: { toc, chapterIndex, _, bookID in
                    await openBookFromDetail(
                        title: draft.title,
                        author: draft.author,
                        bookID: bookID,
                        coverURL: draft.coverURL,
                        toc: toc,
                        openingIndex: chapterIndex
                    )
                },
                onAddToShelf: { toc, _, _ in
                    Task {
                        await addToShelf(draft: draft, toc: toc)
                    }
                }
            )
        }
        .onChange(of: showSwitchSheet) { _, isOpen in
            guard !isOpen, let entry = selectedEntry, entry.id != selectedSiteID else { return }
            selectedSiteID = entry.id
            UserDefaults.standard.set(entry.id, forKey: BookSourceLibrary.selectionKey)
            Task { await loadDiscover() }
        }
        .onChange(of: switchableSources.map(\.id)) { _, ids in
            guard !ids.contains(selectedSiteID) else { return }
            guard let first = switchableSources.first else {
                discoverBooks = []
                searchResults = []
                discoverError = "没有可用书源。请在书源管理里勾选要使用的书源。"
                return
            }
            updateSite(first)
        }
        .alert("书源", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
        .task {
            // 自动化自检支持
            if ProcessInfo.processInfo.arguments.contains("-openSwitchSite") {
                showSwitchSheet = true
            }
            if let initialIdx = ProcessInfo.processInfo.arguments.firstIndex(of: "-site"),
               initialIdx + 1 < ProcessInfo.processInfo.arguments.count {
                let siteKey = ProcessInfo.processInfo.arguments[initialIdx + 1]
                if let match = switchableSources.first(where: {
                    $0.id == siteKey || $0.name == siteKey || $0.host.contains(siteKey) || $0.source.sourceURL.contains(siteKey)
                }) {
                    selectedSiteID = match.id
                }
            }
            if selectedSiteID.isEmpty || selectedEntry?.id != selectedSiteID {
                if let preferred = preferredDiscoverSource() {
                    selectedSiteID = preferred.id
                    UserDefaults.standard.set(preferred.id, forKey: BookSourceLibrary.selectionKey)
                }
            }
            if ProcessInfo.processInfo.arguments.contains("-searchTest"), !didPreview {
                didPreview = true
                query = "灯塔"
                await search()
            } else {
                await loadDiscover()
            }
        }
    }

    private var sourceManagerButton: some View {
        Button {
            showSourceManager = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .foregroundStyle(ShelfInk.ink)
        }
        .accessibilityLabel("书源管理")
    }

    // MARK: - 搜索栏

    private var searchBarHeader: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(ShelfInk.secondary)
                TextField("搜索书名或作者", text: $query)
                    .foregroundStyle(ShelfInk.ink)
                    .font(.system(size: 14))
                    .onSubmit {
                        Task { await search() }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        searchResults = []
                        Task { await loadDiscover() }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(ShelfInk.secondary)
                            .font(.system(size: 14))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(ShelfInk.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(ShelfInk.line, lineWidth: 1)
            }

            Button("检索") {
                Task { await search() }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(ShelfInk.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(ShelfInk.paper)
    }

    // MARK: - 一级分类频道栏（根据当前书源实际频道动态渲染）

    private var channelTabBar: some View {
        Group {
            if exploreChannels.count > 1 || (exploreChannels.count == 1 && exploreChannels[0].title != "全部") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 24) {
                        ForEach(exploreChannels) { channel in
                            let chosen = currentChannel?.id == channel.id
                            VStack(spacing: 4) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedChannel = channel.id
                                        filterSelections = channel.defaultSelections()
                                    }
                                    Task { await loadDiscover() }
                                } label: {
                                    Text(channel.title)
                                        .font(.system(size: 15, weight: chosen ? .bold : .regular))
                                        .foregroundStyle(chosen ? ShelfInk.accent : ShelfInk.ink)
                                }
                                .buttonStyle(.plain)

                                Rectangle()
                                    .fill(chosen ? ShelfInk.accent : Color.clear)
                                    .frame(height: 2)
                                    .cornerRadius(1)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                }
                .background(ShelfInk.paper)
            }
        }
    }

    // MARK: - 二级多维属性筛选器（根据当前书源实际筛选行动态渲染）

    private var filterDimensionsView: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let channel = currentChannel {
                ForEach(channel.filters) { filter in
                    filterLineView(filter)
                }
            }
            if channelSupportsSort {
                sortLineView
            }
        }
        .padding(.vertical, currentChannel?.filters.isEmpty == false ? 6 : 0)
        .background(ShelfInk.paper)
    }

    @ViewBuilder
    private var sortLineView: some View {
        let options: [(String, String)] = [("最新", "newstime"), ("人气", "hot"), ("完本", "end")]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, item in
                    Button {
                        selectedSort = item.1
                        Task { await loadDiscover() }
                    } label: {
                        Text(item.0)
                            .font(.system(size: 13, weight: selectedSort == item.1 ? .semibold : .regular))
                            .foregroundStyle(selectedSort == item.1 ? ShelfInk.accent : ShelfInk.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func filterLineView(_ filter: ExploreFilter) -> some View {
        let currentValue = filterSelections[filter.key] ?? filter.options.first?.value
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(Array(filter.options.enumerated()), id: \.element.id) { index, option in
                    HStack(spacing: 5) {
                        Button {
                            filterSelections[filter.key] = option.value
                            Task { await loadDiscover() }
                        } label: {
                            Text(option.label)
                                .font(.system(size: 13, weight: currentValue == option.value ? .semibold : .regular))
                                .foregroundStyle(currentValue == option.value ? ShelfInk.accent : ShelfInk.secondary)
                        }
                        .buttonStyle(.plain)

                        if index < filter.options.count - 1 {
                            Text("·")
                                .font(.system(size: 12))
                                .foregroundStyle(ShelfInk.secondary.opacity(0.6))
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 书籍列表视图

    @ViewBuilder
    private var bookStreamView: some View {
        if searching || discoverLoading {
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                    .tint(ShelfInk.accent)
                Text(status.isEmpty ? "正在连接 \(selectedEntry?.name ?? "书源")..." : status)
                    .font(.system(size: 14))
                    .foregroundStyle(ShelfInk.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !searchResults.isEmpty {
            bookList(searchResults, badge: "搜索")
        } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messageView(
                symbol: "magnifyingglass",
                title: "在\(selectedEntry?.name ?? "当前书源")未找到匹配书籍",
                detail: "可点顶部书源名称，切换其他已启用书源"
            )
        } else if !discoverBooks.isEmpty {
            bookList(discoverBooks, badge: currentChannel?.title ?? "发现", isDiscover: true)
        } else {
            messageView(
                symbol: "books.vertical",
                title: discoverError ?? "当前书源没有可显示的书",
                detail: selectedEntry.map { "来源 \($0.host)" } ?? "请先在书源管理中勾选书源"
            )
        }
    }

    private func bookList(_ books: [CatalogBook], badge: String, isDiscover: Bool = false) -> some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                    bookCard(
                        title: book.title,
                        author: book.author.isEmpty ? "未知作者" : book.author,
                        category: book.category.isEmpty ? (selectedEntry?.name ?? "发现") : book.category,
                        status: book.status.isEmpty ? "在线" : book.status,
                        summary: book.summary.isEmpty ? "点击查看详情和目录。" : book.summary,
                        badge: badge,
                        bookID: book.id,
                        coverURL: book.coverURL,
                        latestChapter: book.latestChapter
                    )
                    .task(id: book.id + "\n" + book.coverURL) {
                        await backfillCover(bookID: book.id, index: index, discover: isDiscover)
                    }
                }
                if isDiscover {
                    loadMoreFooter
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private var loadMoreFooter: some View {
        if hasMoreDiscover {
            Button {
                Task { await loadMoreDiscover() }
            } label: {
                HStack {
                    if loadingMore {
                        ProgressView().tint(ShelfInk.accent)
                    }
                    Text(loadingMore ? "正在加载下一页..." : "加载更多")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(ShelfInk.accent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .disabled(loadingMore)
        } else {
            Text("已经到底啦")
                .font(.system(size: 12))
                .foregroundStyle(ShelfInk.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
    }

    private func messageView(symbol: String, title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundStyle(ShelfInk.secondary.opacity(0.6))
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(ShelfInk.ink)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(ShelfInk.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("重试") {
                    Task { await loadDiscover() }
                }
                Button("换源") {
                    showSwitchSheet = true
                }
                Button("书源管理") {
                    showSourceManager = true
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ShelfInk.accent)
            Spacer()
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 书籍卡片组件（参考截图 1：左封面+右上红角标，右书名+作者标签+简介）

    private func bookCard(
        title: String,
        author: String,
        category: String,
        status: String,
        summary: String,
        badge: String,
        bookID: String,
        coverURL: String = "",
        latestChapter: String = ""
    ) -> some View {
        Button {
            pendingDetail = BookDetailDraft(
                title: title,
                author: author,
                summary: summary,
                category: category,
                status: status,
                coverURL: coverURL,
                bookID: bookID,
                sourceID: selectedEntry?.id ?? "",
                latestChapter: latestChapter
            )
        } label: {
            HStack(alignment: .top, spacing: 14) {
                // 左侧封面图（艺术阴影与右上红角标）
                NovelCoverView(
                    title: title,
                    author: author,
                    badge: badge,
                    category: category,
                    coverURL: coverURL
                )

                // 右侧信息区
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ShelfInk.ink)
                        .lineLimit(1)

                    Text([author, category, status]
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.system(size: 13))
                        .foregroundStyle(ShelfInk.secondary)
                        .lineLimit(1)

                    Text(summary)
                        .font(.system(size: 12))
                        .foregroundStyle(ShelfInk.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if addingID == bookID {
                        Text(self.status.isEmpty ? "正在加入书架..." : self.status)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ShelfInk.accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(ShelfInk.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(ShelfInk.line, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(addingID != nil)
    }

    // MARK: - 当前书源（切换后立刻换成这一条，不再回退到别的源或本地假书单）

    private var switchableSources: [SwitchableSource] {
        BookSourceLibrary.switchable(records: sources)
    }

    private var selectedEntry: SwitchableSource? {
        switchableSources.first { $0.id == selectedSiteID } ?? switchableSources.first
    }

    private var exploreChannels: [ExploreChannel] {
        guard let source = selectedEntry?.source else { return [] }
        return ExploreURLParser.channels(from: source.exploreRule)
    }

    private var currentChannel: ExploreChannel? {
        exploreChannels.first { $0.id == selectedChannel } ?? exploreChannels.first
    }

    private var activeCatalog: BookCatalog? {
        guard let entry = selectedEntry else { return nil }
        return BookSourceLibrary.catalog(for: entry)
    }

    private var ruleCatalog: RuleBasedBookCatalog? {
        guard let entry = selectedEntry, entry.source.kind != .doudou else { return nil }
        return RuleBasedBookCatalog(recordID: entry.id, source: entry.source)
    }

    private func updateSite(_ item: SwitchableSource) {
        selectedSiteID = item.id
        UserDefaults.standard.set(item.id, forKey: BookSourceLibrary.selectionKey)
        selectedChannel = ""
        filterSelections = [:]
        searchResults = []
        discoverBooks = []
        discoverError = nil
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await search() }
        } else {
            Task { await loadDiscover() }
        }
    }

    private func selectionsForLoad() -> [String: String] {
        guard let channel = currentChannel else { return [:] }
        var selections = channel.defaultSelections()
        for filter in channel.filters {
            if let chosen = filterSelections[filter.key] {
                selections[filter.key] = chosen
            }
        }
        // 频道模板支持 {{sort}}/%@sort 时，注入当前排序变量。
        if channel.urlTemplate.contains("{{sort}}") || channel.urlTemplate.contains("%@sort") {
            selections["sort"] = selectedSort
        }
        if selections["filter"] == nil {
            selections["filter"] = channel.filters.first.flatMap { filterSelections[$0.key] ?? $0.options.first?.value } ?? ""
        }
        return selections
    }

    /// 没有记住的站点时，优先选 https 书源，避免默认落到已经失效的明文站点。
    private func preferredDiscoverSource() -> SwitchableSource? {
        if let saved = switchableSources.first(where: { $0.id == selectedSiteID }) {
            return saved
        }
        return switchableSources.first { $0.source.sourceURL.lowercased().hasPrefix("https://") }
            ?? switchableSources.first
    }

    /// 频道模板是否支持排序变量。
    private var channelSupportsSort: Bool {
        guard let tpl = currentChannel?.urlTemplate else { return false }
        return tpl.contains("{{sort}}") || tpl.contains("%@sort")
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })
    }

    // MARK: - 搜索与下载

    private func search() async {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else {
            searchResults = []
            await loadDiscover()
            return
        }
        guard let catalog = activeCatalog else {
            searchResults = []
            errorText = "没有选中书源"
            return
        }
        searching = true
        status = "正在检索 \(selectedEntry?.name ?? "书源")..."
        defer { searching = false }

        do {
            searchResults = try await catalog.search(query: needle)
            errorText = nil
        } catch {
            searchResults = []
            errorText = error.localizedDescription
        }
    }

    private func loadDiscover() async {
        discoverGeneration += 1
        let generation = discoverGeneration
        discoverPage = 1
        hasMoreDiscover = false
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.isEmpty else { return }

        guard let entry = selectedEntry else {
            discoverBooks = []
            discoverLoading = false
            discoverError = "没有可用书源。请在书源管理里勾选要使用的书源。"
            return
        }
        guard let channel = currentChannel, !channel.urlTemplate.isEmpty else {
            discoverBooks = []
            discoverLoading = false
            discoverError = "\(entry.name) 没有发现规则，请用上方搜索。"
            return
        }
        guard let catalog = ruleCatalog else {
            discoverBooks = []
            discoverLoading = false
            discoverError = "\(entry.name) 使用标准接口，请用搜索找书。"
            return
        }

        discoverLoading = true
        discoverError = nil
        status = "正在加载 \(entry.name)..."
        defer {
            if generation == discoverGeneration {
                discoverLoading = false
                status = ""
            }
        }

        do {
            let books = try await catalog.explore(
                channel: channel,
                selections: selectionsForLoad(),
                page: 1
            )
            guard generation == discoverGeneration else { return }
            discoverBooks = books
            hasMoreDiscover = !books.isEmpty
            if books.isEmpty {
                discoverError = "\(entry.name) 的「\(channel.title)」没有解析到书籍。"
            }
        } catch {
            guard generation == discoverGeneration else { return }
            discoverBooks = []
            discoverError = error.localizedDescription
        }
    }

    /// 列表行经常只有书名。卡片露出来以后，再向详情页补封面（仅限前 10 条，防止触发站点 403）。
    private func backfillCover(bookID: String, index: Int, discover: Bool) async {
        guard index < 10 else { return }
        let current = discover ? discoverBooks : searchResults
        guard let book = current.first(where: { $0.id == bookID }),
              book.coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let catalog = activeCatalog as? any IncrementalBookCatalog else { return }
        let generation = discoverGeneration
        await CoverBackfillGate.shared.enter()
        let cover = await catalog.fetchCover(bookID: bookID)
        await CoverBackfillGate.shared.leave()
        guard !Task.isCancelled, !cover.isEmpty else { return }
        if discover {
            guard generation == discoverGeneration,
                  let index = discoverBooks.firstIndex(where: { $0.id == bookID }),
                  discoverBooks[index].coverURL.isEmpty else { return }
            discoverBooks[index].coverURL = cover
        } else if let index = searchResults.firstIndex(where: { $0.id == bookID }),
                  searchResults[index].coverURL.isEmpty {
            searchResults[index].coverURL = cover
        }
    }

    /// 列表底部「加载更多」：追加下一页并按 book.id 去重。
    private func loadMoreDiscover() async {
        guard !discoverLoading, !loadingMore, hasMoreDiscover,
              selectedEntry != nil, let channel = currentChannel, let catalog = ruleCatalog else {
            return
        }
        let generation = discoverGeneration
        let nextPage = discoverPage + 1
        loadingMore = true
        defer { loadingMore = false }
        do {
            let books = try await catalog.explore(
                channel: channel,
                selections: selectionsForLoad(),
                page: nextPage
            )
            guard generation == discoverGeneration else { return }
            var seen = Set(discoverBooks.map(\.id))
            for book in books where seen.insert(book.id).inserted {
                discoverBooks.append(book)
            }
            discoverPage = nextPage
            hasMoreDiscover = !books.isEmpty
        } catch {
            // 翻页失败不打断已加载列表，仅停止继续加载。
            hasMoreDiscover = false
        }
    }

    private func addToShelf(draft: BookDetailDraft, toc: OnlineTOC?) async {
        let remoteID = draft.bookID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !remoteID.isEmpty else { return }
        if BookLibrary.existingRemote(bookID: remoteID, context: modelContext) != nil
            || BookLibrary.existingOnline(title: draft.title, author: draft.author, context: modelContext) != nil {
            return
        }
        guard let catalog = activeCatalog as? IncrementalBookCatalog else {
            errorText = "这个书源不能按章阅读"
            return
        }
        do {
            _ = try await importBook(
                title: draft.title,
                author: draft.author,
                bookID: remoteID,
                coverURL: draft.coverURL,
                catalog: catalog,
                toc: toc,
                openingIndex: 0
            )
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func openBookFromDetail(
        title: String,
        author: String,
        bookID: String,
        coverURL: String,
        toc: OnlineTOC?,
        openingIndex: Int
    ) async -> String? {
        await openOrDownloadBook(
            title: title,
            author: author,
            bookID: bookID,
            coverURL: coverURL,
            toc: toc,
            openingIndex: openingIndex,
            presentAlert: false,
            beforeOpen: { pendingDetail = nil }
        )
    }

    @discardableResult
    private func openOrDownloadBook(
        title: String,
        author: String,
        bookID: String,
        coverURL: String = "",
        toc: OnlineTOC? = nil,
        openingIndex: Int = 0,
        presentAlert: Bool = true,
        beforeOpen: (() -> Void)? = nil
    ) async -> String? {
        addingID = bookID
        status = openingIndex > 0 ? "正在读取章节..." : "正在读取第一章..."
        defer {
            addingID = nil
            if !discoverLoading && !searching {
                status = ""
            }
        }

        if let existing = BookLibrary.existingRemote(bookID: bookID, context: modelContext) {
            if existing.coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                existing.coverURL = coverURL
                try? modelContext.save()
            }
            beforeOpen?()
            onOpen(existing.id)
            return nil
        }

        guard let catalog = activeCatalog as? IncrementalBookCatalog else {
            let message = "这个书源不能按章阅读"
            if presentAlert { errorText = message }
            return message
        }

        do {
            let imported = try await importBook(
                title: title,
                author: author,
                bookID: bookID,
                coverURL: coverURL,
                catalog: catalog,
                toc: toc,
                openingIndex: openingIndex
            )
            beforeOpen?()
            onOpen(imported.book.id)
            return nil
        } catch {
            let message = error.localizedDescription
            if presentAlert { errorText = message }
            return message
        }
    }

    private func importBook(
        title: String,
        author: String,
        bookID: String,
        coverURL: String,
        catalog: IncrementalBookCatalog,
        toc: OnlineTOC?,
        openingIndex: Int
    ) async throws -> ImportedBook {
        let imported: ImportedBook
        if let toc, !toc.chapters.isEmpty {
            let normalized = RemoteChapterList.normalizedAscending(toc.chapters)
            let targetIndex = normalized.indices.contains(openingIndex) ? openingIndex : 0
            let body = try await catalog.fetchChapterText(url: normalized[targetIndex].url)
            let importedTitle = toc.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCover = toc.coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? coverURL : toc.coverURL
            let resolvedAuthor = toc.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? author : toc.author
            imported = try BookLibrary.importOnline(
                text: "",
                suggestedTitle: importedTitle.isEmpty ? title : importedTitle,
                author: resolvedAuthor,
                remoteBookID: bookID,
                remoteSourceID: selectedEntry?.id ?? "",
                chapters: normalized,
                openingBody: body,
                coverURL: resolvedCover,
                openingIndex: targetIndex,
                context: modelContext
            )
        } else {
            let opening = try await catalog.fetchOpening(bookID: bookID)
            let importedTitle = opening.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCover = opening.coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? coverURL : opening.coverURL
            imported = try BookLibrary.importOnline(
                text: opening.text,
                suggestedTitle: importedTitle.isEmpty ? title : importedTitle,
                author: author,
                remoteBookID: bookID,
                remoteSourceID: selectedEntry?.id ?? "",
                chapters: opening.chapters,
                openingBody: opening.openingBody,
                coverURL: resolvedCover,
                openingIndex: 0,
                context: modelContext
            )
        }
        let listedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        if imported.isNew, imported.book.author.isEmpty, !listedAuthor.isEmpty, listedAuthor != "未知作者" {
            imported.book.author = listedAuthor
            try? modelContext.save()
        }
        return imported
    }
}

// MARK: - 切换站点弹窗（参考截图 2：切换已勾选书源）

struct SwitchSiteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SourceRecord.addedAt) private var sources: [SourceRecord]

    @Binding var selectedID: String
    var onSelect: (SwitchableSource) -> Void

    @State private var tempSelectedID: String
    @State private var searchText = ""
    @State private var showingManager = false

    init(
        selectedID: Binding<String>,
        onSelect: @escaping (SwitchableSource) -> Void
    ) {
        self._selectedID = selectedID
        self.onSelect = onSelect
        self._tempSelectedID = State(initialValue: selectedID.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .trailing) {
                VStack(spacing: 0) {
                    // 顶部导航条（取消、切换站点、确定）
                    HStack {
                        Button("取消") {
                            dismiss()
                        }
                        .font(.system(size: 17))
                        .foregroundStyle(ShelfInk.accent)

                        Spacer()

                        Text("切换站点")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ShelfInk.ink)

                        Spacer()

                        Button("确定") {
                            applySelection()
                            dismiss()
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ShelfInk.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                    // 搜索框（搜索名称与 host）
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(ShelfInk.secondary)
                            .font(.system(size: 15))
                        TextField("搜索名称与 host", text: $searchText)
                            .foregroundStyle(ShelfInk.ink)
                            .font(.system(size: 15))
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(ShelfInk.secondary)
                                    .font(.system(size: 14))
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(ShelfInk.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(ShelfInk.line, lineWidth: 1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                    // 站点分组平铺列表
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if groupedSites.isEmpty {
                                Text("没有已启用的书源。请到书源管理里勾选，或导入新书源。")
                                    .font(.system(size: 14))
                                    .foregroundStyle(ShelfInk.secondary)
                                    .padding(24)
                            }
                            ForEach(Array(groupedSites.enumerated()), id: \.element.name) { index, group in
                                Text(group.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ShelfInk.secondary)
                                    .padding(.horizontal, 16)
                                    .padding(.top, index == 0 ? 10 : 18)
                                    .padding(.bottom, 6)

                                ForEach(group.sites) { site in
                                    siteRow(site: site)
                                        .padding(.horizontal, 16)
                                    Divider()
                                        .padding(.leading, 42)
                                }
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    .background(ShelfInk.paper)

                    // 底部管理与导入快捷入口
                    HStack {
                        Button {
                            showingManager = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "gearshape")
                                Text("管理与导入外部书源")
                            }
                            .font(.system(size: 14))
                            .foregroundStyle(ShelfInk.accent)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .background(ShelfInk.paper.ignoresSafeArea())
            }
            .navigationDestination(isPresented: $showingManager) {
                SourceManagerView()
            }
        }
    }

    // MARK: - 站点行渲染（左文档图标，中名称+备注，右选中对勾）

    private func siteRow(site: SwitchableSource) -> some View {
        Button {
            tempSelectedID = site.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(ShelfInk.secondary)

                Text(site.siteTitle)
                    .font(.system(size: 14.5))
                    .foregroundStyle(ShelfInk.ink)
                    .lineLimit(1)

                Spacer()

                if tempSelectedID == site.id {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ShelfInk.accent)
                }
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 数据分组与过滤

    private var filteredSites: [SwitchableSource] {
        let items = BookSourceLibrary.switchable(records: sources)
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter {
            $0.name.lowercased().contains(needle) ||
            $0.note.lowercased().contains(needle) ||
            $0.host.lowercased().contains(needle) ||
            $0.group.lowercased().contains(needle)
        }
    }

    private struct SourceGroupSection: Identifiable {
        var name: String
        var sites: [SwitchableSource]
        var id: String { name }
    }

    private var groupedSites: [SourceGroupSection] {
        var order: [String] = []
        var map: [String: [SwitchableSource]] = [:]
        for item in filteredSites {
            let group = item.group.isEmpty ? "文本/小说" : item.group
            if map[group] == nil {
                order.append(group)
            }
            map[group, default: []].append(item)
        }
        let pinned = ["TOP", "文本/小说"]
        let rest = order.filter { !pinned.contains($0) }
        let finalOrder = pinned.filter { order.contains($0) } + rest
        return finalOrder.compactMap { name in
            guard let sites = map[name], !sites.isEmpty else { return nil }
            return SourceGroupSection(name: name, sites: sites)
        }
    }

    private func applySelection() {
        if let found = BookSourceLibrary.switchable(records: sources).first(where: { $0.id == tempSelectedID }) {
            selectedID = found.id
            onSelect(found)
        }
    }
}

// MARK: - 精致小说封面视图（参考截图 1：质感书脊、书名与右上角小红角标）

struct NovelCoverView: View {
    var title: String
    var author: String
    var badge: String
    var category: String
    var coverURL: String = ""

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // 背景渐变书封
            RoundedRectangle(cornerRadius: 4)
                .fill(gradientForCategory(category))
                .frame(width: 68, height: 92)
                .overlay(
                    // 书脊立体阴影
                    HStack {
                        LinearGradient(
                            colors: [Color.black.opacity(0.45), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: 8)
                        Spacer()
                    }
                )
                .overlay(
                    BookCoverImageView(coverURL: coverURL) {
                        titleOverlay
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                )

            // 右上角红底白字小角标（如 "10万"、"完本"、"精选"）
            if !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.9, green: 0.22, blue: 0.22))
                    .cornerRadius(3)
                    .padding(3)
            }
        }
        .frame(width: 68, height: 92)
        .shadow(color: .black.opacity(0.4), radius: 3, x: 0, y: 2)
        .accessibilityLabel("书封：\(title.isEmpty ? "未命名" : title)")
    }

    private var titleOverlay: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
            Spacer()
            if !author.isEmpty {
                Text(author)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(Color.white.opacity(0.85))
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.6), radius: 1, x: 0, y: 1)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func gradientForCategory(_ cat: String) -> LinearGradient {
        if cat.contains("玄幻") || cat.contains("奇幻") {
            return LinearGradient(
                colors: [Color(red: 0.10, green: 0.12, blue: 0.32), Color(red: 0.58, green: 0.22, blue: 0.12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if cat.contains("仙侠") || cat.contains("武侠") {
            return LinearGradient(
                colors: [Color(red: 0.08, green: 0.24, blue: 0.28), Color(red: 0.16, green: 0.44, blue: 0.40)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if cat.contains("科幻") || cat.contains("诸天") {
            return LinearGradient(
                colors: [Color(red: 0.10, green: 0.10, blue: 0.26), Color(red: 0.22, green: 0.16, blue: 0.48)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if cat.contains("都市") || cat.contains("现实") {
            return LinearGradient(
                colors: [Color(red: 0.22, green: 0.16, blue: 0.16), Color(red: 0.38, green: 0.22, blue: 0.22)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [Color(red: 0.16, green: 0.18, blue: 0.22), Color(red: 0.30, green: 0.34, blue: 0.40)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

// MARK: - 书源管理中心（保持 100% 向后兼容与外部导入功能）

struct SourceManagerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SourceRecord.addedAt) private var sources: [SourceRecord]

    @State private var name = ""
    @State private var address = ""
    @State private var allowInsecureHTTP = false
    @State private var errorText: String?
    @State private var showingImportSheet = false
    @State private var importSheetMode = 0
    @State private var updatingID: UUID?
    // P2-12：测试 / 编辑规则 / 详情
    @State private var testingID: UUID?
    @State private var testResult: String?
    @State private var testAlert = false
    @State private var editingRecord: SourceRecord?
    @State private var detailRecord: SourceRecord?
    @State private var loginRecord: SourceRecord?
    @State private var importingLocalFile = false
    @State private var sourceSearch = ""
    @State private var checkStatuses: [UUID: SourceCheckStatus] = [:]
    @State private var batchChecking = false

    private enum SourceCheckStatus: Equatable {
        case testing
        case ok(ms: Int)
        case empty
        case failed(String)

        var isAbnormal: Bool {
            switch self {
            case .empty, .failed:
                return true
            case .testing, .ok:
                return false
            }
        }
    }

    private var abnormalCheckedIDs: [UUID] {
        sources.compactMap { source in
            guard source.enabled, let status = checkStatuses[source.id], status.isAbnormal else { return nil }
            return source.id
        }
    }

    var body: some View {
        List {
            Section {
                Button {
                    importSheetMode = 0
                    showingImportSheet = true
                } label: {
                    Label("导入精选推荐书源 (\(PresetBookSources.all.count))", systemImage: "sparkles")
                        .foregroundStyle(Color.accentColor)
                }

                Button {
                    importSheetMode = 1
                    showingImportSheet = true
                } label: {
                    Label("粘贴导入阅读 / 香色书源 JSON", systemImage: "doc.on.clipboard")
                }

                Button {
                    importSheetMode = 2
                    showingImportSheet = true
                } label: {
                    Label("通过网络 URL 一键订阅书源", systemImage: "link.badge.plus")
                }

                Button {
                    importingLocalFile = true
                } label: {
                    Label("导入本地 .xbs / .json 书源文件", systemImage: "folder")
                }
            } header: {
                Text("快捷导入")
            }

            Section {
                TextField("名称（留空按主机名）", text: $name)
                TextField("地址（https://... 或局域网 http://...）", text: $address)
                    .autocorrectionDisabled()
                    #if os(iOS) || os(visionOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                Button("添加原生书源", action: add)
                    .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Toggle("允许公网 http 书源（明文，有安全风险）", isOn: $allowInsecureHTTP)
                    .toggleStyle(.switch)
                if allowInsecureHTTP {
                    Text("仅当书源确为 http:// 公网地址时开启；明文传输可能被窃听或篡改，请确认来源可信。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("手动添加原生接口")
            }

            Section {
                TextField("搜索名称 / 地址 / 分组", text: $sourceSearch)
                    .textFieldStyle(.roundedBorder)
                HStack(spacing: 12) {
                    Button {
                        Task { await batchCheckEnabledSources() }
                    } label: {
                        HStack(spacing: 6) {
                            if batchChecking {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.shield")
                            }
                            Text(batchChecking ? "正在校验..." : "一键校验启用源")
                        }
                    }
                    .disabled(batchChecking || sources.allSatisfy { !$0.enabled })

                    Spacer()

                    if !batchChecking && !abnormalCheckedIDs.isEmpty {
                        Button("停用异常源 (\(abnormalCheckedIDs.count))", role: .destructive) {
                            disableAbnormalSources()
                        }
                        .font(.footnote.weight(.medium))
                    }
                }
            } header: {
                HStack {
                    Text("已添加的书源 (\(sources.count))")
                    Spacer()
                    if !sources.isEmpty {
                        Button("导出全部") { exportAll() }
                            .font(.footnote)
                    }
                }
            }
            if groupedFilteredSources.isEmpty {
                Section {
                    Text(sources.isEmpty ? "还没有自定义书源，可点击上方导入推荐书源。" : "没有匹配的书源。")
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(groupedFilteredSources) { group in
                    Section {
                        ForEach(group.sources) { source in
                            sourceRow(source: source)
                        }
                    } header: {
                        Text(group.name)
                    }
                }
            }
        }
        .navigationTitle("书源管理")
        .fileImporter(
            isPresented: $importingLocalFile,
            allowedContentTypes: localBookSourceTypes,
            allowsMultipleSelection: true
        ) { result in
            importLocalFiles(result)
        }
        .sheet(isPresented: $showingImportSheet) {
            SourceImportSheet(initialMode: importSheetMode) { newSources, subscriptionURL in
                importSources(newSources, subscriptionURL: subscriptionURL)
            }
        }
        .alert("书源", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(errorText ?? "")
        }
        .alert("测试结果", isPresented: $testAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(testResult ?? "")
        }
        .sheet(item: $editingRecord) { record in
            if let decoded = try? BookSourceParser.decodeSingleSource(json: record.rawJSON) {
                EditSourceSheet(source: decoded) { edited in
                    record.name = edited.name
                    record.rawJSON = (try? BookSourceParser.encode(source: edited)) ?? record.rawJSON
                    try? modelContext.save()
                }
            } else {
                Text("该源不是可编辑的规则书源。").padding()
            }
        }
        .sheet(item: $detailRecord) { record in
            SourceDetailSheet(record: record)
        }
        .sheet(item: $loginRecord) { record in
            if let url = SourceURL.parse(record.baseURL, allowInsecureHTTP: true) ?? URL(string: record.baseURL) {
                SourceWebLoginSheet(url: url, title: "\(record.name) · 登录验证")
            } else {
                Text("该书源地址无效，无法打开网页。").padding()
            }
        }
    }

    @ViewBuilder
    private func badgeFor(source: SourceRecord) -> some View {
        switch source.format {
        case BookSourceKind.legado.rawValue:
            badgeView(title: "阅读 3.0", color: .green)
        case BookSourceKind.xiangse.rawValue:
            badgeView(title: "香色闺阁", color: .purple)
        default:
            badgeView(title: "标准接口", color: .blue)
        }
    }

    private func badgeView(title: String, color: Color) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private var errorPresented: Binding<Bool> {
        Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })
    }

    private struct ManagedGroup: Identifiable {
        var name: String
        var sources: [SourceRecord]
        var id: String { name }
    }

    private var filteredSources: [SourceRecord] {
        let needle = sourceSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return sources }
        return sources.filter {
            $0.name.lowercased().contains(needle)
                || $0.baseURL.lowercased().contains(needle)
                || $0.groupName.lowercased().contains(needle)
        }
    }

    /// 按分组名归组，空分组归入「默认分组」，保持导入顺序。
    private var groupedFilteredSources: [ManagedGroup] {
        var order: [String] = []
        var map: [String: [SourceRecord]] = [:]
        for source in filteredSources {
            let trimmed = source.groupName.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = trimmed.isEmpty ? "默认分组" : trimmed
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(source)
        }
        return order.map { ManagedGroup(name: $0, sources: map[$0] ?? []) }
    }

    private var localBookSourceTypes: [UTType] {
        var types: [UTType] = [.json]
        if let xbs = UTType(filenameExtension: "xbs") { types.append(xbs) }
        return types
    }

    @ViewBuilder
    private func sourceRow(source: SourceRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(source.name).font(.headline)
                Spacer()
                checkBadge(for: source.id)
                badgeFor(source: source)
                if !source.subscriptionURL.isEmpty, updatingID != source.id {
                    Button {
                        updatingID = source.id
                        Task { await checkUpdate(source: source) }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.plain)
                    .help("检查更新")
                } else if updatingID == source.id {
                    ProgressView().controlSize(.small)
                }
                Toggle("", isOn: Bindable(source).enabled)
                    .labelsHidden()
                Menu {
                    Button {
                        testingID = source.id
                        Task { await testSource(source: source) }
                    } label: { Label("测试搜索", systemImage: "waveform.magnifyingglass") }
                    Button { loginRecord = source } label: { Label("网页登录 / 验证", systemImage: "person.badge.key") }
                    Button { editingRecord = source } label: { Label("编辑规则", systemImage: "pencil") }
                    Button { detailRecord = source } label: { Label("查看详情", systemImage: "doc.text") }
                    Button {
                        copyToClipboard(source.rawJSON)
                        errorText = "已复制该源 JSON 到剪贴板"
                    } label: { Label("复制 JSON", systemImage: "doc.on.doc") }
                    Button(role: .destructive) {
                        modelContext.delete(source)
                        try? modelContext.save()
                    } label: { Label("删除", systemImage: "trash") }
                } label: {
                    if testingID == source.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Text(source.baseURL)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Text("权重 \(source.weight)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Stepper("", value: Bindable(source).weight, in: 0...9999)
                    .labelsHidden()
                    .controlSize(.small)
                Spacer(minLength: 0)
            }
        }
    }

    private func add() {
        guard let url = SourceURL.parse(address, allowInsecureHTTP: allowInsecureHTTP) else {
            errorText = SourceError.badURL.errorDescription
            return
        }
        let normalized = url.absoluteString
        if sources.contains(where: { SourceURL.parse($0.baseURL)?.absoluteString == normalized }) {
            errorText = "这个书源已经添加"
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? (url.host ?? "书源") : trimmed
        modelContext.insert(SourceRecord(name: title, baseURL: normalized, format: "doudou"))
        try? modelContext.save()
        name = ""
        address = ""
    }

    private func importSources(_ parsedList: [UniversalBookSource], subscriptionURL: String = "") {
        var seenHosts = Set(sources.map { BookSourceLibrary.hostKey($0.baseURL) })
        var inserted: [SourceRecord] = []
        for source in parsedList {
            let normalizedURL = source.sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
            // 同站（按 host）多名字也视为重复；导入批次内部也去重。
            let host = BookSourceLibrary.hostKey(normalizedURL)
            if !host.isEmpty {
                if seenHosts.contains(host) { continue }
                seenHosts.insert(host)
            } else if sources.contains(where: { $0.baseURL == normalizedURL && $0.name == source.name }) {
                continue
            }
            let rawJSON = (try? BookSourceParser.encode(source: source)) ?? source.rawJSON
            let record = SourceRecord(
                name: source.name,
                baseURL: normalizedURL,
                format: source.kind.rawValue,
                rawJSON: rawJSON,
                subscriptionURL: subscriptionURL,
                groupName: source.group,
                weight: source.weight
            )
            modelContext.insert(record)
            inserted.append(record)
        }
        try? modelContext.save()
        if !inserted.isEmpty {
            Task { await probeImported(inserted) }
        }
    }

    /// 导入后探测分类或搜索。解析不到书的源先停用；网络失败的源保持启用并计入未验证。
    private func probeImported(_ records: [SourceRecord]) async {
        var disabled = 0
        var unverified = 0
        for record in records {
            guard let decoded = try? BookSourceParser.decodeSingleSource(json: record.rawJSON) else { continue }
            switch await SourceAvailability.probe(decoded) {
            case .books:
                break
            case .empty:
                record.enabled = false
                disabled += 1
            case .unreachable:
                unverified += 1
            }
        }
        try? modelContext.save()
        if disabled > 0 || unverified > 0 {
            errorText = "已检测新书源：\(disabled) 个没有返回书籍，已停用；\(unverified) 个暂时无法访问，仍保持启用。"
        }
    }

    /// 本地选择 .xbs / .json 文件导入。xbs 会先在 BookSourceParser 里自动解密。
    private func importLocalFiles(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            errorText = "没有拿到文件"
        case .success(let urls):
            var total = 0
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                let data: Data
                let parsed: [UniversalBookSource]
                do {
                    data = try Data(contentsOf: url)
                    parsed = try BookSourceParser.parse(data: data)
                } catch {
                    if scoped { url.stopAccessingSecurityScopedResource() }
                    errorText = "文件 \(url.lastPathComponent) 解析失败：\(error.localizedDescription)"
                    return
                }
                if scoped { url.stopAccessingSecurityScopedResource() }
                importSources(parsed)
                total += parsed.count
            }
            errorText = total > 0 ? "已导入 \(total) 个书源" : "这些文件里没有可用书源"
        }
    }

    /// 重拉订阅地址并覆盖 rawJSON，保留 enabled 状态。
    private func checkUpdate(source: SourceRecord) async {
        defer { updatingID = nil }
        do {
            let parsed = try await BookSourceParser.fetchAndParse(from: source.subscriptionURL)
            let targetHost = BookSourceLibrary.hostKey(source.baseURL)
            let matched = parsed.first { BookSourceLibrary.hostKey($0.sourceURL) == targetHost } ?? parsed.first
            guard let matched else {
                errorText = "订阅返回的书源为空"
                return
            }
            let rawJSON = (try? BookSourceParser.encode(source: matched)) ?? matched.rawJSON
            source.rawJSON = rawJSON
            source.name = matched.name
            source.format = matched.kind.rawValue
            try? modelContext.save()
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 复制文本到系统剪贴板。
    private func copyToClipboard(_ text: String) {
        #if os(iOS) || os(visionOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    /// 批量导出所有书源为 JSON 数组并复制到剪贴板。
    private func exportAll() {
        let objects: [Any] = sources.compactMap { record in
            guard let data = record.rawJSON.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return json
        }
        guard JSONSerialization.isValidJSONObject(objects),
              let data = try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted]),
              let text = String(data: data, encoding: .utf8) else {
            errorText = "没有可导出的书源 JSON"
            return
        }
        copyToClipboard(text)
        errorText = "已导出 \(objects.count) 个书源到剪贴板"
    }

    /// 跑一次该源的搜索，展示结果摘要或错误。
    private func testSource(source: SourceRecord) async {
        defer { testingID = nil }
        do {
            guard let decoded = try? BookSourceParser.decodeSingleSource(json: source.rawJSON) else {
                testResult = "该源为标准接口或无法解析 rawJSON，无需规则测试。"
                testAlert = true
                return
            }
            let catalog = RuleBasedBookCatalog(recordID: source.id.uuidString, source: decoded)
            let results = try await catalog.search(query: "斗破")
            if results.isEmpty {
                testResult = "已请求并解析，但没有命中任何结果（检查搜索列表选择器）。"
            } else {
                let first = results[0]
                testResult = "成功，返回 \(results.count) 本。示例：《\(first.title)》\(first.author)"
            }
        } catch {
            testResult = "测试失败：\(error.localizedDescription)"
        }
        testAlert = true
    }

    @ViewBuilder
    private func checkBadge(for id: UUID) -> some View {
        if let status = checkStatuses[id] {
            switch status {
            case .testing:
                ProgressView()
                    .controlSize(.mini)
            case .ok(let ms):
                badgeView(title: "\(ms)ms", color: .green)
            case .empty:
                badgeView(title: "无结果", color: .orange)
            case .failed:
                badgeView(title: "失败", color: .red)
            }
        }
    }

    private func batchCheckEnabledSources() async {
        guard !batchChecking else { return }
        let targets: [(id: UUID, rawJSON: String)] = sources
            .filter(\.enabled)
            .compactMap { source in
                guard !source.rawJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return (source.id, source.rawJSON)
            }
        guard !targets.isEmpty else { return }
        batchChecking = true
        defer { batchChecking = false }

        for target in targets {
            checkStatuses[target.id] = .testing
        }

        let maxConcurrency = 6
        await withTaskGroup(of: (UUID, SourceCheckStatus).self) { group in
            var index = 0
            func enqueueNext() {
                guard index < targets.count else { return }
                let target = targets[index]
                index += 1
                group.addTask {
                    await Self.checkSingleSource(id: target.id, rawJSON: target.rawJSON)
                }
            }
            for _ in 0..<min(maxConcurrency, targets.count) {
                enqueueNext()
            }
            for await (id, status) in group {
                checkStatuses[id] = status
                enqueueNext()
            }
        }
    }

    private nonisolated static func checkSingleSource(id: UUID, rawJSON: String) async -> (UUID, SourceCheckStatus) {
        guard let decoded = try? BookSourceParser.decodeSingleSource(json: rawJSON) else {
            return (id, .failed("规则无效"))
        }
        let clock = ContinuousClock()
        let start = clock.now
        do {
            let catalog = RuleBasedBookCatalog(recordID: id.uuidString, source: decoded)
            let results = try await catalog.search(query: "斗破")
            let elapsed = start.duration(to: clock.now)
            let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            if results.isEmpty {
                return (id, .empty)
            }
            return (id, .ok(ms: max(1, ms)))
        } catch {
            return (id, .failed(error.localizedDescription))
        }
    }

    private func disableAbnormalSources() {
        let abnormalSet = Set(abnormalCheckedIDs)
        guard !abnormalSet.isEmpty else { return }
        for source in sources where abnormalSet.contains(source.id) {
            source.enabled = false
        }
        try? modelContext.save()
    }
}

// MARK: - 书源导入弹窗

struct SourceImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    var initialMode: Int = 0
    var onImport: ([UniversalBookSource], _ subscriptionURL: String) -> Void

    @State private var mode = 0
    @State private var textInput = ""
    @State private var urlInput = ""
    @State private var parsing = false
    @State private var errorText: String?
    @State private var previewSources: [UniversalBookSource] = []
    @State private var selectedIDs: Set<String> = []
    @State private var presetSelectedIDs: Set<String> = Set(PresetBookSources.all.map(\.id))
    @State private var presetSearch = ""

    init(initialMode: Int = 0, onImport: @escaping ([UniversalBookSource], _ subscriptionURL: String) -> Void) {
        self.initialMode = initialMode
        self.onImport = onImport
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if previewSources.isEmpty {
                    Picker("导入方式", selection: $mode) {
                        Text("精选推荐 (\(PresetBookSources.all.count))").tag(0)
                        Text("粘贴书源").tag(1)
                        Text("网络链接").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding()

                    if mode == 0 {
                        presetSection
                    } else if mode == 1 {
                        pasteSection
                    } else {
                        urlSection
                    }
                } else {
                    previewSection
                }
            }
            .navigationTitle(previewSources.isEmpty ? (mode == 0 ? "精选推荐书源" : "导入书源") : "确认书源 (\(previewSources.count))")
            #if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(previewSources.isEmpty ? "取消" : "返回") {
                        if previewSources.isEmpty {
                            dismiss()
                        } else {
                            previewSources = []
                        }
                    }
                }
                if !previewSources.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("确认导入 (\(selectedIDs.count))") {
                            let chosen = previewSources.filter { selectedIDs.contains($0.id) }
                            onImport(chosen, mode == 2 ? urlInput.trimmingCharacters(in: .whitespacesAndNewlines) : "")
                            dismiss()
                        }
                        .disabled(selectedIDs.isEmpty)
                    }
                }
            }
            .alert("解析失败", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private var presetSection: some View {
        VStack(spacing: 0) {
            HStack {
                Button(presetSelectedIDs.count == PresetBookSources.all.count ? "取消全选" : "全选 (\(PresetBookSources.all.count))") {
                    if presetSelectedIDs.count == PresetBookSources.all.count {
                        presetSelectedIDs.removeAll()
                    } else {
                        presetSelectedIDs = Set(PresetBookSources.all.map(\.id))
                    }
                }
                .font(.subheadline)
                Spacer()
                Text("已选 \(presetSelectedIDs.count) / \(PresetBookSources.all.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            TextField("搜索内置书源目录", text: $presetSearch)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .padding(.bottom, 8)

            List(filteredPresets) { item in
                Button {
                    if presetSelectedIDs.contains(item.id) {
                        presetSelectedIDs.remove(item.id)
                    } else {
                        presetSelectedIDs.insert(item.id)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: presetSelectedIDs.contains(item.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(presetSelectedIDs.contains(item.id) ? .accentColor : .secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.fullDisplayName).font(.headline)
                                Spacer()
                                Text(item.kind.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(item.kind == .legado ? Color.green.opacity(0.14) : Color.purple.opacity(0.14), in: Capsule())
                                    .foregroundStyle(item.kind == .legado ? Color.green : Color.purple)
                            }
                            Text(item.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
                .buttonStyle(.plain)
            }

            VStack {
                Button {
                    let chosen = PresetBookSources.all.filter { presetSelectedIDs.contains($0.id) }.map(\.source)
                    onImport(chosen, "")
                    dismiss()
                } label: {
                    Text("立即导入所选书源 (\(presetSelectedIDs.count))")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(presetSelectedIDs.isEmpty)
            }
            .padding()
        }
    }

    private var pasteSection: some View {
        VStack(spacing: 12) {
            Text("支持直接粘贴“阅读 3.0”单条或数组 JSON，以及“香色闺阁”书源配置。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

            TextEditor(text: $textInput)
                .font(.system(.body, design: .monospaced))
                .padding(8)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal)

            HStack {
                Button("从剪贴板粘贴") {
                    #if os(iOS) || os(visionOS)
                    if let string = UIPasteboard.general.string {
                        textInput = string
                    }
                    #elseif os(macOS)
                    if let string = NSPasteboard.general.string(forType: .string) {
                        textInput = string
                    }
                    #endif
                }
                Spacer()
                Button("清空") {
                    textInput = ""
                }
            }
            .font(.footnote)
            .padding(.horizontal)

            Button {
                parsePastedText()
            } label: {
                if parsing {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("解析书源")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(textInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsing)
            .padding()
        }
    }

    private var urlSection: some View {
        VStack(spacing: 16) {
            Text("支持输入网络公开订阅链接，或阅读一键导入链接（legado://...）。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal)

            TextField("https://example.com/booksources.json", text: $urlInput)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS) || os(visionOS)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .padding(.horizontal)

            Button {
                Task { await fetchFromURL() }
            } label: {
                if parsing {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("拉取并解析")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsing)
            .padding()

            Spacer()
        }
    }

    private var previewSection: some View {
        VStack(spacing: 0) {
            HStack {
                Button(selectedIDs.count == previewSources.count ? "取消全选" : "全选") {
                    if selectedIDs.count == previewSources.count {
                        selectedIDs.removeAll()
                    } else {
                        selectedIDs = Set(previewSources.map(\.id))
                    }
                }
                .font(.subheadline)
                Spacer()
                Text("已选 \(selectedIDs.count) / \(previewSources.count)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            List(previewSources) { source in
                Button {
                    if selectedIDs.contains(source.id) {
                        selectedIDs.remove(source.id)
                    } else {
                        selectedIDs.insert(source.id)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selectedIDs.contains(source.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(selectedIDs.contains(source.id) ? .accentColor : .secondary)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(source.name).font(.headline)
                                Spacer()
                                Text(source.kind.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(source.kind == .legado ? Color.green.opacity(0.14) : Color.purple.opacity(0.14), in: Capsule())
                                    .foregroundStyle(source.kind == .legado ? Color.green : Color.purple)
                            }
                            Text(source.sourceURL)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var filteredPresets: [PresetBookSourceItem] {
        let needle = presetSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return PresetBookSources.all }
        return PresetBookSources.all.filter {
            $0.name.lowercased().contains(needle)
                || $0.summary.lowercased().contains(needle)
                || $0.group.lowercased().contains(needle)
        }
    }

    private func parsePastedText() {
        parsing = true
        defer { parsing = false }
        do {
            let parsed = try BookSourceParser.parse(text: textInput)
            previewSources = parsed
            selectedIDs = Set(parsed.map(\.id))
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func fetchFromURL() async {
        parsing = true
        defer { parsing = false }
        do {
            let parsed = try await BookSourceParser.fetchAndParse(from: urlInput)
            previewSources = parsed
            selectedIDs = Set(parsed.map(\.id))
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 规则编辑与详情（P2-12）

/// 编辑规则书源的关键选择器字段，保存时经 BookSourceParser.encode 回写 rawJSON。
struct EditSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let source: UniversalBookSource
    let onSave: (UniversalBookSource) -> Void

    @State private var name: String
    @State private var searchURL: String
    @State private var searchList: String
    @State private var searchName: String
    @State private var searchAuthor: String
    @State private var searchDetail: String
    @State private var tocList: String
    @State private var tocName: String
    @State private var tocURL: String
    @State private var contentSelector: String

    init(source: UniversalBookSource, onSave: @escaping (UniversalBookSource) -> Void) {
        self.source = source
        self.onSave = onSave
        _name = State(initialValue: source.name)
        _searchURL = State(initialValue: source.searchRule.urlTemplate)
        _searchList = State(initialValue: source.searchRule.listSelector)
        _searchName = State(initialValue: source.searchRule.nameSelector)
        _searchAuthor = State(initialValue: source.searchRule.authorSelector)
        _searchDetail = State(initialValue: source.searchRule.detailURLSelector)
        _tocList = State(initialValue: source.tocRule.listSelector)
        _tocName = State(initialValue: source.tocRule.nameSelector)
        _tocURL = State(initialValue: source.tocRule.urlSelector)
        _contentSelector = State(initialValue: source.contentRule.contentSelector)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本") {
                    TextField("名称", text: $name)
                }
                Section("搜索规则") {
                    field("搜索地址模板", $searchURL)
                    field("列表选择器", $searchList)
                    field("书名选择器", $searchName)
                    field("作者选择器", $searchAuthor)
                    field("详情地址选择器", $searchDetail)
                }
                Section("目录规则") {
                    field("章节列表选择器", $tocList)
                    field("章节名选择器", $tocName)
                    field("章节地址选择器", $tocURL)
                }
                Section("正文规则") {
                    field("正文选择器", $contentSelector)
                }
            }
            .navigationTitle("编辑规则")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 520)
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField("", text: text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .font(.system(.caption, design: .monospaced))
        }
    }

    private func save() {
        var edited = source
        edited.name = name
        edited.searchRule.urlTemplate = searchURL
        edited.searchRule.listSelector = searchList
        edited.searchRule.nameSelector = searchName
        edited.searchRule.authorSelector = searchAuthor
        edited.searchRule.detailURLSelector = searchDetail
        edited.tocRule.listSelector = tocList
        edited.tocRule.nameSelector = tocName
        edited.tocRule.urlSelector = tocURL
        edited.contentRule.contentSelector = contentSelector
        onSave(edited)
        dismiss()
    }
}

/// 只读展示书源解析后的规则摘要与原始 JSON。
struct SourceDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let record: SourceRecord

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let s = try? BookSourceParser.decodeSingleSource(json: record.rawJSON) {
                        detailRow("名称", s.name)
                        detailRow("类型", s.kind.displayName)
                        detailRow("地址", s.sourceURL)
                        detailRow("搜索列表", s.searchRule.listSelector)
                        detailRow("目录列表", s.tocRule.listSelector)
                        detailRow("正文", s.contentRule.contentSelector)
                    }
                    Text("原始 JSON").font(.headline)
                    Text(record.rawJSON)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .navigationTitle("规则详情")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
        .frame(minWidth: 440, minHeight: 520)
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value.isEmpty ? "（空）" : value).font(.system(.callout, design: .monospaced))
        }
    }
}
