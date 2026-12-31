import CryptoKit
import Foundation
import SwiftData

nonisolated enum ImportError: LocalizedError {
    case unreadableEncoding
    case empty
    case tooLarge
    case fontUnreadable

    var errorDescription: String? {
        switch self {
        case .unreadableEncoding: "无法识别文本编码"
        case .empty: "文件是空的"
        case .tooLarge: "文件超过 40MB"
        case .fontUnreadable: "无法读取字体文件"
        }
    }
}

struct ImportedBook {
    var book: BookRecord
    var isNew: Bool
}

enum BookMetadata {
    static func author(in text: String) -> String {
        let ns = text as NSString
        var location = 0
        var lines = 0
        while location < ns.length && lines < 30 {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("作者") {
                let rest = line.dropFirst(2)
                let pieces = rest.split(whereSeparator: { $0 == ":" || $0 == "：" })
                let name = pieces.last.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                if !name.isEmpty, name.count <= 20 {
                    return name
                }
            }
            lines += 1
            let next = NSMaxRange(lineRange)
            if next <= location { break }
            location = next
        }
        return ""
    }

    static func title(from filename: String) -> String {
        let base = (filename as NSString).deletingPathExtension
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名" : trimmed
    }

    static func coverHue(for title: String) -> Double {
        var hash = 0
        for unit in title.utf8 {
            hash = (hash &* 31 &+ Int(unit)) % 360
        }
        return Double(abs(hash) % 360) / 360.0
    }
}

enum BookStorage {
    nonisolated static let byteLimit = 40 * 1024 * 1024

    nonisolated static var supportRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DouDouReader", isDirectory: true)
    }

    nonisolated static var booksDirectory: URL { directory("Books") }
    nonisolated static var coversDirectory: URL { directory("Covers") }
    static var fontsDirectory: URL { directory("Fonts") }

    nonisolated static func fileURL(_ fileName: String) -> URL {
        booksDirectory.appendingPathComponent(fileName)
    }

    nonisolated static func coverFileURL(_ fileName: String) -> URL {
        let stem = (fileName as NSString).deletingPathExtension
        return coversDirectory.appendingPathComponent("\(stem).cover")
    }

    nonisolated static func writeCover(_ data: Data, for fileName: String) {
        guard !fileName.isEmpty, !data.isEmpty else { return }
        try? data.write(to: coverFileURL(fileName), options: .atomic)
    }

    nonisolated static func readCover(fileName: String) -> Data? {
        guard !fileName.isEmpty else { return nil }
        return try? Data(contentsOf: coverFileURL(fileName))
    }

    nonisolated static func hasCover(fileName: String) -> Bool {
        guard !fileName.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: coverFileURL(fileName).path)
    }

    static func write(_ text: String) throws -> String {
        let fileName = UUID().uuidString + ".txt"
        try Data(text.utf8).write(to: fileURL(fileName), options: .atomic)
        return fileName
    }

    nonisolated static func read(fileName: String) throws -> String {
        let data = try Data(contentsOf: fileURL(fileName))
        guard let text = TextDecoding.decode(data) else { throw ImportError.unreadableEncoding }
        return TextDecoding.normalize(text)
    }

    static func overwrite(fileName: String, text: String) throws {
        guard text.utf8.count <= byteLimit else { throw ImportError.tooLarge }
        try Data(text.utf8).write(to: fileURL(fileName), options: .atomic)
    }

    static func delete(fileName: String) {
        try? FileManager.default.removeItem(at: fileURL(fileName))
        try? FileManager.default.removeItem(at: coverFileURL(fileName))
        StoredChapters.delete(fileName: fileName)
    }

    nonisolated private static func directory(_ name: String) -> URL {
        let url = supportRoot.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// 书架上认作同一本书：书名相同，作者都有时也要相同。缺作者时只看书名。
nonisolated enum BookIdentity {
    static func normalize(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: "《", with: "")
        text = text.replacingOccurrences(of: "》", with: "")
        let parts = text.split { $0.isWhitespace }.map(String.init)
        return parts.joined().folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "zh_Hans"))
    }

    static func same(title: String, author: String, otherTitle: String, otherAuthor: String) -> Bool {
        let left = normalize(title)
        let right = normalize(otherTitle)
        guard !left.isEmpty, left == right else { return false }
        let leftAuthor = normalize(author)
        let rightAuthor = normalize(otherAuthor)
        if leftAuthor.isEmpty || rightAuthor.isEmpty { return true }
        return leftAuthor == rightAuthor
    }

    /// 换源时认同一本书：书名完全一致，或较短书名至少两个字且被另一方包含。作者规则与 `same` 相同。
    static func sameForSwitch(title: String, author: String, otherTitle: String, otherAuthor: String) -> Bool {
        if same(title: title, author: author, otherTitle: otherTitle, otherAuthor: otherAuthor) { return true }
        let left = normalize(title)
        let right = normalize(otherTitle)
        guard left.count >= 2, right.count >= 2 else { return false }
        guard left.contains(right) || right.contains(left) else { return false }
        let leftAuthor = normalize(author)
        let rightAuthor = normalize(otherAuthor)
        if leftAuthor.isEmpty || rightAuthor.isEmpty { return true }
        return leftAuthor == rightAuthor
    }
}

