import CoreGraphics
import Darwin
import Foundation
#if os(iOS) || os(visionOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

enum LogicChecks {
    private static var testing = false

    static func exitIfRequested() {
        guard ProcessInfo.processInfo.arguments.contains("-selfTest"), !testing else { return }
        testing = true
        let errors = run()
        if errors.isEmpty {
            print("LOGIC_OK")
            exit(0)
        }
        for error in errors {
            print("LOGIC_FAIL \(error)")
        }
        exit(1)
    }

    static func run() -> [String] {
        var errors: [String] = []
        checkSplitter(&errors)
        checkPaginator(&errors)
        checkProvisionalPaging(&errors)
        checkIncrementalExtension(&errors)
        checkRealisticIncrementalExtension(&errors)
        checkEngine(&errors)
        checkLazyChapter(&errors)
        checkReaderCatalog(&errors)
        checkBookIdentity(&errors)
        checkChapterMatching(&errors)
        checkSparseChapter(&errors)
        checkEncoding(&errors)
        checkAuthor(&errors)
        checkBlockWords(&errors)
        checkSample(&errors)
        checkConversion(&errors)
        checkSources(&errors)
        checkTransportPolicy(&errors)
        checkBookSourceParsing(&errors)
        checkRuleEngineRegression(&errors)
        checkEpub(&errors)
        checkBookSearch(&errors)
        checkSourceSwitchHits(&errors)
        checkLatestChapterLabel(&errors)
        checkUnclosedChapterList(&errors)
        checkXBS(&errors)
        checkBookUpdateComparison(&errors)
        checkReaderTapZones(&errors)
        checkPageTurnFlow(&errors)
        checkBookCachePlan(&errors)
        checkSpeechEntry(&errors)
        checkSpeechRateMenu(&errors)
        checkTypography(&errors)
        checkLineSpacingConsistency(&errors)
        checkBookCoverAndXiangSeEnhancements(&errors)
        checkXiangSeRuntime(&errors)
        checkXiangSeFollowups(&errors)
        checkReadingPageCatalogAndSwitch(&errors)
        checkXiangSeExperienceUpgrades(&errors)
        if BookLibrary.hash("豆豆").count != 64 {
            errors.append("内容哈希长度不对")
        }
        return errors
    }

    private static func checkSplitter(_ errors: inout [String]) {
        let sample = "这是开头\n\n第一章 雨\n正文甲\n第二章 风\n正文乙\n"
        let slices = ChapterSplitter.split(sample, fallbackTitle: "书")
        if slices.map(\.title) != ["开头", "第一章 雨", "第二章 风"] {
            errors.append("切章标题不符 \(slices.map(\.title))")
        }
        if slices.count > 1 {
            let body = ChapterSplitter.substring(sample, start: slices[1].bodyStart, end: slices[1].bodyEnd)
            if body.contains("第一章") || !body.contains("正文甲") {
                errors.append("章节正文不应包含标题行")
            }
        }
        if ChapterSplitter.isHeading("第一章，下雨了") {
            errors.append("带标点的行不应当成标题")
        }
        if !ChapterSplitter.isHeading("Chapter 2") || !ChapterSplitter.isHeading("尾声") {
            errors.append("英文标题或尾声没有被识别")
        }
        let longLine = "第一章 " + String(repeating: "很长", count: 30)
        if ChapterSplitter.isHeading(longLine) {
            errors.append("超长标题应当被拒绝")
        }
        if ChapterSplitter.split("", fallbackTitle: "").first?.title != "正文" {
            errors.append("空书应得到正文一章")
        }
    }

    private static func checkPaginator(_ errors: inout [String]) {
        let paragraph = String(repeating: "山高水长。", count: 400)
        let text = NSAttributedString(
            string: paragraph,
            attributes: [.font: PlatformFont.make(name: "", size: 18)]
        )
        let ranges = TextPaginator.ranges(for: text, pageSize: CGSize(width: 200, height: 280))
        let length = (paragraph as NSString).length
        var cursor = 0
        for range in ranges {
            if range.location != cursor || range.length <= 0 {
                errors.append("分页范围没有首尾相接，停在 \(cursor)")
                return
            }
            cursor = NSMaxRange(range)
        }
        if cursor != length {
            errors.append("分页没有覆盖全文 \(cursor)/\(length)")
        }
        if ranges.count < 2 {
            errors.append("长文本应当分成多页")
        }
    }

