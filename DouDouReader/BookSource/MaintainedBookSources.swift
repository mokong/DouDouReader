import Foundation

/// 2026-12-23 对照过公开书源库和线上页面的站点。搜索或分类能列出书，目录能进到章节，章节页能读出正文。
extension PresetBookSources {
    static func maintainedVerifiedPresets() -> [PresetBookSourceItem] {
        [
            itemListPreset(
                id: "preset-deqi",
                name: "得奇小说网",
                base: "https://www.deqitxt.com",
                weight: 8080,
                summary: "得奇小说网分类页和搜索都能列出书。书籍页目录从第一章开始，章节分页会自动续上。",
                searchURL: "https://www.deqitxt.com/so/so.aspx?key={{key}}",
                searchMethod: "GET",
                searchBody: nil,
                explore: channels("https://www.deqitxt.com", [
                    ("玄幻", "/xuanhuan/"),
                    ("仙侠", "/xianxia/"),
                    ("都市", "/dushi/"),
                    ("历史", "/lishi/"),
                    ("网游", "/wangyou/"),
                    ("科幻", "/kehuan/")
                ]),
                list: ".item",
                name: ".itemtxt h3 a@text",
                author: ".itemtxt p a@text##作者：##",
                detail: ".itemtxt h3 a@href",
                cover: ".item img@src",
                toc: "#list a",
                content: ".con@text",
                startAtFirst: false
            ),
            itemListPreset(
                id: "preset-sudugu",
                name: "速读谷",
                base: "https://www.sudugu520.com",
                weight: 8040,
                summary: "速读谷分类页和搜索都能列出书。书籍页目录从第1章开始，章节分页会自动续上。",
                searchURL: "https://www.sudugu520.com/i/sor.aspx?key={{key}}",
                searchMethod: "GET",
                searchBody: nil,
                explore: channels("https://www.sudugu520.com", [
                    ("玄幻", "/xuanhuan/"),
                    ("仙侠", "/xianxia/"),
                    ("都市", "/dushi/"),
                    ("历史", "/lishi/"),
                    ("网游", "/wangyou/"),
                    ("科幻", "/kehuan/")
                ]),
                list: ".item",
                name: ".itemtxt h3 a@text",
                author: ".itemtxt p a@text##作者：##",
                detail: ".itemtxt h3 a@href",
                cover: ".item img@src",
                toc: "#list a",
                content: ".con@text",
                startAtFirst: false
            ),
            makePreset(
                id: "preset-wanwx",
                name: "玩文学",
                kind: .legado,
                summary: "玩文学书库和搜索都能列出书。详情页里的全部章节从第1章排起，正文在章节区。",
                sourceURL: "https://www.wanwx.com",
                weight: 8000,
                search: SourceSearchRule(
                    urlTemplate: "https://www.wanwx.com/search,{\"method\":\"POST\",\"body\":\"keyword={{key}}\"}",
                    httpMethod: "POST",
                    postBody: "keyword={{key}}",
                    listSelector: ".col-md-10",
                    nameSelector: "h4 a@text",
                    detailURLSelector: "h4 a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    listSelector: "#list-chapterAll a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: "#htmlContent@text"),
                explore: SourceExploreRule(
                    urlTemplate: "书库::https://www.wanwx.com/shuku/\n首页::https://www.wanwx.com/",
                    listSelector: "//a[contains(@href,'/book/')]",
                    nameSelector: "text",
                    authorSelector: "",
                    detailURLSelector: "href",
                    coverSelector: "img@src"
                )
            ),
            itemListPreset(
                id: "preset-bqxia",
                name: "笔下之趣",
                base: "https://www.bqquge.org",
                weight: 7960,
                summary: "笔下之趣的分类页和搜索都能列出书。书籍页目录从第1章开始，正文在章节区。",
                searchURL: "https://www.bqquge.org/so/{{key}}",
                searchMethod: "GET",
                searchBody: nil,
                explore: channels("https://www.bqquge.org", [
                    ("玄幻", "/xuanhuan"),
                    ("仙侠", "/xianxia"),
                    ("都市", "/dushi"),
                    ("历史", "/lishi"),
                    ("科幻", "/kehuan"),
                    ("言情", "/yanqing")
                ]),
                list: ".item",
                name: ".itemtxt h3 a@text",
                author: ".itemtxt p a@text##作者：##",
                detail: ".itemtxt h3 a@href",
                cover: ".item img@src",
                toc: "#list a",
                content: ".con@text",
                startAtFirst: false
            ),
            makePreset(
                id: "preset-luoxia123",
                name: "落霞小说",
                kind: .legado,
                summary: "落霞小说分类页能列出书名，搜索结果也能进到书籍页。目录从第一章开始，正文在内容区。",
                sourceURL: "https://www.luoxia123.com",
                weight: 7920,
                search: SourceSearchRule(
                    urlTemplate: "https://www.luoxia123.com/e/search/index.php,{\"method\":\"POST\",\"body\":\"keyboard={{key}}&show=title,writer&tempid=1&tbname=bookname\"}",
                    httpMethod: "POST",
                    postBody: "keyboard={{key}}&show=title,writer&tempid=1&tbname=bookname",
                    listSelector: "tbody tr",
                    nameSelector: "td a@text",
                    detailURLSelector: "td a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".list-group a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.luoxia123.com", [
                        ("玄幻", "/xuanhuan/"),
                        ("言情", "/yanqing/")
                    ]),
                    listSelector: ".list-group-item",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-luoxiaread",
                name: "落霞读书",
                kind: .legado,
                summary: "落霞读书分类页列出书名和作者，搜索能找到对应书籍。目录和章节正文都能直接打开。",
                sourceURL: "https://luoxiadushu.com",
                weight: 7880,
                search: SourceSearchRule(
                    urlTemplate: "https://luoxiadushu.com/?s={{key}}",
                    listSelector: ".cat-search-item",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".book-list a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: "#nr1@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://luoxiadushu.com", [
                        ("世界名著", "/mingzhu/"),
                        ("古典文学", "/jingdian/"),
                        ("武侠", "/wuxia/"),
                        ("悬疑", "/xuanyi/")
                    ]),
                    listSelector: ".pop-tit",
                    nameSelector: "text",
                    authorSelector: "",
                    detailURLSelector: ""
                )
            ),
            makePreset(
                id: "preset-kanxiaoshuo",
                name: "看小说网",
                kind: .legado,
                summary: "看小说网分类和搜索都能列出书。完整目录在章节页，正文在阅读区。",
                sourceURL: "https://kanxiaoshuo.org",
                weight: 7840,
                search: SourceSearchRule(
                    urlTemplate: "https://kanxiaoshuo.org/search?keywords={{key}}",
                    listSelector: ".list2",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    tocURLSelector: "//a[contains(@href,'/chapters')]/@href",
                    listSelector: "#chapter-ul a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: ".reading-container@text"),
                explore: SourceExploreRule(
                    urlTemplate: "全部::https://kanxiaoshuo.org/category?page={{page}}",
                    listSelector: ".book-card",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                )
            ),
            makePreset(
                id: "preset-bimidu",
                name: "笔迷读",
                kind: .legado,
                summary: "笔迷读分类页和搜索都能列出书。完整目录从第1章开始，正文在章节区。",
                sourceURL: "https://www.bimidu.com",
                weight: 7800,
                search: SourceSearchRule(
                    urlTemplate: "https://www.bimidu.com/modules/article/search.php,{\"method\":\"POST\",\"body\":\"searchkey={{key}}&searchtype=articlename\",\"charset\":\"gbk\"}",
                    httpMethod: "POST",
                    postBody: "searchkey={{key}}&searchtype=articlename",
                    listSelector: ".newlist-title",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".dirlist a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: true
                ),
                content: SourceContentRule(contentSelector: "#nr@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.bimidu.com", [
                        ("玄幻", "/fenlei/1_1.html"),
                        ("武侠", "/fenlei/2_1.html"),
                        ("都市", "/fenlei/3_1.html"),
                        ("历史", "/fenlei/4_1.html")
                    ]),
                    listSelector: ".media",
                    nameSelector: "a@title",
                    detailURLSelector: "a@href",
                    coverSelector: "img@src"
                )
            ),
            makePreset(
                id: "preset-quanbenio",
                name: "全本小说网io",
                kind: .legado,
                summary: "全本小说网分类和搜索都能列出书。详情页会转到章节列表，正文在章节区。",
                sourceURL: "https://quanben.io",
                weight: 7760,
                search: SourceSearchRule(
                    urlTemplate: "https://quanben.io/index.php?c=book&a=search&keywords={{key}}",
                    listSelector: ".list2",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    tocURLSelector: "//a[contains(@href,'list.html')]/@href",
                    listSelector: "//a[contains(@href,'/n/')]",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: ".articlebody@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://quanben.io", [
                        ("玄幻", "/c/xuanhuan.html"),
                        ("都市", "/c/dushi.html"),
                        ("仙侠", "/c/xianxia.html")
                    ]),
                    listSelector: ".list2",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                )
            ),
            makePreset(
                id: "preset-kxdu",
                name: "开心文学",
                kind: .legado,
                summary: "开心文学分类页和搜索都能列出书。目录会跳过开头的最新章，从第一章读起。",
                sourceURL: "https://www.kxdu.net",
                weight: 7720,
                search: SourceSearchRule(
                    urlTemplate: "https://www.kxdu.net/search/{{key}}.html",
                    listSelector: ".grid tr",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".chapterNum a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: true
                ),
                content: SourceContentRule(contentSelector: ".mainContenr@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.kxdu.net", [
                        ("玄幻", "/list/1.html"),
                        ("武侠", "/list/2.html"),
                        ("都市", "/list/3.html"),
                        ("历史", "/list/4.html")
                    ]),
                    listSelector: "ul.seeWell li",
                    nameSelector: "a@title",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-kushuge",
                name: "酷书阁",
                kind: .legado,
                summary: "酷书阁分类页和搜索都能列出书。目录从第1章开始，后续目录页会继续拼接。",
                sourceURL: "https://www.kushuge.com",
                weight: 7680,
                search: SourceSearchRule(
                    urlTemplate: "https://www.kushuge.com/search.php?q={{key}}",
                    listSelector: ".col-md-6 dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    listSelector: ".book_list2 a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: "//a[text()='>']/@href"
                ),
                content: SourceContentRule(contentSelector: "article@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.kushuge.com", [
                        ("玄幻", "/list1/"),
                        ("武侠", "/list2/"),
                        ("都市", "/list3/"),
                        ("历史", "/list4/")
                    ]),
                    listSelector: ".col-md-6 dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href",
                    coverSelector: "img@src"
                )
            )
        ]
    }

    private static func itemListPreset(
        id: String,
        name: String,
        base: String,
        weight: Int,
        summary: String,
        searchURL: String,
        searchMethod: String,
        searchBody: String?,
        explore: String,
        list: String,
        name nameSelector: String,
        author: String,
        detail: String,
        cover: String,
        toc: String,
        content: String,
        startAtFirst: Bool
    ) -> PresetBookSourceItem {
        makePreset(
            id: id,
            name: name,
            kind: .legado,
            summary: summary,
            sourceURL: base,
            weight: weight,
            search: SourceSearchRule(
                urlTemplate: searchURL,
                httpMethod: searchMethod,
                postBody: searchBody,
                listSelector: list,
                nameSelector: nameSelector,
                authorSelector: author,
                detailURLSelector: detail,
                coverSelector: cover
            ),
            toc: SourceTocRule(
                listSelector: toc,
                nameSelector: "text",
                urlSelector: "href",
                startAtFirstChapter: startAtFirst
            ),
            content: SourceContentRule(contentSelector: content),
            explore: SourceExploreRule(
                urlTemplate: explore,
                listSelector: list,
                nameSelector: nameSelector,
                authorSelector: author,
                detailURLSelector: detail,
                coverSelector: cover
            )
        )
    }

    private static func channels(_ base: String, _ categories: [(String, String)]) -> String {
        var lines = ["最新::\(base)/"]
        for (title, path) in categories {
            lines.append("\(title)::\(base)\(path)")
        }
        return lines.joined(separator: "\n")
    }
}