/// 在线书已下载的章节。按目录下标保存，中间可以有空档。
nonisolated struct StoredChapter: Codable, Equatable, Sendable {
    var index: Int
    var title: String
    var body: String
}

/// 索引里的一行：只存元数据，正文单独落在 bodies 目录里，按正文内容寻址。
nonisolated struct StoredChapterIndexEntry: Codable, Equatable, Sendable {
    var i: Int
    var t: String
    var b: String
}

nonisolated enum StoredChapters {
    static func block(title: String, body: String) -> String {
        let cleaned = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(title)\n\(cleaned)\n"
    }

    static func assemble(_ items: [StoredChapter]) -> String {
        items.sorted { $0.index < $1.index }.map { block(title: $0.title, body: $0.body) }.joined()
    }

    static func layout(_ items: [StoredChapter]) -> (text: String, slices: [ChapterSlice]) {
        let ordered = items.sorted { $0.index < $1.index }
        var text = ""
        var slices: [ChapterSlice] = []
        for (engineIndex, item) in ordered.enumerated() {
            let piece = block(title: item.title, body: item.body)
            let start = (text as NSString).length
            text += piece
            let titleLength = (item.title as NSString).length
            let end = (text as NSString).length
            slices.append(
                ChapterSlice(
                    index: engineIndex,
                    title: item.title,
                    lineStart: start,
                    bodyStart: min(start + titleLength + 1, end),
                    bodyEnd: end,
                    remoteIndex: item.index
                )
            )
        }
        return (text, slices)
    }

    static func offset(of remoteIndex: Int, in items: [StoredChapter]) -> Int {
        let ordered = items.sorted { $0.index < $1.index }
        var cursor = 0
        for item in ordered {
            if item.index == remoteIndex { return cursor }
            cursor += (block(title: item.title, body: item.body) as NSString).length
        }
        return 0
    }

    /// 读回全部已下载章节（含正文）。优先新格式（index.jsonl + bodies/），
    /// 没有则读旧的整份 chapters.json 并在首次读取时一次性迁移成新格式。
    static func load(fileName: String) -> [StoredChapter] {
        let index = loadIndex(fileName: fileName)
        guard !index.isEmpty else { return [] }
        return readBodies(fileName: fileName, entries: Array(index.values)).sorted { $0.index < $1.index }
    }

    /// 仅解析章节索引（不读取正文 `.body` 文件）。若尚无新格式但存在旧 `chapters.json`，先做一次迁移。
    static func loadIndex(fileName: String) -> [Int: StoredChapterIndexEntry] {
        if !persistedIndexExists(fileName: fileName),
           let legacy = loadLegacyJSON(fileName), !legacy.isEmpty {
            try? save(fileName: fileName, chapters: legacy)
        }
        return parseIndex(fileName)
    }

    /// 窗口懒加载：只读取 `[targetIndex - radius, targetIndex + radius]` 区间内的正文文件；
    /// 若该区间为空，则退回读取离 `targetIndex` 最近的 1~3 章。
    static func loadWindow(fileName: String, around targetIndex: Int, radius: Int = 8) -> [StoredChapter] {
        let index = loadIndex(fileName: fileName)
        guard !index.isEmpty else { return [] }
        let safeRadius = max(0, radius)
        let lower = targetIndex - safeRadius
        let upper = targetIndex + safeRadius
        var selected = index.values.filter { $0.i >= lower && $0.i <= upper }
        if selected.isEmpty {
            selected = Array(
                index.values
                    .sorted { abs($0.i - targetIndex) < abs($1.i - targetIndex) }
                    .prefix(3)
            )
        }
        return readBodies(fileName: fileName, entries: selected).sorted { $0.index < $1.index }
    }

    /// O(1) 读取单章正文。
    static func loadSingle(fileName: String, index: Int) -> StoredChapter? {
        let map = loadIndex(fileName: fileName)
        guard let entry = map[index] else { return nil }
        return readBody(fileName: fileName, entry: entry)
    }

    /// 整份重写索引并补齐正文文件。只在换源 remap、首次迁移、建书时调用，
    /// 逐章下载不走这里。
    static func save(fileName: String, chapters: [StoredChapter]) throws {
        let dir = try makeChapDir(fileName)
        let bodiesDir = dir.appendingPathComponent("bodies", isDirectory: true)
        try FileManager.default.createDirectory(at: bodiesDir, withIntermediateDirectories: true)
        var lines = ""
        for item in chapters.sorted(by: { $0.index < $1.index }) {
            let bodyID = bodyID(for: item.body)
            let bodyURL = bodiesDir.appendingPathComponent("\(bodyID).body")
            if !FileManager.default.fileExists(atPath: bodyURL.path) {
                try Data(item.body.utf8).write(to: bodyURL, options: .atomic)
            }
            let entry = StoredChapterIndexEntry(i: item.index, t: item.title, b: bodyID)
            if let line = Self.line(entry) { lines += line }
        }
        try Data(lines.utf8).write(to: dir.appendingPathComponent("index.jsonl"), options: .atomic)
    }

    /// 只写这一章：正文文件 + 追加一行索引。逐章下载/整本缓存走这里。
    static func upsert(fileName: String, index: Int, title: String, body: String) throws {
        let dir = try makeChapDir(fileName)
        let bodiesDir = dir.appendingPathComponent("bodies", isDirectory: true)
        try FileManager.default.createDirectory(at: bodiesDir, withIntermediateDirectories: true)
        let bodyID = bodyID(for: body)
        try Data(body.utf8).write(to: bodiesDir.appendingPathComponent("\(bodyID).body"), options: .atomic)
        let entry = StoredChapterIndexEntry(i: index, t: title, b: bodyID)
        guard let line = Self.line(entry) else { return }
        let indexURL = dir.appendingPathComponent("index.jsonl")
        if FileManager.default.fileExists(atPath: indexURL.path),
           let handle = try? FileHandle(forWritingTo: indexURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            if let data = line.data(using: .utf8) { try handle.write(contentsOf: data) }
        } else {
            try Data(line.utf8).write(to: indexURL, options: .atomic)
        }
    }

    static func delete(fileName: String) {
        try? FileManager.default.removeItem(at: chapDir(fileName))
        try? FileManager.default.removeItem(at: legacySidecarURL(fileName))
    }

    /// 新格式索引是否已经落盘（用于判断这次打开是否属于旧格式首次迁移）。
    static func persistedIndexExists(fileName: String) -> Bool {
        FileManager.default.fileExists(atPath: chapDir(fileName).appendingPathComponent("index.jsonl").path)
    }

    /// 缓存目录是否存在且非空（有 index.jsonl）。
    nonisolated static func hasCache(fileName: String) -> Bool {
        persistedIndexExists(fileName: fileName)
    }

    /// 整个缓存目录的字节数（index.jsonl + bodies/），用于全局缓存管理的占用统计。
    nonisolated static func cacheSize(fileName: String) -> Int64 {
        let dir = chapDir(fileName)
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let item as URL in enumerator {
            let values = try? item.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    /// 旧书只有连续的前几章正文，没有分章记录。按拆出来的章节当成 0、1、2… 记下。
    static func migrated(from text: String, fallbackTitle: String) -> [StoredChapter] {
        let slices = ChapterSplitter.split(text, fallbackTitle: fallbackTitle)
        return slices.map { slice in
            let body = ChapterSplitter.substring(text, start: slice.bodyStart, end: slice.bodyEnd)
            return StoredChapter(index: slice.index, title: slice.title, body: body)
        }
    }

    /// 换书源后目录下标会变。能对上标题的正文留在新目录里，对不上的丢掉。
    static func remap(_ items: [StoredChapter], onto chapters: [RemoteChapterRef]) -> [StoredChapter] {
        var used = Set<Int>()
        var result: [StoredChapter] = []
        for item in items {
            let key = BookIdentity.normalize(item.title)
            guard !key.isEmpty else { continue }
            guard let index = chapters.indices.first(where: { candidate in
                !used.contains(candidate) && BookIdentity.normalize(chapters[candidate].title) == key
            }) else { continue }
            used.insert(index)
            result.append(StoredChapter(index: index, title: chapters[index].title, body: item.body))
        }
        return result.sorted { $0.index < $1.index }
    }

    // MARK: - 内部：磁盘布局

    /// 正文按内容寻址：同一章重下、换源后标题变了但正文没变，正文文件都能复用。
    private static func bodyID(for body: String) -> String {
        BookLibrary.hash(body)
    }

    private static func line(_ entry: StoredChapterIndexEntry) -> String? {
        guard let data = try? JSONEncoder().encode(entry),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text + "\n"
    }

    private static func chapDir(_ fileName: String) -> URL {
        let stem = (fileName as NSString).deletingPathExtension
        return BookStorage.booksDirectory.appendingPathComponent("\(stem).chap", isDirectory: true)
    }

    private static func makeChapDir(_ fileName: String) throws -> URL {
        let url = chapDir(fileName)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func legacySidecarURL(_ fileName: String) -> URL {
        BookStorage.fileURL(fileName).appendingPathExtension("chapters.json")
    }

    private static func parseIndex(_ fileName: String) -> [Int: StoredChapterIndexEntry] {
        let indexURL = chapDir(fileName).appendingPathComponent("index.jsonl")
        guard let data = try? Data(contentsOf: indexURL) else { return [:] }
        let text = String(decoding: data, as: UTF8.self)
        // 同一 index 出现多行时，后写的覆盖先写的（重下/追加）。
        var latest: [Int: StoredChapterIndexEntry] = [:]
        for raw in text.split(whereSeparator: { $0.isNewline }) {
            guard !raw.isEmpty,
                  let lineData = String(raw).data(using: .utf8),
                  let entry = try? JSONDecoder().decode(StoredChapterIndexEntry.self, from: lineData) else { continue }
            latest[entry.i] = entry
        }
        return latest
    }

    private static func readBody(fileName: String, entry: StoredChapterIndexEntry) -> StoredChapter? {
        let bodyURL = chapDir(fileName)
            .appendingPathComponent("bodies", isDirectory: true)
            .appendingPathComponent("\(entry.b).body")
        guard let bodyData = try? Data(contentsOf: bodyURL) else { return nil }
        let body = String(decoding: bodyData, as: UTF8.self)
        return StoredChapter(index: entry.i, title: entry.t, body: body)
    }

    private static func readBodies(fileName: String, entries: [StoredChapterIndexEntry]) -> [StoredChapter] {
        entries.compactMap { readBody(fileName: fileName, entry: $0) }
    }

    private static func loadLegacyJSON(_ fileName: String) -> [StoredChapter]? {
        let url = legacySidecarURL(fileName)
        guard let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([StoredChapter].self, from: data) else { return nil }
        return items
    }
}

nonisolated enum RemoteChapterList {
    static func encode(_ chapters: [RemoteChapterRef]) -> String {
        guard let data = try? JSONEncoder().encode(chapters) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func decode(_ raw: String) -> [RemoteChapterRef] {
        guard let data = raw.data(using: .utf8),
              let chapters = try? JSONDecoder().decode([RemoteChapterRef].self, from: data) else {
            return []
        }
        return chapters
    }

    /// 站点目录可能按更新倒序（最新章在前、第1章在后）。
    /// 检测到开头不是第1章、而末尾是第1章时，整份翻回正序，保证下标 0 是第一章。
    static func normalizedAscending(_ chapters: [RemoteChapterRef]) -> [RemoteChapterRef] {
        guard chapters.count >= 2 else { return chapters }
        if !looksLikeOpening(chapters[0].title), looksLikeOpening(chapters[chapters.count - 1].title) {
            return chapters.reversed()
        }
        return chapters
    }

    /// 是否像「第1章 / 第一章 / 序章 / 楔子」这类开头章节。
    static func looksLikeOpening(_ raw: String) -> Bool {
        let compact = raw.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
        var text = String(String.UnicodeScalarView(compact))
        if let range = text.range(of: #"^\d+[\.、]"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        return text.range(
            of: #"^(序章|楔子|前言|引子|第[0０]*[1１一][章节回节])"#,
            options: .regularExpression
        ) != nil
    }

    /// 阅读中刷新目录：旧章节仍停在原来的下标时，直接换成新目录。顺序变了就返回 nil，由调用方重排缓存。
    static func alignedRefresh(old: [RemoteChapterRef], new: [RemoteChapterRef]) -> [RemoteChapterRef]? {
        let previous = normalizedAscending(old)
        let next = normalizedAscending(new)
        guard !next.isEmpty else { return nil }
        guard previous.count <= next.count else { return nil }
        for index in previous.indices {
            let left = previous[index]
            let right = next[index]
            let sameURL = !left.url.isEmpty && left.url == right.url
            let sameTitle = BookIdentity.normalize(left.title) == BookIdentity.normalize(right.title)
            if !sameURL && !sameTitle { return nil }
        }
        return next
    }
}

enum BookLibrary {
    nonisolated static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func importText(
        _ raw: String,
        suggestedTitle: String,
        author: String = "",
        context: ModelContext
    ) throws -> ImportedBook {
        let text = TextDecoding.normalize(raw)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ImportError.empty
        }
        guard text.utf8.count <= BookStorage.byteLimit else { throw ImportError.tooLarge }
        let digest = hash(text)
        if let existing = find(hash: digest, in: context) {
            return ImportedBook(book: existing, isNew: false)
        }
        let fileName = try BookStorage.write(text)
        let trimmed = suggestedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "未命名" : trimmed
        let namedAuthor = author.trimmingCharacters(in: .whitespacesAndNewlines)
        let book = BookRecord(
            title: title,
            author: namedAuthor.isEmpty ? BookMetadata.author(in: text) : namedAuthor,
            fileName: fileName,
            contentHash: digest,
            coverHue: BookMetadata.coverHue(for: title),
            totalUTF16: (text as NSString).length
        )
        context.insert(book)
        try context.save()
        return ImportedBook(book: book, isNew: true)
    }

    static func importFile(url: URL, context: ModelContext) throws -> ImportedBook {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values.fileSize, size > BookStorage.byteLimit {
            throw ImportError.tooLarge
        }
        let data = try Data(contentsOf: url)
        guard data.count <= BookStorage.byteLimit else { throw ImportError.tooLarge }
        if EpubParser.isEpub(data, filename: url.lastPathComponent) {
            let book = try EpubParser.parse(data)
            let trimmed = book.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let suggested = trimmed.isEmpty ? BookMetadata.title(from: url.lastPathComponent) : trimmed
            let imported = try importText(book.text, suggestedTitle: suggested, author: book.author, context: context)
            if let coverData = book.coverData, !coverData.isEmpty {
                BookStorage.writeCover(coverData, for: imported.book.fileName)
                if imported.book.coverURL.isEmpty {
                    imported.book.coverURL = "local://\(imported.book.fileName)"
                    try? context.save()
                }
            }
            return imported
        }
        guard let decoded = TextDecoding.decode(data) else { throw ImportError.unreadableEncoding }
        return try importText(
            decoded,
            suggestedTitle: BookMetadata.title(from: url.lastPathComponent),
            context: context
        )
    }

    static func existingRemote(bookID: String, context: ModelContext) -> BookRecord? {
        let needle = bookID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        let books = (try? context.fetch(FetchDescriptor<BookRecord>())) ?? []
        return books.first { $0.remoteBookID == needle }
    }

    /// 不同书源上的同一本书。只认已经从书源加进书架的。
    static func existingOnline(title: String, author: String, context: ModelContext) -> BookRecord? {
        let books = (try? context.fetch(FetchDescriptor<BookRecord>())) ?? []
        return books
            .filter { !$0.remoteBookID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .filter { BookIdentity.same(title: title, author: author, otherTitle: $0.title, otherAuthor: $0.author) }
            .max { $0.lastReadAt < $1.lastReadAt }
    }

    static func importOnline(
        text raw: String,
        suggestedTitle: String,
        author listedAuthor: String = "",
        remoteBookID: String,
        remoteSourceID: String,
        chapters: [RemoteChapterRef],
        openingBody: String = "",
        coverURL: String = "",
        openingIndex: Int = 0,
        context: ModelContext
    ) throws -> ImportedBook {
        let resolvedCover = coverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = existingRemote(bookID: remoteBookID, context: context) {
            if existing.coverURL.isEmpty && !resolvedCover.isEmpty {
                existing.coverURL = resolvedCover
                try? context.save()
            }
            return ImportedBook(book: existing, isNew: false)
        }
        let text = TextDecoding.normalize(raw)
        let body = openingBody.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = suggestedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "未命名" : trimmed
        let metaAuthor = BookMetadata.author(in: text)
        let author = listedAuthor.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAuthor = author.isEmpty || author == "未知作者" ? metaAuthor : author
        let safeIndex = chapters.indices.contains(openingIndex) ? openingIndex : 0
        if let existing = existingOnline(title: title, author: resolvedAuthor, context: context) {
            try adoptSource(
                existing,
                author: resolvedAuthor,
                coverURL: resolvedCover,
                remoteBookID: remoteBookID,
                remoteSourceID: remoteSourceID,
                chapters: chapters,
                openingBody: body,
                openingIndex: safeIndex > 0 ? safeIndex : nil,
                context: context
            )
            return ImportedBook(book: existing, isNew: false)
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !body.isEmpty else {
            throw ImportError.empty
        }
        let openingTitle = chapters.indices.contains(safeIndex)
            ? chapters[safeIndex].title.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil
        let stored: [StoredChapter]
        let fileText: String
        if !body.isEmpty {
            let chapterTitle = (openingTitle?.isEmpty == false) ? openingTitle! : title
            stored = [StoredChapter(index: safeIndex, title: chapterTitle, body: body)]
            fileText = StoredChapters.assemble(stored)
        } else {
            stored = []
            fileText = text
        }
        let fileName = try BookStorage.write(fileText)
        if !stored.isEmpty {
            try StoredChapters.save(fileName: fileName, chapters: stored)
        }
        let book = BookRecord(
            title: title,
            author: resolvedAuthor,
            fileName: fileName,
            contentHash: hash(fileText),
            coverHue: BookMetadata.coverHue(for: title),
            totalUTF16: (fileText as NSString).length
        )
        book.coverURL = resolvedCover
        book.remoteBookID = remoteBookID
        book.remoteSourceID = remoteSourceID
        book.remoteChapterList = RemoteChapterList.encode(chapters)
        book.loadedChapterCount = stored.isEmpty ? min(1, chapters.count) : stored.count
        if safeIndex > 0, let firstStored = stored.first {
            book.chapterIndex = safeIndex
            book.currentChapterTitle = firstStored.title
            book.utf16Offset = 0
        }
        context.insert(book)
        try context.save()
        return ImportedBook(book: book, isNew: true)
    }

    /// 同一本书换了书源：目录和之后的下载改用这次的书源，对得上标题的正文留下来。
    static func adoptSource(
        _ book: BookRecord,
        author: String,
        coverURL: String = "",
        remoteBookID: String,
        remoteSourceID: String,
        chapters: [RemoteChapterRef],
        openingBody: String,
        openingIndex: Int? = nil,
        context: ModelContext
    ) throws {
        let previousTitle = book.currentChapterTitle
        var items = StoredChapters.load(fileName: book.fileName)
        if items.isEmpty {
            let text = (try? BookStorage.read(fileName: book.fileName)) ?? ""
            items = StoredChapters.migrated(from: text, fallbackTitle: book.title)
        }
        var merged = StoredChapters.remap(items, onto: chapters)
        let body = openingBody.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty, !chapters.isEmpty {
            let index: Int
            if let openingIndex, chapters.indices.contains(openingIndex) {
                index = openingIndex
            } else if let first = chapters.first {
                let key = BookIdentity.normalize(first.title)
                index = chapters.indices.first(where: { BookIdentity.normalize(chapters[$0].title) == key }) ?? 0
            } else {
                index = 0
            }
            if !merged.contains(where: { $0.index == index }) {
                let title = chapters[index].title.trimmingCharacters(in: .whitespacesAndNewlines)
                merged.append(StoredChapter(index: index, title: title.isEmpty ? "章节" : title, body: body))
                merged.sort { $0.index < $1.index }
            }
        }
        let assembled = StoredChapters.assemble(merged)
        guard !assembled.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ImportError.empty }
        try BookStorage.overwrite(fileName: book.fileName, text: assembled)
        try StoredChapters.save(fileName: book.fileName, chapters: merged)
        book.remoteBookID = remoteBookID
        book.remoteSourceID = remoteSourceID
        book.remoteChapterList = RemoteChapterList.encode(chapters)
        book.loadedChapterCount = merged.count
        book.totalUTF16 = (assembled as NSString).length
        book.contentHash = hash(assembled)
        let trimmedCover = coverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCover.isEmpty, book.coverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            book.coverURL = trimmedCover
        }
        let named = author.trimmingCharacters(in: .whitespacesAndNewlines)
        if book.author.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !named.isEmpty, named != "未知作者" {
            book.author = named
        }
        if let openingIndex, merged.contains(where: { $0.index == openingIndex }) {
            book.chapterIndex = openingIndex
            book.currentChapterTitle = chapters.indices.contains(openingIndex) ? chapters[openingIndex].title : previousTitle
            book.utf16Offset = StoredChapters.offset(of: openingIndex, in: merged)
        } else if let match = merged.first(where: { BookIdentity.normalize($0.title) == BookIdentity.normalize(previousTitle) }) {
            book.chapterIndex = match.index
            book.currentChapterTitle = match.title
            book.utf16Offset = StoredChapters.offset(of: match.index, in: merged)
        } else if let first = merged.first {
            book.chapterIndex = first.index
            book.currentChapterTitle = first.title
            book.utf16Offset = StoredChapters.offset(of: first.index, in: merged)
        } else {
            book.chapterIndex = 0
            book.utf16Offset = 0
            book.currentChapterTitle = ""
        }
        book.lastReadAt = Date()
        try context.save()
    }

    /// 书架上已经重复的在线书并成一本，留下最近读过的那本和它当时的书源。
    static func collapseOnlineDuplicates(context: ModelContext) throws {
        let books = ((try? context.fetch(FetchDescriptor<BookRecord>())) ?? [])
            .filter { !$0.remoteBookID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let byTitle = Dictionary(grouping: books) { BookIdentity.normalize($0.title) }
        for (_, sameTitle) in byTitle {
            let authors = Set(sameTitle.map { BookIdentity.normalize($0.author) }.filter { !$0.isEmpty })
            if authors.count <= 1 {
                try keepLatest(sameTitle, context: context)
            } else {
                for author in authors {
                    let group = sameTitle.filter { BookIdentity.normalize($0.author) == author }
                    try keepLatest(group, context: context)
                }
                let unnamed = sameTitle.filter { BookIdentity.normalize($0.author).isEmpty }
                try keepLatest(unnamed, context: context)
            }
        }
    }

    static func delete(_ book: BookRecord, context: ModelContext) throws {
        BookStorage.delete(fileName: book.fileName)
        context.delete(book)
        try context.save()
    }

    private static func keepLatest(_ group: [BookRecord], context: ModelContext) throws {
        guard group.count > 1 else { return }
        let kept = group.max { $0.lastReadAt < $1.lastReadAt }
        if let kept, kept.coverURL.isEmpty,
           let fallbackCover = group.first(where: { !$0.coverURL.isEmpty })?.coverURL {
            kept.coverURL = fallbackCover
        }
        for book in group where book.id != kept?.id {
            try delete(book, context: context)
        }
    }

    private static func find(hash: String, in context: ModelContext) -> BookRecord? {
        let books = (try? context.fetch(FetchDescriptor<BookRecord>())) ?? []
        return books.first { $0.contentHash == hash }
    }
}
