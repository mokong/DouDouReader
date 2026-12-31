import Foundation

/// 基于规则（阅读 3.0 或香色闺阁）的通用书源目录执行器
nonisolated struct RuleBasedBookCatalog: IncrementalBookCatalog {
    var id: String
    var name: String
    var source: UniversalBookSource
    var session: URLSession

    /// 带 URLCache 与共享 Cookie 存储的默认会话，避免每次请求都新建连接、丢失会话 Cookie。
    nonisolated static let configuredSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 0)
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .useProtocolCachePolicy
        return URLSession(configuration: config)
    }()

    init(recordID: String, source: UniversalBookSource, session: URLSession = RuleBasedBookCatalog.configuredSession) {
        self.id = recordID
        self.name = source.name
        self.source = source
        self.session = session
    }

    // MARK: - 搜索

    func search(query: String) async throws -> [CatalogBook] {
        try await search(query: query, page: 1)
    }

    func search(query: String, page: Int) async throws -> [CatalogBook] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        let (request, detectedCharset) = try buildSearchRequest(needle: needle, page: max(1, page))

        let (data, response) = try await loadData(request: request)
        let htmlOrJSON = decode(data, response: response, preferredCharset: detectedCharset)

        // 优先尝试作为 JSON 响应解析
        if let jsonBooks = tryParseJSONSearchResults(htmlOrJSON, selectors: searchFieldSelectors()) {
            return jsonBooks
        }

        // 作为 HTML 响应解析
        guard let requestURL = request.url else {
            throw SourceError.badURL
        }
        return parseHTMLBooks(htmlOrJSON, baseURL: requestURL, selectors: searchFieldSelectors())
    }

    // MARK: - 发现

    /// 按当前频道和筛选抓取发现页。切换书源后必须走这本书源自己的发现地址。
    func explore(channelURL: String, selections: [String: String], page: Int) async throws -> [CatalogBook] {
        try await explore(
            channel: ExploreChannel(id: "explore", title: "全部", urlTemplate: channelURL, filters: []),
            selections: selections,
            page: page
        )
    }

    func explore(channel: ExploreChannel, selections: [String: String], page: Int) async throws -> [CatalogBook] {
        var merged = selections
        if merged["filter"] == nil {
            merged["filter"] = selections.values.first ?? ""
        }
        let request = try buildResolvedRequest(
            channel.urlTemplate,
            params: requestParams(page: page, filters: merged)
        )
        guard let url = request.url else { throw SourceError.badURL }

        let (data, response) = try await loadData(request: request)
        let prefersGBK = source.rawJSON.lowercased().contains("gbk")
            || source.searchRule.urlTemplate.lowercased().contains("gbk")
        let text = decode(data, response: response, preferredCharset: prefersGBK ? "gbk" : nil)
        let selectors = exploreFieldSelectors(channel: channel)
        if let jsonBooks = tryParseJSONSearchResults(text, selectors: selectors) {
            return jsonBooks
        }
        return parseHTMLBooks(text, baseURL: url, selectors: selectors)
    }

    // MARK: - 获取正文

    func fetchText(bookID: String, progress: (@Sendable (Int, Int) -> Void)?) async throws -> (title: String, text: String) {
        let prepared = try await prepare(bookID: bookID)
        let count = prepared.chapters.count
        // 约 4 路并发下载；字节累计用 actor 保证线程安全。
        let gate = ChapterDownloadGate(limit: 4)
        let counter = ByteCounter()
        let collected = try await withThrowingTaskGroup(of: (Int, String).self) { group -> [(Int, String)] in
            for (index, item) in prepared.chapters.enumerated() {
                group.addTask {
                    await gate.acquire()
                    do {
                        let content = try await downloadChapter(item.url, title: item.title)
                        await gate.release()
                        try await counter.add(content.utf8.count)
                        return (index, content)
                    } catch {
                        await gate.release()
                        throw error
                    }
                }
            }
            var results: [(Int, String)] = []
            var done = 0
            for try await entry in group {
                results.append(entry)
                done += 1
                progress?(done, count)
            }
            return results
        }
        let ordered = collected.sorted { $0.0 < $1.0 }.map { (prepared.chapters[$0.0].title, $0.1) }
        let fullText = CatalogText.assemble(author: prepared.author, chapters: ordered)
        guard ordered.contains(where: { !$1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw SourceError.emptyBook
        }
        return (prepared.title, fullText)
    }

    func fetchOpening(bookID: String) async throws -> OnlineOpening {
        let prepared = try await prepare(bookID: bookID)
        guard let first = prepared.chapters.first else { throw SourceError.emptyBook }
        let body = try await downloadChapter(first.url, title: first.title)
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SourceError.emptyBook
        }
        let text = CatalogText.assemble(author: prepared.author, chapters: [(first.title, body)])
        let refs = prepared.chapters.map {
            RemoteChapterRef(title: $0.title, url: $0.url.absoluteString)
        }
        return OnlineOpening(
            title: prepared.title,
            author: prepared.author,
            text: text,
            chapters: refs,
            openingBody: body,
            coverURL: prepared.coverURL
        )
    }

    /// 列表卡片缺封面时，只打开详情页取封面，不解析整份目录。
    func fetchCover(bookID: String) async -> String {
        do {
            let detailRequest = try makeDetailRequest(bookID: bookID)
            guard let bookURL = detailRequest.url else { return "" }
            let (detailData, detailResponse) = try await loadData(request: detailRequest)
            let detailHtml = decode(detailData, response: detailResponse)
            if let json = Self.jsonObject(from: detailHtml),
               let cover = jsonCover(json, baseURL: bookURL) {
                return cover
            }
            let detailRoot = HTMLMiniParser.parse(detailHtml)
            let title = HTMLMiniParser.queryStrings(root: detailRoot, rule: "//h1/text()").first
                ?? HTMLMiniParser.queryStrings(root: detailRoot, rule: "//h3//span/text()").first
                ?? HTMLMiniParser.queryStrings(root: detailRoot, rule: "title").first
                ?? ""
            return extractDetailCoverURL(from: detailRoot, baseURL: bookURL, title: title)
        } catch {
            return ""
        }
    }

    /// 书架检查更新用：只拉详情页和目录，不下任何章节正文。
    func fetchTOC(bookID: String) async throws -> OnlineTOC {
        let prepared = try await prepare(bookID: bookID)
        return OnlineTOC(
            title: prepared.title,
            author: prepared.author,
            chapters: prepared.chapters.map { RemoteChapterRef(title: $0.title, url: $0.url.absoluteString) },
            coverURL: prepared.coverURL
        )
    }

    func fetchChapterText(url: String) async throws -> String {
        guard let chapterURL = resolveURL(url, relativeTo: source.sourceURL) else {
            throw SourceError.badURL
        }
        let body = try await downloadChapter(chapterURL)
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SourceError.emptyBook
        }
        return body
    }

    private struct PreparedBook {
        var title: String
        var author: String
        var coverURL: String
        var chapters: [(title: String, url: URL)]
    }

    private func prepare(bookID: String) async throws -> PreparedBook {
        let detailRequest = try makeDetailRequest(bookID: bookID)
        guard let bookURL = detailRequest.url else { throw SourceError.badURL }
        let (detailData, detailResponse) = try await loadData(request: detailRequest)
        let detailHtml = decode(detailData, response: detailResponse)
        let detailRoot = HTMLMiniParser.parse(detailHtml)

        var query = bookQuery(bookID: bookID, detailURL: bookURL.absoluteString, pageURL: bookURL.absoluteString)
        let titleRule = source.tocRule.infoNameSelector.isEmpty ? "//h1/text()" : source.tocRule.infoNameSelector
        let title = HTMLMiniParser.queryStrings(root: detailRoot, rule: titleRule, baseURL: bookURL.absoluteString, params: requestParams(result: bookID, queryInfo: query)).first
            ?? HTMLMiniParser.queryStrings(root: detailRoot, rule: "title").first
            ?? "未知书名"
        let authorRule = source.tocRule.infoAuthorSelector.isEmpty ? "//span[@class='author']/text()" : source.tocRule.infoAuthorSelector
        let author = HTMLMiniParser.queryStrings(root: detailRoot, rule: authorRule, baseURL: bookURL.absoluteString, params: requestParams(result: bookID, queryInfo: query)).first ?? ""
        query["bookName"] = title
        query["title"] = title
        query["author"] = author
        let coverURL: String
        if let json = Self.jsonObject(from: detailHtml), let jsonCover = jsonCover(json, baseURL: bookURL) {
            coverURL = jsonCover
        } else {
            coverURL = extractDetailCoverURL(from: detailRoot, baseURL: bookURL, title: title)
        }

        var chapters: [(title: String, url: URL)] = []
        if source.tocRule.listSelector.hasPrefix("$"), let json = Self.jsonObject(from: detailHtml) {
            let listed = loadChapterList(bookURL: bookURL, json: json).map { ($0.title, $0.url, Int?.none) }
            let followed = await appendFollowingTOCPages(
                firstRoot: nil,
                firstText: detailHtml,
                firstURL: bookURL,
                listRule: source.tocRule.listSelector,
                initial: listed,
                query: query
            )
            chapters = await appendPagedTOC(
                orderedChapters(followed),
                bookURL: bookURL,
                query: query,
                firstText: detailHtml,
                firstRoot: nil
            )
        }
        if chapters.isEmpty {
            chapters = try await loadChapterList(bookURL: bookURL, detailRoot: detailRoot, detailText: detailHtml, query: query)
        }
        guard !chapters.isEmpty else { throw SourceError.emptyBook }
        return PreparedBook(title: title, author: author, coverURL: coverURL, chapters: chapters)
    }

    private func bookQuery(bookID: String, detailURL: String, pageURL: String, title: String = "", author: String = "") -> [String: String] {
        [
            "bookId": bookID,
            "detailUrl": detailURL,
            "url": pageURL,
            "bookName": title,
            "title": title,
            "author": author
        ]
    }

    /// 搜索结果只给出纯书号时，用香色 bookDetail.requestInfo 拼装详情页地址；JS 模板对任意 bookID 都执行。
    private func detailURL(bookID: String) throws -> URL {
        let trimmed = bookID.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = source.tocRule.detailRequestTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeAddress = trimmed.contains("://") || trimmed.contains("/") || trimmed.contains("?")
        let scripted = template.hasPrefix("@js:") || template.hasPrefix("{") || template.contains("@js:")
        if !template.isEmpty, !trimmed.isEmpty, scripted || !looksLikeAddress {
            if let resolved = XiangSeRequest.resolve(template, params: requestParams(result: trimmed)),
               let url = resolveURL(resolved.url, relativeTo: source.sourceURL) {
                return url
            }
            if !looksLikeAddress {
                for token in ["%@result", "{{key}}", "%@"] where template.contains(token) {
                    if let url = resolveURL(template.replacingOccurrences(of: token, with: trimmed), relativeTo: source.sourceURL) {
                        return url
                    }
                }
            }
        }
        guard let url = resolveURL(trimmed, relativeTo: source.sourceURL) else { throw SourceError.badURL }
        return url
    }

    private static func jsonObject(from text: String) -> Any? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else { return nil }
        guard let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// 详情页直接返回 JSON 时，按 listSelector（如 $.data.chapters）提取章节数组。
    private func loadChapterList(bookURL: URL, json: Any) -> [(title: String, url: URL)] {
        guard let raw = navigateJSON(json, path: source.tocRule.listSelector),
              let array = raw as? [Any] else { return [] }
        var entries: [(title: String, url: URL)] = []
        for case let item as [String: Any] in array {
            let name = jsonString(in: item, selector: source.tocRule.nameSelector, fallbackKeys: ["title", "name", "chapterName"]) ?? ""
            guard let href = jsonString(in: item, selector: source.tocRule.urlSelector, fallbackKeys: ["url", "href", "chapterUrl", "link"]),
                  let chapterURL = resolveURL(href, relativeTo: bookURL.absoluteString) else { continue }
            entries.append((name.isEmpty ? "章节" : name, chapterURL))
        }
        return entries
    }

    /// JSON 字段取值：选择器写成 `$.a.b` 时按路径导航，写成 `text`/`href` 这类 HTML 别名时按候选键回退。
    private func jsonString(in item: [String: Any], selector: String, fallbackKeys: [String]) -> String? {
        let path = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.hasPrefix("$"), let value = navigateJSON(item, path: path) {
            return Self.stringFromJSONValue(value)
        }
        for key in [path] + fallbackKeys where !key.isEmpty {
            if let value = item[key] { return Self.stringFromJSONValue(value) }
        }
        return nil
    }

    private func downloadChapter(_ url: URL, title: String = "") async throws -> String {
        let contentTemplate = source.contentRule.contentRequestTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = bookQuery(bookID: url.absoluteString, detailURL: url.absoluteString, pageURL: url.absoluteString, title: title)
        let firstRequest: URLRequest
        if !contentTemplate.isEmpty {
            firstRequest = try buildResolvedRequest(contentTemplate, params: requestParams(result: url.absoluteString, queryInfo: query))
        } else {
            firstRequest = try buildResolvedRequest(url.absoluteString, params: requestParams(result: url.absoluteString, queryInfo: query))
        }
        guard let firstURL = firstRequest.url else { throw SourceError.badURL }
        var currentURL = firstURL
        var visited: Set<String> = [firstURL.absoluteString]
        var pages: [String] = []
        var fetched = 0
        let maxPages = 10

        while true {
            let page: ChapterPage
            do {
                if fetched == 0 {
                    page = try await fetchChapterPage(request: firstRequest, pageURL: firstURL)
                } else {
                    page = try await fetchChapterPage(url: currentURL)
                }
            } catch {
                // 中间页失败时保留已抓到的页；首页失败仍按原语义抛出。
                if fetched == 0 { throw error }
                break
            }
            fetched += 1
            // 正文接口直接返回 JSON 时，按 $.a.b[0] 极简 JSONPath 取值，不参与分页。
            if let jsonBody = page.jsonBody {
                if pages.isEmpty { return jsonBody }
                pages.append(jsonBody)
                break
            }

            let body = stripPaginationNoise(page.body, chapterTitle: title, isFirstPage: fetched == 1)
            if !body.isEmpty { pages.append(body) }

            guard fetched < maxPages,
                  let root = page.root,
                  let next = extractNextContentPageURL(from: root, currentPageURL: currentURL, firstPageURL: firstURL),
                  !visited.contains(next.absoluteString) else { break }
            visited.insert(next.absoluteString)
            currentURL = next
        }
        return applyReplaceRules(pages.joined(separator: "\n\n")).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct ChapterPage {
        /// 启发式找下一页要用它；JSON 响应时为 nil。
        var root: HTMLNode?
        /// 未过 replaceRules 的正文文本。
        var body: String
        /// JSON 正文接口返回的已清洗正文。
        var jsonBody: String?
    }

    private func fetchChapterPage(url: URL) async throws -> ChapterPage {
        let query = bookQuery(bookID: url.absoluteString, detailURL: url.absoluteString, pageURL: url.absoluteString)
        let request = try buildResolvedRequest(url.absoluteString, params: requestParams(result: url.absoluteString, queryInfo: query))
        return try await fetchChapterPage(request: request, pageURL: url)
    }

    private func fetchChapterPage(request: URLRequest, pageURL: URL? = nil) async throws -> ChapterPage {
        let data = try await loadData(request: request)
        let raw = decode(data.0, response: data.1)
        if let json = Self.jsonObject(from: raw) {
            let body = chapterBodyFromJSON(json)
            if !body.isEmpty { return ChapterPage(root: nil, body: "", jsonBody: body) }
        }
        let root = HTMLMiniParser.parse(raw)
        let page = pageURL ?? request.url
        return ChapterPage(root: root, body: chapterRawText(from: root, pageURL: page), jsonBody: nil)
    }

    /// 从 JSON 正文响应中按 contentRule.contentSelector（如 $.chapter.content）提取正文。
    private func chapterBodyFromJSON(_ json: Any) -> String {
        let selector = source.contentRule.contentSelector
        guard !selector.isEmpty, let value = navigateJSON(json, path: selector) else { return "" }
        let body = Self.stringFromJSONValue(value)
        return applyReplaceRules(body).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 行尾的页码标记：`(1/3)`、`（第2/2页）`。按单行匹配，`$` 保证只吃行尾。
    private nonisolated static let pageMarkerRegex = try? NSRegularExpression(
        pattern: #"[（(]\s*(?:第\s*)?\d+\s*/\s*\d+\s*页?\s*[)）]\s*$"#
    )

    /// 整行都以提示词开头才算噪音，避免删掉含「下一页」字样的正文句子。
    private nonisolated static let pageHintRegex = try? NSRegularExpression(
        pattern: #"^(?:本章未完[^\n]{0,24}|下一页[^\n]{0,16}|下一节[^\n]{0,16}|上一页[^\n]{0,16}|正在手打中[^\n]{0,16}|第?\s*\d+\s*/\s*\d+\s*页?|第\s*\d+\s*页)$"#
    )

    /// 剥离分页交界处的页码、翻页提示语与重复章节标题。
    private func stripPaginationNoise(_ text: String, chapterTitle: String, isFirstPage: Bool) -> String {
        let compactTitle = Self.compactWhitespace(chapterTitle)
        var kept: [String] = []
        for line in text.components(separatedBy: .newlines) {
            var trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let regex = Self.pageMarkerRegex {
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                trimmed = regex.stringByReplacingMatches(in: trimmed, range: range, withTemplate: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard !trimmed.isEmpty else {
                kept.append("")
                continue
            }
            if let regex = Self.pageHintRegex {
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                if regex.firstMatch(in: trimmed, range: range) != nil { continue }
            }
            if !isFirstPage, !compactTitle.isEmpty, Self.compactWhitespace(trimmed) == compactTitle { continue }
            kept.append(trimmed)
        }
        return kept.joined(separator: "\n")
    }

    private nonisolated static func compactWhitespace(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) })
    }

    /// 找当前章的下一页：显式规则直接信任，启发式结果必须通过同章分页校验。
    private func extractNextContentPageURL(from root: HTMLNode, currentPageURL: URL, firstPageURL: URL) -> URL? {
        let rule = source.contentRule.nextContentURLSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rule.isEmpty {
            let query = bookQuery(bookID: firstPageURL.absoluteString, detailURL: firstPageURL.absoluteString, pageURL: currentPageURL.absoluteString)
            for candidate in HTMLMiniParser.queryStrings(
                root: root,
                rule: rule,
                baseURL: currentPageURL.absoluteString,
                params: requestParams(result: currentPageURL.absoluteString, queryInfo: query)
            ) {
                let text = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty,
                      let url = resolveURL(text, relativeTo: currentPageURL.absoluteString) else { continue }
                return url
            }
        }
        for link in HTMLMiniParser.queryNodes(root: root, rule: "//a") {
            let label = link.allText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, label.count <= 20 else { continue }
            let pageHint = label.contains("下一页") || label.contains("下一节") || label.contains("本章未完")
            // 有的站点把同章下一页也标成「下一章」，只有地址仍是本章分页时才跟进去。
            let sameChapterHint = label.contains("下一章") || label.contains("下一篇")
            guard pageHint || sameChapterHint else { continue }
            guard let href = link.get(attr: "href"),
                  let candidate = resolveURL(href, relativeTo: currentPageURL.absoluteString),
                  isSameChapterPage(candidate, firstPage: firstPageURL) else { continue }
            return candidate
        }
        return nil
    }

    /// 启发式链接必须证明自己是同一章的下一页：同主机，且路径是首页 stem 的 `_2`/`-2`/`/2` 分页，或 query 带 `page=`。
    private func isSameChapterPage(_ candidate: URL, firstPage: URL) -> Bool {
        guard candidate.host?.lowercased() == firstPage.host?.lowercased() else { return false }
        if (candidate.query ?? "").lowercased().contains("page=") { return true }
        let (firstDir, firstStem) = Self.pathParts(of: firstPage)
        let (candDir, candStem) = Self.pathParts(of: candidate)
        if candDir == firstDir, candStem.hasPrefix(firstStem) {
            let tail = candStem.dropFirst(firstStem.count)
            if let head = tail.first, head == "_" || head == "-" {
                let digits = tail.dropFirst()
                return !digits.isEmpty && digits.allSatisfy { $0.isNumber }
            }
        }
        if candDir == firstDir + firstStem + "/", !candStem.isEmpty, candStem.allSatisfy({ $0.isNumber }) {
            return true
        }
        return false
    }

    /// 拆出目录与去后缀文件名：`/txt/100/500_2.html` -> `("/txt/100/", "500_2")`。
    private nonisolated static func pathParts(of url: URL) -> (dir: String, stem: String) {
        let path = url.path
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        var file = String(path[path.index(after: slash)...])
        for suffix in [".shtml", ".html", ".htm"] where file.lowercased().hasSuffix(suffix) {
            file = String(file.dropLast(suffix.count))
            break
        }
        return (String(path[...slash]), file)
    }

    /// 极简 JSONPath 导航：支持 $.a.b[0].c。字典段按 key 取，数组段按 [n] 取下标。
    private func navigateJSON(_ json: Any, path: String) -> Any? {
        var p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.hasPrefix("$") { p = String(p.dropFirst()) }
        if p.hasPrefix(".") { p = String(p.dropFirst()) }
        guard !p.isEmpty else { return json }
        var current: Any = json
        for segment in p.components(separatedBy: ".") where !segment.isEmpty {
            let keyRange = segment.range(of: "[")
            let key = keyRange.map { String(segment[..<$0.lowerBound]) } ?? segment
            if !key.isEmpty {
                guard let dict = current as? [String: Any],
                      let next = dict[key] else { return nil }
                current = next
            }
            if let keyRange {
                let bracketContent = segment[keyRange.upperBound...]
                if let endBracket = bracketContent.range(of: "]") {
                    let idxText = String(bracketContent[..<endBracket.lowerBound])
                    if let idx = Int(idxText) {
                        guard let arr = current as? [Any], idx >= 0, idx < arr.count else { return nil }
                        current = arr[idx]
                    }
                }
            }
        }
        return current
    }

    private static func stringFromJSONValue(_ value: Any) -> String {
        if let str = value as? String {
            return str
        }
        if let arr = value as? [String] {
            return arr.filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        if let arr = value as? [Any] {
            return arr.map { stringFromJSONValue($0) }
                .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                .joined(separator: "\n\n")
        }
        return "\(value)"
    }

    // MARK: - 构建搜索请求

    private func buildSearchRequest(needle: String, page: Int) throws -> (request: URLRequest, charset: String) {
        var rawTemplate = source.searchRule.urlTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        if rawTemplate.isEmpty {
            rawTemplate = source.sourceURL + "/search?q={{key}}"
        }

        if usesXiangSeRequest(rawTemplate) {
            let gbk = rawTemplate.lowercased().contains("gbk")
                || rawTemplate.contains("modules/article/")
                || source.rawJSON.lowercased().contains("\"charset\":\"gbk\"")
                || source.rawJSON.lowercased().contains("\"charset\": \"gbk\"")
            var params = requestParams(page: page, keyWord: needle)
            params.gbk = gbk
            guard let resolved = XiangSeRequest.resolve(rawTemplate, params: params),
                  let url = resolveURL(resolved.url, relativeTo: source.sourceURL) else {
                throw SourceError.badURL
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 20
            request.httpMethod = resolved.method
            applyBrowserHeaders(to: &request, baseURL: url)
            for (key, value) in resolved.headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            if resolved.method == "POST", let body = resolved.body {
                request.httpBody = body.data(using: .utf8)
                if request.value(forHTTPHeaderField: "Content-Type") == nil {
                    request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
                }
            }
            return (request, gbk ? "gbk" : "utf-8")
        }

        var baseTemplate = rawTemplate
        var method = source.searchRule.httpMethod.uppercased()
        var bodyTemplate = source.searchRule.postBody
        var extraHeaders: [String: String] = [:]
        var charsetOption: String? = nil

        // 解析阅读 3.0 的后缀扩展选项，例如：url,{"method":"POST","body":"key={{key}}","charset":"gbk"}
        if let commaIndex = rawTemplate.firstIndex(of: ",") {
            let suffix = String(rawTemplate[rawTemplate.index(after: commaIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if suffix.hasPrefix("{") && suffix.hasSuffix("}"),
               let data = suffix.data(using: .utf8),
               let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                baseTemplate = String(rawTemplate[..<commaIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                if let m = dict["method"] as? String { method = m.uppercased() }
                if let b = dict["body"] as? String { bodyTemplate = b }
                if let h = dict["headers"] as? [String: String] { extraHeaders = h }
                if let c = dict["charset"] as? String { charsetOption = c }
            }
        }

        // 检测是否使用 GBK / GB2312 编码
        let isGBK = (charsetOption?.lowercased().contains("gb") == true)
            || baseTemplate.contains("{{key%gbk}}")
            || baseTemplate.contains("{{key%GBK}}")
            || baseTemplate.lowercased().contains("charset=gbk")
            || baseTemplate.lowercased().contains("charset=gb2312")
            || baseTemplate.contains("modules/article/")
            || baseTemplate.contains("waps.php")
            || source.rawJSON.lowercased().contains("\"charset\":\"gbk\"")
            || source.rawJSON.lowercased().contains("\"charset\": \"gbk\"")

        let encodedNeedle: String
        if isGBK {
            encodedNeedle = Self.gbkPercentEncode(needle)
        } else {
            encodedNeedle = needle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? needle
        }

        // 变量替换
        let interpolatedURLString = interpolateVariables(baseTemplate, encodedQuery: encodedNeedle)

        // 构造完整 URL（支持相对路径与基于 sourceURL 补齐）
        guard let finalURL = resolveURL(interpolatedURLString, relativeTo: source.sourceURL) else {
            throw SourceError.badURL
        }

        var request = URLRequest(url: finalURL)
        request.timeoutInterval = 20
        request.httpMethod = method
        applyBrowserHeaders(to: &request, baseURL: finalURL)

        for (k, v) in source.searchRule.headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        for (k, v) in extraHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }

        if method == "POST", let bodyTemplate = bodyTemplate {
            let body = interpolateVariables(bodyTemplate, encodedQuery: encodedNeedle)
            let charsetName = isGBK ? "gbk" : "utf-8"
            if isGBK {
                let cfEnc = CFStringEncodings.GB_18030_2000.rawValue
                let nsEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc))
                request.httpBody = body.data(using: String.Encoding(rawValue: nsEnc)) ?? body.data(using: .utf8)
            } else {
                request.httpBody = body.data(using: .utf8)
            }
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/x-www-form-urlencoded; charset=\(charsetName)", forHTTPHeaderField: "Content-Type")
            }
        }

        return (request, isGBK ? "gbk" : "utf-8")
    }

    private func interpolateVariables(_ template: String, encodedQuery: String) -> String {
        var str = template
        let keyPlaceholders = [
            "{{key%gbk}}", "{{key%GBK}}", "{{key}}", "{{keyWord}}", "{{keyword}}",
            "%@keyWord", "%@keyword", "%@key", "%@result"
        ]
        for p in keyPlaceholders {
            str = str.replacingOccurrences(of: p, with: encodedQuery)
        }
        let pagePlaceholders = ["{{page}}", "{{pageIndex}}", "%@pageIndex", "%@page"]
        for p in pagePlaceholders {
            str = str.replacingOccurrences(of: p, with: "1")
        }
        return str
    }

    // MARK: - 网络请求与错误诊断

    private func applyBrowserHeaders(to request: inout URLRequest, baseURL: URL) {
        let host = baseURL.host?.lowercased() ?? ""
        let userAgent: String
        if host == "zongheng.com" || host.hasSuffix(".zongheng.com")
            || host == "wenxue.iqiyi.com" || host == "wenxue.m.iqiyi.com" {
            // 纵横手机站直接 500。爱奇艺文学手机详情和阅读页只返回脚本壳，目录和正文在桌面 HTML 里。
            userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
        } else {
            userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"
        }
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh-Hans;q=0.9,zh;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        if let host = baseURL.host {
            let scheme = baseURL.scheme ?? "https"
            request.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        for (key, value) in source.httpHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
    }

    private func usesXiangSeRequest(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return source.kind == .xiangse
            || text.hasPrefix("@js:")
            || text.hasPrefix("{")
    }

    private func requestParams(
        page: Int = 1,
        keyWord: String = "",
        result: String = "",
        filters: [String: String] = [:],
        queryInfo: [String: String] = [:],
        pageSize: Int? = nil
    ) -> XiangSeRequestParams {
        var params = XiangSeRequestParams()
        params.keyWord = keyWord
        params.pageIndex = max(page, 1)
        params.filters = filters
        params.filter = filters["filter"] ?? filters.values.first ?? ""
        params.result = result
        params.pageSize = pageSize ?? (source.exploreRule.pageSize > 0 ? source.exploreRule.pageSize : 20)
        params.sourceURL = source.sourceURL
        params.headers = source.httpHeaders
        params.gbk = source.rawJSON.lowercased().contains("gbk")
        params.queryInfo = queryInfo
        return params
    }

    private var tocPageSize: Int {
        source.tocRule.tocPageSize > 0 ? source.tocRule.tocPageSize : 20
    }

    private func tocParams(page: Int, bookURL: URL, query: [String: String]) -> XiangSeRequestParams {
        var info = query
        info["url"] = bookURL.absoluteString
        info["detailUrl"] = query["detailUrl"] ?? bookURL.absoluteString
        return requestParams(
            page: page,
            result: bookURL.absoluteString,
            queryInfo: info,
            pageSize: tocPageSize
        )
    }

    private func tocTemplateUsesPages(_ template: String) -> Bool {
        let text = template.lowercased()
        return text.contains("%@pageindex")
            || text.contains("%@page")
            || text.contains("%@offset")
            || text.contains("pageindex")
            || text.contains("params.page")
    }

    private func makeDetailRequest(bookID: String) throws -> URLRequest {
        let trimmed = bookID.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = source.tocRule.detailRequestTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikeAddress = trimmed.contains("://") || trimmed.contains("/") || trimmed.contains("?")
        let scripted = template.hasPrefix("@js:") || template.hasPrefix("{") || template.contains("@js:")
        let query = bookQuery(bookID: trimmed, detailURL: trimmed, pageURL: trimmed)
        if !template.isEmpty, !trimmed.isEmpty, scripted || !looksLikeAddress {
            return try buildResolvedRequest(template, params: requestParams(result: trimmed, queryInfo: query))
        }
        let url = try detailURL(bookID: trimmed)
        var resolved = query
        resolved["detailUrl"] = url.absoluteString
        resolved["url"] = url.absoluteString
        return try buildResolvedRequest(url.absoluteString, params: requestParams(result: trimmed, queryInfo: resolved))
    }

    private func buildResolvedRequest(_ raw: String, params: XiangSeRequestParams) throws -> URLRequest {
        let template = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved: XiangSeResolvedRequest
        if usesXiangSeRequest(template), let evaluated = XiangSeRequest.resolve(template, params: params) {
            resolved = evaluated
        } else {
            let substituted = ExploreURLParser.resolve(
                template: template,
                selections: params.filters,
                page: params.pageIndex,
                pageSize: params.pageSize
            )
            resolved = XiangSeResolvedRequest(url: substituted, headers: params.headers)
        }
        guard let url = resolveURL(resolved.url, relativeTo: source.sourceURL) else {
            throw SourceError.badURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.httpMethod = resolved.method
        applyBrowserHeaders(to: &request, baseURL: url)
        for (key, value) in resolved.headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if resolved.method == "POST" {
            request.httpBody = (resolved.body ?? "").data(using: .utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            }
        }
        return request
    }

    private func loadData(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // 对超时、连接中断、5xx 做 1 次退避重试。
        for attempt in 0...1 {
            do {
                let (data, http) = try await performLoad(request: request)
                if (500...599).contains(http.statusCode) {
                    if attempt == 0 {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        continue
                    }
                    throw SourceError.detailedBadResponse("HTTP \(http.statusCode)（书源服务器发生内部故障）")
                }
                if http.statusCode == 403 || SourceWebFetcher.looksLikeChallenge(data) {
                    if let rendered = await renderedChallengePage(request: request) {
                        return rendered
                    }
                    if http.statusCode == 403 {
                        throw SourceError.detailedBadResponse("HTTP 403 Forbidden（书源站点启用了反爬保护或 Cloudflare 防护，已拦截请求）")
                    }
                }
                return (data, http)
            } catch let error as URLError {
                if (error.code == .timedOut || error.code == .networkConnectionLost), attempt == 0 {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                throw mapURLError(error)
            }
        }
        throw SourceError.badResponse
    }

    /// 单次网络请求。404/403/非 2xx 直接抛 SourceError；5xx 正常返回，由 loadData 决定是否重试。
    private func performLoad(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SourceError.badResponse
        }
        if http.statusCode == 404 {
            throw SourceError.notFound
        }
        if http.statusCode == 403 {
            return (data, http)
        }
        if !(200..<300).contains(http.statusCode) && !(500...599).contains(http.statusCode) {
            throw SourceError.detailedBadResponse("HTTP 状态码 \(http.statusCode)")
        }
        return (data, http)
    }

    /// 验证页交给系统 WebView 渲染。失败时返回 nil，由调用方维持原来的错误语义。
    private func renderedChallengePage(request: URLRequest) async -> (Data, HTTPURLResponse)? {
        guard let url = request.url else { return nil }
        var headers: [String: String] = [:]
        for (key, value) in request.allHTTPHeaderFields ?? [:] {
            headers[key] = value
        }
        do {
            let html = try await SourceWebFetcher.html(for: url, headers: headers)
            guard let rendered = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/html; charset=utf-8"]) else {
                return nil
            }
            return (Data(html.utf8), rendered)
        } catch {
            return nil
        }
    }

    private func mapURLError(_ urlError: URLError) -> SourceError {
        let host = urlError.failingURL?.absoluteString
            ?? requestHostFallback
        switch urlError.code {
        case .timedOut:
            return SourceError.detailedUnreachable("连接超时（\(host) 响应超时，请检查网络或稍后重试）")
        case .cannotFindHost:
            return SourceError.detailedUnreachable("找不到主机域名（\(host) DNS 解析失败，可能域名已失效或被封禁）")
        case .cannotConnectToHost:
            return SourceError.detailedUnreachable("无法连接到服务器（\(host) 拒绝连接或站点已停机维护）")
        case .networkConnectionLost:
            return SourceError.detailedUnreachable("网络连接意外中断，请重试")
        case .notConnectedToInternet:
            return SourceError.detailedUnreachable("当前设备未连接互联网，请检查 Wi-Fi 或蜂窝网络设置")
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return SourceError.detailedUnreachable("SSL 证书安全校验未通过（\(host) 证书可能已过期或不安全）")
        case .appTransportSecurityRequiresSecureConnection:
            return SourceError.detailedUnreachable("系统安全策略拦截(ATS)：书源站点使用未加密 HTTP，已被系统拦截")
        default:
            return SourceError.detailedUnreachable("网络请求失败: \(urlError.localizedDescription)")
        }
    }

    private var requestHostFallback: String { "书源服务器" }

    // MARK: - 辅助方法

    private func resolveURL(_ path: String, relativeTo base: String) -> URL? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        // 飞卢、纵横的链接写成 //host/path，相对解析不会补上协议。
        if trimmed.hasPrefix("//") {
            return URL(string: "https:" + trimmed)
        }

        var baseTrimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if !baseTrimmed.contains("://") && !baseTrimmed.isEmpty {
            baseTrimmed = "https://" + baseTrimmed
        }

        guard let baseURL = URL(string: baseTrimmed) else {
            if !trimmed.contains("://") {
                return URL(string: "https://" + trimmed)
            }
            return URL(string: trimmed)
        }

        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
    }

    private static func gbkPercentEncode(_ str: String) -> String {
        let cfEnc = CFStringEncodings.GB_18030_2000.rawValue
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEnc))
        guard let data = str.data(using: String.Encoding(rawValue: nsEnc)) else {
            return str.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? str
        }
        return data.map { byte in
            // ASCII unreserved: 0-9, A-Z, a-z, '-', '_', '.', '~'
            if (byte >= 0x30 && byte <= 0x39) ||
               (byte >= 0x41 && byte <= 0x5A) ||
               (byte >= 0x61 && byte <= 0x7A) ||
               byte == 0x2D || byte == 0x5F || byte == 0x2E || byte == 0x7E {
                return String(UnicodeScalar(byte))
            } else {
                return String(format: "%%%02X", byte)
            }
        }.joined()
    }

    /// 三层编码判定：①响应头 Content-Type charset ②HTML 全文 meta charset ③UTF-8 严格解码失败再回退 GBK。
    private func decode(_ data: Data, response: HTTPURLResponse? = nil, preferredCharset: String? = nil) -> String {
        let gbkEncoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let header = response?.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        let meta = sniffCharset(data)

        // 任一来源声明 GBK，就优先按 GBK 解，避免先按 UTF-8 把汉字解坏。
        let signaledGB = meta == "gbk"
            || header.contains("gb")
            || (preferredCharset?.lowercased().contains("gb") ?? false)
        if signaledGB,
           let gbk = String(data: data, encoding: String.Encoding(rawValue: gbkEncoding)) {
            return gbk
        }

        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }

        if let gbk = String(data: data, encoding: String.Encoding(rawValue: gbkEncoding)) {
            return gbk
        }

        return String(decoding: data, as: UTF8.self)
    }

    /// 全文（前 256KB）扫描 meta charset，不再只看前 4096 字节。返回 "gbk"/"utf-8"/nil。
    private func sniffCharset(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .isoLatin1)?.lowercased() else {
            return nil
        }
        let scan = String(text.prefix(256_000))
        if scan.range(of: #"charset\s*=\s*["']?gb(k|2312|18030)"#, options: .regularExpression) != nil {
            return "gbk"
        }
        if scan.range(of: #"charset\s*=\s*["']?utf-?8"#, options: .regularExpression) != nil {
            return "utf-8"
        }
        return nil
    }

    private func loadChapterList(
        bookURL: URL,
        detailRoot: HTMLNode,
        detailText: String,
        query: [String: String]
    ) async throws -> [(title: String, url: URL)] {
        let listRule = source.tocRule.listSelector.isEmpty ? "//div[@class='chapters']//a" : source.tocRule.listSelector
        let tocTemplate = source.tocRule.tocRequestTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tocTemplate.isEmpty {
            do {
                let request = try buildResolvedRequest(tocTemplate, params: tocParams(page: 1, bookURL: bookURL, query: query))
                let tocURL = request.url ?? bookURL
                let (data, response) = try await loadData(request: request)
                let text = decode(data, response: response)
                let parsed = chapters(from: text, pageURL: tocURL, listRule: listRule, query: query)
                if !parsed.entries.isEmpty {
                    let followed = await appendFollowingTOCPages(
                        firstRoot: parsed.root,
                        firstText: text,
                        firstURL: tocURL,
                        listRule: listRule,
                        initial: parsed.entries,
                        query: query
                    )
                    let paged = await appendPagedTOC(
                        orderedChapters(followed),
                        bookURL: bookURL,
                        query: query,
                        firstText: text,
                        firstRoot: parsed.root
                    )
                    if !paged.isEmpty { return paged }
                }
            } catch {
                // 目录专用请求失败时，继续走详情页和候选目录地址。
            }
        }
        var transport: Error?
        for candidate in catalogCandidates(bookURL: bookURL, detailRoot: detailRoot) {
            let root: HTMLNode
            let text: String
            if candidate.absoluteString == bookURL.absoluteString {
                root = detailRoot
                text = detailText
            } else {
                do {
                    let request = try buildResolvedRequest(
                        candidate.absoluteString,
                        params: tocParams(page: 1, bookURL: bookURL, query: query)
                    )
                    let (data, chapterResponse) = try await loadData(request: request)
                    text = decode(data, response: chapterResponse)
                    root = HTMLMiniParser.parse(text)
                } catch let error as SourceError {
                    if case .notFound = error { continue }
                    transport = error
                    continue
                } catch {
                    transport = error
                    continue
                }
            }
            // 父节点是 weak。必须在这棵树还活着时读 data-num，整份目录收齐后再排序。
            let parsed = chapters(from: text, pageURL: candidate, listRule: listRule, query: query, root: root)
            if !parsed.entries.isEmpty {
                let followed = await appendFollowingTOCPages(
                    firstRoot: parsed.root ?? root,
                    firstText: text,
                    firstURL: candidate,
                    listRule: listRule,
                    initial: parsed.entries,
                    query: query
                )
                return await appendPagedTOC(
                    orderedChapters(followed),
                    bookURL: bookURL,
                    query: query,
                    firstText: text,
                    firstRoot: parsed.root
                )
            }
        }
        if let transport { throw transport }
        throw SourceError.emptyBook
    }

    /// 目录请求带页码时，按同一模板每批 4 页并发抓取后续页（最多 80 页），直到某页空或无新章节。
    private func appendPagedTOC(
        _ initial: [(title: String, url: URL)],
        bookURL: URL,
        query: [String: String],
        firstText: String,
        firstRoot: HTMLNode?
    ) async -> [(title: String, url: URL)] {
        let template = source.tocRule.tocRequestTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tocTemplateUsesPages(template), source.tocRule.nextTocURLSelector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return initial
        }
        var all = initial
        var seen = Set(initial.map { $0.url.absoluteString })
        let listRule = source.tocRule.listSelector.isEmpty ? "//div[@class='chapters']//a" : source.tocRule.listSelector
        let maxPage = 80
        let batchSize = 4
        var startPage = 2
        outer: while startPage <= maxPage {
            let endPage = min(maxPage, startPage + batchSize - 1)
            let pageResults = await withTaskGroup(of: (Int, [(title: String, url: URL)]?).self) { group in
                for page in startPage...endPage {
                    group.addTask {
                        do {
                            let request = try buildResolvedRequest(template, params: tocParams(page: page, bookURL: bookURL, query: query))
                            let pageURL = request.url ?? bookURL
                            let (data, response) = try await loadData(request: request)
                            let text = decode(data, response: response)
                            let parsed = chapters(from: text, pageURL: pageURL, listRule: listRule, query: query)
                            return (page, parsed.entries.map { ($0.title, $0.url) })
                        } catch {
                            return (page, nil)
                        }
                    }
                }
                var collected: [(Int, [(title: String, url: URL)]?)] = []
                for await item in group {
                    collected.append(item)
                }
                return collected.sorted { $0.0 < $1.0 }
            }
            for (_, entriesOpt) in pageResults {
                guard let entries = entriesOpt, !entries.isEmpty else {
                    break outer
                }
                var added = 0
                for entry in entries where seen.insert(entry.url.absoluteString).inserted {
                    all.append((entry.title, entry.url))
                    added += 1
                }
                if added == 0 {
                    break outer
                }
            }
            startPage = endPage + 1
        }
        _ = firstText
        _ = firstRoot
        return orderedChapters(all.map { ($0.title, $0.url, nil) })
    }

    /// 按目录下一页选择器继续抓后续目录页，最多 40 页，并用已见地址防止回环。
    private func appendFollowingTOCPages(
        firstRoot: HTMLNode?,
        firstText: String,
        firstURL: URL,
        listRule: String,
        initial: [(title: String, url: URL, sort: Int?)],
        query: [String: String]
    ) async -> [(title: String, url: URL, sort: Int?)] {
        let selector = source.tocRule.nextTocURLSelector.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selector.isEmpty else { return initial }
        var all = initial
        var seen = Set(initial.map { $0.url.absoluteString })
        var visited: Set<String> = [firstURL.absoluteString]
        var pageURL = firstURL
        var pageText = firstText
        var root = firstRoot
        for _ in 0..<40 {
            guard let next = nextTOCPageURL(text: pageText, root: root, pageURL: pageURL, selector: selector, query: query),
                  visited.insert(next.absoluteString).inserted else { break }
            do {
                var info = query
                info["url"] = next.absoluteString
                let request = try buildResolvedRequest(next.absoluteString, params: requestParams(result: next.absoluteString, queryInfo: info))
                let (data, response) = try await loadData(request: request)
                let text = decode(data, response: response)
                let parsed = chapters(from: text, pageURL: next, listRule: listRule, query: query)
                pageText = text
                root = parsed.root
                pageURL = next
                var added = 0
                for entry in parsed.entries where seen.insert(entry.url.absoluteString).inserted {
                    all.append(entry)
                    added += 1
                }
                if added == 0 { break }
            } catch {
                break
            }
        }
        return all
    }

    /// 目录下一页可以是 HTML 选择器、JSON 路径或 `@js:`，结果都收成绝对地址。
    private func nextTOCPageURL(
        text: String,
        root: HTMLNode?,
        pageURL: URL,
        selector: String,
        query: [String: String]
    ) -> URL? {
        var info = query
        info["url"] = pageURL.absoluteString
        let params = requestParams(result: text, queryInfo: info, pageSize: tocPageSize)
        let trimmed = selector.trimmingCharacters(in: .whitespacesAndNewlines)
        let pureScript = trimmed.hasPrefix("@js:") || trimmed.hasPrefix("||@js:")
        if pureScript, let range = trimmed.range(of: "@js:") {
            let script = String(trimmed[range.upperBound...])
            guard let value = RuleJSEvaluator.evaluateValue(
                script: script,
                input: text,
                baseURL: pageURL.absoluteString,
                params: params
            ) else { return nil }
            let href: String
            if let textValue = value as? String {
                href = textValue
            } else {
                href = Self.stringFromJSONValue(value)
            }
            return resolveURL(href, relativeTo: pageURL.absoluteString)
        }
        if trimmed.hasPrefix("$"), let json = Self.jsonObject(from: text),
           let value = navigateJSON(json, path: trimmed) {
            return resolveURL(Self.stringFromJSONValue(value), relativeTo: pageURL.absoluteString)
        }
        let parsedRoot = root ?? HTMLMiniParser.parse(text)
        guard let href = HTMLMiniParser.queryStrings(
            root: parsedRoot,
            rule: selector,
            baseURL: pageURL.absoluteString,
            params: requestParams(result: pageURL.absoluteString, queryInfo: info, pageSize: tocPageSize)
        ).first else { return nil }
        return resolveURL(href, relativeTo: pageURL.absoluteString)
    }

    private func chapters(
        from text: String,
        pageURL: URL,
        listRule: String,
        query: [String: String],
        root: HTMLNode? = nil
    ) -> (entries: [(title: String, url: URL, sort: Int?)], root: HTMLNode?) {
        var info = query
        info["url"] = pageURL.absoluteString
        let params = requestParams(result: pageURL.absoluteString, queryInfo: info, pageSize: tocPageSize)
        if listRule.contains("@js:"), let scripted = scriptedChapters(response: text, rule: listRule, pageURL: pageURL, params: params), !scripted.isEmpty {
            return (scripted.map { ($0.title, $0.url, nil) }, root ?? HTMLMiniParser.parse(text))
        }
        if listRule.hasPrefix("$"), let json = Self.jsonObject(from: text) {
            let entries = loadChapterList(bookURL: pageURL, json: json).map { ($0.title, $0.url, Int?.none) }
            return (entries, nil)
        }
        let parsedRoot = root ?? HTMLMiniParser.parse(text)
        let nodes = HTMLMiniParser.queryNodes(root: parsedRoot, rule: listRule)
        var entries = rawChapterEntries(from: nodes, pageURL: pageURL, params: params)
        if entries.isEmpty, listRule.contains("@js:"),
           let scripted = scriptedChapters(response: text, rule: listRule, pageURL: pageURL, params: params) {
            entries = scripted.map { ($0.title, $0.url, nil) }
        }
        return (entries, parsedRoot)
    }

    private func scriptedChapters(
        response: String,
        rule: String,
        pageURL: URL,
        params: XiangSeRequestParams
    ) -> [(title: String, url: URL)]? {
        guard let range = rule.range(of: "@js:") else { return nil }
        let script = String(rule[range.upperBound...])
        guard let value = RuleJSEvaluator.evaluateValue(script: script, input: response, baseURL: pageURL.absoluteString, params: params) else {
            return nil
        }
        return chapters(fromScript: value, pageURL: pageURL)
    }

    private func chapters(fromScript value: Any, pageURL: URL) -> [(title: String, url: URL)] {
        if let text = value as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let json = Self.jsonObject(from: trimmed) {
                return chapters(fromScript: json, pageURL: pageURL)
            }
            return []
        }
        let array: [Any]
        if let list = value as? [Any] {
            array = list
        } else if let dict = value as? [String: Any], let list = dict["list"] as? [Any] {
            array = list
        } else {
            return []
        }
        var entries: [(title: String, url: URL)] = []
        for item in array {
            if let row = item as? [String: Any] {
                let name = jsonString(in: row, selector: source.tocRule.nameSelector, fallbackKeys: ["title", "name", "chapterName"]) ?? ""
                guard let href = jsonString(in: row, selector: source.tocRule.urlSelector, fallbackKeys: ["url", "href", "chapterUrl", "link"]),
                      let chapterURL = resolveURL(href, relativeTo: pageURL.absoluteString) else { continue }
                entries.append((name.isEmpty ? "章节" : name, chapterURL))
            }
        }
        return entries
    }

    private func orderedChapters(_ entries: [(title: String, url: URL, sort: Int?)]) -> [(title: String, url: URL)] {
        var ordered = entries
        if ordered.contains(where: { $0.sort != nil }) {
            ordered.sort { ($0.sort ?? Int.max) < ($1.sort ?? Int.max) }
        }
        var chapters = ordered.map { ($0.title, $0.url) }
        if !ordered.contains(where: { $0.sort != nil }) {
            chapters = normalizeAscending(chapters)
        }
        if source.tocRule.startAtFirstChapter {
            return openingChapterOrder(chapters)
        }
        return chapters
    }

    /// 先跟「完整目录」，再试 69书吧把详情地址换成目录地址，最后才用详情页自己。
    private func catalogCandidates(bookURL: URL, detailRoot: HTMLNode) -> [URL] {
        var urls: [URL] = []
        func append(_ url: URL?) {
            guard let url else { return }
            if !urls.contains(where: { $0.absoluteString == url.absoluteString }) {
                urls.append(url)
            }
        }

        for part in source.tocRule.tocURLSelector.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !part.isEmpty {
            if part.hasPrefix("rewrite:") {
                append(rewriteCatalogURL(bookURL, spec: String(part.dropFirst("rewrite:".count))))
            } else if let href = HTMLMiniParser.queryStrings(root: detailRoot, rule: part).first {
                append(resolveURL(href, relativeTo: bookURL.absoluteString))
            }
        }
        for derived in shubaCatalogURLs(from: bookURL) {
            append(derived)
        }
        append(bookURL)
        return urls
    }

    private func rewriteCatalogURL(_ url: URL, spec: String) -> URL? {
        var text = url.absoluteString
        for pair in spec.split(separator: "|") {
            let sides = pair.split(separator: "=", maxSplits: 1).map(String.init)
            guard sides.count == 2, !sides[0].isEmpty else { continue }
            text = text.replacingOccurrences(of: sides[0], with: sides[1])
        }
        guard text != url.absoluteString else { return nil }
        return URL(string: text)
    }

    private static let shubaRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: #"(?:/book/|/txt/)(\d+)"#)
    }()

    /// /book/123.htm、/txt/123.htm、/txt/123/456 的目录都在 /book/123/。
    private func shubaCatalogURLs(from url: URL) -> [URL] {
        let host = (url.host ?? "").lowercased()
        let sourceHost = (URL(string: source.sourceURL)?.host ?? "").lowercased()
        guard host.contains("69shu") || sourceHost.contains("69shu") else { return [] }
        guard let regex = Self.shubaRegex else { return [] }
        let path = url.path
        let range = NSRange(path.startIndex..., in: path)
        guard let match = regex.firstMatch(in: path, range: range),
              let idRange = Range(match.range(at: 1), in: path) else {
            return []
        }
        let id = String(path[idRange])
        return ["/book/\(id)/", "/\(id)/"].compactMap { catalogPath in
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
            parts?.path = catalogPath
            parts?.query = nil
            parts?.fragment = nil
            let derived = parts?.url
            return derived?.absoluteString == url.absoluteString ? nil : derived
        }
    }

    private func rawChapterEntries(
        from nodes: [HTMLNode],
        pageURL: URL,
        params: XiangSeRequestParams
    ) -> [(title: String, url: URL, sort: Int?)] {
        var entries: [(title: String, url: URL, sort: Int?)] = []
        for node in nodes {
            let chapTitle = HTMLMiniParser.queryStrings(
                root: node,
                rule: source.tocRule.nameSelector.isEmpty ? "text" : source.tocRule.nameSelector,
                baseURL: pageURL.absoluteString,
                params: params
            ).first ?? node.allText
            let chapHref = HTMLMiniParser.queryStrings(
                root: node,
                rule: source.tocRule.urlSelector.isEmpty ? "href" : source.tocRule.urlSelector,
                baseURL: pageURL.absoluteString,
                params: params
            ).first ?? node.get(attr: "href")
            guard let chapHref, let chapURL = resolveURL(chapHref, relativeTo: pageURL.absoluteString) else {
                continue
            }
            if isBookInfoLink(chapURL) { continue }
            let cleanedTitle = chapTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let sort = Int(node.parent?.get(attr: "data-num") ?? "")
            entries.append((cleanedTitle.isEmpty ? "章节" : cleanedTitle, chapURL, sort))
        }
        return entries
    }

    /// 站点目录可能按更新倒序（最新章在前、第1章在后）。
    /// 开头不是第1章而末尾是第1章时，整份翻回正序，保证 remoteIndex 0 是第一章。
    private func normalizeAscending(_ entries: [(title: String, url: URL)]) -> [(title: String, url: URL)] {
        guard entries.count >= 2 else { return entries }
        let firstIsOpening = RemoteChapterList.looksLikeOpening(entries[0].title)
        let lastIsOpening = RemoteChapterList.looksLikeOpening(entries[entries.count - 1].title)
        if !firstIsOpening, lastIsOpening {
            return entries.reversed()
        }
        return entries
    }

    /// 最新章节横幅通常只有几条，紧跟着才是从第1章排到接近最新章的正文目录。
    private func openingChapterOrder(_ entries: [(title: String, url: URL)]) -> [(title: String, url: URL)] {
        guard let index = entries.firstIndex(where: { isOpeningChapter($0.title) }), index <= 40 else {
            return entries
        }
        if index == 0 {
            return dedupeChapters(entries)
        }
        let prefix = entries[..<index]
        var result = dedupeChapters(Array(entries[index...]))
        var seen = Set(result.map { $0.url.absoluteString })
        for item in prefix.reversed() where seen.insert(item.url.absoluteString).inserted {
            result.append(item)
        }
        return result
    }

    private func dedupeChapters(_ entries: [(title: String, url: URL)]) -> [(title: String, url: URL)] {
        var seen = Set<String>()
        var result: [(title: String, url: URL)] = []
        for entry in entries where seen.insert(entry.url.absoluteString).inserted {
            result.append(entry)
        }
        return result
    }

    /// 去掉空白和「1.」这类序号后，只认第1章、第一章、第一回、序章、楔子。
    private func isOpeningChapter(_ title: String) -> Bool {
        let compact = title.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        var text = String(String.UnicodeScalarView(compact))
        if let range = text.range(of: #"^\d+[\.、]"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.range(
            of: #"^(序章|楔子|前言|引子|第[0０]*[1１一][章节回节])"#,
            options: .regularExpression
        ) != nil
    }

    /// 目录页里指回书籍详情的链接不是章节。
    private func isBookInfoLink(_ url: URL) -> Bool {
        url.path.range(of: #"/book/\d+\.htm$"#, options: .regularExpression) != nil
    }

    private func chapterRawText(from root: HTMLNode, pageURL: URL?) -> String {
        let rule = source.contentRule.contentSelector
        if rule.contains("txtnav"),
           let nav = HTMLMiniParser.queryNodes(root: root, rule: ".txtnav").first {
            return readableText(nav)
        }
        let selector = rule.isEmpty ? "//div[@id='content']/text()" : rule
        let page = pageURL?.absoluteString ?? ""
        let query = bookQuery(bookID: page, detailURL: page, pageURL: page)
        return HTMLMiniParser.queryStrings(
            root: root,
            rule: selector,
            baseURL: page,
            params: requestParams(result: page, queryInfo: query)
        ).joined(separator: "\n\n")
    }

    /// 正文容器里的标题、作者栏和右侧广告不算正文。
    private func readableText(_ node: HTMLNode) -> String {
        var lines: [String] = []
        func walk(_ current: HTMLNode) {
            if current.tag == "h1" || current.tag == "script" || current.tag == "style" { return }
            let className = current.attributes["class"] ?? ""
            let elementID = current.attributes["id"] ?? ""
            if className.contains("txtinfo") || elementID == "txtright" || className.contains("contentadv")
                || className.contains("bottom-ad") || className.contains("page1") {
                return
            }
            if current.tag == "br" {
                lines.append("")
                return
            }
            if current.tag == "#text" {
                let text = current.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { lines.append(text) }
                return
            }
            for child in current.children {
                walk(child)
            }
        }
        walk(node)
        return lines.filter { line in
            let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return true }
            if text.count <= 40, text.contains("69书吧") || text.contains("69shuba.com") {
                return false
            }
            return true
        }.joined(separator: "\n")
    }

    private func applyReplaceRules(_ text: String) -> String {
        var rawContent = text
        // 多规则串联：replaceRules 为数组，逐条按 pattern##replacement（缺省 replacement 即删除匹配）应用。
        for replaceRule in source.contentRule.replaceRules {
            let parts = replaceRule.components(separatedBy: "##").filter { !$0.isEmpty }
            guard let pattern = parts.first else { continue }
            let repl = parts.count > 1 ? parts[1] : ""
            if let regex = try? NSRegularExpression(pattern: pattern) {
                rawContent = regex.stringByReplacingMatches(
                    in: rawContent,
                    range: NSRange(location: 0, length: (rawContent as NSString).length),
                    withTemplate: repl
                )
            }
        }
        // 按行过滤：删掉清洗后变空的广告行/水印行，并折叠多余空行为单空行。
        var kept: [String] = []
        for line in rawContent.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if kept.last?.isEmpty == false { kept.append("") }
            } else {
                kept.append(trimmed)
            }
        }
        return kept.joined(separator: "\n")
    }

    // MARK: - 解析搜索结果

    private struct FieldSelectors {
        var list: String
        var name: String
        var author: String
        var detail: String
        var summary: String
        var cover: String
        var lastChapter: String
        var category: String
        var status: String
    }

    private func searchFieldSelectors() -> FieldSelectors {
        FieldSelectors(
            list: source.searchRule.listSelector,
            name: source.searchRule.nameSelector,
            author: source.searchRule.authorSelector,
            detail: source.searchRule.detailURLSelector,
            summary: source.searchRule.summarySelector,
            cover: source.searchRule.coverSelector,
            lastChapter: source.searchRule.lastChapterSelector,
            category: source.searchRule.categorySelector,
            status: source.searchRule.statusSelector
        )
    }

    private func exploreFieldSelectors(channel: ExploreChannel? = nil) -> FieldSelectors {
        func pick(_ channelValue: String, _ explore: String, _ search: String) -> String {
            if !channelValue.isEmpty { return channelValue }
            return explore.isEmpty ? search : explore
        }
        return FieldSelectors(
            list: pick(channel?.listSelector ?? "", source.exploreRule.listSelector, source.searchRule.listSelector),
            name: pick(channel?.nameSelector ?? "", source.exploreRule.nameSelector, source.searchRule.nameSelector),
            author: pick(channel?.authorSelector ?? "", source.exploreRule.authorSelector, source.searchRule.authorSelector),
            detail: pick(channel?.detailURLSelector ?? "", source.exploreRule.detailURLSelector, source.searchRule.detailURLSelector),
            summary: pick(channel?.summarySelector ?? "", source.exploreRule.summarySelector, source.searchRule.summarySelector),
            cover: pick(channel?.coverSelector ?? "", source.exploreRule.coverSelector, source.searchRule.coverSelector),
            lastChapter: source.searchRule.lastChapterSelector,
            category: pick(channel?.categorySelector ?? "", source.exploreRule.categorySelector, source.searchRule.categorySelector),
            status: pick(channel?.statusSelector ?? "", source.exploreRule.statusSelector, source.searchRule.statusSelector)
        )
    }

    private func parseHTMLBooks(_ html: String, baseURL: URL, selectors: FieldSelectors) -> [CatalogBook] {
        let root = HTMLMiniParser.parse(html)
        let listRule = selectors.list.isEmpty ? "//ul[@id='result']/li" : selectors.list
        let nodes = HTMLMiniParser.queryNodes(root: root, rule: listRule)

        var books: [CatalogBook] = []
        var seen = Set<String>()
        for node in nodes {
            let title = HTMLMiniParser.queryStrings(
                root: node,
                rule: selectors.name.isEmpty ? "//a/text()" : selectors.name
            ).first ?? ""

            let author = HTMLMiniParser.queryStrings(
                root: node,
                rule: selectors.author.isEmpty ? "//span[@class='author']/text()" : selectors.author
            ).first ?? ""

            let summary = HTMLMiniParser.queryStrings(
                root: node,
                rule: selectors.summary.isEmpty ? "//p[@class='desc']/text()" : selectors.summary
            ).first ?? ""

            let queriedHref = HTMLMiniParser.queryStrings(
                root: node,
                rule: selectors.detail.isEmpty ? "//a/@href" : selectors.detail
            ).first
            let detailHref = node.nearestHref(preferred: queriedHref) ?? ""

            let resolvedForCover = resolveURL(detailHref, relativeTo: baseURL.absoluteString)
            let coverURL = extractCoverURL(
                from: node,
                selector: selectors.cover,
                baseURL: baseURL,
                bookURL: resolvedForCover
            )
            let latestChapter = selectors.lastChapter.isEmpty
                ? ""
                : (HTMLMiniParser.queryStrings(root: node, rule: selectors.lastChapter).first ?? "")
            let category = selectors.category.isEmpty
                ? ""
                : (HTMLMiniParser.queryStrings(root: node, rule: selectors.category).first ?? "")
            let status = selectors.status.isEmpty
                ? ""
                : (HTMLMiniParser.queryStrings(root: node, rule: selectors.status).first ?? "")

            guard !title.isEmpty, let resolvedDetailURL = resolveURL(detailHref, relativeTo: baseURL.absoluteString) else {
                continue
            }
            let bookKey = resolvedDetailURL.absoluteString
            if !seen.insert(bookKey).inserted {
                // 同一本书可能先出现在无图文字行，后出现在带封面的书卡。后到的封面要补上。
                if let index = books.firstIndex(where: { $0.id == bookKey }),
                   books[index].coverURL.isEmpty,
                   !coverURL.isEmpty {
                    books[index].coverURL = coverURL
                }
                continue
            }

            let meta = BookMetadataCleaner.clean(category: category, status: status)
            books.append(CatalogBook(
                id: bookKey,
                title: title,
                author: author,
                summary: summary,
                category: meta.category,
                status: meta.status,
                coverURL: coverURL,
                latestChapter: LatestChapterLabel.clean(latestChapter)
            ))
        }

        let pageCovers = pageCoverIndex(root: root, baseURL: baseURL)
        for index in books.indices where books[index].coverURL.isEmpty {
            if let cover = pageCovers[books[index].id], !cover.isEmpty {
                books[index].coverURL = cover
            }
        }
        return books
    }

    /// 列表行经常只有书名。同一页其它书卡如果指向同一地址，就把那张封面补给这本书。
    private func pageCoverIndex(root: HTMLNode, baseURL: URL) -> [String: String] {
        var covers: [String: String] = [:]
        for anchor in HTMLMiniParser.queryNodes(root: root, rule: "//a") {
            guard let href = anchor.get(attr: "href"),
                  let url = resolveURL(href, relativeTo: baseURL.absoluteString) else { continue }
            let key = url.absoluteString
            if covers[key] != nil { continue }
            let cover = extractCoverURL(from: anchor, selector: "", baseURL: baseURL, bookURL: url)
            if !cover.isEmpty {
                covers[key] = cover
            }
        }
        return covers
    }

    /// 提取列表项封面图：优先使用书源规则，其次兼容图片懒加载属性、srcset 和背景图，并过滤站点的无封面占位图。
    private func extractCoverURL(from node: HTMLNode, selector: String, baseURL: URL, bookURL: URL? = nil) -> String {
        if let cover = coverCandidates(in: node, selector: selector, baseURL: baseURL, bookURL: bookURL) {
            return cover
        }
        // 书名链接本身没有图时，只向上找仍然只包含这一本书的卡片，避免把旁边那本的封面安过来。
        var current = node.parent
        var depth = 0
        while let parent = current, depth < 5 {
            if bookLinkCount(in: parent) > 3 { break }
            if let bookURL, !containerMentions(parent, bookURL: bookURL, baseURL: baseURL) {
                current = parent.parent
                depth += 1
                continue
            }
            if let cover = coverCandidates(in: parent, selector: "", baseURL: baseURL, bookURL: bookURL) {
                return cover
            }
            current = parent.parent
            depth += 1
        }
        return ""
    }

    private func coverCandidates(in node: HTMLNode, selector: String, baseURL: URL, bookURL: URL?) -> String? {
        if !selector.isEmpty {
            for raw in HTMLMiniParser.queryStrings(root: node, rule: selector) {
                let piece = firstImageCandidate(raw)
                if let valid = validatedCoverURL(piece, relativeTo: baseURL) {
                    return valid
                }
            }
        }
        let imageAttributes = ["data-original", "data-src", "data-lazy", "data-lazy-src", "data-echo", "data-url", "src", "srcset", "data-srcset"]
        for image in HTMLMiniParser.queryNodes(root: node, rule: "//img") {
            if let bookURL, !imageBelongs(image, bookURL: bookURL, baseURL: baseURL, container: node) {
                continue
            }
            for attribute in imageAttributes {
                guard let raw = image.get(attr: attribute) else { continue }
                let piece = firstImageCandidate(raw)
                if let valid = validatedCoverURL(piece, relativeTo: baseURL) {
                    return valid
                }
            }
        }
        if bookURL == nil || linksAllSameBook(node, bookURL: bookURL, baseURL: baseURL) {
            for raw in backgroundImageURLs(in: node) {
                let piece = firstImageCandidate(raw)
                if let valid = validatedCoverURL(piece, relativeTo: baseURL) {
                    return valid
                }
            }
        }
        return nil
    }

    /// 图片包在链接里时，链接必须指向这本书。图片不在链接里时，容器里的链接都得属于这本书。
    private func imageBelongs(_ image: HTMLNode, bookURL: URL, baseURL: URL, container: HTMLNode) -> Bool {
        var current = image.parent
        while let node = current {
            if node.tag == "a", let href = node.get(attr: "href"),
               let url = resolveURL(href, relativeTo: baseURL.absoluteString) {
                return sameBook(url, bookURL)
            }
            if node === container { break }
            current = node.parent
        }
        return linksAllSameBook(container, bookURL: bookURL, baseURL: baseURL)
    }

    private func containerMentions(_ node: HTMLNode, bookURL: URL, baseURL: URL) -> Bool {
        for anchor in HTMLMiniParser.queryNodes(root: node, rule: "//a") {
            guard let href = anchor.get(attr: "href"),
                  let url = resolveURL(href, relativeTo: baseURL.absoluteString) else { continue }
            if sameBook(url, bookURL) { return true }
        }
        if node.tag == "a", let href = node.get(attr: "href"),
           let url = resolveURL(href, relativeTo: baseURL.absoluteString) {
            return sameBook(url, bookURL)
        }
        return false
    }

    private func linksAllSameBook(_ node: HTMLNode, bookURL: URL?, baseURL: URL) -> Bool {
        guard let bookURL else { return true }
        var sawBook = false
        var anchors = HTMLMiniParser.queryNodes(root: node, rule: "//a")
        if node.tag == "a" { anchors.insert(node, at: 0) }
        for anchor in anchors {
            guard let href = anchor.get(attr: "href"), !href.isEmpty, !href.hasPrefix("javascript:") else { continue }
            guard let url = resolveURL(href, relativeTo: baseURL.absoluteString) else { continue }
            if sameBook(url, bookURL) {
                sawBook = true
            } else {
                return false
            }
        }
        return sawBook
    }

    /// 章节地址通常落在书籍地址下面。`/book/12` 不能算成 `/book/1` 的同一本书。
    private func sameBook(_ url: URL, _ bookURL: URL) -> Bool {
        if url.absoluteString == bookURL.absoluteString { return true }
        guard url.host == bookURL.host else { return false }
        let bookPath = bookURL.path.hasSuffix("/") ? bookURL.path : bookURL.path + "/"
        guard bookPath.count > 1 else { return false }
        return url.path.hasPrefix(bookPath)
    }

    private func firstImageCandidate(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains(",") || trimmed.contains(" ") else { return trimmed }
        let first = trimmed.split(separator: ",").first.map(String.init) ?? trimmed
        return first.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? first
    }

    private func backgroundImageURLs(in node: HTMLNode) -> [String] {
        var urls: [String] = []
        var pending = [node]
        while let current = pending.popLast() {
            if let style = current.get(attr: "style"),
               let regex = Self.backgroundURLRegex {
                let ns = style as NSString
                let matches = regex.matches(in: style, range: NSRange(location: 0, length: ns.length))
                for match in matches where match.numberOfRanges > 1 {
                    urls.append(ns.substring(with: match.range(at: 1)))
                }
            }
            pending.append(contentsOf: current.children)
        }
        return urls
    }

    private func bookLinkCount(in node: HTMLNode) -> Int {
        var count = 0
        var pending = [node]
        while let current = pending.popLast() {
            if current.tag == "a", let href = current.get(attr: "href"), !href.isEmpty, !href.hasPrefix("javascript:") {
                count += 1
                if count > 3 { return count }
            }
            pending.append(contentsOf: current.children)
        }
        return count
    }

    private static let backgroundURLRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: #"url\(\s*['"]?([^'")]+)['"]?\s*\)"#, options: .caseInsensitive)
    }()

    private func jsonCover(_ json: Any, baseURL: URL) -> String? {
        guard let dict = json as? [String: Any] else { return nil }
        let keys = ["cover", "coverUrl", "coverURL", "img", "coverImage", "image"]
        for key in keys {
            if let raw = dict[key] as? String, let valid = validatedCoverURL(raw, relativeTo: baseURL) {
                return valid
            }
        }
        if let data = dict["data"] as? [String: Any] {
            return jsonCover(data, baseURL: baseURL)
        }
        return nil
    }

    /// 提取详情页封面图：优先使用 infoCoverSelector，其次尝试 OpenGraph og:image 与常见封面容器。
    private func extractDetailCoverURL(from root: HTMLNode, baseURL: URL, title: String = "") -> String {
        var candidates: [String] = []
        if !source.tocRule.infoCoverSelector.isEmpty {
            candidates.append(contentsOf: HTMLMiniParser.queryStrings(root: root, rule: source.tocRule.infoCoverSelector))
        }
        let detailFallbackRules = [
            "//meta[@property='og:image']/@content",
            "//div[@id='fmimg']//img/@data-original",
            "//div[@id='fmimg']//img/@data-src",
            "//div[@id='fmimg']//img/@src",
            "//div[@class='bookimg']//img/@data-original",
            "//div[@class='bookimg']//img/@data-src",
            "//div[@class='bookimg']//img/@src",
            "//div[@class='booknav2']//img/@src",
            "//div[@class='cover']//img/@data-original",
            "//div[@class='cover']//img/@data-src",
            "//div[@class='cover']//img/@src",
            "//div[@class='pic']//img/@data-original",
            "//div[@class='pic']//img/@data-src",
            "//div[@class='pic']//img/@src",
            "//div[contains(@class,'book-cover')]//img/@data-src",
            "//div[contains(@class,'book-cover')]//img/@src",
            "//div[@id='bookimg']//img/@src"
        ]
        for rule in detailFallbackRules {
            candidates.append(contentsOf: HTMLMiniParser.queryStrings(root: root, rule: rule))
        }
        for raw in candidates {
            if let valid = validatedCoverURL(firstImageCandidate(raw), relativeTo: baseURL) {
                return valid
            }
        }
        let needle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return "" }
        for image in HTMLMiniParser.queryNodes(root: root, rule: "//img") {
            let alt = image.get(attr: "alt") ?? ""
            guard !alt.isEmpty, alt.contains(needle) || needle.contains(alt) else { continue }
            for attribute in ["data-original", "data-src", "src"] {
                guard let raw = image.get(attr: attribute),
                      let valid = validatedCoverURL(firstImageCandidate(raw), relativeTo: baseURL) else { continue }
                return valid
            }
        }
        return ""
    }

    private func validatedCoverURL(_ raw: String, relativeTo baseURL: URL) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !Self.isPlaceholderCover(trimmed) else { return nil }
        guard let resolved = resolveURL(trimmed, relativeTo: baseURL.absoluteString) else { return nil }
        let abs = resolved.absoluteString
        guard !Self.isPlaceholderCover(abs) else { return nil }
        return abs
    }

    nonisolated static func isPlaceholderCover(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("about:") {
            return true
        }
        let placeholders = [
            "nocover", "no-cover", "no_cover", "noimg", "no-img", "no_img",
            "nopic", "no-pic", "no_pic", "default.jpg", "default.png",
            "default_cover", "default-cover", "defaultcover", "none.gif",
            "blank.gif", "loading.gif", "lazy.gif", "/s.gif", "zanwu",
            "/style/logo", "logo.png", "logo.jpg"
        ]
        for token in placeholders where lower.contains(token) {
            return true
        }
        return false
    }

    private func tryParseJSONSearchResults(_ text: String, selectors: FieldSelectors? = nil) -> [CatalogBook]? {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }

        let sel = selectors ?? searchFieldSelectors()
        var listAny: [Any]?
        // 优先按配置的 listSelector（如 $.data.list）导航到数组。
        let listSel = sel.list.trimmingCharacters(in: .whitespacesAndNewlines)
        if listSel.hasPrefix("$") || listSel.hasPrefix(".") {
            listAny = navigateJSON(json, path: listSel) as? [Any]
        }
        if listAny == nil {
            if let array = json as? [Any] {
                listAny = array
            } else if let dict = json as? [String: Any] {
                let keys = ["books", "list", "data", "results", "items"]
                for key in keys {
                    if let sub = dict[key] as? [Any] {
                        listAny = sub
                        break
                    }
                }
            }
        }

        guard let listArray = listAny, !listArray.isEmpty else { return nil }

        var books: [CatalogBook] = []
        for itemAny in listArray {
            guard let item = itemAny as? [String: Any] else { continue }
            let id = jsonString(in: item, selector: sel.detail, fallbackKeys: ["id", "bookId", "book_id", "articleid", "url"]) ?? UUID().uuidString
            let title = jsonString(in: item, selector: sel.name, fallbackKeys: ["title", "name", "bookName", "book_name"]) ?? "未命名"
            let author = jsonString(in: item, selector: sel.author, fallbackKeys: ["author", "writer", "authorName"]) ?? ""
            let summary = jsonString(in: item, selector: sel.summary, fallbackKeys: ["summary", "desc", "intro", "description"]) ?? ""
            let rawCover = jsonString(in: item, selector: sel.cover, fallbackKeys: ["cover", "coverUrl", "coverURL", "img", "coverImage", "image"]) ?? ""
            let cover = Self.isPlaceholderCover(rawCover) ? "" : (resolveURL(rawCover, relativeTo: source.sourceURL)?.absoluteString ?? rawCover)
            let category = jsonString(in: item, selector: sel.category, fallbackKeys: ["category", "cat", "kind", "sort"]) ?? ""
            let status = jsonString(in: item, selector: sel.status, fallbackKeys: ["status", "state", "fullflag"]) ?? ""
            let latest = jsonString(in: item, selector: sel.lastChapter, fallbackKeys: ["lastChapter", "latestChapter", "newChapter", "last_chapter"]) ?? ""

            let meta = BookMetadataCleaner.clean(category: category, status: status)
            books.append(CatalogBook(
                id: id,
                title: title,
                author: author,
                summary: summary,
                category: meta.category,
                status: meta.status,
                coverURL: cover,
                latestChapter: LatestChapterLabel.clean(latest)
            ))
        }

        return books.isEmpty ? nil : books
    }
}

/// 异步并发闸门，限制整本下载的并发请求数并避免阻塞协作线程池。
private actor ChapterDownloadGate {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        self.available = max(1, limit)
    }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume()
        } else {
            available += 1
        }
    }
}

/// 并发整本下载时线程安全地累计字节数，超过 40MB 上限即抛错。
private actor ByteCounter {
    private var total = 0

    func add(_ bytes: Int) throws {
        total += bytes
        if total > BookStorage.byteLimit {
            throw ImportError.tooLarge
        }
    }
}