    /// 首屏分页只是「先排几页交主线程」，补完后的整章排版必须与它逐页等价，
    /// 且没排完之前不能被当作章末。这两条是排版下沉后台后不串页、不丢页的前提。
    private static func checkProvisionalPaging(_ errors: inout [String]) {
        let body = String(repeating: "风过檐铃不肯休。", count: 200)
        let snapshot = ReaderSettingsStore(loadSaved: false).layoutSnapshot(interfaceDark: false)
        let pageSize = CGSize(width: 220, height: 300)
        let sourceBodyUTF16 = (body as NSString).length
        if body.utf16.count <= 1500 {
            errors.append("分段排版样本太短，测不到长章分支")
            return
        }
        let head = ChapterLayouter.layout(
            title: "第一章 檐铃",
            body: body,
            sourceBodyUTF16: sourceBodyUTF16,
            snapshot: snapshot,
            theme: ReadingThemes.paper,
            pageSize: pageSize,
            maxPages: ReaderEngine.provisionalFirstPages
        )
        let full = ChapterLayouter.layout(
            title: "第一章 檐铃",
            body: body,
            sourceBodyUTF16: sourceBodyUTF16,
            snapshot: snapshot,
            theme: ReadingThemes.paper,
            pageSize: pageSize
        )
        if head.isComplete {
            errors.append("长章首屏分页不该一次排完整章")
            return
        }
        if !full.isComplete {
            errors.append("整章排版应当覆盖全章")
        }
        if head.pageCount != ReaderEngine.provisionalFirstPages {
            errors.append("首屏分页页数不符：\(head.pageCount)")
        }
        if full.characterRanges.count <= head.characterRanges.count {
            errors.append("整章排版的页数应当多于首屏")
        }
        for page in 0..<head.characterRanges.count {
            if head.characterRanges[page] != full.characterRanges[page] {
                errors.append("首屏分页第 \(page) 页与整章排版边界不一致")
                break
            }
        }
        if head.coversWholeChapter || !head.mayHaveMoreContent {
            errors.append("首屏分页不该被判定为整章已排完")
        }
        let estimate = head.estimatedPageCount
        let real = full.characterRanges.count
        if estimate < head.pageCount || abs(estimate - real) > max(2, real / 5) {
            errors.append("首屏分页数估算偏离真实页数：\(estimate) / \(real)")
        }

        // 引擎层：长章首屏没排完时翻页不能当作到了章末，取到权威排版后才补齐缓存。
        let settings = ReaderSettingsStore(loadSaved: false)
        let engine = ReaderEngine(
            text: "第一章 檐铃\n\(body)\n",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        engine.setPageSize(pageSize)
        guard let engineHead = engine.layout(for: 0) else {
            errors.append("引擎长章没有排版")
            return
        }
        if engineHead.isComplete {
            errors.append("引擎长章首屏不该同步排完整章")
        }
        let lastKnown = engineHead.pageCount - 1
        if engine.neighbor(after: ReaderPosition(chapterIndex: 0, pageIndex: lastKnown))?.pageIndex != lastKnown + 1 {
            errors.append("首屏分页没排完就判定到了章末")
        }
        guard let authoritative = engine.completeLayout(for: 0), authoritative.isComplete else {
            errors.append("权威排版没有排完整章")
            return
        }
        if engine.layout(for: 0)?.isComplete != true {
            errors.append("取过权威排版后，缓存应当换成整章结果")
        }

        // 阈值以下的短篇仍一次排完，保持改动前的行为。
        let shortEngine = ReaderEngine(
            text: "第一章 短\n\(String(repeating: "字", count: 800))\n",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        shortEngine.setPageSize(pageSize)
        if shortEngine.layout(for: 0)?.isComplete != true {
            errors.append("短篇应当一次排完整章")
        }
    }

    /// 增量续排是「翻页不从章首重排」的前提：续排出来的页边界必须与一次性排完逐页相同，
    /// 一页一页爬到章末也要与整章排版完全一致，否则快翻会串页、跳页。
    private static func checkIncrementalExtension(_ errors: inout [String]) {
        let body = String(repeating: "风过檐铃不肯休。", count: 200)
        let settings = ReaderSettingsStore(loadSaved: false)
        let snapshot = settings.layoutSnapshot(interfaceDark: false)
        let pageSize = CGSize(width: 220, height: 300)
        let sourceBodyUTF16 = (body as NSString).length

        func headLayout() -> ChapterLayout {
            ChapterLayouter.layout(
                title: "第一章 檐铃",
                body: body,
                sourceBodyUTF16: sourceBodyUTF16,
                snapshot: snapshot,
                theme: ReadingThemes.paper,
                pageSize: pageSize,
                maxPages: ReaderEngine.provisionalFirstPages
            )
        }

        let full = ChapterLayouter.layout(
            title: "第一章 檐铃",
            body: body,
            sourceBodyUTF16: sourceBodyUTF16,
            snapshot: snapshot,
            theme: ReadingThemes.paper,
            pageSize: pageSize
        )
        guard full.isComplete, full.characterRanges.count > ReaderEngine.provisionalFirstPages + 6 else {
            errors.append("增量续排样本太短，页数 \(full.characterRanges.count)")
            return
        }
        let head = headLayout()
        guard !head.isComplete else {
            errors.append("增量续排样本不该一次排完")
            return
        }

        let target = head.pageCount + 2
        let stepped = head.extended(toPageCount: target)
        if stepped.characterRanges.count != target {
            errors.append("续排页数不符：\(stepped.characterRanges.count) / \(target)")
        }
        for page in stepped.characterRanges.indices
        where stepped.characterRanges[page] != full.characterRanges[page] {
            errors.append("续排第 \(page) 页与整章排版边界不一致")
            break
        }
        if stepped.isComplete {
            errors.append("只续排两页不该判定整章排完")
        }
        // 过期对象（它之后已经有人续排过）再续排会跳过中间的正文，必须原样退回。
        if head.extended(toPageCount: target).characterRanges.count != head.characterRanges.count {
            errors.append("过期的排版对象不该被再次续排")
        }

        var crawl = stepped
        var hops = 0
        while !crawl.isComplete, hops < 10_000 {
            crawl = crawl.extended(toPageCount: crawl.pageCount + 1)
            hops += 1
        }
        if !crawl.isComplete {
            errors.append("逐页续排没能排完整章")
        }
        if crawl.characterRanges != full.characterRanges {
            errors.append("逐页续排的页边界与整章排版不同")
        }
        if crawl.containers.count != crawl.characterRanges.count {
            errors.append("续排后容器数与页数不符：\(crawl.containers.count)/\(crawl.characterRanges.count)")
        }

        let completed = headLayout().completed()
        if !completed.isComplete || completed.characterRanges != full.characterRanges {
            errors.append("completed() 与整章排版不等价")
        }
        let tiny = ChapterLayouter.layout(
            title: "第三章 空",
            body: "",
            sourceBodyUTF16: 0,
            snapshot: snapshot,
            theme: ReadingThemes.paper,
            pageSize: pageSize
        )
        if !tiny.isComplete || tiny.completed().characterRanges != tiny.characterRanges {
            errors.append("空章续排后页数变了")
        }

        // 引擎层：翻到首屏分页之外的页时，续排结果必须与随后的权威排版一致。
        let engine = ReaderEngine(
            text: "第一章 檐铃\n\(body)\n",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        engine.setPageSize(pageSize)
        guard let engineHead = engine.layout(for: 0), !engineHead.isComplete else {
            errors.append("引擎长章首屏分页没有生效")
            return
        }
        let nearPage = engineHead.pageCount + 1
        guard let near = engine.layout(forChapter: 0, coveringPage: nearPage) else {
            errors.append("引擎续排没有结果")
            return
        }
        if !near.covers(page: nearPage) {
            errors.append("续排没有覆盖到目标页 \(nearPage)/\(near.characterRanges.count)")
        }
        if near.isComplete {
            errors.append("续排一页不该顺带排完整章")
        }
        guard let authoritative = engine.completeLayout(for: 0), authoritative.isComplete else {
            errors.append("引擎权威排版没有排完整章")
            return
        }
        for page in near.characterRanges.indices
        where near.characterRanges[page] != authoritative.characterRanges[page] {
            errors.append("引擎续排第 \(page) 页与权威排版边界不一致")
            break
        }

        // 进度恢复/转屏：目标落在首屏分页之后时，续排定位必须与权威排版定位一致。
        let restored = ReaderEngine(
            text: "第一章 檐铃\n\(body)\n",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        restored.setPageSize(pageSize)
        let chapter = restored.chapters[0]
        let offset = chapter.bodyStart + (chapter.bodyEnd - chapter.bodyStart) * 2 / 3
        let incremental = restored.positionFor(offset: offset)
        if incremental.pageIndex <= ReaderEngine.provisionalFirstPages {
            errors.append("续排定位样本没有落到首屏分页之后：\(incremental)")
        }
        _ = restored.completeLayout(for: 0)
        let settled = restored.positionFor(offset: offset)
        if incremental != settled {
            errors.append("续排定位与权威排版定位不一致：\(incremental) / \(settled)")
        }

        checkSourceOffsets(engine, errors: &errors, label: "长章")
        checkMutableSource(settings: settings, pageSize: pageSize, errors: &errors)
    }

    /// checkIncrementalExtension 用的是等长段落，掩盖了真实正文的混排：
    /// 短对白、空行、超长段交错时，逐页续排仍必须给出与一次性排完完全相同的页边界，
    /// 否则后台整章排版回写缓存会让当前页的正文发生位移。
    private static func checkRealisticIncrementalExtension(_ errors: inout [String]) {
        let paragraphs = [
            "「你到底走不走？」她把伞往他那边推了推，雨点砸在伞面上，密得像谁在头顶撒豆子。",
            "走。",
            "",
            "他没有再说话。街口的路灯亮起来，一盏，又一盏，把积水照成一块块碎掉的镜子。远处有自行车铃响，声音被雨吞掉一半，剩下的那一半落在地上溅开。她忽然想起很多年前那个夏天，也是这样一场雨，也是这样一条看不见尽头的街，只是那时候陪她站着的人不是他。她那时候还以为只要一直走下去，路就会自己把人带到该去的地方。",
            "……",
            "「走吧。」",
            "他终于动了。",
            "雨小了。",
            "她说：好。",
        ]
        let body = (0..<140).map { paragraphs[$0 % paragraphs.count] }.joined(separator: "\n") + "\n"
        let settings = ReaderSettingsStore(loadSaved: false)
        let snapshot = settings.layoutSnapshot(interfaceDark: false)
        let pageSize = CGSize(width: 350, height: 640)
        let sourceBodyUTF16 = (body as NSString).length

        func make(maxPages: Int) -> ChapterLayout {
            ChapterLayouter.layout(
                title: "第一章 雨夜",
                body: body,
                sourceBodyUTF16: sourceBodyUTF16,
                snapshot: snapshot,
                theme: ReadingThemes.paper,
                pageSize: pageSize,
                maxPages: maxPages
            )
        }

        let full = make(maxPages: .max)
        guard full.isComplete, full.characterRanges.count > ReaderEngine.provisionalFirstPages + 8 else {
            errors.append("真实正文样本页数不够：\(full.characterRanges.count)")
            return
        }
        let provisional = make(maxPages: ReaderEngine.provisionalFirstPages)
        guard !provisional.isComplete else {
            errors.append("真实正文样本不该一次排完")
            return
        }

        var crawl = provisional
        var hops = 0
        while !crawl.isComplete, hops < 10_000 {
            crawl = crawl.extended(toPageCount: crawl.pageCount + 1)
            hops += 1
        }
        if !crawl.isComplete {
            errors.append("真实正文逐页续排没能排完整章")
        }
        if crawl.characterRanges != full.characterRanges {
            let bad = crawl.characterRanges.indices.first { crawl.characterRanges[$0] != full.characterRanges[$0] } ?? -1
            errors.append("真实正文逐页续排边界与整章排版不同，首个分歧页 \(bad)")
        }
        let done = make(maxPages: ReaderEngine.provisionalFirstPages).completed()
        if done.characterRanges != full.characterRanges {
            errors.append("真实正文 completed() 与整章排版不等价")
        }

        // 引擎层：一页一页往后翻，中途权威排版回写，页边界都不能动。
        let engine = ReaderEngine(
            text: "第一章 雨夜\n\(body)",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        engine.setPageSize(pageSize)
        guard let head = engine.layout(for: 0), !head.isComplete else {
            errors.append("真实正文引擎首屏分页没有生效")
            return
        }
        for page in 0..<full.characterRanges.count {
            guard let laid = engine.layout(forChapter: 0, coveringPage: page) else {
                errors.append("真实正文第 \(page) 页取不到排版")
                return
            }
            guard laid.covers(page: page) else {
                errors.append("真实正文第 \(page) 页没被覆盖（只有 \(laid.characterRanges.count) 页）")
                return
            }
            if laid.characterRanges[page] != full.characterRanges[page] {
                errors.append("真实正文引擎第 \(page) 页边界与整章排版不同：\(laid.characterRanges[page]) / \(full.characterRanges[page])")
                return
            }
        }
        guard let authoritative = engine.completeLayout(for: 0), authoritative.isComplete else {
            errors.append("真实正文权威排版没有排完整章")
            return
        }
        if authoritative.characterRanges != full.characterRanges {
            errors.append("真实正文权威排版与整章排版不同")
        }

        // 绘制端补偿：每页首行都该从容器顶部起排，否则 origin.y 会把整页正文推上去。
        for page in full.containers.indices {
            let glyphs = full.layoutManager.glyphRange(for: full.containers[page])
            guard glyphs.length > 0 else {
                errors.append("真实正文第 \(page) 页没有字形")
                return
            }
            let fragment = full.layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            if abs(fragment.minY) > 0.5 {
                errors.append("真实正文第 \(page) 页首行不在容器顶部：minY=\(fragment.minY)")
                return
            }
        }
    }

    /// 正文改用 NSMutableString 存放之后，缓存的字数与每一章的偏移仍要对得上。
    private static func checkSourceOffsets(_ engine: ReaderEngine, errors: inout [String], label: String) {
        let ns = engine.source as NSString
        if engine.totalUTF16 != ns.length {
            errors.append("\(label)：totalUTF16 与正文长度不一致 \(engine.totalUTF16)/\(ns.length)")
        }
        for slice in engine.chapters {
            guard slice.lineStart >= 0, slice.lineStart <= slice.bodyStart,
                  slice.bodyStart <= slice.bodyEnd, slice.bodyEnd <= ns.length else {
                errors.append("\(label)：章节「\(slice.title)」偏移越界")
                return
            }
            let heading = ns.substring(
                with: NSRange(location: slice.lineStart, length: min(slice.bodyStart, ns.length) - slice.lineStart)
            )
            if !heading.hasPrefix(slice.title) {
                errors.append("\(label)：章节「\(slice.title)」的偏移对不上正文")
                return
            }
        }
    }

    private static func checkMutableSource(
        settings: ReaderSettingsStore,
        pageSize: CGSize,
        errors: inout [String]
    ) {
        let paragraph = String(repeating: "字", count: 800)
        let appended = ReaderEngine(
            text: "第一章 甲\n\(paragraph)\n",
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        appended.setPageSize(pageSize)
        checkSourceOffsets(appended, errors: &errors, label: "追加前")
        if !appended.appendLoadedChapter(title: "第二章 乙", body: paragraph) {
            errors.append("追加章节失败")
            return
        }
        checkSourceOffsets(appended, errors: &errors, label: "追加后")
        if appended.chapters.count != 2 {
            errors.append("追加后章节数不对：\(appended.chapters.count)")
        }

        let sparse = ReaderEngine(
            stored: [
                StoredChapter(index: 0, title: "第一章 甲", body: paragraph),
                StoredChapter(index: 4, title: "第五章 戊", body: paragraph)
            ],
            remoteCount: 6,
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        sparse.setPageSize(pageSize)
        checkSourceOffsets(sparse, errors: &errors, label: "插章前")
        if !sparse.insertRemoteChapter(remoteIndex: 2, title: "第三章 丙", body: paragraph) {
            errors.append("中间插章失败")
            return
        }
        checkSourceOffsets(sparse, errors: &errors, label: "中间插章后")
        if sparse.chapters.map(\.remoteIndex) != [0, 2, 4] {
            errors.append("中间插章后的顺序不对：\(sparse.chapters.map(\.remoteIndex))")
        }
        if !sparse.insertRemoteChapter(remoteIndex: 1, title: "第二章 乙", body: paragraph) {
            errors.append("章首插章失败")
            return
        }
        checkSourceOffsets(sparse, errors: &errors, label: "章首插章后")
        if !sparse.insertRemoteChapter(remoteIndex: 5, title: "第六章 己", body: paragraph) {
            errors.append("章末插章失败")
            return
        }
        checkSourceOffsets(sparse, errors: &errors, label: "章末插章后")
        if sparse.chapters.map(\.remoteIndex) != [0, 1, 2, 4, 5] {
            errors.append("插章后的顺序不对：\(sparse.chapters.map(\.remoteIndex))")
        }
        // 插章之后章节正文没有串位：每一章取出来的正文都该是自己的。
        for slice in sparse.chapters {
            let text = ChapterSplitter.substring(sparse.source, start: slice.bodyStart, end: slice.bodyEnd)
            if !text.contains("字") || text.contains("第") {
                errors.append("插章后「\(slice.title)」的正文串了")
                return
            }
        }
    }

    private static func checkEngine(_ errors: inout [String]) {
        let paragraph = String(repeating: "字", count: 800)
        let text = "第一章 甲\n\(paragraph)\n第二章 乙\n\(paragraph)\n"
        let settings = ReaderSettingsStore(loadSaved: false)
        let engine = ReaderEngine(text: text, fallbackTitle: "测", startOffset: 0, settings: settings)
        engine.setPageSize(CGSize(width: 180, height: 240))
        if engine.position != ReaderPosition(chapterIndex: 0, pageIndex: 0) {
            errors.append("打开书应停在第一页")
        }
        if engine.chapters.count < 2 {
            errors.append("测试文本应当有两章")
            return
        }
        if engine.currentUTF16() != engine.chapters[0].lineStart {
            errors.append("第 0 页的进度应落在章首")
        }
        guard let first = engine.layout(for: 0) else {
            errors.append("第一章没有排版")
            return
        }
        var covered = 0
        for range in first.characterRanges {
            if range.location != covered || range.length <= 0 {
                errors.append("章节分页没有覆盖排版结果")
                return
            }
            covered = NSMaxRange(range)
        }
        if covered != first.storage.length {
            errors.append("章节分页长度不符")
        }
        if first.pageCount < 2 {
            errors.append("第一章应当超过一页")
            return
        }
        let origin = engine.position
        engine.go(delta: 1)
        if engine.position == origin {
            errors.append("下一页没有翻动")
        }
        engine.go(delta: -1)
        if engine.position != origin {
            errors.append("上一页没有回到原页")
        }
        engine.seek(to: engine.chapters[0].lineStart)
        for page in 0..<first.pageCount {
            if engine.position != ReaderPosition(chapterIndex: 0, pageIndex: page) {
                errors.append("翻到第 \(page) 页时位置是 \(engine.position)")
                break
            }
            let offset = engine.currentUTF16()
            if engine.positionFor(offset: offset) != engine.position {
                errors.append("进度 \(offset) 不能回到当前页")
                break
            }
            if page + 1 < first.pageCount {
                engine.go(delta: 1)
            }
        }
        var guardCount = 0
        while engine.position.chapterIndex == 0 && !engine.isEnd && guardCount < 200 {
            engine.go(delta: 1)
            guardCount += 1
        }
        if engine.position.chapterIndex != 1 {
            errors.append("没有进入第二章")
        } else if engine.currentUTF16() < engine.chapters[1].lineStart {
            errors.append("第二章的进度仍落在第一章")
        }
        var steps = 0
        while !engine.isEnd && steps < 400 {
            engine.go(delta: 1)
            steps += 1
        }
        if !engine.isEnd {
            errors.append("没有走到全书完")
        }
        engine.go(delta: -1)
        if engine.isEnd {
            errors.append("从全书完返回失败")
        }
        let total = (TextDecoding.normalize(text) as NSString).length
        let reopened = ReaderEngine(text: text, fallbackTitle: "测", startOffset: total, settings: settings)
        reopened.setPageSize(CGSize(width: 180, height: 240))
        if reopened.isEnd || reopened.position.chapterIndex != reopened.chapters.count - 1 {
            errors.append("读完后重新打开应落在最后一页")
        }
    }

    /// 读到已加载章节的最后一页才要下一章。人还在本章时，新章节接在后面，不把进度拽走。
    private static func checkLazyChapter(_ errors: inout [String]) {
        let settings = ReaderSettingsStore(loadSaved: false)
        let paragraph = String(repeating: "字", count: 800)
        let engine = ReaderEngine(text: "第一章 甲\n\(paragraph)\n", fallbackTitle: "测", startOffset: 0, settings: settings)
        engine.hasUnloadedChapters = true
        var asks = 0
        engine.onNeedNextChapter = { asks += 1 }
        engine.setPageSize(CGSize(width: 180, height: 240))
        guard let layout = engine.layout(for: 0), layout.pageCount >= 2 else {
            errors.append("懒加载测试第一章应当超过一页")
            return
        }
        if asks != 0 {
            errors.append("还没到章末就去要下一章")
        }
        if engine.endTitle != "正在加载下一章" {
            errors.append("还有后续章节时文末提示不对")
        }
        while engine.position.pageIndex < layout.pageCount - 1, !engine.isEnd {
            engine.go(delta: 1)
        }
        if asks != 1 {
            errors.append("章末没有请求下一章 \(asks)")
            return
        }
        let stayed = engine.position
        guard engine.appendLoadedChapter(title: "第二章 乙", body: paragraph) else {
            errors.append("追加下一章失败")
            return
        }
        if engine.position != stayed {
            errors.append("还在本章时追加不该把读者带走")
        }
        if engine.chapters.count != 2 || engine.chapters[1].title != "第二章 乙" {
            errors.append("追加后的章节不对")
        }
        if asks != 1 {
            errors.append("追加后不该立刻再要一章")
        }
        engine.hasUnloadedChapters = false
        var guardCount = 0
        while !engine.isEnd, guardCount < 400 {
            engine.go(delta: 1)
            guardCount += 1
        }
        if !engine.isEnd || engine.endTitle != "全书完" {
            errors.append("没有后续章节时应走到全书完")
        }
        if asks != 1 {
            errors.append("没有后续章节时不该再请求")
        }

        let tail = ReaderEngine(text: "第一章 甲\n很短。\n", fallbackTitle: "测", startOffset: 0, settings: settings)
        tail.hasUnloadedChapters = true
        tail.setPageSize(CGSize(width: 180, height: 240))
        guard tail.layout(for: 0)?.pageCount == 1 else {
            errors.append("短章应当只有一页")
            return
        }
        tail.go(delta: 1)
        if !tail.isEnd || tail.endTitle != "正在加载下一章" {
            errors.append("短章翻过最后一页应停在加载页")
            return
        }
        guard tail.appendLoadedChapter(title: "第二章 乙", body: "新的一章。") else {
            errors.append("加载页追加失败")
            return
        }
        if tail.position != ReaderPosition(chapterIndex: 1, pageIndex: 0) || tail.isEnd {
            errors.append("停在加载页时追加应进入新章")
        }
    }

    /// 在线书的目录用保存下来的全部章节名。只下载了第一章时，后面的章节也要列出来。
    private static func checkReaderCatalog(_ errors: inout [String]) {
        let online = ReaderCatalog.rows(
            engineTitles: ["第一章 甲"],
            remoteTitles: ["第一章 甲", "第二章 乙", "第三章 丙"],
            loadedIndices: [0]
        )
        if online.map(\.title) != ["第一章 甲", "第二章 乙", "第三章 丙"]
            || online.map(\.isLoaded) != [true, false, false] {
            errors.append("在线目录应当列出还没下载的章节")
        }
        let local = ReaderCatalog.rows(engineTitles: ["序章", "第一章"], remoteTitles: [], loadedIndices: [])
        if local.map(\.title) != ["序章", "第一章"] || local.contains(where: { !$0.isLoaded }) {
            errors.append("本地目录应当只用已经拆出的章节")
        }
        let blank = ReaderCatalog.rows(engineTitles: ["书名"], remoteTitles: ["  ", ""], loadedIndices: [0])
        if blank.map(\.title) != ["书名", "第2章"] || blank.map(\.isLoaded) != [true, false] {
            errors.append("空白的远端章节名应当回退 \(blank.map(\.title))")
        }
        let gap = ReaderCatalog.rows(
            engineTitles: ["第一章 甲", "第六章 己"],
            remoteTitles: ["第一章 甲", "第二章 乙", "第三章 丙", "第四章 丁", "第五章 戊", "第六章 己"],
            loadedIndices: [0, 5]
        )
        if gap.map(\.isLoaded) != [true, false, false, false, false, true] {
            errors.append("目录不该把中间空档标成已下载")
        }
    }

    private static func checkBookIdentity(_ errors: inout [String]) {
        if !BookIdentity.same(title: "《三体》", author: "刘慈欣", otherTitle: "三体", otherAuthor: "刘慈欣") {
            errors.append("同一本书应当认作一本")
        }
        if BookIdentity.same(title: "三体", author: "刘慈欣", otherTitle: "三体", otherAuthor: "王晋康") {
            errors.append("作者不同不应当并成一本")
        }
        if !BookIdentity.same(title: "三体", author: "", otherTitle: "三体", otherAuthor: "刘慈欣") {
            errors.append("一边没有作者时按书名并成一本")
        }
    }

    private static func checkChapterMatching(_ errors: inout [String]) {
        let candidates = [
            "第1章 决战光明顶",
            "第2章 华山论剑",
            "第3章 尾声（全书完）"
        ]
        if ChapterMatching.bestMatch(wantedTitle: "第一章 决战光明顶", in: candidates) != 0 {
            errors.append("中英文数字章节应该匹配成功")
        }
        if ChapterMatching.bestMatch(wantedTitle: "尾声", in: candidates) != 2 {
            errors.append("括号清洗后应该匹配成功")
        }
        let jsResult = RuleJSEvaluator.evaluate(script: "result.replace(/world/, 'doudou')", input: ["hello world"])
        if jsResult != ["hello doudou"] {
            errors.append("JavaScriptCore 执行替换应该成功")
        }
    }

    /// 跳到后面的章节只下载那一章。滑到交界处才要相邻的一章。
    private static func checkSparseChapter(_ errors: inout [String]) {
        let settings = ReaderSettingsStore(loadSaved: false)
        let engine = ReaderEngine(
            stored: [StoredChapter(index: 0, title: "第一章 甲", body: "很短。")],
            remoteCount: 4,
            fallbackTitle: "测",
            startOffset: 0,
            settings: settings
        )
        engine.setPageSize(CGSize(width: 180, height: 240))
        guard engine.layout(for: 0)?.pageCount == 1 else {
            errors.append("稀疏章应当只有一页")
            return
        }
        var asked: [Int] = []
        engine.onNeedRemoteChapter = { asked.append($0) }
        if !asked.isEmpty {
            errors.append("还没到交界不该要章节")
            return
        }
        engine.go(delta: 1)
        if asked != [1] || engine.position.boundaryRemote != 1 {
            errors.append("章末应当只请求下一章 \(asked) \(String(describing: engine.position.boundaryRemote))")
            return
        }
        guard engine.insertRemoteChapter(remoteIndex: 3, title: "第四章 丁", body: "很远。") else {
            errors.append("插入远处章节失败")
            return
        }
        if engine.position.boundaryRemote != 1 || engine.chapters.map(\.remoteIndex) != [0, 3] {
            errors.append("插入不相邻的章节不该离开交界 \(engine.chapters.map(\.remoteIndex))")
            return
        }
        guard engine.insertRemoteChapter(remoteIndex: 1, title: "第二章 乙", body: "相邻。") else {
            errors.append("插入相邻章节失败")
            return
        }
        if engine.position.chapterIndex != 1 || engine.position.boundaryRemote != nil
            || engine.chapters.map(\.remoteIndex) != [0, 1, 3] {
            errors.append("补上相邻章节后应进入该章 \(engine.chapters.map(\.remoteIndex))")
            return
        }
        if engine.animateNextTurn {
            errors.append("交界处下载完成后应直接显示该章第一页，不应触发翻页动画导致白屏")
        }
        let first = ChapterSplitter.substring(engine.source, start: engine.chapters[0].bodyStart, end: engine.chapters[0].bodyEnd)
        let second = ChapterSplitter.substring(engine.source, start: engine.chapters[1].bodyStart, end: engine.chapters[1].bodyEnd)
        if !first.contains("很短") || !second.contains("相邻") {
            errors.append("插入后正文串了")
        }
        engine.jump(to: 0)
        asked.removeAll()
        engine.go(delta: 1)
        if engine.position.chapterIndex != 1 || engine.position.boundaryRemote != nil || !asked.isEmpty {
            errors.append("下一章已经在本地时应直接翻过去")
        }
        engine.jumpToRemote(3)
        asked.removeAll()
        engine.go(delta: -1)
        if asked != [2] || engine.position.boundaryRemote != 2 {
            errors.append("章首应当只请求上一章 \(asked) \(String(describing: engine.position.boundaryRemote))")
        }
        engine.noteNextChapterFailed()
        if !engine.isChapterLoadFailed {
            errors.append("章节加载失败后应当能重试")
            return
        }
        asked.removeAll()
        engine.retryCurrentChapter()
        if asked != [2] || engine.isChapterLoadFailed || engine.position.boundaryRemote != 2 {
            errors.append("重试应当再请求这一章 \(asked)")
        }
    }

    private static func checkSourceSwitchHits(_ errors: inout [String]) {
        let batches = [
            SourceSearchBatch(sourceID: "current", sourceName: "当前", phase: .books([
                CatalogBook(id: "same", title: "三体", author: "刘慈欣", summary: "")
            ])),
            SourceSearchBatch(sourceID: "other", sourceName: "乙源", phase: .books([
                CatalogBook(id: "ok", title: "《三体》", author: "刘慈欣", summary: "最新"),
                CatalogBook(id: "no", title: "三体", author: "别人", summary: ""),
                CatalogBook(id: "same", title: "三体", author: "刘慈欣", summary: "同一地址")
            ])),
            SourceSearchBatch(sourceID: "down", sourceName: "丙源", phase: .failed("超时"))
        ]
        let hits = BookSearch.switchHits(
            title: "三体",
            author: "刘慈欣",
            excludingSourceID: "current",
            excludingBookID: "same",
            batches: batches
        )
        if hits.map(\.sourceID) != ["other"] || hits.map(\.book.id) != ["ok"] {
            errors.append("换源应当只留下其他书源里的同一本书")
        }
    }

    private static func checkLatestChapterLabel(_ errors: inout [String]) {
        let newestFirst = [
            RemoteChapterRef(title: "第3章 结局", url: "c"),
            RemoteChapterRef(title: "第1章 开始", url: "a")
        ]
        if LatestChapterLabel.pick(newestFirst) != "第3章 结局" {
            errors.append("倒序目录应当把最新章放在主行")
        }
        let ascending = [
            RemoteChapterRef(title: "第一章 开始", url: "a"),
            RemoteChapterRef(title: "第9章 雨", url: "b")
        ]
        if LatestChapterLabel.pick(ascending) != "第9章 雨" {
            errors.append("正序目录应当显示最后一章")
        }
        if LatestChapterLabel.pick([]) != "" {
            errors.append("空目录不应当编出章节名")
        }
        if LatestChapterLabel.clean("最新章节：第8章 夜航") != "第8章 夜航" {
            errors.append("最新章节前缀没有去掉")
        }
        let stated = LatestChapterLabel.fromSearch(latestChapter: "第12章 岸", summary: "这是一段很长的简介，里面虽然有章字也不该当成章节名来显示。")
        if stated != "第12章 岸" {
            errors.append("搜索结果里的最新章节应当优先于简介")
        }
        let short = LatestChapterLabel.fromSearch(latestChapter: "", summary: "第4章 回信")
        if short != "第4章 回信" {
            errors.append("像章节名的短简介可以先显示")
        }
        let blurb = LatestChapterLabel.fromSearch(latestChapter: "", summary: "海岸北端的灯塔邮局，守塔人把地址写清楚。")
        if !blurb.isEmpty {
            errors.append("普通简介不应当当成最新章节")
        }
    }

    /// 目录页常漏写 </dd></a>。套成几千层时，读完释放 DOM 会撑爆栈。
    private static func checkUnclosedChapterList(_ errors: inout [String]) {
        var html = "<div id=\"list\">"
        for index in 1...2000 {
            html += "<dd><a href=\"/c/\(index)\">第\(index)章"
        }
        html += "</div>"
        let root = HTMLMiniParser.parse(html)
        let links = HTMLMiniParser.queryNodes(root: root, rule: "//a")
        if links.count != 2000 {
            errors.append("未闭合目录应当列出每一章 \(links.count)")
            return
        }
        if links[0].allText != "第1章" || links[1999].allText != "第2000章" {
            errors.append("未闭合目录的章节名不应串在一起 \(links[0].allText) / \(links[1999].allText)")
        }
        var depth = 0
        var node: HTMLNode? = links[1999]
        while let current = node, current.tag != "root" {
            depth += 1
            node = current.parent
            if depth > 32 { break }
        }
        if depth > 32 {
            errors.append("未闭合目录嵌套过深 \(depth)")
        }
    }

    private static func checkEncoding(_ errors: inout [String]) {
        if TextDecoding.normalize("\u{FEFF}a\r\nb\rc") != "a\nb\nc" {
            errors.append("换行和 BOM 没有整理干净")
        }
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("豆".utf8)
        if TextDecoding.decode(bom) != "豆" {
            errors.append("UTF-8 BOM 解码失败")
        }
        let original = "豆豆阅读，简体。"
        guard let data = original.data(using: TextDecoding.gb18030) else {
            errors.append("GB18030 编码失败")
            return
        }
        if TextDecoding.decode(data) != original {
            errors.append("GB18030 解码结果不符")
        }
    }

    private static func checkAuthor(_ errors: inout [String]) {
        let text = "灯塔邮局\n作者：豆豆\n第一章 甲\n正文"
        if BookMetadata.author(in: text) != "豆豆" {
            errors.append("作者行没有解析出来")
        }
        if BookMetadata.author(in: "作者:林书") != "林书" {
            errors.append("半角冒号的作者行没有解析出来")
        }
        let longName = "作者：" + String(repeating: "名", count: 21)
        if !BookMetadata.author(in: longName).isEmpty {
            errors.append("过长的作者名应当忽略")
        }
    }

    private static func checkBlockWords(_ errors: inout [String]) {
        // 1. 短句独立广告行应整行剔除
        let filtered = ChapterTextBuilder.plainParagraphs("甲\n这是广告句\n乙", blockWords: "广告")
        if filtered != "甲\n乙" {
            errors.append("屏蔽词没有去掉整段：\(filtered)")
        }
        // 2. 长正文段落内嵌站点水印应只抹除水印及残留空括号，不误删整段小说正文
        let longLine = "林书把信举到灯下，墨迹没有晕开，她读了第一行又把它放回桌上，好像多看一眼就会把别人的句子看成自己的（请记住本站域名）。"
        let purifiedLong = ChapterTextBuilder.plainParagraphs(longLine, blockWords: "请记住本站域名")
        let expectedLong = "林书把信举到灯下，墨迹没有晕开，她读了第一行又把它放回桌上，好像多看一眼就会把别人的句子看成自己的。"
        if purifiedLong != expectedLong {
            errors.append("长段内嵌屏蔽词应当只抹除水印并保留正文：\(purifiedLong)")
        }
        // 3. 支持 原词=>替换词 与 re:正则=>替换
        let replaced = ChapterTextBuilder.plainParagraphs(
            "他走进大厅www.test123.com坐下，看着错别字。",
            blockWords: "re:www\\.[a-z0-9]+\\.com=>, 错别字=>正字"
        )
        if replaced != "他走进大厅坐下，看着正字。" {
            errors.append("替换与正则净化规则未生效：\(replaced)")
        }
    }

    private static func checkLineSpacingConsistency(_ errors: inout [String]) {
        let snapshot = LayoutSnapshot(
            fontName: "",
            fontSize: 20,
            lineSpacing: 8,
            paragraphSpacing: 14,
            indentChars: 2,
            kern: 0,
            alignment: 0,
            script: 0,
            themeID: "paper",
            blockWords: "",
            interfaceDark: false
        )
        let theme = ReadingThemes.paper
        for h in stride(from: 500, through: 650, by: 15) {
            let layout = ChapterLayouter.layout(
                title: "第一章 雨夜的信封",
                body: SampleNovel.text,
                sourceBodyUTF16: SampleNovel.text.utf16.count,
                snapshot: snapshot,
                theme: theme,
                pageSize: CGSize(width: 375, height: CGFloat(h))
            )
            for pageIdx in 0..<min(layout.containers.count, 5) {
                let container = layout.containers[pageIdx]
                let glyphRange = layout.layoutManager.glyphRange(for: container)
                var gi = glyphRange.location
                var lineRects: [CGRect] = []
                while gi < NSMaxRange(glyphRange) {
                    var range = NSRange()
                    let rect = layout.layoutManager.lineFragmentRect(forGlyphAt: gi, effectiveRange: &range)
                    lineRects.append(rect)
                    gi = NSMaxRange(range)
                }
                if lineRects.count >= 2 {
                    let last = lineRects[lineRects.count - 1]
                    let secondLast = lineRects[lineRects.count - 2]
                    let gap = last.minY - secondLast.minY
                    if gap < 27.5 {
                        errors.append("排版行间距异常压缩：高度 \(h) 第 \(pageIdx) 页倒数第二行与倒数第一行间距为 \(gap)，未保留行间距")
                    }
                }
            }
        }
    }

    private static func checkTypography(_ errors: inout [String]) {
        let (attr, prefix, bodyLen) = ChapterTextBuilder.make(
            title: "第一章",
            body: "春眠不觉晓，处处闻啼鸟。夜来风雨声，花落知多少。",
            fontName: "",
            fontSize: 16,
            lineSpacing: 8,
            paragraphSpacing: 12,
            indentChars: 2,
            kern: 0,
            alignment: .justified,
            color: .black,
            blockWords: ""
        )
        if attr.length == 0 || bodyLen == 0 {
            errors.append("两端对齐排版生成富文本长度为空")
        }
        var effectiveRange = NSRange(location: 0, length: 0)
        if bodyLen > 0, let style = attr.attribute(.paragraphStyle, at: prefix, effectiveRange: &effectiveRange) as? NSParagraphStyle {
            if style.alignment != NSTextAlignment.justified {
                errors.append("两端对齐段落样式未生效：\(style.alignment.rawValue)")
            }
        }
    }

    private static func checkSample(_ errors: inout [String]) {
        let titles = ChapterSplitter.split(SampleNovel.text, fallbackTitle: SampleNovel.title).map(\.title)
        let expected = ["序章", "第一章 雨夜的信封", "第二章 灯塔不回信", "第三章 第三班邮船", "第四章 把地址写对", "尾声"]
        if titles != expected {
            errors.append("示例章节不符 \(titles)")
        }
        if BookMetadata.author(in: SampleNovel.text) != "豆豆" {
            errors.append("示例作者不符")
        }
    }

    private static func checkConversion(_ errors: inout [String]) {
        let traditional = ChineseConverter.convert("后", to: .traditional)
        if traditional == "后" {
            errors.append("简体转繁体没有生效")
        }
        if ChineseConverter.convert(traditional, to: .simplified) != "后" {
            errors.append("繁体转回简体失败")
        }
        if ChineseConverter.convert("后", to: .original) != "后" {
            errors.append("原文模式不应改字")
        }
    }

    /// 书源大量使用明文 HTTP。局部 ATS 例外会让全局放行失效。
    private static func checkTransportPolicy(_ errors: inout [String]) {
        let ats = Bundle.main.infoDictionary?["NSAppTransportSecurity"] as? [String: Any]
        if (ats?["NSAllowsArbitraryLoads"] as? Bool) != true {
            errors.append("ATS 没有允许明文 HTTP，书源会被系统拦截")
        }
        let overriding = [
            "NSAllowsLocalNetworking",
            "NSAllowsArbitraryLoadsInWebContent",
            "NSAllowsArbitraryLoadsForMedia"
        ].filter { ats?[$0] != nil }
        if overriding.isEmpty != true {
            errors.append("ATS 局部例外会让明文放行失效 \(overriding)")
        }
    }

    private static func checkSources(_ errors: inout [String]) {
        if SourceURL.parse("https://example.com/api")?.host != "example.com" {
            errors.append("https 书源地址没有被接受")
        }
        if SourceURL.parse("http://example.com") != nil {
            errors.append("公网 http 书源应当被拒绝")
        }
        if SourceURL.parse("http://example.com", allowInsecureHTTP: true)?.host != "example.com" {
            errors.append("显式授权后公网 http 书源应当被接受")
        }
        if SourceURL.parse("http://10.0.0.8/catalog")?.host != "10.0.0.8" {
            errors.append("局域网 http 书源应当被接受")
        }
        if SourceURL.parse("http://127.0.0.1") == nil || SourceURL.parse("http://192.168.1.9/books") == nil {
            errors.append("本机或 192.168 的 http 应当被接受")
        }
        if SourceURL.parse("http://172.16.0.4/a") == nil || SourceURL.parse("http://172.15.0.4/a") != nil {
            errors.append("172 网段的 http 判断不对")
        }
        if SourceURL.parse("http://169.254.169.254/") != nil || SourceURL.parse("file:///tmp/book.txt") != nil {
            errors.append("链路本地地址或文件地址不应当成为书源")
        }
        if let stripped = SourceURL.parse("https://user:secret@example.com/api?token=1#part"),
           let parts = URLComponents(url: stripped, resolvingAgainstBaseURL: false) {
            if parts.user != nil || parts.query != nil || parts.fragment != nil || parts.path != "/api" {
                errors.append("书源地址应当去掉账号、查询和片段")
            }
        } else {
            errors.append("带账号的 https 书源没有被解析")
        }

        let base = URL(string: "https://books.example/v1")!
        guard let search = SourceEndpoint.search(base, query: "灯塔"),
              let searchParts = URLComponents(url: search, resolvingAgainstBaseURL: false) else {
            errors.append("搜索地址没有生成")
            return
        }
        if !search.path.hasSuffix("/search") || searchParts.queryItems?.first(where: { $0.name == "q" })?.value != "灯塔" {
            errors.append("搜索地址应当是 /search?q=灯塔")
        }
        if SourceEndpoint.safeID("a/b") != nil || SourceEndpoint.safeID("..") != nil || SourceEndpoint.safeID("") != nil {
            errors.append("不安全的书号没有被拒绝")
        }
        if SourceEndpoint.book(base, id: "../secret") != nil || SourceEndpoint.chapter(base, bookID: "demo", chapterID: "a?b") != nil {
            errors.append("带路径或查询的书号不应当拼进地址")
        }
        if SourceEndpoint.book(base, id: "demo")?.path != "/v1/books/demo" {
            errors.append("书籍地址应当是 /books/{id}")
        }

        do {
            let books = try CatalogParser.books(from: Data(
                #"{"books":[{"id":"demo","title":"海岸来信","author":"林书","summary":"一封信"}]}"#.utf8
            ))
            if books.count != 1 || books[0].id != "demo" || books[0].title != "海岸来信" || books[0].author != "林书" {
                errors.append("书源搜索结果解析不符")
            }
            let detail = try CatalogParser.detail(from: Data(
                #"{"id":"demo","title":"海岸来信","author":"林书","chapters":[{"id":"c1","title":"第一章 来信"},{"id":"c2","title":"第二章 回信"}]}"#.utf8
            ))
            let first = try CatalogParser.chapter(from: Data(
                #"{"id":"c1","title":"第一章 来信","content":"信封是湿的。"}"#.utf8
            ))
            let second = try CatalogParser.chapter(from: Data(
                #"{"id":"c2","title":"第二章 回信","content":"灯塔亮了一夜。"}"#.utf8
            ))
            let assembled = CatalogText.assemble(
                author: detail.author,
                chapters: [(first.title, first.content), (second.title, second.content)]
            )
            let titles = ChapterSplitter.split(assembled, fallbackTitle: detail.title).map(\.title)
            if !titles.contains("第一章 来信") || !titles.contains("第二章 回信") || BookMetadata.author(in: assembled) != "林书" {
                errors.append("拼好的正文切章不符 \(titles)")
            }
        } catch {
            errors.append("书源 JSON 解析失败")
        }
        do {
            _ = try CatalogParser.books(from: Data("[]".utf8))
            errors.append("坏的书源 JSON 应当失败")
        } catch let error as SourceError {
            if case .badResponse = error {
            } else {
                errors.append("书源 JSON 失败原因不对")
            }
        } catch {
            errors.append("书源 JSON 解析抛出了意外错误")
        }

        let kept = SourceRecord(name: "家里", baseURL: "http://10.0.0.8/catalog")
        kept.enabled = true
        let disabled = SourceRecord(name: "停用", baseURL: "http://192.168.0.2/catalog")
        disabled.enabled = false
        let rejected = SourceRecord(name: "公网", baseURL: "http://example.com/catalog")
        let catalogs = BookCatalogs.enabled(records: [kept, disabled, rejected])
        if catalogs.map(\.id) != [SampleBookCatalog.stableID, kept.id.uuidString] || catalogs.map(\.name) != ["豆豆书库", "家里"] {
            errors.append("可用书源应当保留内置和启用的局域网源")
        }

        switch finishAsync({ try await probeCatalogs() }) {
        case .failure(let error):
            errors.append("书源请求没有完成：\(error)")
        case .success(let probe):
            let sampleTitles = ChapterSplitter.split(probe.sampleText, fallbackTitle: probe.sampleFetchedTitle).map(\.title)
            let remoteTitles = ChapterSplitter.split(probe.remoteText, fallbackTitle: probe.remoteFetchedTitle).map(\.title)
            if probe.sampleTitle != SampleNovel.title || probe.sampleAuthor != "豆豆" || probe.sampleID != "lighthouse" {
                errors.append("内置书库搜索不符")
            }
            if !probe.sampleMissed || sampleTitles != ["序章", "第一章 雨夜的信封", "第二章 灯塔不回信", "第三章 第三班邮船", "第四章 把地址写对", "尾声"] {
                errors.append("内置书库正文不符 \(sampleTitles)")
            }
            if !probe.sampleMissing {
                errors.append("内置书库应当拒绝不存在的书")
            }
            if probe.remoteTitle != "海岸来信" || probe.remoteID != "demo" || BookMetadata.author(in: probe.remoteText) != "林书" {
                errors.append("远端书源搜索或作者不符")
            }
            if !remoteTitles.contains("第一章 来信") || !remoteTitles.contains("第二章 回信") || probe.marks != ["1/2", "2/2"] {
                errors.append("远端书源章节不符 \(remoteTitles) \(probe.marks)")
            }
            if probe.openingCount != 2
                || !probe.openingText.contains("信封是湿的。")
                || probe.openingText.contains("灯塔亮了一夜。")
                || !probe.openingNext.contains("灯塔亮了一夜。") {
                errors.append("点开远端书应当只带第一章")
            }
            if !probe.missingIsNotFound || !probe.badJSON {
                errors.append("远端书源的错误结果不对")
            }
        }
        CatalogURLStub.setRoutes([:])
    }

    private static func checkBookSourceParsing(_ errors: inout [String]) {
        // 1. 测试阅读 3.0 (Legado) 单源与数组解析
        let legadoJSON = """
        [
          {
            "bookSourceName": "测试笔趣阁",
            "bookSourceUrl": "https://biquge.test",
            "bookSourceGroup": "阅读精选",
            "searchUrl": "https://biquge.test/search?keyword={{key}}",
            "ruleSearch": {
              "bookList": ".search-list .item",
              "name": ".title@text",
              "author": ".author@text",
              "bookUrl": ".title a@href",
              "intro": ".desc@text",
              "lastChapter": ".latest@text"
            },
            "ruleToc": {
              "chapterList": ".chapters a",
              "chapterName": "text",
              "chapterUrl": "href"
            },
            "ruleContent": {
              "content": "#content@text",
              "replaceRegex": "##广告.*##"
            }
          }
        ]
        """
        do {
            let parsed = try BookSourceParser.parse(text: legadoJSON)
            if parsed.count != 1 {
                errors.append("阅读 3.0 书源解析数量不为 1")
            } else {
                let first = parsed[0]
                if first.kind != .legado || first.name != "测试笔趣阁" || first.group != "阅读精选" {
                    errors.append("阅读 3.0 书源元数据不符")
                }
                if first.searchRule.urlTemplate != "https://biquge.test/search?keyword={{key}}" {
                    errors.append("阅读 3.0 搜索模板不符")
                }
                if first.searchRule.nameSelector != ".title@text" || first.contentRule.replaceRules != ["##广告.*##"] {
                    errors.append("阅读 3.0 规则选择器不符")
                }
                if first.searchRule.lastChapterSelector != ".latest@text" {
                    errors.append("阅读 3.0 最新章节选择器不符")
                }
            }
        } catch {
            errors.append("阅读 3.0 JSON 解析失败：\(error)")
        }

        // 2. 测试香色闺阁 (XiangSe) alias 字典格式解析
        let xiangseJSON = """
        {
          "bato-v1": {
            "sourceName": "测试香色源",
            "sourceUrl": "https://xiangse.test",
            "sourceType": "text",
            "weight": "8888",
            "searchBook": {
              "actionID": "searchBook",
              "requestInfo": "https://xiangse.test/search?word=%@keyWord&page=%@pageIndex",
              "list": "//ul[@id='result']/li",
              "bookName": "//h2/a/text()",
              "author": "//span[@class='author']/text()",
              "detailUrl": "//h2/a/@href",
              "desc": "//p[@class='intro']/text()"
            },
            "chapterList": {
              "actionID": "chapterList",
              "list": "//div[@id='chapters']/a",
              "title": "//text()",
              "url": "//@href"
            },
            "chapterContent": {
              "actionID": "chapterContent",
              "content": "//div[@id='content']/text()"
            }
          }
        }
        """
        do {
            let parsed = try BookSourceParser.parse(text: xiangseJSON)
            if parsed.count != 1 {
                errors.append("香色闺阁书源解析数量不为 1")
            } else {
                let first = parsed[0]
                if first.kind != .xiangse || first.name != "测试香色源" || first.weight != 8888 {
                    errors.append("香色闺阁元数据不符")
                }
                if !first.searchRule.urlTemplate.contains("word=%@keyWord") {
                    errors.append("香色闺阁搜索链接模板不符")
                }
                if first.searchRule.listSelector != "//ul[@id='result']/li" {
                    errors.append("香色闺阁搜索列表选择器不符")
                }
                if !first.exploreRule.urlTemplate.isEmpty {
                    errors.append("没有发现规则的香色书源不应带发现地址")
                }
            }
        } catch {
            errors.append("香色闺阁 JSON 解析失败：\(error)")
        }

        checkSourceSwitch(&errors)

        // 3. 测试 HTMLMiniParser 与选择器引擎
        let sampleHTML = """
        <html>
          <body>
            <div id="wrapper">
              <ul class="book-list">
                <li class="book-item">
                  <a href="/book/101">海边的&nbsp;&amp;&nbsp;灯塔</a>
                  <span class="author">林书</span>
                </li>
                <li class="book-item">
                  <a href="/book/102">第二本书</a>
                  <span class="author">测试</span>
                </li>
              </ul>
              <div id="content">
                第一行正文。<br/>第二行正文。
                广告：点击购买会员
              </div>
            </div>
          </body>
        </html>
        """
        let dom = HTMLMiniParser.parse(sampleHTML)
        let listItems = HTMLMiniParser.queryNodes(root: dom, rule: "//ul[@class='book-list']/li")
        if listItems.count != 2 {
            errors.append("HTMLMiniParser 列表节点匹配数量不为 2: \(listItems.count)")
        } else {
            let firstTitle = HTMLMiniParser.queryStrings(root: listItems[0], rule: "a@text").first
            if firstTitle != "海边的 & 灯塔" {
                errors.append("HTMLMiniParser 文本提取或实体解码不符：\(firstTitle ?? "nil")")
            }
            let firstHref = HTMLMiniParser.queryStrings(root: listItems[0], rule: "a@href").first
            if firstHref != "/book/101" {
                errors.append("HTMLMiniParser 属性提取不符：\(firstHref ?? "nil")")
            }
        }
        let cleanContent = HTMLMiniParser.queryStrings(root: dom, rule: "#content@text##广告.*##").first
        if cleanContent?.contains("广告") == true {
            errors.append("HTMLMiniParser 正则替换未生效：\(cleanContent ?? "nil")")
        }
        let commaHTML = """
        <div class="newbox"><ul><li><a href="/book/1">甲</a></li></ul></div>
        <div class="mybox"><li><a href="/book/2">乙</a></li></div>
        """
        let commaNodes = HTMLMiniParser.queryNodes(root: HTMLMiniParser.parse(commaHTML), rule: ".newbox ul li, .mybox li")
        if commaNodes.count != 2 {
            errors.append("逗号选择器没有分别匹配：\(commaNodes.count)")
        }

        // 3.5 @js: 规则字面量提取：纯 @js: 不应被整体丢弃。
        let jsReturn = HTMLMiniParser.queryStrings(root: dom, rule: "@js:return 'https://site.test/ch/1'").first
        if jsReturn != "https://site.test/ch/1" {
            errors.append("@js: return 字面量提取不符：\(jsReturn ?? "nil")")
        }
        let jsURL = HTMLMiniParser.queryStrings(root: dom, rule: "@js:result = 'https://direct.test/x';").first
        if jsURL != "https://direct.test/x" {
            errors.append("@js: 字面 URL 提取不符：\(jsURL ?? "nil")")
        }
        // 带选择器主体 + @js: 后缀时，选择器照常执行、JS 部分跳过。
        let withSelector = HTMLMiniParser.queryStrings(root: dom, rule: "a@text||@js:result.title").first
        if withSelector?.contains("灯塔") != true && withSelector?.contains("第二本") != true {
            errors.append("@js: 后缀附加在选择器后未保留选择器结果：\(withSelector ?? "nil")")
        }

        // 3.6 XPath 函数谓词：contains / starts-with / text()= / last()
        let containsNodes = HTMLMiniParser.queryNodes(root: dom, rule: "//li[contains(@class,'book-item')]")
        if containsNodes.count != 2 {
            errors.append("contains 谓词匹配数量不为 2：\(containsNodes.count)")
        }
        let startsNodes = HTMLMiniParser.queryStrings(root: dom, rule: "//a[starts-with(@href,'/book/1')]/@text")
        if startsNodes.first != "海边的 & 灯塔" {
            errors.append("starts-with 谓词匹配不符：\(startsNodes.first ?? "nil")")
        }
        let textEqNodes = HTMLMiniParser.queryNodes(root: dom, rule: "//a[text()='第二本书']")
        if textEqNodes.count != 1 {
            errors.append("text()= 谓词匹配数量不为 1：\(textEqNodes.count)")
        }
        let lastNodes = HTMLMiniParser.queryNodes(root: dom, rule: "//li[last()]")
        if lastNodes.count != 1 || lastNodes[0].allText.contains("灯塔") {
            errors.append("last() 谓词未取到最后一个 li")
        }

        // 3.7 CSS 子选择器 > 与伪类 :first/:last/:nth-child(n)
        let directChildren = HTMLMiniParser.queryNodes(root: dom, rule: "ul.book-list > li")
        if directChildren.count != 2 {
            errors.append("CSS > 直接子选择器匹配数量不为 2：\(directChildren.count)")
        }
        let firstLi = HTMLMiniParser.queryStrings(root: dom, rule: "li:first a@text").first
        if firstLi != "海边的 & 灯塔" {
            errors.append(":first 伪类匹配不符：\(firstLi ?? "nil")")
        }
        let nthLi = HTMLMiniParser.queryStrings(root: dom, rule: "li:nth-child(2) a@text").first
        if nthLi != "第二本书" {
            errors.append(":nth-child(2) 伪类匹配不符：\(nthLi ?? "nil")")
        }

        // 3.8 @css: 前缀不应被误当成属性抽取。
        let cssPrefixed = HTMLMiniParser.queryNodes(root: dom, rule: "@css:.book-list li")
        if cssPrefixed.count != 2 {
            errors.append("@css: 前缀规则匹配数量不为 2：\(cssPrefixed.count)")
        }
        let cssHref = HTMLMiniParser.queryStrings(root: dom, rule: "@css:.book-list li a@href")
        if cssHref.first != "/book/101" {
            errors.append("@css: 前缀 + @href 属性抽取不符：\(cssHref.first ?? "nil")")
        }

        // 3.9 || 是回退（首个非空分组胜出），, 才合并。
        let orHTML = "<div id='content'>正文甲</div><div class='alt'>正文乙</div>"
        let orResult = HTMLMiniParser.queryStrings(root: HTMLMiniParser.parse(orHTML), rule: "#content||.alt")
        if orResult != ["正文甲"] {
            errors.append("|| 回退应为首个非空分组，实际：\(orResult)")
        }
        let commaMerge = HTMLMiniParser.queryStrings(root: HTMLMiniParser.parse(orHTML), rule: "#content,.alt")
        if commaMerge != ["正文甲", "正文乙"] {
            errors.append(", 仍应合并所有命中，实际：\(commaMerge)")
        }

        // 4. 测试 RuleBasedBookCatalog 端到端链路与网络模拟
        switch finishAsync({ try await probeRuleCatalog() }) {
        case .failure(let error):
            errors.append("规则书源请求测试失败：\(error)")
        case .success(let passed):
            if !passed {
                errors.append("规则书源搜索或内容抓取不符")
            }
        }
        switch finishAsync({ try await probeJSONSource() }) {
        case .failure(let error):
            errors.append("JSON 接口书源测试失败：\(error)")
        case .success(let passed):
            if !passed {
                errors.append("JSON 接口搜索或正文抓取不符")
            }
        }
        if let shuba = BookSourceLibrary.switchable(records: []).first(where: { $0.id == "preset-69shuba" }) {
            switch finishAsync({ try await probeShubaBook(recordID: shuba.id, source: shuba.source) }) {
            case .failure(let error):
                errors.append("69书吧正文抓取失败：\(error)")
            case .success(let message):
                if let message {
                    errors.append(message)
                }
            }
        } else {
            errors.append("切换列表没有 69书吧")
        }
        if let b365 = BookSourceLibrary.switchable(records: []).first(where: { $0.id == "preset-biqu365" }) {
            switch finishAsync({ try await probeBiqu365Book(recordID: b365.id, source: b365.source) }) {
            case .failure(let error):
                errors.append("笔趣阁365正文抓取失败：\(error)")
            case .success(let message):
                if let message {
                    errors.append(message)
                }
            }
        } else {
            errors.append("切换列表没有笔趣阁365")
        }
        switch finishAsync({ try await probeOpeningChapterOrder() }) {
        case .failure(let error):
            errors.append("最新章节横幅目录测试失败：\(error)")
        case .success(let message):
            if let message {
                errors.append(message)
            }
        }
        CatalogURLStub.setRoutes([:])

        // 5. 测试 SourceRecord 与 SwiftData 兼容字段
        let record = SourceRecord(
            name: "阅读源",
            baseURL: "https://example.com",
            format: BookSourceKind.legado.rawValue,
            rawJSON: legadoJSON
        )
        if record.format != "legado" || record.rawJSON != legadoJSON {
            errors.append("SourceRecord 新增字段保存不符")
        }
        let enabledCatalogs = BookCatalogs.enabled(records: [record])
        if !enabledCatalogs.contains(where: { $0 is RuleBasedBookCatalog }) {
            errors.append("启用书源中未生成 RuleBasedBookCatalog")
        }

        // 6. 测试预设书源规范与完整性
        let presets = PresetBookSources.all
        if presets.count != 51 {
            errors.append("预设书源数量不为 51: \(presets.count)")
        }
        let legadoPresets = presets.filter { $0.kind == .legado }
        let xiangsePresets = presets.filter { $0.kind == .xiangse }
        if legadoPresets.isEmpty || xiangsePresets.isEmpty {
            errors.append("预设书源必须同时包含阅读 3.0 与香色闺阁格式")
        }
        for item in presets {
            if item.source.name.isEmpty || item.source.sourceURL.isEmpty || item.source.searchRule.urlTemplate.isEmpty {
                errors.append("预设书源 \(item.name) 关键规则缺失")
            }
            if item.source.exploreRule.urlTemplate.isEmpty {
                errors.append("预设书源 \(item.name) 缺少发现规则")
            }
        }
    }

    private static func checkSourceSwitch(_ errors: inout [String]) {
        let sites = BookSourceLibrary.switchable(records: [])
        guard let feilu = sites.first(where: { $0.id == "site-feilu" }),
              let shuba = sites.first(where: { $0.id == "preset-69shuba" }),
              let xiangshu = sites.first(where: { $0.id == "preset-xiangshu" }) else {
            errors.append("切换列表缺少飞卢、69书吧或香书小说")
            return
        }
        let removedIDs = [
            "site-y52", "preset-qidian", "site-allnovel", "site-witch",
            "site-kuangren", "site-wanwenxue", "site-gegedang", "site-wuwen"
        ]
        if sites.contains(where: { removedIDs.contains($0.id) }) {
            errors.append("无法解析出书的书源仍在切换列表")
        }
        if !feilu.source.sourceURL.contains("faloo.com") {
            errors.append("飞卢没有切到自己的站点 \(feilu.source.sourceURL)")
        }
        if sites.contains(where: { $0.id != feilu.id && $0.source.sourceURL.contains("faloo.com") }) {
            errors.append("别的书源占用了飞卢地址")
        }
        let presetHosts = PresetBookSources.all.map { BookSourceLibrary.hostKey($0.source.sourceURL) }
        if Set(presetHosts).count != presetHosts.count {
            errors.append("预设书源主机重复 \(presetHosts)")
        }
        if PresetBookSources.all.contains(where: { $0.kind == .xiangse && $0.id == "preset-xiangshu" }) != true {
            errors.append("香书小说没有作为香色闺阁格式保留")
        }
        let filterTemplate = "男频::https://www.qidian.com/all/chanId{{分类}}-subCateId-1-orderId{{排序}}-style{{属性}}-pageSize20-siteid1-pubflag0-hiddenField0-page{{page}}/?words={{字数}}&status={{状态}}&quality={{品质}}&update={{更新}}&&分类&&全部::-1&&玄幻::21&&字数&&全部::0&&30万字以下::1"
        let filterChannels = ExploreURLParser.channels(from: filterTemplate)
        if filterChannels.first?.title != "男频"
            || filterChannels.first?.filters.first(where: { $0.key == "分类" })?.options.contains(where: { $0.label == "玄幻" && $0.value == "21" }) != true {
            errors.append("发现筛选语法不符")
        }
        if let template = filterChannels.first?.urlTemplate {
            let url = ExploreURLParser.resolve(
                template: template,
                selections: ["分类": "21", "排序": "0", "属性": "-1", "字数": "1", "状态": "0", "品质": "-1", "更新": "0"],
                page: 2
            )
            if !url.contains("chanId21") || !url.contains("page2") || !url.contains("words=1") {
                errors.append("发现地址没有套用筛选 \(url)")
            }
        }
        let xiangshuHTML = """
        <div id="newscontent"><div class="l"><ul>
          <li><span class="s2"><a href="http://www.ibiqugu.net/166/166645/">旧生物</a></span><span class="s4">穿黄衣的阿肥</span></li>
          <li><span class="s2"><a href="http://www.ibiqugu.net/146/146318/">御兽，我是最强路人</a></span><span class="s5">雾雨风雾霭</span></li>
        </ul></div></div>
        """
        let xiangshuBooks = books(in: xiangshuHTML, rule: xiangshu.source.exploreRule)
        if xiangshuBooks.first?.title != "旧生物" || xiangshuBooks.first?.author != "穿黄衣的阿肥"
            || xiangshuBooks.contains(where: { $0.title == "御兽，我是最强路人" && $0.author == "雾雨风雾霭" }) != true {
            errors.append("香书小说没有解析出书籍 \(xiangshuBooks)")
        }

        let disabled = SourceRecord(
            name: "飞卢小说网",
            baseURL: "https://wap.faloo.com",
            format: BookSourceKind.legado.rawValue,
            rawJSON: ""
        )
        disabled.enabled = false
        let hidden = BookSourceLibrary.switchable(records: [disabled])
        if hidden.contains(where: { $0.id == "site-feilu" || BookSourceLibrary.hostKey($0.source.sourceURL) == "wap.faloo.com" }) {
            errors.append("关闭飞卢后它仍出现在切换列表")
        }

        if let preset = PresetBookSources.all.first {
            do {
                let data = try JSONEncoder().encode(preset.source)
                guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    errors.append("旧书源 JSON 不是对象")
                    return
                }
                object.removeValue(forKey: "exploreRule")
                object.removeValue(forKey: "httpHeaders")
                if var toc = object["tocRule"] as? [String: Any] {
                    toc.removeValue(forKey: "startAtFirstChapter")
                    toc.removeValue(forKey: "detailRequestTemplate")
                    toc.removeValue(forKey: "tocRequestTemplate")
                    toc.removeValue(forKey: "nextTocURLSelector")
                    toc.removeValue(forKey: "tocPageSize")
                    object["tocRule"] = toc
                }
                if var content = object["contentRule"] as? [String: Any] {
                    content.removeValue(forKey: "replaceRules")
                    content.removeValue(forKey: "nextContentURLSelector")
                    content.removeValue(forKey: "contentRequestTemplate")
                    object["contentRule"] = content
                }
                let stripped = try JSONSerialization.data(withJSONObject: object)
                let decoded = try JSONDecoder().decode(UniversalBookSource.self, from: stripped)
                if decoded.name != preset.source.name || !decoded.exploreRule.urlTemplate.isEmpty {
                    errors.append("旧书源 JSON 缺少发现规则时还原失败")
                }
                if decoded.tocRule.startAtFirstChapter {
                    errors.append("旧目录规则被当成从第1章开始")
                }
                if !decoded.tocRule.detailRequestTemplate.isEmpty || !decoded.contentRule.nextContentURLSelector.isEmpty {
                    errors.append("旧正文/详情规则缺新字段时未回退默认值")
                }
                if !decoded.httpHeaders.isEmpty || !decoded.tocRule.tocRequestTemplate.isEmpty || !decoded.contentRule.contentRequestTemplate.isEmpty || !decoded.tocRule.nextTocURLSelector.isEmpty || decoded.tocRule.tocPageSize != 0 {
                    errors.append("旧书源缺请求头或目录/正文模板时未回退默认值")
                }
                if !decoded.contentRule.replaceRules.isEmpty {
                    errors.append("旧正文规则缺 replaceRules 时未回退空数组")
                }
            } catch {
                errors.append("旧书源 JSON 解码失败 \(error)")
            }
        }

        let exploreJSON = """
        {
          "bookSourceName": "发现测试",
          "bookSourceUrl": "https://explore.test",
          "exploreUrl": "玄幻::/xuanhuan/{{page}}.html\\n都市::/dushi/{{page}}.html",
          "ruleExplore": {"bookList": ".book", "name": "a@text", "bookUrl": "a@href"}
        }
        """
        do {
            let parsed = try BookSourceParser.parse(text: exploreJSON)
            if parsed.first?.exploreRule.listSelector != ".book" {
                errors.append("阅读发现选择器没有解析")
            }
            let found = ExploreURLParser.channels(from: parsed.first?.exploreRule.urlTemplate ?? "")
            if found.map(\.title) != ["玄幻", "都市"] {
                errors.append("阅读发现频道不符 \(found.map(\.title))")
            }
        } catch {
            errors.append("阅读发现 JSON 解析失败 \(error)")
        }

        let findJSON = """
        {
          "sourceName": "香色发现",
          "sourceUrl": "https://xiangse.test",
          "findBook": {
            "requestInfo": "言情::/yanqing/{{page}}.html",
            "list": "//li",
            "bookName": "//a/text()",
            "detailUrl": "//a/@href"
          }
        }
        """
        do {
            let parsed = try BookSourceParser.parse(text: findJSON)
            let rule = parsed.first?.exploreRule
            if rule?.listSelector != "//li" || rule?.urlTemplate.contains("https://xiangse.test/yanqing/") != true {
                errors.append("香色发现规则不符 \(rule?.urlTemplate ?? "nil")")
            }
        } catch {
            errors.append("香色发现 JSON 解析失败 \(error)")
        }

        if let penguin = sites.first(where: { $0.id == "site-penguin" }) {
            if !penguin.source.sourceURL.contains("qiexs.cc") {
                errors.append("企鹅小说仍指向 \(penguin.source.sourceURL)")
            }
            let home = """
            <ul class="list-group list-top">
              <li class="list-group-item">
                <a href="https://www.qiexs.cc/xiaoshuo/7399.html" title="江边柔风起">江边柔风起</a>
                <small class="text-muted">/ 暮二十九</small>
              </li>
            </ul>
            """
            let homeBooks = books(in: home, rule: penguin.source.exploreRule)
            if homeBooks.first?.title != "江边柔风起" || homeBooks.first?.author != "暮二十九" {
                errors.append("企鹅小说首页没有解析出排行 \(homeBooks)")
            }
            let category = """
            <table class="mytable table">
              <tr><th>书名</th><th>作者</th></tr>
              <tr>
                <td><a href="https://www.qiexs.cc/xiaoshuo/21094.html" title="边关第一猎户">边关第一猎户</a></td>
                <td class="hidden-xs"><a class="text-muted" href="https://www.qiexs.cc/xiaoshuo/21094/1.html">第1章</a></td>
                <td class="text-muted">柳白飞</td>
                <td class="text-nowrap">连载</td>
              </tr>
            </table>
            """
            let categoryBooks = books(in: category, rule: penguin.source.exploreRule)
            if categoryBooks.first?.title != "边关第一猎户" || categoryBooks.first?.author != "柳白飞" {
                errors.append("企鹅小说分类页没有解析出表格 \(categoryBooks)")
            }
            let searchCard = """
            <div class="col-md-10">
              <h4 class="bookTitle"><a href="https://www.qiexs.cc/xiaoshuo/948.html"><em>斗破</em>之无上之境</a></h4>
              <p class="booktag"><a class="red" href="https://www.qiexs.cc/author/1741.html">夜雨闻铃0</a></p>
            </div>
            """
            let searched = books(in: searchCard, rule: penguin.source.searchRule)
            if searched.first?.author != "夜雨闻铃0" || searched.first?.title.contains("斗破") != true {
                errors.append("企鹅小说搜索结果没有解析 \(searched)")
            }
        } else {
            errors.append("切换列表缺少企鹅小说")
        }

        let shubaChannels = ExploreURLParser.channels(from: shuba.source.exploreRule.urlTemplate)
        if shubaChannels.first?.title != "全部分类" || shubaChannels.contains(where: { $0.urlTemplate.contains("/novels/class/1.htm") }) != true {
            errors.append("69书吧发现频道不符 \(shubaChannels.map(\.title))")
        }
        let shubaHTML = """
        <div id="article_list_content">
          <ul>
            <li>
              <h3><a href="/class/1.htm">玄幻</a><a href="/book/1.htm">灯塔传说</a></h3>
              <label>守塔人</label>
              <p class="ellipsis_2">海岸上的灯</p>
            </li>
          </ul>
        </div>
        """
        let shubaBooks = books(in: shubaHTML, rule: shuba.source.exploreRule)
        if shubaBooks.first?.title != "灯塔传说" || shubaBooks.first?.author != "守塔人" {
            errors.append("69书吧分类页没有解析出书籍 \(shubaBooks)")
        }

        let feiluChannels = ExploreURLParser.channels(from: feilu.source.exploreRule.urlTemplate)
        if !feilu.source.sourceURL.contains("wap.faloo.com")
            || feiluChannels.contains(where: { $0.urlTemplate.contains("y_4_14_0_0_0_0.html") }) != true {
            errors.append("飞卢发现地址不符 \(feilu.source.sourceURL)")
        }
        let falooHome = """
        <li><a href="//wap.faloo.com/1547460.html" title="四合院：李云龙是我大哥"><div class="novelName">四合院：李云龙是我大哥</div></a></li>
        """
        let falooBooks = books(in: falooHome, rule: feilu.source.exploreRule)
        if falooBooks.first?.title != "四合院：李云龙是我大哥" || falooBooks.first?.author != "" {
            errors.append("飞卢首页没有解析出书卡 \(falooBooks)")
        }
        let falooCategory = """
        <div class="nl_r1">
          <div class="bl_r1_tit"><a href="//wap.faloo.com/1406705.html">四合院：从民国开始起飞</a></div>
          <div class="nl_r1_author"><a href="//wap.faloo.com/author">计算机</a><a href="//wap.faloo.com/y_4_14_0_0_0_0.html">都市生活</a></div>
        </div>
        """
        let falooCategoryBooks = books(in: falooCategory, rule: feilu.source.exploreRule)
        if falooCategoryBooks.first?.title != "四合院：从民国开始起飞" || falooCategoryBooks.first?.author != "计算机" {
            errors.append("飞卢分类页没有解析出书籍 \(falooCategoryBooks)")
        }

        guard let wucuo = sites.first(where: { $0.id == "preset-wucuo" }),
              let jiujiu = sites.first(where: { $0.id == "site-jiujiu" }),
              let zongheng = sites.first(where: { $0.id == "site-zongheng" }),
              let shuqi = sites.first(where: { $0.id == "site-shuqi" }) else {
            errors.append("切换列表缺少无错、久久、纵横或书旗")
            return
        }
        if !wucuo.source.sourceURL.contains("m.wucuoxs.com")
            || !wucuo.source.exploreRule.urlTemplate.contains("/sort-1-1/") {
            errors.append("无错小说仍指向 \(wucuo.source.sourceURL)")
        }
        let wucuoHTML = """
        <article>
          <a href="/wcxs-26874/"><div class="info"><h2 class="title">江左伪郎</h2><p>作者：历史系之狼</p><p class="intro">简介：衣冠南渡</p></div></a>
        </article>
        """
        let wucuoBooks = books(in: wucuoHTML, rule: wucuo.source.exploreRule)
        if wucuoBooks.first?.title != "江左伪郎" || wucuoBooks.first?.author != "历史系之狼" {
            errors.append("无错小说没有解析出书籍 \(wucuoBooks)")
        }
        if !jiujiu.source.sourceURL.contains("ijjxsxzw.com")
            || !jiujiu.source.exploreRule.urlTemplate.contains("/txt/chuanyue/") {
            errors.append("久久小说仍指向 \(jiujiu.source.sourceURL)")
        }
        let jiujiuHome = """
        <span class="line-main"><span class="cat">穿越</span><a href="/txt/57617.html">清澈女大的六零年代</a><span class="author">九紫</span></span>
        """
        let jiujiuBooks = books(in: jiujiuHome, rule: jiujiu.source.exploreRule)
        if jiujiuBooks.first?.title != "清澈女大的六零年代" || jiujiuBooks.first?.author != "九紫" {
            errors.append("久久首页没有解析出书籍 \(jiujiuBooks)")
        }
        let jiujiuCategory = """
        <div class="listbg">
          <a class="img" href="/txt/57617.html"></a>
          <span class="title"><a href="/txt/57617.html">清澈女大的六零年代</a></span>
          <span class="mainGreen"><a href="/zuozhe/1101.html">九紫</a></span>
        </div>
        """
        let jiujiuCategoryBooks = books(in: jiujiuCategory, rule: jiujiu.source.exploreRule)
        if jiujiuCategoryBooks.first?.title != "清澈女大的六零年代" || jiujiuCategoryBooks.first?.author != "九紫" {
            errors.append("久久分类页没有解析出书籍 \(jiujiuCategoryBooks)")
        }
        let jiujiuSearch = """
        <div class="searchTopic">1 、<a href="/txt/57617.html" class="searchtitle"><mark>清澈</mark>女大的六零年代</a> 作者：九紫</div>
        """
        let jiujiuSearched = books(in: jiujiuSearch, rule: jiujiu.source.searchRule)
        if jiujiuSearched.first?.title.contains("女大的六零年代") != true || jiujiuSearched.first?.author != "九紫" {
            errors.append("久久搜索没有解析出书籍 \(jiujiuSearched)")
        }
        if !zongheng.source.exploreRule.urlTemplate.contains("cateFineId=8101") {
            errors.append("纵横发现地址不符 \(zongheng.source.exploreRule.urlTemplate)")
        }
        let zonghengHTML = """
        <div class="recommend-item">
          <a class="recommend-img--cover" href="//www.zongheng.com/detail/1327987" title="史上最强师父"></a>
          <div class="recommend-type"><a href="//home.zongheng.com/u">炒方便面</a><a href="//www.zongheng.com/categories?cateFineId=8101">玄幻奇幻</a></div>
        </div>
        <div class="zh-modules-rank-book">
          <p class="book-rank--title-text"><a href="//www.zongheng.com/detail/1610880">明君</a></p>
        </div>
        """
        let zonghengBooks = books(in: zonghengHTML, rule: zongheng.source.exploreRule)
        if zonghengBooks.first?.title != "史上最强师父" || zonghengBooks.first?.author != "炒方便面"
            || zonghengBooks.contains(where: { $0.title == "明君" }) != true {
            errors.append("纵横首页没有解析出书籍 \(zonghengBooks)")
        }
        if !shuqi.source.sourceURL.contains("t.shuqi.com") {
            errors.append("书旗仍指向 \(shuqi.source.sourceURL)")
        }
        let shuqiHTML = """
        <a class="item" href="/book/8229478.html"><p class="book-name">玄幻：从蛋开始无敌</p><p class="author-name">突兀</p></a>
        <a class="book-item-a" href="/book/6813921.html"><h3>鸿蒙道尊</h3><label>九支书竹</label></a>
        """
        let shuqiBooks = books(in: shuqiHTML, rule: shuqi.source.exploreRule)
        if shuqiBooks.first?.title != "玄幻：从蛋开始无敌" || shuqiBooks.first?.author != "突兀"
            || shuqiBooks.contains(where: { $0.title == "鸿蒙道尊" && $0.author == "九支书竹" }) != true {
            errors.append("书旗首页没有解析出书籍 \(shuqiBooks)")
        }

        if let bijian = sites.first(where: { $0.id == "preset-bijian" }) {
            let html = """
            <div class="l"><ul>
              <li><span class="s2"><a href="http://www.xbiquwk.com/0_580/">绝世唐门</a></span><span class="s4">唐家三少</span><span class="s5">10-09</span></li>
            </ul></div>
            """
            let parsed = books(in: html, rule: bijian.source.exploreRule)
            if parsed.first?.title != "绝世唐门" || parsed.first?.author != "唐家三少" {
                errors.append("笔尖中文没有解析出书籍 \(parsed)")
            }
        } else {
            errors.append("切换列表缺少笔尖中文")
        }
        if let b365 = sites.first(where: { $0.id == "preset-biqu365" }) {
            let html = """
            <ul class="gengxin"><li><span class="name"><a href="/book/21601/">军工科技</a></span></li></ul>
            """
            let parsed = books(in: html, rule: b365.source.exploreRule)
            if parsed.first?.title != "军工科技" {
                errors.append("笔趣阁365没有解析出书籍 \(parsed)")
            }
            let searched = books(in: """
            <ul class="search"><li class="fen"><span class="name">书名</span></li><li><span class="name"><a href="/book/007042/">军工：开局打造神级战机</a></span></li></ul>
            """, rule: b365.source.searchRule)
            if searched.first?.title != "军工：开局打造神级战机" {
                errors.append("笔趣阁365搜索没有解析出书籍 \(searched)")
            }
        } else {
            errors.append("切换列表缺少笔趣阁365")
        }
        if let quanben = sites.first(where: { $0.id == "preset-quanben5" }) {
            let html = """
            <div class="pic_txt_list"><h3><a href="/n/xinghedadi/"><span>星河大帝</span></a></h3><p class="info">作者: <span class="author">梦入神机</span></p></div>
            <ul class="list2"><li><a href="/n/jueshiwushen/">绝世武神</a></li></ul>
            """
            let parsed = books(in: html, rule: quanben.source.exploreRule)
            if parsed.contains(where: { $0.title == "星河大帝" && $0.author == "梦入神机" }) != true
                || parsed.contains(where: { $0.title == "绝世武神" }) != true {
                errors.append("全本小说网没有解析出书籍 \(parsed)")
            }
        } else {
            errors.append("切换列表缺少全本小说网")
        }
        if let yeudu = sites.first(where: { $0.id == "preset-yeudu" }) {
            let html = """
            <li class="recommend-item"><a class="ends" href="http://www.yeudusk.com/html/510/510881/">夜玄</a></li>
            <div class="c_subject"><a class="note" href="http://www.yeudusk.com/html/1440/1440726/">目录</a><a href="http://www.yeudusk.com/book/1440726/">妖女，快住口！</a></div>
            """
            let parsed = books(in: html, rule: yeudu.source.exploreRule)
            if parsed.first?.title != "夜玄"
                || parsed.contains(where: { $0.title == "妖女，快住口！" && $0.author == "" }) != true {
                errors.append("阅读库没有解析出书籍 \(parsed)")
            }
            if parsed.contains(where: { $0.title == "目录" }) {
                errors.append("阅读库把目录图标当成了书")
            }
        } else {
            errors.append("切换列表缺少阅读库")
        }
        if let ujxsw = sites.first(where: { $0.id == "preset-ujxsw" }) {
            let html = """
            <dl><dt><a href="http://www.ujxsw.org/book/1022/"><img alt="大奉打更人"></a></dt><dd><a href="http://www.ujxsw.org/book/1022/">大奉打更人</a></dd><dd class="tit">作者：卖报小郎君</dd></dl>
            """
            let parsed = books(in: html, rule: ujxsw.source.exploreRule)
            if parsed.first?.title != "大奉打更人" || parsed.first?.author != "卖报小郎君" {
                errors.append("悠久小说网没有解析出书籍 \(parsed)")
            }
        } else {
            errors.append("切换列表缺少悠久小说网")
        }

        let maintained: [(String, String, String)] = [
            ("preset-deqi", #"<div class="item"><div class="itemtxt"><h3><a href="/85/">神宠供应商</a></h3><p><a href="/21/">作者：轻泉流响</a></p></div></div>"#, "神宠供应商"),
            ("preset-sudugu", #"<div class="item"><div class="itemtxt"><h3><a href="/14/">没钱修什么仙？</a></h3></div></div>"#, "没钱修什么仙？"),
            ("preset-wanwx", #"<div class="col-md-10"><h4><a href="/book/rhzznzff.html">如何阻止男主发疯</a></h4></div>"#, "如何阻止男主发疯"),
            ("preset-bqxia", #"<div class="item"><div class="itemtxt"><h3><a href="/1">夜无疆</a></h3></div></div>"#, "夜无疆"),
            ("preset-luoxia123", #"<li class="list-group-item"><a href="/489/">风起青萍</a></li>"#, "风起青萍"),
            ("preset-luoxiaread", #"<li><a href="https://luoxiadushu.com/1984/"><h2 class="pop-tit">1984</h2></a></li>"#, "1984"),
            ("preset-kanxiaoshuo", #"<div class="book-card"><h3><a href="/novel/dzslshbygmm/">都重生了谁还不养个妹妹</a></h3></div>"#, "都重生了谁还不养个妹妹"),
            ("preset-bimidu", #"<div class="media"><a href="/0/1/" title="全娱乐圈等我C位出道"></a></div>"#, "全娱乐圈等我C位出道"),
            ("preset-quanbenio", #"<div class="list2"><h3><a href="/n/doupocangqiong/"><span>斗破苍穹</span></a></h3></div>"#, "斗破苍穹"),
            ("preset-kxdu", #"<ul class="seeWell"><li><a href="/book/572/" title="斗罗大陆">马上阅读</a></li></ul>"#, "斗罗大陆"),
            ("preset-kushuge", #"<div class="col-md-6"><dl><dd><h3><a href="/104/104318/">失忆后死对头成了我男朋友？</a></h3></dd></dl></div>"#, "失忆后死对头成了我男朋友？"),
            ("preset-douyinxs", #"<span class="s2"><a href="/bqg/1388400/">蛇影奇缘</a></span>"#, "蛇影奇缘"),
            ("preset-xiaoshuo5", #"<dl><dd><h3><a href="/135_135214/">武炼成仙</a></h3></dd></dl>"#, "武炼成仙"),
            ("preset-dtxsw", #"<dl><dd><h3><a href="/135/135206/">从车迟国开始，布局西游</a></h3></dd></dl>"#, "从车迟国开始，布局西游"),
            ("preset-aishuw", #"<dl><dd><h3><a href="/135/135145/">情道无法增长的剑道天才</a></h3></dd></dl>"#, "情道无法增长的剑道天才"),
            ("preset-zhuishu", #"<dl><dd><h3><a href="/id135281/">从铬龙开始</a></h3></dd></dl>"#, "从铬龙开始"),
            ("preset-bqg9", #"<span class="s2"><a href="/147_147321/">万相之王</a></span>"#, "万相之王"),
            ("preset-biquge555", #"<span class="s2"><a href="/book/68957/">修仙异能</a></span>"#, "修仙异能"),
            ("preset-shoujix", #"<span class="s2"><a href="/shoujixs_231178/">天命契人</a></span>"#, "天命契人"),
            ("preset-sto66", #"<div class="bookbox"><h2 class="bookname"><a href="/book/4F81y3Brx2oXbEqcmo7B02.html">斗破苍穹</a></h2></div>"#, "斗破苍穹"),
            ("preset-wtzw", #"<ul class="w_picTxt_lr"><li><span class="sTit"><a href="/book/224292.html">我的少年班</a></span></li></ul>"#, "我的少年班"),
            ("preset-iqiyi", #"<li class="stacksBook"><h3 class="stacksBook-tit"><a href="//wenxue.iqiyi.com/book/detail-18l2h0mqkl.html">别人家的小哥哥</a></h3></li>"#, "别人家的小哥哥"),
            ("preset-diancang", #"<table class="table-striped"><tbody><tr><td><a href="https://www.diancang.xyz/waiguomingzhu/22301/">血</a></td></tr></tbody></table>"#, "血")
        ]
        for (id, html, title) in maintained {
            guard let site = sites.first(where: { $0.id == id }) else {
                errors.append("切换列表缺少 \(id)")
                continue
            }
            let parsed = books(in: html, rule: site.source.exploreRule)
            if parsed.first?.title != title {
                errors.append("\(site.name)没有解析出书籍 \(parsed)")
            }
        }
    }

    private static func books(in html: String, rule: SourceExploreRule) -> [(title: String, author: String)] {
        books(
            in: html,
            list: rule.listSelector,
            name: rule.nameSelector,
            author: rule.authorSelector,
            detail: rule.detailURLSelector
        )
    }

    private static func books(in html: String, rule: SourceSearchRule) -> [(title: String, author: String)] {
        books(
            in: html,
            list: rule.listSelector,
            name: rule.nameSelector,
            author: rule.authorSelector,
            detail: rule.detailURLSelector
        )
    }

    private static func books(
        in html: String,
        list: String,
        name: String,
        author: String,
        detail: String
    ) -> [(title: String, author: String)] {
        let root = HTMLMiniParser.parse(html)
        return HTMLMiniParser.queryNodes(root: root, rule: list).compactMap { node in
            let title = HTMLMiniParser.queryStrings(root: node, rule: name).first ?? ""
            let author = HTMLMiniParser.queryStrings(root: node, rule: author).first ?? ""
            let href = node.nearestHref(preferred: HTMLMiniParser.queryStrings(root: node, rule: detail).first) ?? ""
            guard !title.isEmpty, !href.isEmpty else { return nil }
            return (title, author)
        }
    }

    private nonisolated static func probeRuleCatalog() async throws -> Bool {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let searchHTML = """
        <div class="search-list">
          <div class="item">
            <div class="title"><a href="/novel/99">灯塔传说</a></div>
            <span class="author">守塔人</span>
            <p class="desc">关于灯塔的故事</p>
          </div>
        </div>
        """
        let detailHTML = """
        <h1>灯塔传说</h1>
        <span class="author">守塔人</span>
        <div class="chapters">
          <a href="/novel/99/c1">第一章 晨曦</a>
          <a href="/novel/99/c2">第二章 黄昏</a>
        </div>
        """
        let c1HTML = """
        <div id="content">清晨的雾气笼罩着海岸。##广告:请勿相信##</div>
        """
        let c2HTML = """
        <div id="content">落日把海面染成了金色。</div>
        """

        CatalogURLStub.setRoutes([
            "/search": (200, Data(searchHTML.utf8)),
            "/explore/21/1.html": (200, Data(searchHTML.utf8)),
            "/novel/99": (200, Data(detailHTML.utf8)),
            "/novel/99/c1": (200, Data(c1HTML.utf8)),
            "/novel/99/c2": (200, Data(c2HTML.utf8))
        ])

        let source = UniversalBookSource(
            kind: .legado,
            name: "测试规则源",
            sourceURL: "https://catalog.test",
            searchRule: SourceSearchRule(
                urlTemplate: "https://catalog.test/search?keyword={{key}}",
                listSelector: ".search-list .item",
                nameSelector: ".title a@text",
                authorSelector: ".author@text",
                detailURLSelector: ".title a@href",
                summarySelector: ".desc@text"
            ),
            tocRule: SourceTocRule(
                listSelector: ".chapters a",
                nameSelector: "text",
                urlSelector: "href"
            ),
            contentRule: SourceContentRule(
                contentSelector: "#content@text",
                replaceRules: ["##广告.*?##"]
            ),
            exploreRule: SourceExploreRule(
                urlTemplate: "男频::https://catalog.test/explore/{{分类}}/{{page}}.html&&分类&&全部::-1&&玄幻::21",
                listSelector: ".search-list .item",
                nameSelector: ".title a@text",
                authorSelector: ".author@text",
                detailURLSelector: ".title a@href",
                summarySelector: ".desc@text"
            )
        )

        let catalog = RuleBasedBookCatalog(recordID: "test-rule-id", source: source, session: session)
        let found = try await catalog.search(query: "灯塔")
        guard found.count == 1, found[0].title == "灯塔传说", found[0].author == "守塔人" else {
            return false
        }

        let downloaded = try await catalog.fetchText(bookID: found[0].id, progress: nil)
        guard downloaded.title == "灯塔传说" else {
            return false
        }
        guard downloaded.text.contains("第一章 晨曦"), downloaded.text.contains("第二章 黄昏") else {
            return false
        }
        guard !downloaded.text.contains("广告") else {
            return false
        }

        let channels = ExploreURLParser.channels(from: source.exploreRule.urlTemplate)
        guard let channel = channels.first else { return false }
        let explored = try await catalog.explore(channelURL: channel.urlTemplate, selections: ["分类": "21"], page: 1)
        guard explored.count == 1, explored[0].title == "灯塔传说", explored[0].author == "守塔人" else {
            return false
        }

        return true
    }

    /// 搜索走 $.data.list、正文走 $.chapter.content 的 JSON 接口源。
    private nonisolated static func probeJSONSource() async throws -> Bool {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let searchJSON = "{\"data\":{\"list\":[{\"title\":\"JSON书\",\"author\":\"作者甲\",\"url\":\"https://catalog.test/j/1\"}]}}"
        let detailHTML = "<h1>JSON书</h1><span class=\"author\">作者甲</span><div class=\"chapters\"><a href=\"/j/1/c1\">第一章</a></div>"
        let c1JSON = "{\"chapter\":{\"content\":\"这是JSON正文内容。\"}}"

        CatalogURLStub.setRoutes([
            "/search": (200, Data(searchJSON.utf8)),
            "/j/1": (200, Data(detailHTML.utf8)),
            "/j/1/c1": (200, Data(c1JSON.utf8))
        ])

        let source = UniversalBookSource(
            kind: .legado,
            name: "JSON源",
            sourceURL: "https://catalog.test",
            searchRule: SourceSearchRule(
                urlTemplate: "https://catalog.test/search?keyword={{key}}",
                listSelector: "$.data.list"
            ),
            tocRule: SourceTocRule(
                listSelector: ".chapters a",
                nameSelector: "text",
                urlSelector: "href"
            ),
            contentRule: SourceContentRule(
                contentSelector: "$.chapter.content"
            )
        )

        let catalog = RuleBasedBookCatalog(recordID: "json-test", source: source, session: session)
        let found = try await catalog.search(query: "任意")
        guard found.count == 1, found[0].title == "JSON书" else { return false }
        let opening = try await catalog.fetchOpening(bookID: found[0].id)
        guard opening.openingBody.contains("这是JSON正文内容。") else { return false }
        return true
    }

    /// 详情页没有目录。目录在把 .htm 换成 / 的地址上，而且最新章节排在前面。
    private nonisolated static func probeShubaBook(recordID: String, source: UniversalBookSource) async throws -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let detail = """
        <h1>灯塔传说</h1>
        <div class="booknav2"><a href="/author/1">守塔人</a></div>
        """
        let catalog = """
        <div id="catalog"><ul>
          <li data-num="2"><a href="/txt/88/2">第2章 黄昏</a></li>
          <li data-num="1"><a href="/txt/88/1">第1章 晨曦</a></li>
          <li data-num="0"><a href="/book/88.htm">灯塔传说目录</a></li>
        </ul></div>
        """
        let first = """
        <div class="txtnav">
          <h1>第1章 晨曦</h1>
          <div class="txtinfo">作者：守塔人</div>
          <div id="txtright">广告位</div>
          清晨的雾气笼罩着海岸。
          <br>69书吧 www.69shuba.com
        </div>
        """
        let second = """
        <div class="txtnav">
          <h1>第2章 黄昏</h1>
          <div class="txtinfo">作者：守塔人</div>
          落日把海面染成了金色。
        </div>
        """
        CatalogURLStub.setRoutes([
            "/book/88.htm": (200, Data(detail.utf8)),
            "/book/88": (200, Data(catalog.utf8)),
            "/txt/88/1": (200, Data(first.utf8)),
            "/txt/88/2": (200, Data(second.utf8))
        ])
        let downloader = RuleBasedBookCatalog(recordID: recordID, source: source, session: session)
        let fetched = try await downloader.fetchText(bookID: "https://www.69shuba.com/book/88.htm", progress: nil)
        if fetched.title != "灯塔传说" {
            return "69书吧书名不符 \(fetched.title)"
        }
        guard let dawn = fetched.text.range(of: "第1章 晨曦"),
              let dusk = fetched.text.range(of: "第2章 黄昏"),
              dawn.lowerBound < dusk.lowerBound else {
            return "69书吧章节顺序不符"
        }
        if !fetched.text.contains("清晨的雾气笼罩着海岸。") || !fetched.text.contains("落日把海面染成了金色。") {
            return "69书吧没有抓到正文"
        }
        if fetched.text.contains("广告位") || fetched.text.contains("69书吧") || fetched.text.contains("灯塔传说目录") {
            return "69书吧正文混进了广告或目录链接"
        }
        let opening = try await downloader.fetchOpening(bookID: "https://www.69shuba.com/book/88.htm")
        if opening.chapters.count != 2 {
            return "69书吧目录章数不符 \(opening.chapters.count)"
        }
        if !opening.text.contains("清晨的雾气笼罩着海岸。") || opening.text.contains("落日把海面染成了金色。") {
            return "点开 69书吧应当只带第一章"
        }
        let next = try await downloader.fetchChapterText(url: opening.chapters[1].url)
        if !next.contains("落日把海面染成了金色。") || next.contains("清晨的雾气笼罩着海岸。") {
            return "69书吧下一章正文不符"
        }
        return nil
    }

    /// 详情页没有完整目录。目录在 div.gongneng 指向的 ul.info。正文用 br 分行，两页写在同一个 #txt 里。
    private nonisolated static func probeBiqu365Book(recordID: String, source: UniversalBookSource) async throws -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let detail = """
        <h1>词条修仙</h1>
        <div class="gongneng">
          <span><a href="/newbook/082952/">全部章节目录</a></span>
          <span><a href="javascript:void(0)">加入书架</a></span>
        </div>
        <ul class="newchapter"><li><a href="/chapter/082952/2.html">第2章 后写的</a></li></ul>
        """
        let catalog = """
        <ul class="info">
          <li><a href="/chapter/082952/1.html">第1章 开局</a></li>
          <li><a href="/chapter/082952/2.html">第2章 后写的</a></li>
        </ul>
        """
        let first = """
        <div id="txt" class="txt">
          <p style="font-weight:bold";>一秒记住【笔趣阁】biquge365.net，更新快，无弹窗！</p><br>
          &nbsp;&nbsp;&nbsp;&nbsp;第1章 开局(第1/2页)<br/>
          &nbsp;&nbsp;&nbsp;&nbsp;开局只有一条大裤衩。<br/>
          &nbsp;&nbsp;&nbsp;&nbsp;（本章未完，请点击下一页继续阅读）第1章 开局(第2/2页)<br/>
          &nbsp;&nbsp;&nbsp;&nbsp;海风灌进裤管。<br/>
        </div>
        """
        let second = """
        <div id="txt"><p>一秒记住【笔趣阁】biquge365.net，更新快，无弹窗！</p><br>&nbsp;&nbsp;&nbsp;&nbsp;灯塔还亮着。</div>
        """
        CatalogURLStub.setRoutes([
            "/book/082952": (200, Data(detail.utf8)),
            "/book/082952/": (200, Data(detail.utf8)),
            "/newbook/082952": (200, Data(catalog.utf8)),
            "/newbook/082952/": (200, Data(catalog.utf8)),
            "/chapter/082952/1.html": (200, Data(first.utf8)),
            "/chapter/082952/2.html": (200, Data(second.utf8))
        ])
        let downloader = RuleBasedBookCatalog(recordID: recordID, source: source, session: session)
        let opening = try await downloader.fetchOpening(bookID: "https://www.biquge365.net/book/082952/")
        if opening.title != "词条修仙" {
            return "笔趣阁365书名不符 \(opening.title)"
        }
        if opening.chapters.count != 2 || opening.chapters.first?.title != "第1章 开局" {
            return "笔趣阁365目录不符 \(opening.chapters.map(\.title))"
        }
        guard let pants = opening.text.range(of: "开局只有一条大裤衩。"),
              let wind = opening.text.range(of: "海风灌进裤管。"),
              pants.upperBound < wind.lowerBound else {
            return "笔趣阁365两页顺序不符 \(opening.text)"
        }
        if opening.text.contains("开局只有一条大裤衩。 海风灌进裤管。") {
            return "笔趣阁365正文被连成一段 \(opening.text)"
        }
        if opening.text.contains("笔趣阁") || opening.text.contains("本章未完") || opening.text.contains("第1/2页") || opening.text.contains("第2/2页") {
            return "笔趣阁365正文混进了水印或分页 \(opening.text)"
        }
        if opening.text.contains("灯塔还亮着") {
            return "点开笔趣阁365应当只带第一章"
        }
        let next = try await downloader.fetchChapterText(url: opening.chapters[1].url)
        if !next.contains("灯塔还亮着。") || next.contains("笔趣阁") || next.contains("大裤衩") {
            return "笔趣阁365下一章正文不符 \(next)"
        }
        return nil
    }

    /// 横幅在前、第1章在后时，打开的是第1章，横幅里多出来的章补到目录末尾。没开这个开关时仍按页面顺序。
    private nonisolated static func probeOpeningChapterOrder() async throws -> String? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let detail = """
        <h1>横幅测试</h1>
        <div id="list">
          <dd><a href="/banner/3.html">第3章 只在横幅</a></dd>
          <dd><a href="/banner/1.html">第 1 章 开端</a></dd>
          <dd><a href="/banner/2.html">第2章 接着</a></dd>
        </div>
        """
        let first = "<div id=\"content\">开端写在第一章。</div>"
        let second = "<div id=\"content\">接着写下去。</div>"
        let third = "<div id=\"content\">横幅里的句子。</div>"
        CatalogURLStub.setRoutes([
            "/bannerbook/9": (200, Data(detail.utf8)),
            "/banner/1.html": (200, Data(first.utf8)),
            "/banner/2.html": (200, Data(second.utf8)),
            "/banner/3.html": (200, Data(third.utf8))
        ])

        func source(startsAtFirst: Bool) -> UniversalBookSource {
            UniversalBookSource(
                kind: .legado,
                name: "横幅目录",
                sourceURL: "https://banner.test",
                searchRule: SourceSearchRule(urlTemplate: "https://banner.test/?keyword={{key}}"),
                tocRule: SourceTocRule(
                    listSelector: "#list a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: startsAtFirst
                ),
                contentRule: SourceContentRule(contentSelector: "#content@text")
            )
        }

        let ordered = RuleBasedBookCatalog(recordID: "banner-order", source: source(startsAtFirst: true), session: session)
        let opening = try await ordered.fetchOpening(bookID: "https://banner.test/bannerbook/9")
        if opening.chapters.count != 3
            || opening.chapters[0].title != "第 1 章 开端"
            || opening.chapters[2].title != "第3章 只在横幅" {
            return "横幅目录没有从第1章排到补上的末章 \(opening.chapters.map(\.title))"
        }
        if !opening.text.contains("开端写在第一章。") || opening.text.contains("横幅里的句子") {
            return "横幅目录打开的不是第一章 \(opening.text)"
        }
        let kept = RuleBasedBookCatalog(recordID: "banner-keep", source: source(startsAtFirst: false), session: session)
        let original = try await kept.fetchOpening(bookID: "https://banner.test/bannerbook/9")
        if original.chapters.first?.title != "第3章 只在横幅" || !original.text.contains("横幅里的句子") {
            return "没开从第1章开始时目录被改写了 \(original.chapters.map(\.title))"
        }
        return nil
    }

    private nonisolated struct SourceProbe: Sendable {
        var sampleTitle = ""
        var sampleAuthor = ""
        var sampleID = ""
        var sampleMissed = false
        var sampleMissing = false
        var sampleFetchedTitle = ""
        var sampleText = ""
        var remoteTitle = ""
        var remoteID = ""
        var remoteFetchedTitle = ""
        var remoteText = ""
        var openingText = ""
        var openingCount = 0
        var openingNext = ""
        var marks: [String] = []
        var missingIsNotFound = false
        var badJSON = false
    }

    private nonisolated static func probeCatalogs() async throws -> SourceProbe {
        var probe = SourceProbe()
        let sample = SampleBookCatalog()
        let found = try await sample.search(query: "灯塔")
        probe.sampleTitle = found.first?.title ?? ""
        probe.sampleAuthor = found.first?.author ?? ""
        probe.sampleID = found.first?.id ?? ""
        probe.sampleMissed = try await sample.search(query: "没有这本书xyz").isEmpty
        let fetched = try await sample.fetchText(bookID: "lighthouse", progress: nil)
        probe.sampleFetchedTitle = fetched.title
        probe.sampleText = fetched.text
        do {
            _ = try await sample.fetchText(bookID: "missing", progress: nil)
        } catch let error as SourceError {
            if case .notFound = error { probe.sampleMissing = true }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogURLStub.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let root = URL(string: "https://catalog.test/v1")!
        CatalogURLStub.setRoutes([
            "/v1/search": (200, Data(#"{"books":[{"id":"demo","title":"海岸来信","author":"林书","summary":"一封没有地址的信"}]}"#.utf8)),
            "/v1/books/demo": (200, Data(#"{"id":"demo","title":"海岸来信","author":"林书","summary":"一封没有地址的信","chapters":[{"id":"c1","title":"第一章 来信"},{"id":"c2","title":"第二章 回信"}]}"#.utf8)),
            "/v1/books/demo/chapters/c1": (200, Data(#"{"id":"c1","title":"第一章 来信","content":"信封是湿的。"}"#.utf8)),
            "/v1/books/demo/chapters/c2": (200, Data(#"{"id":"c2","title":"第二章 回信","content":"灯塔亮了一夜。"}"#.utf8))
        ])
        let remote = RemoteBookCatalog(id: "test", name: "测试", baseURL: root, session: session)
        let remoteFound = try await remote.search(query: "海岸")
        probe.remoteTitle = remoteFound.first?.title ?? ""
        probe.remoteID = remoteFound.first?.id ?? ""
        let opening = try await remote.fetchOpening(bookID: "demo")
        probe.openingText = opening.text
        probe.openingCount = opening.chapters.count
        if opening.chapters.count > 1 {
            probe.openingNext = try await remote.fetchChapterText(url: opening.chapters[1].url)
        }
        let marks = MarkList()
        let remoteText = try await remote.fetchText(bookID: "demo") { done, total in
            marks.values.append("\(done)/\(total)")
        }
        probe.marks = marks.values
        probe.remoteFetchedTitle = remoteText.title
        probe.remoteText = remoteText.text

        CatalogURLStub.setRoutes(["/v1/books/missing": (404, Data("{}".utf8))])
        do {
            _ = try await remote.fetchText(bookID: "missing", progress: nil)
        } catch let error as SourceError {
            if case .notFound = error { probe.missingIsNotFound = true }
        }

        CatalogURLStub.setRoutes(["/v1/search": (200, Data("nope".utf8))])
        do {
            _ = try await remote.search(query: "海岸")
        } catch let error as SourceError {
            if case .badResponse = error { probe.badJSON = true }
        }
        return probe
    }

    private nonisolated final class MarkList: @unchecked Sendable {
        var values: [String] = []
    }

    private struct ProbeFailure: Error, CustomStringConvertible {
        var description: String
    }

    private nonisolated final class StoredResultBox<T: Sendable>: @unchecked Sendable {
        var value: T?
        var failure: String?
    }

    private static func finishAsync<T: Sendable>(_ body: @escaping @Sendable () async throws -> T) -> Result<T, ProbeFailure> {
        let box = StoredResultBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                box.value = try await body()
            } catch {
                box.failure = String(describing: error)
            }
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 8) != .success {
            return .failure(ProbeFailure(description: "超时"))
        }
        if let value = box.value {
            return .success(value)
        }
        return .failure(ProbeFailure(description: box.failure ?? "没有结果"))
    }

    private static func checkEpub(_ errors: inout [String]) {
        let marked = ChapterSplitter.forcedHeadingPrefix + "Chapter 9: The long road goes on past the gate"
        if !ChapterSplitter.isHeading(marked)
            || ChapterSplitter.displayTitle(marked) != "Chapter 9: The long road goes on past the gate" {
            errors.append("EPUB 强制标题没有被识别")
        }
        if ChapterSplitter.isHeading("Chapter 9: The long road goes on past the gate") {
            errors.append("带标点的长标题不该被普通规则认成章节")
        }
        do {
            let book = try EpubParser.parse(sampleEpub())
            if book.title != "豆豆 EPUB" || book.author != "测试作者" {
                errors.append("EPUB 书名或作者不符 \(book.title) / \(book.author)")
            }
            if book.text.contains("封面不要进来") {
                errors.append("EPUB 把非正文封面读进来了")
            }
            let slices = ChapterSplitter.split(book.text, fallbackTitle: book.title)
            let titles = slices.map(\.title)
            if titles != ["第一章 雨", "终章：风", "序章", "Chapter 3: End"] {
                errors.append("EPUB 章节不符 \(titles)")
            }
            for needle in ["正文甲，下了雨。", "第二段。", "正文乙，起了风。", "序的正文。", "结尾。"] where !book.text.contains(needle) {
                errors.append("EPUB 正文缺少 \(needle)")
            }
            if let wind = slices.first(where: { $0.title == "终章：风" }) {
                let body = ChapterSplitter.substring(book.text, start: wind.bodyStart, end: wind.bodyEnd)
                if body.contains("终章") {
                    errors.append("EPUB 章节正文重复了标题")
                }
            }
        } catch {
            errors.append("EPUB 解析失败 \((error as? LocalizedError)?.errorDescription ?? String(describing: error))")
        }

        do {
            let headed = try EpubParser.parse(headingEpub())
            let titles = ChapterSplitter.split(headed.text, fallbackTitle: headed.title).map(\.title)
            if titles != ["Chapter 1: Rain", "Chapter 2: Wind"]
                || !headed.text.contains("甲的正文")
                || !headed.text.contains("乙的正文") {
                errors.append("同一文件里的标题没有拆成章节 \(titles)")
            }
        } catch {
            errors.append("标题拆章失败 \((error as? LocalizedError)?.errorDescription ?? String(describing: error))")
        }

        do {
            let legacy = try EpubParser.parse(ncxEpub())
            let titles = ChapterSplitter.split(legacy.text, fallbackTitle: legacy.title).map(\.title)
            if legacy.title != "旧书" || titles != ["楔子"] || !legacy.text.contains("旧目录正文") {
                errors.append("NCX 目录没有成为章节 \(titles)")
            }
        } catch {
            errors.append("NCX EPUB 解析失败 \((error as? LocalizedError)?.errorDescription ?? String(describing: error))")
        }

        do {
            let archive = try ZipArchive.open(deflateZip())
            let hello = try archive.file("hello.txt")
            let blob = try archive.file("blob.txt")
            let expectedBlob = Data(String(repeating: "甲乙丙丁戊己庚辛。", count: 300).utf8)
            if hello != Data("你好，章节。".utf8) || blob != expectedBlob {
                errors.append("EPUB 的 deflate 没有解开")
            }
        } catch {
            errors.append("deflate 解压失败 \(error)")
        }

        do {
            _ = try EpubParser.parse(Data("不是电子书".utf8))
            errors.append("坏 EPUB 应当失败")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            if message != "这本 EPUB 打不开" {
                errors.append("坏 EPUB 的提示不符 \(message)")
            }
        }

        do {
            _ = try EpubParser.parse(encryptedEpub())
            errors.append("加密 EPUB 应当失败")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? ""
            if message != "这本 EPUB 加了密，打不开" {
                errors.append("加密 EPUB 的提示不符 \(message)")
            }
        }
    }

    private static func sampleEpub() -> Data {
        let container = """
        <?xml version="1.0" encoding="utf-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">
          <metadata>
            <dc:title>豆豆 EPUB</dc:title>
            <dc:creator opf:role="aut">测试作者</dc:creator>
            <dc:language>zh-CN</dc:language>
          </metadata>
          <manifest>
            <item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>
            <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/>
            <item id="split" href="split.xhtml" media-type="application/xhtml+xml"/>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
          </manifest>
          <spine>
            <itemref idref="cover" linear="no"/>
            <itemref idref="c1"/>
            <itemref idref="c2"/>
            <itemref idref="split"/>
          </spine>
        </package>
        """
        let cover = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>封面不要进来</p></body></html>"
        let c1 = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>第一章 雨</title></head><body><h1>第一章 雨</h1><p>正文甲，下了雨。</p><p>第二段。</p></body></html>"
        let c2 = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>终章：风</h1><p>正文乙，起了风。</p></body></html>"
        let split = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><section id=\"a\"><h2>序章</h2><p>序的正文。</p></section><section id=\"b\"><h2>Chapter 3: End</h2><p>结尾。</p></section></body></html>"
        let nav = """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
          <body><nav epub:type="toc"><ol>
            <li><a href="c1.xhtml">第一章 雨</a></li>
            <li><a href="c2.xhtml">终章：风</a></li>
            <li><a href="split.xhtml#a">序章</a></li>
            <li><a href="split.xhtml#b">Chapter 3: End</a></li>
          </ol></nav></body>
        </html>
        """
        return zipParts([
            ZipPart(name: "mimetype", plain: Data("application/epub+zip".utf8)),
            ZipPart(name: "META-INF/container.xml", plain: Data(container.utf8)),
            ZipPart(name: "OEBPS/book.opf", plain: Data(opf.utf8)),
            ZipPart(name: "OEBPS/cover.xhtml", plain: Data(cover.utf8)),
            ZipPart(name: "OEBPS/c1.xhtml", plain: Data(c1.utf8)),
            ZipPart(name: "OEBPS/c2.xhtml", plain: Data(c2.utf8), compressed: hexBytes("b3b1afc8cd51284b2d2acecccfb35532d433505248cd4bce4fc9cc4bb7552a2d49d3b550b2b7e3b2c928012a032acd2bb655ca282929b0d2d72f2f2fd72b37d6cb2f4ad737b4b4b4d4af00a951b2b349ca4fa9b4b3c930b47bbebbe3f9ea05eff7cc7ab9b8cf461f28605360f76cede267d3da9fec9cf97e4fcf8baddb9fec6a034a3e6e68b2d12fb0b3d18768d50719640700")),
            ZipPart(name: "OEBPS/split.xhtml", plain: Data(split.utf8)),
            ZipPart(name: "OEBPS/nav.xhtml", plain: Data(nav.utf8)),
        ])
    }

    private static func headingEpub() -> Data {
        let container = """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="3.0">
          <metadata><dc:title>标题拆章</dc:title><dc:creator>豆豆</dc:creator></metadata>
          <manifest><item id="c" href="c.xhtml" media-type="application/xhtml+xml"/></manifest>
          <spine><itemref idref="c"/></spine>
        </package>
        """
        let chapter = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Chapter 1: Rain</h1><p>甲的正文。</p><h1>Chapter 2: Wind</h1><p>乙的正文。</p></body></html>"
        return zipParts([
            ZipPart(name: "mimetype", plain: Data("application/epub+zip".utf8)),
            ZipPart(name: "META-INF/container.xml", plain: Data(container.utf8)),
            ZipPart(name: "book.opf", plain: Data(opf.utf8)),
            ZipPart(name: "c.xhtml", plain: Data(chapter.utf8)),
        ])
    }

    private static func ncxEpub() -> Data {
        let container = """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="2.0">
          <metadata><dc:title>旧书</dc:title><dc:creator>旧作者</dc:creator></metadata>
          <manifest>
            <item id="c" href="c.xhtml" media-type="application/xhtml+xml"/>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
          </manifest>
          <spine toc="ncx"><itemref idref="c"/></spine>
        </package>
        """
        let chapter = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>旧目录正文。</p></body></html>"
        let ncx = """
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">
          <navMap>
            <navPoint id="n1" playOrder="1">
              <navLabel><text>楔子</text></navLabel>
              <content src="c.xhtml"/>
            </navPoint>
          </navMap>
        </ncx>
        """
        return zipParts([
            ZipPart(name: "mimetype", plain: Data("application/epub+zip".utf8)),
            ZipPart(name: "META-INF/container.xml", plain: Data(container.utf8)),
            ZipPart(name: "book.opf", plain: Data(opf.utf8)),
            ZipPart(name: "c.xhtml", plain: Data(chapter.utf8)),
            ZipPart(name: "toc.ncx", plain: Data(ncx.utf8)),
        ])
    }

    private static func encryptedEpub() -> Data {
        let container = """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="2.0">
          <metadata><dc:title>密文</dc:title></metadata>
          <manifest><item id="c" href="c.xhtml" media-type="application/xhtml+xml"/></manifest>
          <spine><itemref idref="c"/></spine>
        </package>
        """
        return zipParts([
            ZipPart(name: "mimetype", plain: Data("application/epub+zip".utf8)),
            ZipPart(name: "META-INF/container.xml", plain: Data(container.utf8)),
            ZipPart(name: "book.opf", plain: Data(opf.utf8)),
            ZipPart(name: "c.xhtml", plain: Data("<p>秘密</p>".utf8), encrypted: true),
        ])
    }

    private static func deflateZip() -> Data {
        zipParts([
            ZipPart(
                name: "hello.txt",
                plain: Data("你好，章节。".utf8),
                compressed: hexBytes("7bb277c1d3a57bdfefe979be7ac18baea6c70d4d00")
            ),
            ZipPart(
                name: "blob.txt",
                plain: Data(String(repeating: "甲乙丙丁戊己庚辛。", count: 300).utf8),
                compressed: hexBytes("edc9b91140400000c0d69dc88825a882e48e4033ee510645087766b36dd39e8f39a74fa8c358e256cee5b9d6bbeb9b524a29a594524a29a594524a29a594524a29a5feab17")
            ),
        ])
    }

    private struct ZipPart {
        var name: String
        var plain: Data
        var compressed: Data? = nil
        var encrypted: Bool = false
    }

    private static func zipParts(_ parts: [ZipPart]) -> Data {
        var local = Data()
        var central = Data()
        for part in parts {
            let name = Data(part.name.utf8)
            let payload = part.compressed ?? part.plain
            let method: UInt16 = part.compressed == nil ? 0 : 8
            var flags: UInt16 = 1 << 11
            if part.encrypted { flags |= 1 }
            let offset = UInt32(local.count)
            append32(0x04034B50, to: &local)
            append16(20, to: &local)
            append16(flags, to: &local)
            append16(method, to: &local)
            append16(0, to: &local)
            append16(0, to: &local)
            append32(zipCRC(part.plain), to: &local)
            append32(UInt32(payload.count), to: &local)
            append32(UInt32(part.plain.count), to: &local)
            append16(UInt16(name.count), to: &local)
            append16(0, to: &local)
            local.append(name)
            local.append(payload)

            append32(0x02014B50, to: &central)
            append16(20, to: &central)
            append16(20, to: &central)
            append16(flags, to: &central)
            append16(method, to: &central)
            append16(0, to: &central)
            append16(0, to: &central)
            append32(zipCRC(part.plain), to: &central)
            append32(UInt32(payload.count), to: &central)
            append32(UInt32(part.plain.count), to: &central)
            append16(UInt16(name.count), to: &central)
            append16(0, to: &central)
            append16(0, to: &central)
            append16(0, to: &central)
            append16(0, to: &central)
            append32(0, to: &central)
            append32(offset, to: &central)
            central.append(name)
        }
        let directoryOffset = UInt32(local.count)
        var archive = local
        archive.append(central)
        append32(0x06054B50, to: &archive)
        append16(0, to: &archive)
        append16(0, to: &archive)
        append16(UInt16(parts.count), to: &archive)
        append16(UInt16(parts.count), to: &archive)
        append32(UInt32(central.count), to: &archive)
        append32(directoryOffset, to: &archive)
        append16(0, to: &archive)
        return archive
    }

    private static func zipCRC(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask: UInt32 = (crc & 1) == 1 ? 0xEDB8_8320 : 0
                crc = (crc >> 1) ^ mask
            }
        }
        return ~crc
    }

    private static func append16(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8(value >> 8))
    }

    private static func append32(_ value: UInt32, to data: inout Data) {
        var remaining = value
        for _ in 0..<4 {
            data.append(UInt8(remaining & 0xFF))
            remaining >>= 8
        }
    }

    private static func checkBookSearch(_ errors: inout [String]) {
        if BookSearch.shelfHit(title: "灯塔邮局", author: "豆豆", query: "  ") {
            errors.append("空白关键词不该命中书架")
        }
        if !BookSearch.shelfHit(title: "灯塔邮局", author: "豆豆", query: "灯塔")
            || !BookSearch.shelfHit(title: "灯塔邮局", author: "豆豆", query: "豆") {
            errors.append("书架搜索没有命中书名或作者")
        }
        let suiteName = "doudou.search.logic.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            errors.append("搜索历史无法建立测试存储")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var history = BookSearchHistory.remember(" 灯塔 ", defaults: defaults)
        history = BookSearchHistory.remember("完美世界", defaults: defaults)
        history = BookSearchHistory.remember("灯塔", defaults: defaults)
        if history != ["灯塔", "完美世界"] {
            errors.append("搜索历史没有去重或没有把最近的词放到前面 \(history)")
        }
        history = BookSearchHistory.remember("Light", defaults: defaults)
        history = BookSearchHistory.remember("light", defaults: defaults)
        if history.first != "light" || history.filter({ $0.caseInsensitiveCompare("light") == .orderedSame }).count != 1 {
            errors.append("搜索历史大小写没有合并 \(history)")
        }
        for index in 0..<14 {
            history = BookSearchHistory.remember("词\(index)", defaults: defaults)
        }
        if history.count != BookSearchHistory.limit || history.first != "词13" || history.contains("灯塔") {
            errors.append("搜索历史没有只保留最近 \(BookSearchHistory.limit) 条 \(history)")
        }
        BookSearchHistory.clear(defaults: defaults)
        if !BookSearchHistory.load(defaults: defaults).isEmpty {
            errors.append("清空搜索历史失败")
        }

        let kept = SourceSearchBatch(sourceID: "a", sourceName: "甲", phase: .books([
            CatalogBook(id: "1", title: "灯塔", author: "", summary: "")
        ]))
        let empty = SourceSearchBatch(sourceID: "b", sourceName: "乙", phase: .books([]))
        let waiting = SourceSearchBatch(sourceID: "c", sourceName: "丙", phase: .searching)
        let failed = SourceSearchBatch(sourceID: "d", sourceName: "丁", phase: .failed("超时"))
        let listed = BookSearch.listed([kept, empty, waiting, failed]).map(\.sourceID)
        if listed != ["a", "c", "d"] {
            errors.append("没有结果的书源仍留在切换条上 \(listed)")
        }

        let outcome = finishAsync { () -> [String] in
            let box = StoredResultBox<[String]>()
            box.value = []
            await BookSearch.run(
                query: " 灯塔 ",
                sources: [
                    searchStub("fast", "快"),
                    searchStub("slow", "慢"),
                    searchStub("bad", "坏")
                ],
                concurrency: 2,
                timeout: .milliseconds(250),
                search: { source, query in
                    if source.id == "fast" {
                        if query != "灯塔" { throw SourceError.badResponse }
                        return [CatalogBook(id: "1", title: "灯塔邮局", author: "豆豆", summary: "")]
                    }
                    if source.id == "slow" {
                        try await Task.sleep(for: .seconds(30))
                        return []
                    }
                    throw SourceError.unreachable
                },
                onUpdate: { batch in
                    let mark: String
                    switch batch.phase {
                    case .books(let books):
                        mark = books.map(\.title).joined(separator: ",")
                    case .failed(let message):
                        mark = "失败:" + message
                    case .searching:
                        mark = "搜索中"
                    }
                    box.value?.append(batch.sourceID + "=" + mark)
                }
            )
            return box.value ?? []
        }
        switch outcome {
        case .failure(let failure):
            errors.append("多书源搜索没有完成 \(failure)")
        case .success(let lines):
            let text = lines.sorted().joined(separator: "|")
            if text != "bad=失败:连不上这本书源|fast=灯塔邮局|slow=失败:超时" {
                errors.append("多书源搜索结果不对 \(text)")
            }
        }

        let cancelled = finishAsync { () -> String in
            let task = Task {
                await BookSearch.run(
                    query: "灯塔",
                    sources: [searchStub("slow", "慢")],
                    timeout: .seconds(30),
                    search: { _, _ in
                        try await Task.sleep(for: .seconds(30))
                        return []
                    },
                    onUpdate: { _ in }
                )
                return "结束"
            }
            task.cancel()
            return await task.value
        }
        if case .failure(let failure) = cancelled {
            errors.append("取消搜索没有停下来 \(failure)")
        }
    }

    private nonisolated static func searchStub(_ id: String, _ name: String) -> SwitchableSource {
        SwitchableSource(
            id: id,
            name: name,
            icon: "",
            note: "",
            group: "",
            host: "",
            source: UniversalBookSource(kind: .doudou, name: name, sourceURL: "https://example.com")
        )
    }

    private static func hexBytes(_ hex: String) -> Data {
        var data = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            if let byte = UInt8(hex[index..<next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        return data
    }

    /// L2：代表性 HTML 回归样本，一次性覆盖 @js: 字面量、XPath 谓词、CSS 子选择器、@css: 前缀、|| 语义。
    private static func checkRuleEngineRegression(_ errors: inout [String]) {
        let html = """
        <html><body>
        <div class="list">
          <div class="item hot" data-id="1"><a href="/book/1">第一本</a><img src="/c1.jpg"><span class="author">作者甲</span></div>
          <div class="item" data-id="2"><a href="/book/2">第二本</a><img src="/c2.jpg"><span class="author">作者乙</span></div>
          <div class="item" data-id="3"><a href="/book/3">第三本</a><img src="/c3.jpg"><span class="author">作者丙</span></div>
        </div>
        </body></html>
        """
        let root = HTMLMiniParser.parse(html)

        // CSS 子选择器 >：div.list > div.item 应命中 3 个。
        let direct = HTMLMiniParser.queryNodes(root: root, rule: "div.list > div.item")
        if direct.count != 3 { errors.append("回归: CSS > 直接子选择器应命中 3，实际 \(direct.count)") }

        // XPath contains 谓词：class 含 hot 的应命中 1。
        let hot = HTMLMiniParser.queryNodes(root: root, rule: "//div[contains(@class,'hot')]")
        if hot.count != 1 { errors.append("回归: contains 谓词应命中 1，实际 \(hot.count)") }

        // last() 谓词：应取到第三本。
        let last = HTMLMiniParser.queryStrings(root: root, rule: "//div[@class='item'][last()]/a/text()")
        if last.first != "第三本" { errors.append("回归: last() 谓词应取第三本，实际 \(last.first ?? "nil")") }

        // @css: 前缀 + @属性：应正确取到封面地址而不把 css:.list 当属性。
        let cover = HTMLMiniParser.queryStrings(root: root, rule: "@css:div.item > img@src")
        if cover.first != "/c1.jpg" { errors.append("回归: @css: 前缀 img@src 应取 /c1.jpg，实际 \(cover.first ?? "nil")") }

        // || 回退：第一个选择器无命中时回退到第二个。
        let fallback = HTMLMiniParser.queryStrings(root: root, rule: "//div[@class='missing']/text() || //div[contains(@class,'hot')]/a/text()")
        if fallback.first != "第一本" { errors.append("回归: || 应回退到首个非空分组，实际 \(fallback.first ?? "nil")") }

        // @js: return 字面量提取。
        let jsLit = HTMLMiniParser.queryStrings(root: root, rule: "@js:return 'https://example.com/api'")
        if jsLit.first != "https://example.com/api" { errors.append("回归: @js: return 字面量提取不符，实际 \(jsLit.first ?? "nil")") }
    }

    /// xbs 解密与二进制书源导入。向量由独立 Python XXTEA 参考实现生成，钉住小端字序与尾部长度格式。
    private static func checkXBS(_ errors: inout [String]) {
        // 1. 最小向量：解密后应是指定 JSON 文本。
        let tiny = data(hex: "234496a67171b35709eb2b62ca2753cd09fa0cb6dfc899180febe7e49e532ec6b731f065262ba17198a964c42331fd8c")
        guard let tinyJSON = XBSDecoder.decryptJSON(xbs: tiny) else {
            errors.append("xbs 最小向量解密失败")
            return
        }
        let tinyText = String(data: tinyJSON, encoding: .utf8) ?? ""
        if tinyText != "{\"demo-key\":\"中文\",\"n\":42,\"list\":[1,2,3]}" {
            errors.append("xbs 最小向量解密结果不符：\(tinyText)")
        }

        // 2. 真实香色 alias 结构 xbs：解出后走既有 parse 映射为一条香色书源。
        let xiangseXBS = data(hex: "3a98eabb0285b91fe8dbaed170d6c8a83fdd713d1493d29471997bb7799d90a37d7755091a4a60150198b57985baa1580a2c5f86865ed8f9e36e57aae906a360ba7f147d20bededf59adef72bdf6e378c63f2bf431fd5d5684cb73c28b6e27887353618b0cbcad12ad3aad6201cc6a61989bf57dadbb77a5904c5799c2854b2ece72798ed3f55dd1e975de868108290ae64e230532e3fd2672885e95d91f3f6bef967a4f83663979b79cc816204cc9b79e6f26f9f6f0709bac6ce1b1b67a6bb377daf57023e83e2e664855119868857508927ea992c6ba8f6232bb05a06201607d9fbb32759fdf6b4ebba56a9264e63eedc1d97429c5c80eb5d465101c4e04aa5ad2c1b0742dc1132ebe307acf89133d15fe03f8845f840ca6ac4143d419c6df836c2cc36e6b6a330644c23b206d977d9c99bac8078f4686d4a289c19bf04fb1db9f64240700d1b0eb398fb3782d392439df4e753ebe99dd1e995b2ffb055af70fb70b16f81c9052cc27100fd98396ceb807e918102d8b2d605100857b23823f4483ac9437309afd205a442ed26d2b79fdb7de77166e5ec7b0a2ba4878742f22ee200d5c2d438c47d59d8abda177ea0956ac54c1bbd40afe0402b7e037ab7f2942bdbf03367f2d6d93394191e1d634ebba575e1d85b50cfe877dce39d868035af529e104736a17f891f7a86dd241b8bdc0259ed4fbc8891369de084c766f72b83e55fa609b6185adb27a3ee176daf1d6c7dba0bdb10a4b20c10305dc86859b57097ad08a8a58973cada2a6bc8aa020ccb7912e98bf2c8b548442e8a880cd2c7e231581b09e6c18ca3fe65f850f78092d7a41291f")
        do {
            let parsed = try BookSourceParser.parse(data: xiangseXBS)
            guard let first = parsed.first else {
                errors.append("xbs 香色向量解析为空")
                return
            }
            if first.kind != .xiangse || first.name != "测试香色源" || first.weight != 8888 {
                errors.append("xbs 香色书源元数据不符：\(first.kind) \(first.name) \(first.weight)")
            }
            if first.searchRule.listSelector != "//ul[@id='result']/li" {
                errors.append("xbs 香色书源规则选择器不符")
            }
        } catch {
            errors.append("xbs 香色向量解析失败：\(error)")
        }

        // 3. 兜底：非法长度的密文应返回 nil，不能崩溃。
        if XBSDecoder.decryptJSON(xbs: Data([0x01, 0x02, 0x03])) != nil {
            errors.append("xbs 非法长度应解密失败")
        }

        // 4. 回归：普通 JSON 文本数据走 parse(data:) 与 parse(text:) 等价。
        let jsonText = "[{\"bookSourceName\":\"回归源\",\"bookSourceUrl\":\"https://regress.test\"}]"
        do {
            let fromText = try BookSourceParser.parse(text: jsonText)
            let fromData = try BookSourceParser.parse(data: Data(jsonText.utf8))
            if fromText.first?.name != fromData.first?.name {
                errors.append("parse(data:) 文本路径与 parse(text:) 结果不一致")
            }
        } catch {
            errors.append("parse(data:) 文本回归失败：\(error)")
        }
    }

    private static func data(hex: String) -> Data {
        var data = Data()
        var hex = hex
        while hex.count >= 2 {
            let pair = hex.prefix(2)
            hex = String(hex.dropFirst(2))
            if let byte = UInt8(pair, radix: 16) {
                data.append(byte)
            }
        }
        return data
    }

    /// 书架检查更新的目录比较：新增章节数、最新章变化、空目录、源删章兜底。
    private static func checkBookUpdateComparison(_ errors: inout [String]) {        let one = [RemoteChapterRef(title: "第1章", url: "/c1")]
        let two = [
            RemoteChapterRef(title: "第1章", url: "/c1"),
            RemoteChapterRef(title: "第2章", url: "/c2")
        ]

        // 远端多一章：有更新，新章数 1，最新章名为远端最后一章。
        let grown = BookUpdateComparison.compare(local: one, remote: two)
        if grown.newChapterCount != 1 || !grown.hasUpdate || grown.latestTitle != "第2章" {
            errors.append("检查更新: 远端多一章判定不符 \(grown)")
        }

        // 目录完全一致：无更新。
        let same = BookUpdateComparison.compare(local: two, remote: two)
        if same.hasUpdate || same.newChapterCount != 0 {
            errors.append("检查更新: 目录一致应无更新 \(same)")
        }

        // 章节数相同但最新章名变了：仍算有更新，新章数为 0。
        let renamed = [
            RemoteChapterRef(title: "第1章", url: "/c1"),
            RemoteChapterRef(title: "终章", url: "/c2")
        ]
        let changed = BookUpdateComparison.compare(local: two, remote: renamed)
        if !changed.hasUpdate || changed.newChapterCount != 0 {
            errors.append("检查更新: 最新章名变化判定不符 \(changed)")
        }

        // 远端目录为空：不算更新。
        let empty = BookUpdateComparison.compare(local: two, remote: [])
        if empty.hasUpdate { errors.append("检查更新: 远端空目录不应判为更新") }

        // 远端比本地少章（源删章）：不计数为新章节。
        let shrunk = BookUpdateComparison.compare(local: two, remote: one)
        if shrunk.newChapterCount != 0 { errors.append("检查更新: 源删章不应计为新章节 \(shrunk)") }
    }

    /// 点按区域：左 30% 翻上一页、右 30% 翻下一页、中间唤出/收起工具栏。
    private static func checkReaderTapZones(_ errors: inout [String]) {
        if ReaderEngine.tapAction(xFraction: 0.05) != .prevPage {
            errors.append("点按区域: 左侧应翻上一页")
        }
        if ReaderEngine.tapAction(xFraction: 0.30) != .toggleChrome {
            errors.append("点按区域: 30% 边界应属唤出区")
        }
        if ReaderEngine.tapAction(xFraction: 0.50) != .toggleChrome {
            errors.append("点按区域: 中间应唤出工具栏")
        }
        if ReaderEngine.tapAction(xFraction: 0.70) != .toggleChrome {
            errors.append("点按区域: 70% 边界应属唤出区")
        }
        if ReaderEngine.tapAction(xFraction: 0.95) != .nextPage {
            errors.append("点按区域: 右侧应翻下一页")
        }
    }

    /// 翻页转场调度：转场在飞时不许再改页面，新目标合并排队，落定后一次性取出。
    private static func checkPageTurnFlow(_ errors: inout [String]) {
        // 空闲：请求立即应用，动画意图原样传出。
        var idle = PageTurnFlow()
        if idle.request(ReaderPosition(chapterIndex: 0, pageIndex: 1), revision: 3, animated: true) != .apply(animated: true) {
            errors.append("翻页调度: 空闲时请求应立即应用")
        }
        if idle.pending != nil {
            errors.append("翻页调度: 空闲时不应产生排队")
        }
        // 跟手（或动画）期间：只排队，不许再起第二段转场。
        var flow = PageTurnFlow()
        flow.beginInteractive()
        if flow.request(ReaderPosition(chapterIndex: 0, pageIndex: 1), revision: 3, animated: false) != .queued {
            errors.append("翻页调度: 跟手期间请求应排队")
        }
        // 连点合并到最后一页，动画意图取并集（用户已经按下的那一次不能丢）。
        if flow.request(ReaderPosition(chapterIndex: 0, pageIndex: 2), revision: 3, animated: true) != .queued {
            errors.append("翻页调度: 跟手期间后续请求应继续合并排队")
        }
        if flow.pending?.position != ReaderPosition(chapterIndex: 0, pageIndex: 2) || flow.pending?.animated != true {
            errors.append("翻页调度: 排队应保留最终落点与动画意图 \(String(describing: flow.pending))")
        }
        // 后台整章排版回写：位置没变、只有版本号变，同样要能排队。
        if flow.request(ReaderPosition(chapterIndex: 0, pageIndex: 2), revision: 4, animated: false) != .queued {
            errors.append("翻页调度: 排版版本变化应排队")
        }
        if flow.pending?.revision != 4 {
            errors.append("翻页调度: 排队应取最新排版版本")
        }
        // 两段转场必须各自解除才算空闲：跟手结束但动画还在飞时不许落页。
        flow.endInteractive()
        flow.beginAnimated()
        if !flow.isBusy {
            errors.append("翻页调度: 动画播放中仍应视为占用")
        }
        flow.endAnimated()
        if flow.isBusy {
            errors.append("翻页调度: 两段转场都结束后应解除占用")
        }
        guard let request = flow.takePending() else {
            errors.append("翻页调度: 落定后应能取出排队请求")
            return
        }
        if request.position != ReaderPosition(chapterIndex: 0, pageIndex: 2) || request.revision != 4 || !request.animated {
            errors.append("翻页调度: 取出的排队请求与预期不符")
        }
        if flow.pending != nil {
            errors.append("翻页调度: 排队取出后应清空")
        }
        // 兜底：UIKit 不回调收尾时强制解除占用，排队仍需补落。
        var stuck = PageTurnFlow()
        stuck.beginInteractive()
        _ = stuck.request(ReaderPosition(chapterIndex: 1, pageIndex: 0), revision: 9, animated: false)
        stuck.forceIdle()
        if stuck.isBusy || stuck.takePending()?.position != ReaderPosition(chapterIndex: 1, pageIndex: 0) {
            errors.append("翻页调度: 强制解除占用后排队仍应可落位")
        }
        // 切换翻页模式会重建控制器，旧占用与旧排队一起作废。
        var switched = PageTurnFlow()
        switched.beginAnimated()
        _ = switched.request(ReaderPosition(chapterIndex: 0, pageIndex: 5), revision: 1, animated: true)
        switched.reset()
        if switched.isBusy || switched.pending != nil {
            errors.append("翻页调度: reset 后占用与排队都应清空")
        }
        // 程序化翻页的动画意图：仿真模式把 curl 只留给手指跟手，点按/自动翻页/朗读即时落页；
        // 「无」模式任何场合都不出动画；左右/上下滑动仍可播转场。
        if PageTurnFlow.programmaticAnimationAllowed(for: .curl) {
            errors.append("翻页调度: 仿真模式程序化翻页应即时落页")
        }
        if PageTurnFlow.programmaticAnimationAllowed(for: .none) {
            errors.append("翻页调度: 「无」模式不应播动画")
        }
        for mode in [PageTurnMode.cover, .horizontal, .vertical] where !PageTurnFlow.programmaticAnimationAllowed(for: mode) {
            errors.append("翻页调度: \(mode.rawValue) 模式程序化翻页应播动画")
        }
    }

    /// 全本缓存计划：断点续下跳过已落盘章节；字节格式化。
    private static func checkBookCachePlan(_ errors: inout [String]) {
        // 总 10 章、已落盘 0、1：待下载 2..<10。
        let pending = BookCachePlan.pendingIndices(total: 10, downloaded: [0, 1])
        if pending != [2, 3, 4, 5, 6, 7, 8, 9] {
            errors.append("缓存计划: 跳过已落盘章节不符 \(pending)")
        }
        // 全部已落盘：待下载为空。
        let empty = BookCachePlan.pendingIndices(total: 3, downloaded: [0, 1, 2])
        if !empty.isEmpty { errors.append("缓存计划: 全已落盘应无待下载 \(empty)") }
        // 空目录：待下载为空。
        let none = BookCachePlan.pendingIndices(total: 0, downloaded: [])
        if !none.isEmpty { errors.append("缓存计划: 空目录应无待下载") }
        // 落盘集合含总章数之外的下标（换源残留）：不应崩，只取总章数内。
        let stale = BookCachePlan.pendingIndices(total: 2, downloaded: [0, 55])
        if stale != [1] { errors.append("缓存计划: 换源残留下标处理不符 \(stale)") }

        if ByteFormat.string(512) != "512 B" { errors.append("字节格式化: B 级不符 \(ByteFormat.string(512))") }
        if ByteFormat.string(2048) != "2.0 KB" { errors.append("字节格式化: KB 级不符 \(ByteFormat.string(2048))") }
        if !ByteFormat.string(5 * 1024 * 1024).hasSuffix("MB") { errors.append("字节格式化: MB 级不符 \(ByteFormat.string(5 * 1024 * 1024))") }
    }

    /// 工具栏听书入口状态切换：未朗读点一次直接开始，朗读中展开控制菜单。
    private static func checkSpeechEntry(_ errors: inout [String]) {
        if ReaderEngine.speechEntryAction(isActive: false) != .startDirect {
            errors.append("听书入口: 未朗读应点一次直接开始")
        }
        if ReaderEngine.speechEntryAction(isActive: true) != .openControls {
            errors.append("听书入口: 朗读中应展开控制菜单")
        }
    }

    /// 朗读控制菜单的语速档位：升序、落在 0.32–0.80 范围内、标签带 x。
    private static func checkSpeechRateMenu(_ errors: inout [String]) {
        let options = ReaderEngine.SpeechRateMenu.options
        if options != options.sorted() {
            errors.append("朗读语速: 档位应升序排列 \(options)")
        }
        if let out = options.first(where: { $0 < 0.32 || $0 > 0.8 }) {
            errors.append("朗读语速: 档位超出设置范围 \(out)")
        }
        if options.isEmpty {
            errors.append("朗读语速: 档位不应为空")
        }
        if !ReaderEngine.SpeechRateMenu.label(0.48).hasSuffix("x") {
            errors.append("朗读语速: 标签格式不符 \(ReaderEngine.SpeechRateMenu.label(0.48))")
        }
        let store = ReaderSettingsStore(loadSaved: false)
        store.apply(preset: .compact)
        if store.activeSpacingPreset != .compact {
            errors.append("间距预设: 紧凑档位未命中")
        }
        store.resetTypography()
        if store.activeSpacingPreset != .standard || store.fontSize != 20 {
            errors.append("排版重置: 未回到默认适中档位")
        }
        if ReadingThemes.choices.count < 8 {
            errors.append("阅读主题: 香色色板数量不足 \(ReadingThemes.choices.count)")
        }
    }

    private static func checkBookCoverAndXiangSeEnhancements(_ errors: inout [String]) {
        // 1. 占位图过滤与懒加载属性封面提取
        if !RuleBasedBookCatalog.isPlaceholderCover("https://example.com/images/nocover.jpg")
            || !RuleBasedBookCatalog.isPlaceholderCover("/static/default_cover.png")
            || RuleBasedBookCatalog.isPlaceholderCover("https://example.com/files/article/image/12/12345/12345s.jpg") {
            errors.append("封面占位图过滤判定不符")
        }

        // 2. 香色闺阁 bookDetail + 分类/状态 + replace 净化规则解析
        let xiangseJSON = """
        {
          "sourceName": "香色详情测试",
          "sourceUrl": "https://xs.test",
          "searchBook": {
            "requestInfo": "/s?q=%@keyWord",
            "list": "//li",
            "bookName": "//a/text()",
            "author": "//span[@class='author']/text()",
            "detailUrl": "//a/@href",
            "cover": "//img/@data-original",
            "cat": "//span[@class='cat']/text()",
            "status": "//span[@class='status']/text()"
          },
          "bookDetail": {
            "bookName": "//h1/text()",
            "author": "//div[@class='author']/text()",
            "cover": "//div[@id='fmimg']//img/@data-original",
            "tocUrl": "//a[@class='more']/@href"
          },
          "chapterList": {
            "list": "//div[@id='list']//a",
            "title": "text",
            "url": "href"
          },
          "chapterContent": {
            "content": "//div[@id='content']/text()",
            "replace": "记住本站.*?##\\n广告水印##"
          }
        }
        """
        do {
            let parsed = try BookSourceParser.parse(text: xiangseJSON)
            guard let source = parsed.first else {
                errors.append("香色详情测试源解析为空")
                return
            }
            if source.searchRule.categorySelector != "//span[@class='cat']/text()"
                || source.searchRule.statusSelector != "//span[@class='status']/text()" {
                errors.append("香色搜索分类或状态选择器未解析")
            }
            if source.tocRule.infoCoverSelector != "//div[@id='fmimg']//img/@data-original"
                || source.tocRule.tocURLSelector != "//a[@class='more']/@href" {
                errors.append("香色 bookDetail 封面或目录选择器未解析")
            }
            if source.contentRule.replaceRules.count != 2 {
                errors.append("香色 chapterContent.replace 净化规则未解析 \(source.contentRule.replaceRules)")
            }
        } catch {
            errors.append("香色详情测试 JSON 解析失败 \(error)")
        }

        // 3. 搜索懒加载封面（data-original 回退跳过 nocover.jpg）与详情页 og:image 封面提取
        let coverOutcome = finishAsync { () -> (searchCover: String, category: String, status: String, openingCover: String) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let searchHTML = """
            <ul id="result">
              <li>
                <a href="/book/77">星海来信</a>
                <span class="author">林海</span>
                <span class="cat">科幻</span>
                <span class="status">连载</span>
                <img src="/static/nocover.jpg" data-original="/covers/77.jpg"/>
              </li>
            </ul>
            """
            let detailHTML = """
            <html><head><meta property="og:image" content="https://cover.test/img/77-hd.jpg"/></head>
            <body>
              <h1>星海来信</h1>
              <span class="author">林海</span>
              <div class="chapters"><a href="/book/77/1">第一章 启航</a></div>
            </body></html>
            """
            let chapterHTML = "<div id=\"content\">星海浩瀚。</div>"
            CatalogURLStub.setRoutes([
                "/search": (200, Data(searchHTML.utf8)),
                "/book/77": (200, Data(detailHTML.utf8)),
                "/book/77/1": (200, Data(chapterHTML.utf8))
            ])

            let source = UniversalBookSource(
                kind: .legado,
                name: "封面测试源",
                sourceURL: "https://cover.test",
                searchRule: SourceSearchRule(
                    urlTemplate: "https://cover.test/search?q={{key}}",
                    listSelector: "//ul[@id='result']/li",
                    nameSelector: "//a/text()",
                    authorSelector: "//span[@class='author']/text()",
                    detailURLSelector: "//a/@href",
                    coverSelector: "//img/@src",
                    categorySelector: "//span[@class='cat']/text()",
                    statusSelector: "//span[@class='status']/text()"
                ),
                tocRule: SourceTocRule(
                    listSelector: "//div[@class='chapters']/a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                contentRule: SourceContentRule(contentSelector: "//div[@id='content']/text()")
            )
            let catalog = RuleBasedBookCatalog(recordID: "cover-test", source: source, session: session)
            let books = try await catalog.search(query: "星海")
            let first = books.first
            let opening = try await catalog.fetchOpening(bookID: "/book/77")
            return (
                first?.coverURL ?? "",
                first?.category ?? "",
                first?.status ?? "",
                opening.coverURL
            )
        }
        switch coverOutcome {
        case .failure(let err):
            errors.append("封面与懒加载测试失败 \(err)")
        case .success(let res):
            if res.searchCover != "https://cover.test/covers/77.jpg" {
                errors.append("搜索懒加载封面未能跳过 nocover 占位图并取 data-original: \(res.searchCover)")
            }
            if res.category != "科幻" || res.status != "连载中" {
                errors.append("搜索分类或连载状态提取不符: \(res.category) / \(res.status)")
            }
            if res.openingCover != "https://cover.test/img/77-hd.jpg" {
                errors.append("详情页 og:image 封面提取不符: \(res.openingCover)")
            }
        }

        // 4. EPUB 内嵌封面提取与本地封面读写
        let fakeCoverBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02, 0x03, 0x04])
        let container = """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
        let opf = """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" version="2.0">
          <metadata>
            <dc:title>带封面的书</dc:title>
            <dc:creator>画师</dc:creator>
            <meta name="cover" content="cover-img"/>
          </metadata>
          <manifest>
            <item id="cover-img" href="images/cover.png" media-type="image/png"/>
            <item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="c1"/></spine>
        </package>
        """
        let c1 = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>第一章</h1><p>正文内容。</p></body></html>"
        let epubData = zipParts([
            ZipPart(name: "mimetype", plain: Data("application/epub+zip".utf8)),
            ZipPart(name: "META-INF/container.xml", plain: Data(container.utf8)),
            ZipPart(name: "OEBPS/book.opf", plain: Data(opf.utf8)),
            ZipPart(name: "OEBPS/images/cover.png", plain: fakeCoverBytes),
            ZipPart(name: "OEBPS/c1.xhtml", plain: Data(c1.utf8))
        ])
        do {
            let parsed = try EpubParser.parse(epubData)
            if parsed.coverData != fakeCoverBytes {
                errors.append("EPUB 2 meta cover 封面数据未提取")
            }
            let tempFileName = "cover-test-\(UUID().uuidString).txt"
            defer { BookStorage.delete(fileName: tempFileName) }
            BookStorage.writeCover(fakeCoverBytes, for: tempFileName)
            if !BookStorage.hasCover(fileName: tempFileName) || BookStorage.readCover(fileName: tempFileName) != fakeCoverBytes {
                errors.append("本地封面文件写入或读取不一致")
            }
        } catch {
            errors.append("EPUB 封面提取测试失败 \(error)")
        }

        // 5. 章节内分页自动拼接：提示语与重复标题剥离、下一章不误拼、回环终止、中间页失败宽容
        let pagingOutcome = finishAsync { () -> (joined: String, loopGuard: String, partial: String, nextChapter: String) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let source = UniversalBookSource(
                kind: .legado,
                name: "分页测试源",
                sourceURL: "https://page.test",
                tocRule: SourceTocRule(
                    listSelector: "//div[@class='chapters']/a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                contentRule: SourceContentRule(contentSelector: "//div[@id='content']/text()")
            )
            let catalog = RuleBasedBookCatalog(recordID: "paging-test", source: source, session: session)

            let detail = """
            <html><body><h1>分页测试书</h1><span class="author">测试者</span>
            <div class="chapters"><a href="/book/99/c1.html">第1章 启航</a><a href="/book/99/c2.html">第2章 远行</a></div>
            </body></html>
            """
            let page1 = """
            <div id="content">第一章第一页正文。<br/>本章未完，请点击下一页继续阅读</div>
            <div class="pager"><a href="/book/99/c2.html">下一章</a><a href="/book/99/c1_2.html">下一页</a></div>
            """
            let page2 = """
            <div id="content">第1章 启航(第2/2页)<br/>第一章第二页正文。</div>
            <div class="pager"><a href="/book/99/c2.html">下一章</a></div>
            """
            // 末页的「下一页」回指自己，必须被 visited 拦下
            let page2Loop = page2.replacingOccurrences(
                of: "<a href=\"/book/99/c2.html\">下一章</a>",
                with: "<a href=\"/book/99/c1_2.html\">下一页</a>"
            )
            let chapter2 = "<div id=\"content\">第二章正文，独立成页。</div>"
            let routes: [String: (Int, Data)] = [
                "/book/99": (200, Data(detail.utf8)),
                "/book/99/c1.html": (200, Data(page1.utf8)),
                "/book/99/c1_2.html": (200, Data(page2.utf8)),
                "/book/99/c2.html": (200, Data(chapter2.utf8))
            ]
            func with(_ override: (String, (Int, Data))) -> [String: (Int, Data)] {
                var merged = routes
                merged[override.0] = override.1
                return merged
            }

            CatalogURLStub.setRoutes(routes)
            let joined = try await catalog.fetchOpening(bookID: "/book/99").openingBody

            CatalogURLStub.setRoutes(with(("/book/99/c1_2.html", (200, Data(page2Loop.utf8)))))
            let loopGuard = try await catalog.fetchOpening(bookID: "/book/99").openingBody

            CatalogURLStub.setRoutes(with(("/book/99/c1_2.html", (500, Data()))))
            let partial = try await catalog.fetchOpening(bookID: "/book/99").openingBody

            let next = try await catalog.fetchChapterText(url: "/book/99/c2.html")
            return (joined, loopGuard, partial, next)
        }
        switch pagingOutcome {
        case .failure(let error):
            errors.append("分页章节拼接测试失败 \(error)")
        case .success(let result):
            if !result.joined.contains("第一章第一页正文。") || !result.joined.contains("第一章第二页正文。") {
                errors.append("分页章节未自动拼接两页正文: \(result.joined)")
            }
            if result.joined.contains("本章未完") || result.joined.contains("第2/2页") || result.joined.contains("第1章 启航") {
                errors.append("分页噪音（提示语/页码/重复标题）未剥离: \(result.joined)")
            }
            if result.joined.contains("第二章正文") {
                errors.append("下一章被误拼进本章: \(result.joined)")
            }
            let page2Hits = result.loopGuard.components(separatedBy: "第一章第二页正文。").count - 1
            if !result.loopGuard.contains("第一章第一页正文。") || page2Hits != 1 {
                errors.append("分页回环未被 visited 终止（第二页出现 \(page2Hits) 次）: \(result.loopGuard)")
            }
            if !result.partial.contains("第一章第一页正文。") {
                errors.append("中间页失败时未保留已抓到的正文: \(result.partial)")
            }
            if result.nextChapter.contains("第一章") {
                errors.append("单独抓取下一章被分页逻辑污染: \(result.nextChapter)")
            }
        }

        // 5b. 同章下一页若标成「下一章」，只要地址仍是本章分页就继续拼接，真正的下一章不能拼进来
        let labeledNextOutcome = finishAsync { () -> String in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            let source = UniversalBookSource(
                kind: .legado,
                name: "下一章分页源",
                sourceURL: "https://labelpage.test",
                tocRule: SourceTocRule(
                    listSelector: "//div[@class='chapters']/a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                contentRule: SourceContentRule(contentSelector: "//div[@id='content']/text()")
            )
            let catalog = RuleBasedBookCatalog(recordID: "label-page-test", source: source, session: session)
            CatalogURLStub.setRoutes([
                "/book/7": (200, Data("<html><body><h1>标页书</h1><div class=\"chapters\"><a href=\"/book/7/c1.html\">第1章 起</a><a href=\"/book/7/c2.html\">第2章 承</a></div></body></html>".utf8)),
                "/book/7/c1.html": (200, Data("<div id=\"content\">本章第一页。</div><a href=\"/book/7/c1_2.html\">下一章</a>".utf8)),
                "/book/7/c1_2.html": (200, Data("<div id=\"content\">本章第二页。</div><a href=\"/book/7/c2.html\">下一章</a>".utf8)),
                "/book/7/c2.html": (200, Data("<div id=\"content\">第二章不应拼进第一章。</div>".utf8))
            ])
            defer { CatalogURLStub.setRoutes([:]) }
            return try await catalog.fetchOpening(bookID: "/book/7").openingBody
        }
        switch labeledNextOutcome {
        case .failure(let error):
            errors.append("标成下一章的同章分页拼接失败 \(error)")
        case .success(let body):
            if !body.contains("本章第一页。") || !body.contains("本章第二页。") {
                errors.append("标成下一章的同章分页没有拼上: \(body)")
            }
            if body.contains("第二章不应拼进第一章") {
                errors.append("真正的下一章被拼进了本章: \(body)")
            }
        }

        // 6. 香色 bookDetail.requestInfo 详情模板与 chapterContent.nextPageUrl 映射
        let templateJSON = """
        {
          "sourceName": "香色模板测试",
          "sourceUrl": "https://tpl.test",
          "searchBook": { "requestInfo": "/s?q=%@keyWord", "list": "//li", "bookName": "//a/text()" },
          "bookDetail": { "requestInfo": "/book/%@.html", "bookName": "//h1/text()" },
          "chapterList": { "list": "//div[@class='chapters']/a", "title": "text", "url": "href" },
          "chapterContent": { "content": "//div[@id='content']/text()", "nextPageUrl": "//a[@id='nextpage']/@href" }
        }
        """
        do {
            if let parsed = try BookSourceParser.parse(text: templateJSON).first {
                if parsed.tocRule.detailRequestTemplate != "https://tpl.test/book/%@.html" {
                    errors.append("bookDetail.requestInfo 未映射为详情模板: \(parsed.tocRule.detailRequestTemplate)")
                }
                if parsed.contentRule.nextContentURLSelector != "//a[@id='nextpage']/@href" {
                    errors.append("chapterContent.nextPageUrl 未映射为分页选择器: \(parsed.contentRule.nextContentURLSelector)")
                }
            } else {
                errors.append("香色模板源解析为空")
            }
        } catch {
            errors.append("香色模板源解析失败 \(error)")
        }

        // 7. 纯书号按模板拼装详情页 + JSON 详情页目录提取
        let detailOutcome = finishAsync { () -> (templateTitle: String, templateBody: String, jsonChapters: Int, jsonBody: String) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let templateSource = UniversalBookSource(
                kind: .xiangse,
                name: "详情模板源",
                sourceURL: "https://tpl.test",
                tocRule: SourceTocRule(
                    listSelector: "//div[@class='chapters']/a",
                    nameSelector: "text",
                    urlSelector: "href",
                    detailRequestTemplate: "https://tpl.test/book/%@.html"
                ),
                contentRule: SourceContentRule(contentSelector: "//div[@id='content']/text()")
            )
            let jsonSource = UniversalBookSource(
                kind: .legado,
                name: "JSON详情源",
                sourceURL: "https://json.test",
                tocRule: SourceTocRule(listSelector: "$.data.chapters", nameSelector: "$.title", urlSelector: "$.url"),
                contentRule: SourceContentRule(contentSelector: "//div[@id='content']/text()")
            )
            let templateDetail = """
            <html><body><h1>模板拼装的书</h1><span class="author">拼装者</span>
            <div class="chapters"><a href="/book/55/1.html">第一章</a></div>
            </body></html>
            """
            let jsonDetail = """
            {"data":{"chapters":[{"title":"第一章","url":"/book/88/1.html"},{"title":"第二章","url":"/book/88/2.html"}]}}
            """
            CatalogURLStub.setRoutes([
                "/book/55.html": (200, Data(templateDetail.utf8)),
                "/book/55/1.html": (200, Data("<div id=\"content\">模板拼装正文。</div>".utf8)),
                "/book/88": (200, Data(jsonDetail.utf8)),
                "/book/88/1.html": (200, Data("<div id=\"content\">JSON 详情第一章正文。</div>".utf8))
            ])

            let templateCatalog = RuleBasedBookCatalog(recordID: "tpl-test", source: templateSource, session: session)
            let templateOpening = try await templateCatalog.fetchOpening(bookID: "55")

            let jsonCatalog = RuleBasedBookCatalog(recordID: "json-test", source: jsonSource, session: session)
            let jsonOpening = try await jsonCatalog.fetchOpening(bookID: "/book/88")

            return (templateOpening.title, templateOpening.openingBody, jsonOpening.chapters.count, jsonOpening.openingBody)
        }
        switch detailOutcome {
        case .failure(let error):
            errors.append("详情模板与 JSON 详情测试失败 \(error)")
        case .success(let result):
            if result.templateTitle != "模板拼装的书" || !result.templateBody.contains("模板拼装正文。") {
                errors.append("纯书号未按 detailRequestTemplate 拼装详情页: \(result.templateTitle) / \(result.templateBody)")
            }
            if result.jsonChapters != 2 || !result.jsonBody.contains("JSON 详情第一章正文。") {
                errors.append("JSON 详情页目录未提取: \(result.jsonChapters) 章 / \(result.jsonBody)")
            }
        }

        // 8. 分类与连载状态复合文本清洗
        let bracketed = BookMetadataCleaner.clean(category: "[玄幻奇幻]", status: "")
        if bracketed.category != "玄幻奇幻" || !bracketed.status.isEmpty {
            errors.append("括号分类清洗不符: \(bracketed.category)/\(bracketed.status)")
        }
        let composite = BookMetadataCleaner.clean(category: "分类：仙侠 | 连载中", status: "")
        if composite.category != "仙侠" || composite.status != "连载中" {
            errors.append("复合分类未拆出连载状态: \(composite.category)/\(composite.status)")
        }
        let withWordCount = BookMetadataCleaner.clean(category: "玄幻 · 连载中 · 128万字", status: "")
        if withWordCount.category != "玄幻" || withWordCount.status != "连载中" {
            errors.append("含字数的复合分类清洗不符: \(withWordCount.category)/\(withWordCount.status)")
        }
        let explicitStatus = BookMetadataCleaner.clean(category: "都市", status: "状态：完结")
        if explicitStatus.category != "都市" || explicitStatus.status != "完结" {
            errors.append("显式状态归一不符: \(explicitStatus.category)/\(explicitStatus.status)")
        }

        // 8. 文字列表从同页封面卡补图；没有对应封面的书不能误用邻书封面；详情页封面容器可单独取回
        let pageCoverOutcome = finishAsync { () -> (first: String, second: String, bare: String, fetched: String, neighbor: String) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            let listHTML = """
            <html><body>
              <div class="item"><div class="image"><a href="/book/1"><img src="/covers/1.jpg" alt="甲书"/></a></div><a href="/book/1">甲书</a></div>
              <div class="item"><div class="pic"><img src="/covers/2.jpg" alt="乙书"/></div><h3><a href="/book/2"><span>乙书</span></a></h3></div>
              <ul class="gengxin">
                <li><span class="name"><a href="/book/1">甲书</a></span><span class="jie"><a href="/book/1/9.html">第九章</a></span></li>
                <li><span class="name"><a href="/book/2">乙书</a></span></li>
                <li><span class="name"><a href="/book/3">丙书</a></span></li>
              </ul>
            </body></html>
            """
            let detailHTML = """
            <html><body>
              <h1>丙书</h1>
              <div class="pic"><img src="/covers/3.jpg" alt="丙书"/></div>
              <div class="pic"><img src="/covers/9.jpg" alt="别的书"/></div>
            </body></html>
            """
            CatalogURLStub.setRoutes([
                "/list": (200, Data(listHTML.utf8)),
                "/book/3": (200, Data(detailHTML.utf8))
            ])
            let source = UniversalBookSource(
                kind: .legado,
                name: "列表封面源",
                sourceURL: "https://listcover.test",
                searchRule: SourceSearchRule(
                    urlTemplate: "https://listcover.test/list",
                    listSelector: "ul.gengxin li",
                    nameSelector: "span.name a@text",
                    detailURLSelector: "span.name a@href"
                ),
                tocRule: SourceTocRule(
                    listSelector: "//div[@class='chapters']/a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                exploreRule: SourceExploreRule(
                    urlTemplate: "https://listcover.test/list",
                    listSelector: "ul.gengxin li",
                    nameSelector: "span.name a@text",
                    detailURLSelector: "span.name a@href"
                )
            )
            let catalog = RuleBasedBookCatalog(recordID: "list-cover", source: source, session: session)
            let books = try await catalog.explore(channelURL: "https://listcover.test/list", selections: [:], page: 1)
            let fetched = await catalog.fetchCover(bookID: "https://listcover.test/book/3")
            let byID = Dictionary(uniqueKeysWithValues: books.map { ($0.id, $0.coverURL) })
            return (
                byID["https://listcover.test/book/1"] ?? "",
                byID["https://listcover.test/book/2"] ?? "",
                byID["https://listcover.test/book/3"] ?? "missing",
                fetched,
                byID["https://listcover.test/book/2"] ?? ""
            )
        }
        switch pageCoverOutcome {
        case .failure(let error):
            errors.append("列表封面回填测试失败 \(error)")
        case .success(let result):
            if result.first != "https://listcover.test/covers/1.jpg" {
                errors.append("同页封面卡没有补给文字行: \(result.first)")
            }
            if result.second != "https://listcover.test/covers/2.jpg" {
                errors.append("无链接包裹的封面没有按书名卡补上: \(result.second)")
            }
            if !result.bare.isEmpty {
                errors.append("没有封面的书被安上了邻书封面: \(result.bare)")
            }
            if result.fetched != "https://listcover.test/covers/3.jpg" {
                errors.append("详情页封面容器没有取回本书封面: \(result.fetched)")
            }
            if result.neighbor != "https://listcover.test/covers/2.jpg" {
                errors.append("第二本书封面被串到别的书: \(result.neighbor)")
            }
        }
    }

    /// 香色 bookWorld、JS/POST requestInfo、目录/正文 `%@result` 与发现占位符。
    private static func checkXiangSeRuntime(_ errors: inout [String]) {
        var params = XiangSeRequestParams()
        params.keyWord = "灯塔"
        params.pageIndex = 2
        params.pageSize = 20
        params.filter = "21"
        params.filters = ["filter": "21", "type": "玄幻"]
        params.result = "https://xs.test/book/9"
        let substituted = XiangSeRequest.substitute(
            "https://xs.test/list/%@filter_%@pageIndex.html?off=%@offset&id=%@&type=%@type",
            params: params,
            encodeQuery: false
        )
        if substituted != "https://xs.test/list/21_2.html?off=20&id=https://xs.test/book/9&type=玄幻" {
            errors.append("香色占位符替换不符: \(substituted)")
        }

        let jsInfo = """
        @js:
        return { url: config.host + "/s", POST: true, httpParams: { key: params.keyWord }, httpHeaders: config.httpHeaders };
        """
        var jsParams = XiangSeRequestParams()
        jsParams.keyWord = "灯塔"
        jsParams.sourceURL = "https://js.test"
        jsParams.headers = ["X-Source": "xiangse"]
        guard let jsResolved = XiangSeRequest.resolve(jsInfo, params: jsParams) else {
            errors.append("香色 JS requestInfo 未能求值")
            return
        }
        if jsResolved.url != "https://js.test/s" || jsResolved.method != "POST" {
            errors.append("香色 JS requestInfo 未解析出 POST 地址: \(jsResolved.url) \(jsResolved.method)")
        }
        if jsResolved.body?.contains("key=") != true || jsResolved.headers["X-Source"] != "xiangse" {
            errors.append("香色 JS requestInfo 未带上表单或请求头: \(jsResolved.body ?? "nil") \(jsResolved.headers)")
        }

        let worldJSON = """
        {
          "sourceName": "香色分类源",
          "sourceUrl": "https://world.test",
          "httpHeaders": { "Referer": "https://world.test/" },
          "searchBook": {
            "requestInfo": "@js: return { url: config.host + '/search', POST: true, httpParams: { q: params.keyWord } };",
            "list": "//li",
            "bookName": "//a/text()",
            "detailUrl": "//a/@href"
          },
          "bookDetail": { "requestInfo": "/book/%@.html", "bookName": "//h1/text()" },
          "chapterList": {
            "requestInfo": "https://world.test/toc?u=%@result",
            "list": "//div[@id='list']/a",
            "title": "text",
            "url": "href"
          },
          "chapterContent": {
            "requestInfo": "https://world.test/read?u=%@result",
            "content": "//div[@id='content']/text()"
          },
          "bookWorld": {
            "moreKeys": { "pageSize": 20 },
            "玄幻": {
              "requestInfo": "/list/%@filter_%@pageIndex.html",
              "requestFilters": { "filter": { "玄幻": "21", "热血": "22" } },
              "list": "//li",
              "bookName": "//a/text()",
              "detailUrl": "//a/@href"
            },
            "都市": {
              "requestInfo": "/city/%@pageIndex.html",
              "list": "//li",
              "bookName": "//a/text()",
              "detailUrl": "//a/@href"
            }
          }
        }
        """
        do {
            guard let parsed = try BookSourceParser.parse(text: worldJSON).first else {
                errors.append("香色 bookWorld 源解析为空")
                return
            }
            if parsed.httpHeaders["Referer"] != "https://world.test/" {
                errors.append("香色 httpHeaders 未解析: \(parsed.httpHeaders)")
            }
            if !parsed.searchRule.urlTemplate.hasPrefix("@js:") {
                errors.append("香色 JS 搜索 requestInfo 被提前抽成静态地址: \(parsed.searchRule.urlTemplate)")
            }
            if parsed.tocRule.tocRequestTemplate != "https://world.test/toc?u=%@result" {
                errors.append("chapterList.requestInfo 未保留: \(parsed.tocRule.tocRequestTemplate)")
            }
            if parsed.contentRule.contentRequestTemplate != "https://world.test/read?u=%@result" {
                errors.append("chapterContent.requestInfo 未保留: \(parsed.contentRule.contentRequestTemplate)")
            }
            if parsed.exploreRule.pageSize != 20 {
                errors.append("bookWorld.pageSize 未解析: \(parsed.exploreRule.pageSize)")
            }
            let channels = ExploreURLParser.channels(from: parsed.exploreRule)
            if channels.map(\.title) != ["玄幻", "都市"] {
                errors.append("bookWorld 分类频道不符: \(channels.map(\.title))")
            }
            let xuanhuan = channels.first
            if xuanhuan?.urlTemplate.contains("/list/%@filter_%@pageIndex.html") != true {
                errors.append("bookWorld 分类请求未保留占位符: \(xuanhuan?.urlTemplate ?? "nil")")
            }
            if xuanhuan?.filters.first?.options.map(\.value) != ["22", "21"]
                && xuanhuan?.filters.first?.options.map(\.value).sorted() != ["21", "22"] {
                errors.append("bookWorld requestFilters 未映射: \(String(describing: xuanhuan?.filters))")
            }
        } catch {
            errors.append("香色 bookWorld 解析失败 \(error)")
        }

        let runtimeSource = (try? BookSourceParser.parse(text: worldJSON))?.first
        let runtime = finishAsync { () -> (searchTitle: String, exploreTitle: String, tocTitle: String, body: String) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            guard let source = runtimeSource else { throw ProbeFailure(description: "运行时源为空") }
            let catalog = RuleBasedBookCatalog(recordID: "xiangse-runtime", source: source, session: session)
            let searchHTML = """
            <ul><li><a href="/book/9.html">JS搜到的书</a></li></ul>
            """
            let exploreHTML = """
            <ul><li><a href="/book/9.html">分类里的书</a></li></ul>
            """
            let detailHTML = "<html><body><h1>分类里的书</h1></body></html>"
            let tocHTML = """
            <div id="list"><a href="/c/1.html">第一章 启程</a></div>
            """
            let readHTML = "<div id=\"content\">目录模板拉到的正文。</div>"
            CatalogURLStub.setRoutes([
                "/search": (200, Data(searchHTML.utf8)),
                "/list/21_2.html": (200, Data(exploreHTML.utf8)),
                "/book/9.html": (200, Data(detailHTML.utf8)),
                "/toc": (200, Data(tocHTML.utf8)),
                "/read": (200, Data(readHTML.utf8))
            ])

            let searched = try await catalog.search(query: "灯塔")
            let channels = ExploreURLParser.channels(from: source.exploreRule)
            guard let channel = channels.first else { throw ProbeFailure(description: "没有分类频道") }
            let explored = try await catalog.explore(channel: channel, selections: ["filter": "21"], page: 2)
            let opening = try await catalog.fetchOpening(bookID: "9")
            return (
                searched.first?.title ?? "",
                explored.first?.title ?? "",
                opening.chapters.first?.title ?? "",
                opening.openingBody
            )
        }
        switch runtime {
        case .failure(let error):
            errors.append("香色运行时请求失败 \(error)")
        case .success(let result):
            if result.searchTitle != "JS搜到的书" {
                errors.append("JS/POST 搜索未命中: \(result.searchTitle)")
            }
            if result.exploreTitle != "分类里的书" {
                errors.append("bookWorld 分类页未按 %@filter/%@pageIndex 请求: \(result.exploreTitle)")
            }
            if result.tocTitle != "第一章 启程" {
                errors.append("chapterList.requestInfo 未按 %@result 拉目录: \(result.tocTitle)")
            }
            if !result.body.contains("目录模板拉到的正文。") {
                errors.append("chapterContent.requestInfo 未按 %@result 拉正文: \(result.body)")
            }
        }
    }

    /// 导入探测、目录分页、nativeTool 与验证页识别。
    private static func checkXiangSeFollowups(_ errors: inout [String]) {
        if XiangSeNativeTool().md5Encode("abc") != "900150983cd24fb0d6963f7d28e17f72" {
            errors.append("nativeTool.md5Encode 结果不符")
        }
        let plain = XiangSeNativeTool().dataByAesDecryptWithBase64StringWithKeyWithIv(
            "emXfXv5G6YtcRuaqXMxEjw==",
            "1234567890123456",
            "1234567890123456"
        )
        if plain != "hello-xiangse" {
            errors.append("nativeTool AES 解密不符: \(plain)")
        }
        let jsPlain = RuleJSEvaluator.evaluate(
            script: "return params.nativeTool.Base64DecodeToString('emXfXv5G6YtcRuaqXMxEjw==', '1234567890123456', 'AES/CBC/PKCS5Padding', '1234567890123456')",
            input: [],
            baseURL: ""
        ).first ?? ""
        if jsPlain != "hello-xiangse" {
            errors.append("脚本未通过 nativeTool 解密: \(jsPlain)")
        }
        if !SourceWebFetcher.looksLikeChallenge(Data("<html>Just a moment...</html>".utf8))
            || SourceWebFetcher.looksLikeChallenge(Data("<html>普通小说页</html>".utf8)) {
            errors.append("验证页识别不符")
        }

        let tocJSON = """
        {
          "sourceName": "目录分页源",
          "sourceUrl": "https://tocpage.test",
          "searchBook": { "requestInfo": "/s?q=%@keyWord", "list": "//li", "bookName": "//a/text()" },
          "bookDetail": { "bookName": "//h1/text()" },
          "chapterList": {
            "list": "//div[@id='list']/a",
            "title": "text",
            "url": "href",
            "nextPageUrl": "//a[@id='next']/@href"
          },
          "chapterContent": { "content": "//div[@id='content']/text()" }
        }
        """
        do {
            guard let parsed = try BookSourceParser.parse(text: tocJSON).first else {
                errors.append("目录分页源解析为空")
                return
            }
            if parsed.tocRule.nextTocURLSelector != "//a[@id='next']/@href" {
                errors.append("chapterList.nextPageUrl 未映射: \(parsed.tocRule.nextTocURLSelector)")
            }
        } catch {
            errors.append("目录分页源解析失败 \(error)")
        }

        let tocSource = (try? BookSourceParser.parse(text: tocJSON))?.first
        let follow = finishAsync { () -> (chapters: [String], probe: SourceAvailability.Outcome, empty: SourceAvailability.Outcome) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }

            guard let source = tocSource else { throw ProbeFailure(description: "目录分页源为空") }
            let catalog = RuleBasedBookCatalog(recordID: "toc-page", source: source, session: session)
            let detail = """
            <html><body><h1>分页目录书</h1>
            <div id="list"><a href="/c/1.html">第一章</a></div>
            <a id="next" href="/book/1/toc2.html">下一页</a>
            </body></html>
            """
            let toc2 = """
            <div id="list"><a href="/c/2.html">第二章</a></div>
            """
            CatalogURLStub.setRoutes([
                "/book/1": (200, Data(detail.utf8)),
                "/book/1/toc2.html": (200, Data(toc2.utf8)),
                "/c/1.html": (200, Data("<div id=\"content\">一</div>".utf8)),
                "/s": (200, Data("<ul><li><a href=\"/book/1\">分页目录书</a></li></ul>".utf8))
            ])
            let toc = try await catalog.fetchTOC(bookID: "/book/1")

            var live = source
            live.exploreRule = SourceExploreRule()
            live.searchRule.urlTemplate = "https://tocpage.test/s?q=%@keyWord"
            live.searchRule.listSelector = "//li"
            live.searchRule.nameSelector = "//a/text()"
            live.searchRule.detailURLSelector = "//a/@href"
            let probe = await SourceAvailability.probe(live, session: session)

            CatalogURLStub.setRoutes(["/s": (200, Data("<ul></ul>".utf8))])
            let empty = await SourceAvailability.probe(live, session: session)
            return (toc.chapters.map(\.title), probe, empty)
        }
        switch follow {
        case .failure(let error):
            errors.append("目录分页或导入探测失败 \(error)")
        case .success(let result):
            if result.chapters != ["第一章", "第二章"] {
                errors.append("目录下一页未拼接: \(result.chapters)")
            }
            if result.probe != .books {
                errors.append("可用书源探测未返回书籍: \(result.probe)")
            }
            if result.empty != .empty {
                errors.append("空结果书源探测未判定为空: \(result.empty)")
            }
        }
    }

    /// 阅读页目录刷新、queryInfo、脚本目录、JSON 倒序、页码目录，以及换源排序。
    private static func checkReadingPageCatalogAndSwitch(_ errors: inout [String]) {
        let hrefDOM = HTMLMiniParser.parse(#"<div><a href="/c/1.html">第一章</a></div>"#)
        let hrefNode = HTMLMiniParser.queryNodes(root: hrefDOM, rule: "//a").first ?? hrefDOM
        var hrefParams = XiangSeRequestParams()
        hrefParams.queryInfo = ["detailUrl": "https://query.test/book/1"]
        let scriptedHref = HTMLMiniParser.queryStrings(
            root: hrefNode,
            rule: "href||@js: return params.queryInfo.detailUrl + result;",
            baseURL: "https://query.test/book/1",
            params: hrefParams
        ).first
        if scriptedHref != "https://query.test/book/1/c/1.html" {
            errors.append("href 后缀脚本没有拼上详情地址: \(scriptedHref ?? "nil")")
        }

        let old = [
            RemoteChapterRef(title: "第一章", url: "https://a.test/1"),
            RemoteChapterRef(title: "第二章", url: "https://a.test/2")
        ]
        let appended = old + [RemoteChapterRef(title: "第三章", url: "https://a.test/3")]
        if RemoteChapterList.alignedRefresh(old: old, new: appended)?.map(\.title) != ["第一章", "第二章", "第三章"] {
            errors.append("目录刷新没有接上新增章节")
        }
        let reordered = [
            RemoteChapterRef(title: "第二章", url: "https://a.test/2"),
            RemoteChapterRef(title: "第三章", url: "https://a.test/3"),
            RemoteChapterRef(title: "第一章", url: "https://a.test/1")
        ]
        if RemoteChapterList.alignedRefresh(old: old, new: reordered) != nil {
            errors.append("目录顺序变化时不应直接沿用旧下标")
        }
        if !BookIdentity.sameForSwitch(title: "三体", author: "刘慈欣", otherTitle: "三体全集", otherAuthor: "刘慈欣") {
            errors.append("换源应当认得出带后缀的同一本书")
        }
        if ChapterMatching.confidentMatch(wantedTitle: "第2章 华山论剑", in: ["第1章 决战", "第2章 华山论剑"]) != 1 {
            errors.append("换源落点没有对上当前章")
        }
        if ChapterMatching.confidentMatch(wantedTitle: "第2章 华山论剑", in: ["第2章 完全不同的标题"]) != nil {
            errors.append("只有章号相同不应当换源落点")
        }
        let ranked = BookSearch.rankSwitchHits(
            [
                SourceSwitchHit(sourceID: "slow", sourceName: "慢", book: CatalogBook(id: "1", title: "三体", author: "刘慈欣", summary: "", latestChapter: "第3章")),
                SourceSwitchHit(sourceID: "new", sourceName: "新", book: CatalogBook(id: "2", title: "三体", author: "刘慈欣", summary: "", latestChapter: "第9章"))
            ],
            latest: [:],
            arrival: ["slow": 0, "new": 1]
        )
        if ranked.first?.sourceID != "new" {
            errors.append("换源没有把更新的章节排在前面")
        }

        let queryJSON = """
        {
          "sourceName": "上下文目录",
          "sourceUrl": "https://query.test",
          "searchBook": { "requestInfo": "/s?q=%@keyWord", "list": "//li", "bookName": "//a/text()" },
          "bookDetail": { "bookName": "//h1/text()" },
          "chapterList": {
            "list": "//div[@id='list']/a",
            "title": "text",
            "url": "href||@js: return params.queryInfo.detailUrl + result;"
          },
          "chapterContent": { "content": "//div[@id='content']/text()" }
        }
        """
        let scriptJSON = """
        {
          "sourceName": "脚本目录",
          "sourceUrl": "https://script.test",
          "searchBook": { "requestInfo": "/s?q=%@keyWord", "list": "//li", "bookName": "//a/text()" },
          "bookDetail": { "bookName": "//h1/text()" },
          "chapterList": {
            "list": "@js: return [{title:'第一章', url:'/c/1.html'}, {title:'第二章', url:'/c/2.html'}];"
          },
          "chapterContent": { "content": "//div[@id='content']/text()" }
        }
        """
        let jsonOrder = """
        {
          "sourceName": "倒序JSON",
          "sourceUrl": "https://jsontoc.test",
          "bookDetail": { "requestInfo": "https://jsontoc.test/book/1" },
          "chapterList": { "list": "$.chapters", "title": "title", "url": "url" },
          "chapterContent": { "content": "$.content" }
        }
        """
        let pageJSON = """
        {
          "sourceName": "页码目录",
          "sourceUrl": "https://pagetoc.test",
          "bookDetail": { "bookName": "//h1/text()" },
          "chapterList": {
            "requestInfo": "https://pagetoc.test/toc/%@pageIndex",
            "list": "//div[@id='list']/a",
            "title": "text",
            "url": "href"
          },
          "chapterContent": { "content": "//div[@id='content']/text()" }
        }
        """
        let jsonNextJSON = """
        {
          "sourceName": "JSON下一页",
          "sourceUrl": "https://jsonnext.test",
          "bookDetail": { "requestInfo": "https://jsonnext.test/book/1" },
          "chapterList": {
            "list": "$.chapters",
            "title": "title",
            "url": "url",
            "nextPageUrl": "$.next"
          },
          "chapterContent": { "content": "$.content" }
        }
        """

        let querySource = (try? BookSourceParser.parse(text: queryJSON))?.first
        let scriptSource = (try? BookSourceParser.parse(text: scriptJSON))?.first
        let orderSource = (try? BookSourceParser.parse(text: jsonOrder))?.first
        let pageSource = (try? BookSourceParser.parse(text: pageJSON))?.first
        let jsonNextSource = (try? BookSourceParser.parse(text: jsonNextJSON))?.first
        let fetched = finishAsync { () -> (queryURL: String, scriptTitles: [String], orderTitles: [String], pageTitles: [String], jsonNextTitles: [String]) in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CatalogURLStub.self]
            let session = URLSession(configuration: configuration)
            defer { session.invalidateAndCancel() }
            guard let querySource, let scriptSource, let orderSource, let pageSource, let jsonNextSource else {
                throw ProbeFailure(description: "阅读页目录源解析失败")
            }
            CatalogURLStub.setRoutes([
                "/book/1": (200, Data("<html><body><h1>上下文</h1><div id=\"list\"><a href=\"/c/1.html\">第一章</a></div></body></html>".utf8)),
                "/c/1.html": (200, Data("<div id=\"content\">一</div>".utf8))
            ])
            let queryCatalog = RuleBasedBookCatalog(recordID: "query", source: querySource, session: session)
            let queryTOC = try await queryCatalog.fetchTOC(bookID: "https://query.test/book/1")

            CatalogURLStub.setRoutes([
                "/book/2": (200, Data("<html><body><h1>脚本</h1></body></html>".utf8)),
                "/c/1.html": (200, Data("<div id=\"content\">一</div>".utf8)),
                "/c/2.html": (200, Data("<div id=\"content\">二</div>".utf8))
            ])
            let scriptCatalog = RuleBasedBookCatalog(recordID: "script", source: scriptSource, session: session)
            let scriptTOC = try await scriptCatalog.fetchTOC(bookID: "https://script.test/book/2")

            let jsonBody = #"{"chapters":[{"title":"第二章","url":"/c/2"},{"title":"第一章","url":"/c/1"}]}"#
            CatalogURLStub.setRoutes([
                "/book/1": (200, Data(jsonBody.utf8)),
                "/c/1": (200, Data(#"{"content":"一"}"#.utf8))
            ])
            let orderCatalog = RuleBasedBookCatalog(recordID: "order", source: orderSource, session: session)
            let orderTOC = try await orderCatalog.fetchTOC(bookID: "https://jsontoc.test/book/1")

            CatalogURLStub.setRoutes([
                "/book/3": (200, Data("<html><body><h1>页码</h1></body></html>".utf8)),
                "/toc/1": (200, Data("<div id=\"list\"><a href=\"/c/1.html\">第一章</a></div>".utf8)),
                "/toc/2": (200, Data("<div id=\"list\"><a href=\"/c/2.html\">第二章</a></div>".utf8)),
                "/toc/3": (200, Data("<div id=\"list\"></div>".utf8))
            ])
            let pageCatalog = RuleBasedBookCatalog(recordID: "page", source: pageSource, session: session)
            let pageTOC = try await pageCatalog.fetchTOC(bookID: "https://pagetoc.test/book/3")

            CatalogURLStub.setRoutes([
                "/book/1": (200, Data(#"{"chapters":[{"title":"第一章","url":"/c/1"}],"next":"/toc/2"}"#.utf8)),
                "/toc/2": (200, Data(#"{"chapters":[{"title":"第二章","url":"/c/2"}]}"#.utf8)),
                "/c/1": (200, Data(#"{"content":"一"}"#.utf8))
            ])
            let jsonNextCatalog = RuleBasedBookCatalog(recordID: "jsonnext", source: jsonNextSource, session: session)
            let jsonNextTOC = try await jsonNextCatalog.fetchTOC(bookID: "https://jsonnext.test/book/1")
            return (
                queryTOC.chapters.first?.url ?? "",
                scriptTOC.chapters.map(\.title),
                orderTOC.chapters.map(\.title),
                pageTOC.chapters.map(\.title),
                jsonNextTOC.chapters.map(\.title)
            )
        }
        switch fetched {
        case .failure(let error):
            errors.append("阅读页目录规则失败 \(error)")
        case .success(let result):
            if result.queryURL != "https://query.test/book/1/c/1.html" {
                errors.append("章节脚本没有用上 queryInfo.detailUrl: \(result.queryURL)")
            }
            if result.scriptTitles != ["第一章", "第二章"] {
                errors.append("脚本目录没有列出章节: \(result.scriptTitles)")
            }
            if result.orderTitles != ["第一章", "第二章"] {
                errors.append("JSON 倒序目录没有翻回正序: \(result.orderTitles)")
            }
            if result.pageTitles != ["第一章", "第二章"] {
                errors.append("页码目录没有继续抓第 2 页: \(result.pageTitles)")
            }
            if result.jsonNextTitles != ["第一章", "第二章"] {
                errors.append("JSON 目录没有跟着下一页: \(result.jsonNextTitles)")
            }
        }
    }

    private static func checkXiangSeExperienceUpgrades(_ errors: inout [String]) {
        // 1. 点击区域模式（标准 / 单手 / 全屏下翻）边界判定
        if ReaderEngine.tapAction(xFraction: 0.10, mode: .standard) != .prevPage {
            errors.append("标准点击区域左侧未返回上一页")
        }
        if ReaderEngine.tapAction(xFraction: 0.25, mode: .oneHandRight) != .toggleChrome {
            errors.append("单手模式 0.25 未触发菜单")
        }
        if ReaderEngine.tapAction(xFraction: 0.55, mode: .oneHandRight) != .nextPage {
            errors.append("单手模式 0.55 未返回下一页")
        }
        if ReaderEngine.tapAction(xFraction: 0.10, mode: .fullNext) != .nextPage {
            errors.append("全屏下翻模式左侧未返回下一页")
        }
        if ReaderEngine.tapAction(xFraction: 0.50, mode: .fullNext) != .toggleChrome {
            errors.append("全屏下翻模式中央未触发菜单")
        }

        // 2. ReaderSettingsStore 旧版 JSON 向后兼容解码
        let legacyJSON = #"{"fontSize":22,"themeID":"eyecare"}"#
        let testKey = "doudou.reader.settings.v1"
        let backup = UserDefaults.standard.data(forKey: testKey)
        defer {
            if let backup {
                UserDefaults.standard.set(backup, forKey: testKey)
            } else {
                UserDefaults.standard.removeObject(forKey: testKey)
            }
        }
        UserDefaults.standard.set(Data(legacyJSON.utf8), forKey: testKey)
        let restored = ReaderSettingsStore(loadSaved: true)
        if abs(restored.fontSize - 22) > 0.1 || restored.themeID != "eyecare" {
            errors.append("旧版 ReaderSettingsStore JSON 恢复基础字段失败")
        }
        if restored.tapZoneMode != .standard || !restored.followSystemBrightness {
            errors.append("旧版 ReaderSettingsStore JSON 缺失新字段默认值异常")
        }

        // 3. 搜索相关性打分排序（完全匹配 > 前缀匹配 > 作者匹配 > 包含匹配）
        let exact = BookSearch.relevanceScore(title: "凡人修仙传", author: "忘语", query: "凡人修仙传")
        let prefix = BookSearch.relevanceScore(title: "凡人修仙传之仙界篇", author: "忘语", query: "凡人修仙传")
        let authorOnly = BookSearch.relevanceScore(title: "魔天记", author: "忘语", query: "忘语")
        let partial = BookSearch.relevanceScore(title: "重生之凡人修仙", author: "路人", query: "凡人修仙传")
        if !(exact > prefix && prefix > partial) || authorOnly < 500 {
            errors.append("搜索相关性打分顺序错误: exact=\(exact) prefix=\(prefix) author=\(authorOnly) partial=\(partial)")
        }

        // 4. JSContextPool 连续执行隔离性
        let r1 = RuleJSEvaluator.evaluate(script: "var leaked = 'POLLUTED'; return result + '_1';", input: ["alpha"])
        let r2 = RuleJSEvaluator.evaluate(script: "return (typeof leaked === 'undefined' ? 'CLEAN' : leaked) + '_' + result;", input: ["beta"])
        if r1 != ["alpha_1"] || r2 != ["CLEAN_beta"] {
            errors.append("JSContextPool 全局变量隔离失败: r1=\(r1) r2=\(r2)")
        }

        // 5. JSC 原生 atob/btoa 真实可用（非空操作）
        let b64Result = RuleJSEvaluator.evaluate(script: "return atob(btoa('香色闺阁123'));", input: [""])
        if b64Result != ["香色闺阁123"] {
            errors.append("JSC 原生 atob/btoa 编解码失败: \(b64Result)")
        }

        // 6. XiangSeNativeTool 新增 API 与 XPathNode.raw
        let tool = XiangSeNativeTool()
        if tool.base64Encode("doudou") != "ZG91ZG91" || tool.base64Decode("ZG91ZG91") != "doudou" {
            errors.append("XiangSeNativeTool.base64Encode 异常")
        }
        if tool.sha256Encode("abc").count != 64 || tool.sha1Encode("abc").count != 40 {
            errors.append("XiangSeNativeTool 哈希长度异常")
        }
        let aesEncrypted = tool.dataByAesEncryptWithStringWithKeyWithIv("香色测试正文", "1234567890123456", "1234567890123456")
        let aesDecrypted = tool.dataByAesDecryptWithBase64StringWithKeyWithIv(aesEncrypted, "1234567890123456", "1234567890123456")
        if aesEncrypted.isEmpty || aesDecrypted != "香色测试正文" {
            errors.append("XiangSeNativeTool AES 加解密往返失败: \(aesDecrypted)")
        }
        let parsedRaw = tool.XPathParserWithSource("<div class=\"box\"><span>hi</span></div>").queryWithXPath("//div").first?.raw ?? ""
        if !parsedRaw.contains("<div") || !parsedRaw.contains("<span>hi</span>") {
            errors.append("XiangSeXPathNode.raw 未返回原始 HTML: \(parsedRaw)")
        }

        // 7. PurifyRuleItem 作用域与开关合并
        let purifyStore = ReaderSettingsStore(loadSaved: false)
        purifyStore.blockWords = "广告甲"
        purifyStore.purifyRules = [
            PurifyRuleItem(name: "全局替换", pattern: "旧词", replacement: "新词", isRegex: false, enabled: true, scopeBookID: ""),
            PurifyRuleItem(name: "单书正则", pattern: "PS[:：].*", replacement: "", isRegex: true, enabled: true, scopeBookID: "book-A"),
            PurifyRuleItem(name: "已禁用", pattern: "禁用词", replacement: "", isRegex: false, enabled: false, scopeBookID: "")
        ]
        let mergedA = purifyStore.effectiveBlockWords(forBookID: "book-A")
        let mergedB = purifyStore.effectiveBlockWords(forBookID: "book-B")
        if !mergedA.contains("广告甲") || !mergedA.contains("旧词=>新词") || !mergedA.contains("re:PS[:：].*=>") || mergedA.contains("禁用词") {
            errors.append("PurifyRuleItem 合并结果(book-A)异常: \(mergedA)")
        }
        if mergedB.contains("re:PS[:：].*=>") {
            errors.append("PurifyRuleItem 单书规则泄露到其他书籍: \(mergedB)")
        }

        // 8. StoredChapters 滑动窗口懒加载
        let tempBookFile = "selftest_window_\(UUID().uuidString).txt"
        defer { StoredChapters.delete(fileName: tempBookFile) }
        let sampleChapters = (0..<25).map { StoredChapter(index: $0, title: "第\($0 + 1)章", body: "正文\($0)") }
        do {
            try StoredChapters.save(fileName: tempBookFile, chapters: sampleChapters)
            let indexMap = StoredChapters.loadIndex(fileName: tempBookFile)
            let window = StoredChapters.loadWindow(fileName: tempBookFile, around: 12, radius: 3)
            let single = StoredChapters.loadSingle(fileName: tempBookFile, index: 20)
            if indexMap.count != 25 {
                errors.append("StoredChapters.loadIndex 数量异常: \(indexMap.count)")
            }
            if window.map(\.index) != [9, 10, 11, 12, 13, 14, 15] {
                errors.append("StoredChapters.loadWindow 窗口章节异常: \(window.map(\.index))")
            }
            if single?.body != "正文20" {
                errors.append("StoredChapters.loadSingle 读取异常: \(String(describing: single))")
            }
        } catch {
            errors.append("StoredChapters 窗口懒加载测试抛错: \(error)")
        }

        // 9. 在线书窗口懒加载全书百分比
        let sparseEngine = ReaderEngine(
            stored: [StoredChapter(index: 49, title: "第50章", body: "窗口内单章正文")],
            remoteCount: 100,
            fallbackTitle: "测试书",
            startOffset: 0,
            settings: ReaderSettingsStore(loadSaved: false)
        )
        sparseEngine.setPageSize(CGSize(width: 320, height: 500))
        let pctText = sparseEngine.percentLabel.replacingOccurrences(of: "%", with: "")
        let pctVal = Int(pctText) ?? -1
        if !(49...51).contains(pctVal) {
            errors.append("在线书窗口懒加载百分比异常: \(sparseEngine.percentLabel)")
        }

        // 10. ReaderEngine.replaceRemoteChapter 替换正文并保持后续偏移
        let replaceEngine = ReaderEngine(
            stored: [
                StoredChapter(index: 0, title: "第一章", body: "旧正文一"),
                StoredChapter(index: 1, title: "第二章", body: "旧正文二")
            ],
            remoteCount: 2,
            fallbackTitle: "替换测试",
            startOffset: 0,
            settings: ReaderSettingsStore(loadSaved: false)
        )
        replaceEngine.setPageSize(CGSize(width: 320, height: 500))
        let replacedOK = replaceEngine.replaceRemoteChapter(remoteIndex: 0, title: "第一章", body: "全新长正文内容甲乙丙丁")
        if !replacedOK || !replaceEngine.chapterBody(at: 0).contains("全新长正文内容甲乙丙丁") || replaceEngine.chapterBody(at: 1) != "旧正文二\n" && !replaceEngine.chapterBody(at: 1).contains("旧正文二") {
            errors.append("replaceRemoteChapter 替换或后续偏移异常: body0=\(replaceEngine.chapterBody(at: 0)) body1=\(replaceEngine.chapterBody(at: 1))")
        }

        // 11 & 12. JSON 搜索自定义字段选择器 + 多页页码型目录并发抓取顺序
        let asyncPhase3 = finishAsync { () -> ([CatalogBook], [String]) in
            let stubConfig = URLSessionConfiguration.ephemeral
            stubConfig.protocolClasses = [CatalogURLStub.self]
            let stubSession = URLSession(configuration: stubConfig)
            defer { stubSession.invalidateAndCancel() }

            var jsonSearchSource = UniversalBookSource(
                kind: .legado,
                name: "JSON字段源",
                sourceURL: "https://jsonfield.test"
            )
            jsonSearchSource.searchRule = SourceSearchRule(
                urlTemplate: "https://jsonfield.test/api/search?q={{key}}&p={{page}}",
                listSelector: "$.payload.rows",
                nameSelector: "$.book_name",
                authorSelector: "$.writer",
                detailURLSelector: "$.article_id",
                coverSelector: "$.img_url",
                lastChapterSelector: "$.last_chap"
            )

            var pagedTOCSource = UniversalBookSource(
                kind: .xiangse,
                name: "并发页码目录源",
                sourceURL: "https://pagedtoc6.test"
            )
            pagedTOCSource.tocRule = SourceTocRule(
                listSelector: "//div[@id='list']//a",
                nameSelector: "text",
                urlSelector: "href",
                tocRequestTemplate: "https://pagedtoc6.test/toc/p%@pageIndex"
            )

            CatalogURLStub.setRoutes([
                "/api/search": (200, Data(#"{"payload":{"rows":[{"article_id":"/book/777","book_name":"诡秘之主","writer":"爱潜水的乌贼","img_url":"https://jsonfield.test/c/777.jpg","last_chap":"第100章 终章"}]}}"#.utf8)),
                "/book/9": (200, Data("<html><body><h1>并发书</h1></body></html>".utf8)),
                "/toc/p1": (200, Data("<div id=\"list\"><a href=\"/c/1.html\">第1章</a><a href=\"/c/2.html\">第2章</a></div>".utf8))
            ])
            let searchCat = RuleBasedBookCatalog(recordID: "jsonfield", source: jsonSearchSource, session: stubSession)
            let searchHits = try await searchCat.search(query: "诡秘")

            CatalogURLStub.setRoutes([
                "/book/9": (200, Data("<html><body><h1>并发书</h1></body></html>".utf8)),
                "/toc/p1": (200, Data("<div id=\"list\"><a href=\"/c/1.html\">第1章</a></div>".utf8)),
                "/toc/p2": (200, Data("<div id=\"list\"><a href=\"/c/2.html\">第2章</a></div>".utf8)),
                "/toc/p3": (200, Data("<div id=\"list\"><a href=\"/c/3.html\">第3章</a></div>".utf8)),
                "/toc/p4": (200, Data("<div id=\"list\"><a href=\"/c/4.html\">第4章</a></div>".utf8)),
                "/toc/p5": (200, Data("<div id=\"list\"><a href=\"/c/5.html\">第5章</a></div>".utf8)),
                "/toc/p6": (200, Data("<div id=\"list\"></div>".utf8))
            ])
            let pagedCat = RuleBasedBookCatalog(recordID: "pagedtoc6", source: pagedTOCSource, session: stubSession)
            let toc = try await pagedCat.fetchTOC(bookID: "https://pagedtoc6.test/book/9")
            return (searchHits, toc.chapters.map(\.title))
        }
        switch asyncPhase3 {
        case .failure(let error):
            errors.append("第三阶段异步规则自检失败: \(error)")
        case .success(let out):
            if out.0.count != 1 || out.0[0].title != "诡秘之主" || out.0[0].author != "爱潜水的乌贼" || out.0[0].latestChapter != "第100章 终章" || out.0[0].coverURL != "https://jsonfield.test/c/777.jpg" {
                errors.append("JSON 搜索自定义字段解析异常: \(out.0)")
            }
            if out.1 != ["第1章", "第2章", "第3章", "第4章", "第5章"] {
                errors.append("并发页码目录顺序或完整性异常: \(out.1)")
            }
        }

        // 13. SourcePerformanceStore.prioritize 动态优先调度
        SourcePerformanceStore.reset()
        defer { SourcePerformanceStore.reset() }
        let fast = SwitchableSource(id: "fast", name: "快源", icon: "", note: "", group: "", host: "fast.test", source: UniversalBookSource(id: "fast", kind: .doudou, name: "快源", sourceURL: "https://fast.test", weight: 100))
        let slow = SwitchableSource(id: "slow", name: "慢源", icon: "", note: "", group: "", host: "slow.test", source: UniversalBookSource(id: "slow", kind: .doudou, name: "慢源", sourceURL: "https://slow.test", weight: 100))
        let dead = SwitchableSource(id: "dead", name: "死源", icon: "", note: "", group: "", host: "dead.test", source: UniversalBookSource(id: "dead", kind: .doudou, name: "死源", sourceURL: "https://dead.test", weight: 999))
        SourcePerformanceStore.recordSuccess(sourceID: "fast", latencyMs: 250)
        SourcePerformanceStore.recordSuccess(sourceID: "slow", latencyMs: 6000)
        SourcePerformanceStore.recordFailure(sourceID: "dead")
        SourcePerformanceStore.recordFailure(sourceID: "dead")
        SourcePerformanceStore.recordFailure(sourceID: "dead")
        let prioritized = SourcePerformanceStore.prioritize([dead, slow, fast]).map(\.id)
        if prioritized != ["fast", "slow", "dead"] {
            errors.append("SourcePerformanceStore.prioritize 排序异常: \(prioritized)")
        }
    }
}
