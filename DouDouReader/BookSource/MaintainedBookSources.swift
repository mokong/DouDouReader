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
            ),
            makePreset(
                id: "preset-douyinxs",
                name: "抖音小说",
                kind: .legado,
                summary: "抖音小说分类页能列出书，搜索也能返回书名。书籍页目录从最新章排起，正文在章节区。",
                sourceURL: "https://www.douyinxs.com",
                weight: 7640,
                search: SourceSearchRule(
                    urlTemplate: "https://www.douyinxs.com/search/,{\"method\":\"POST\",\"body\":\"searchkey={{key}}&Submit=\"}",
                    httpMethod: "POST",
                    postBody: "searchkey={{key}}&Submit=",
                    listSelector: ".novelslist2 li",
                    nameSelector: ".s2 a@text",
                    detailURLSelector: ".s2 a@href"
                ),
                toc: SourceTocRule(
                    listSelector: "#list dd a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: true
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.douyinxs.com", [
                        ("玄奇", "/fenlei/1/1/"),
                        ("高武", "/fenlei/2/1/"),
                        ("修仙", "/fenlei/3/1/"),
                        ("都市", "/fenlei/4/1/"),
                        ("历史", "/fenlei/6/1/")
                    ]),
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-xiaoshuo5",
                name: "小说屋",
                kind: .legado,
                summary: "小说屋分类页和搜索都能列出书。书籍页目录从第1章开始，正文在章节区。",
                sourceURL: "https://www.xiaoshuo5.com",
                weight: 7600,
                search: SourceSearchRule(
                    urlTemplate: "https://www.xiaoshuo5.com/search.php?q={{key}}&p={{page}}",
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".book_list2 a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: nextIndexPage
                ),
                content: SourceContentRule(contentSelector: "article@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.xiaoshuo5.com", [
                        ("玄幻", "/list1/1.html"),
                        ("武侠", "/list2/1.html"),
                        ("都市", "/list3/1.html"),
                        ("历史", "/list4/1.html")
                    ]),
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                )
            ),
            makePreset(
                id: "preset-dtxsw",
                name: "大唐小说",
                kind: .legado,
                summary: "大唐小说分类页和搜索都能列出书。目录分页会继续拼接，正文在章节区。",
                sourceURL: "https://www.dtxsw.com",
                weight: 7560,
                search: SourceSearchRule(
                    urlTemplate: "https://www.dtxsw.com/search.php?q={{key}}&p={{page}}",
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".book_list2 a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: nextIndexPage
                ),
                content: SourceContentRule(contentSelector: "article@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.dtxsw.com", [
                        ("玄幻", "/list1/1.html"),
                        ("武侠", "/list2/1.html"),
                        ("都市", "/list3/1.html"),
                        ("历史", "/list4/1.html")
                    ]),
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                )
            ),
            makePreset(
                id: "preset-aishuw",
                name: "爱书网",
                kind: .legado,
                summary: "爱书网分类页和搜索都能列出书。书籍页目录从第1章开始，正文在章节区。",
                sourceURL: "https://www.aishuw.com",
                weight: 7520,
                search: SourceSearchRule(
                    urlTemplate: "https://www.aishuw.com/search.php?q={{key}}",
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".book_list2 a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: nextIndexPage
                ),
                content: SourceContentRule(contentSelector: "article@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.aishuw.com", [
                        ("玄幻", "/list1/"),
                        ("武侠", "/list2/"),
                        ("都市", "/list3/"),
                        ("历史", "/list4/")
                    ]),
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                )
            ),
            makePreset(
                id: "preset-zhuishu",
                name: "追书网",
                kind: .legado,
                summary: "追书网分类页和搜索都能列出书。目录分页会继续拼接，正文在章节区。",
                sourceURL: "https://www.zhuishu.com",
                weight: 7480,
                search: SourceSearchRule(
                    urlTemplate: "https://www.zhuishu.com/search.php?q={{key}}&p={{page}}",
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                ),
                toc: SourceTocRule(
                    listSelector: ".book_list2 a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: nextIndexPage
                ),
                content: SourceContentRule(contentSelector: "article@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.zhuishu.com", [
                        ("玄幻", "/list1/1.html"),
                        ("武侠", "/list2/1.html"),
                        ("都市", "/list3/1.html"),
                        ("历史", "/list4/1.html")
                    ]),
                    listSelector: "dl",
                    nameSelector: "h3 a@text",
                    detailURLSelector: "h3 a@href"
                )
            ),
            makePreset(
                id: "preset-bqg9",
                name: "笔趣阁5200（bqg9）",
                kind: .legado,
                summary: "笔趣阁5200 现在在 bqg9.xyz。分类页和搜索都能列出书，书籍页能看到完整目录。",
                sourceURL: "https://www.bqg9.xyz",
                weight: 7440,
                search: SourceSearchRule(
                    urlTemplate: "https://www.bqg9.xyz/modules/article/search.php?searchkey={{key}}",
                    listSelector: "table tr",
                    nameSelector: "td.odd a@text",
                    detailURLSelector: "td.odd a@href"
                ),
                toc: SourceTocRule(
                    listSelector: "#list dd a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: true
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.bqg9.xyz", [
                        ("玄幻", "/xuanhuanxiaoshuo/"),
                        ("修真", "/xiuzhenxiaoshuo/"),
                        ("都市", "/dushixiaoshuo/"),
                        ("穿越", "/chuanyuexiaoshuo/")
                    ]),
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-biquge555",
                name: "笔趣阁555",
                kind: .legado,
                summary: "笔趣阁555 分类页和搜索都能列出书。书籍页目录从第1章开始，正文在章节区。",
                sourceURL: "https://www.biquge555.net",
                weight: 7400,
                search: SourceSearchRule(
                    urlTemplate: "https://www.biquge555.net/search/?searchkey={{key}}",
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                ),
                toc: SourceTocRule(
                    listSelector: "#list a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.biquge555.net", [
                        ("玄幻", "/xiaoshuo/xuanhuan_1/"),
                        ("武侠", "/xiaoshuo/wuxia_1/"),
                        ("言情", "/xiaoshuo/yanqing_1/"),
                        ("穿越", "/xiaoshuo/chuanyue_1/")
                    ]),
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-shoujix",
                name: "手机小说",
                kind: .legado,
                summary: "手机小说分类页能列出书。书籍页目录从最新章排起，正文在章节区。搜索词需要至少 10 个字。",
                sourceURL: "https://www.shoujix.com",
                weight: 7360,
                search: SourceSearchRule(
                    urlTemplate: "https://www.shoujix.com/search/,{\"method\":\"POST\",\"body\":\"searchkey={{key}}\",\"charset\":\"gbk\"}",
                    httpMethod: "POST",
                    postBody: "searchkey={{key}}",
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                ),
                toc: SourceTocRule(
                    listSelector: "#list dd a",
                    nameSelector: "text",
                    urlSelector: "href",
                    startAtFirstChapter: true
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: channels("https://www.shoujix.com", [
                        ("玄幻", "/xhqh/"),
                        ("武侠", "/wx/"),
                        ("仙侠", "/xx/"),
                        ("都市", "/ds/"),
                        ("历史", "/ls/")
                    ]),
                    listSelector: "span.s2",
                    nameSelector: "a@text",
                    detailURLSelector: "a@href"
                )
            ),
            makePreset(
                id: "preset-sto66",
                name: "思兔阅读",
                kind: .legado,
                summary: "思兔阅读书库和搜索都能列出书。详情页会打开完整目录，目录分页会继续拼接。",
                sourceURL: "https://www.sto66.com",
                weight: 7320,
                search: SourceSearchRule(
                    urlTemplate: "https://www.sto66.com/search/{{key}}.html",
                    listSelector: ".bookbox",
                    nameSelector: ".bookname a@text",
                    authorSelector: ".author@text##作者：##",
                    detailURLSelector: ".bookname a@href"
                ),
                toc: SourceTocRule(
                    tocURLSelector: "//a[text()='查看全部章节 >>']/@href",
                    listSelector: "#allchapter dd a",
                    nameSelector: "text",
                    urlSelector: "href",
                    nextTocURLSelector: "//a[@id='linkNext']/@href"
                ),
                content: SourceContentRule(contentSelector: "#content@text"),
                explore: SourceExploreRule(
                    urlTemplate: "书库::https://www.sto66.com/library.html\n排行::https://www.sto66.com/ranking.html\n全本::https://www.sto66.com/full.html",
                    listSelector: ".bookbox",
                    nameSelector: ".bookname a@text",
                    authorSelector: ".author@text##作者：##",
                    detailURLSelector: ".bookname a@href"
                )
            ),
            makePreset(
                id: "preset-wtzw",
                name: "梧桐中文",
                kind: .legado,
                summary: "梧桐中文书库和搜索都能列出书。书籍页目录能进到章节，正文在阅读区。",
                sourceURL: "https://www.wtzw.com",
                weight: 7280,
                search: SourceSearchRule(
                    urlTemplate: "https://www.wtzw.com/search-{{key}}.html?p={{page}}",
                    listSelector: ".w_picTxt_lr li",
                    nameSelector: ".sTit a@text",
                    detailURLSelector: ".sTit a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    listSelector: ".w_ulTxt li a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: "#read_page@text"),
                explore: SourceExploreRule(
                    urlTemplate: "都市::https://www.wtzw.com/shuku.html?category=3&p={{page}}\n历史::https://www.wtzw.com/shuku.html?category=6&p={{page}}",
                    listSelector: ".w_picTxt_lr li",
                    nameSelector: ".sTit a@text",
                    detailURLSelector: ".sTit a@href",
                    coverSelector: "img@src"
                )
            ),
            makePreset(
                id: "preset-iqiyi",
                name: "爱奇艺小说",
                kind: .legado,
                summary: "爱奇艺小说书库和搜索都能列出书。详情页会打开全部章节，正文在阅读区。",
                sourceURL: "https://wenxue.iqiyi.com",
                weight: 7240,
                search: SourceSearchRule(
                    urlTemplate: "https://wenxue.iqiyi.com/book/search-{{key}}-1.html",
                    listSelector: ".stacksBook",
                    nameSelector: ".stacksBook-tit a@text",
                    detailURLSelector: ".stacksBook-tit a@href",
                    coverSelector: "img@src"
                ),
                toc: SourceTocRule(
                    tocURLSelector: "//a[contains(@href,'/book/catalog-')]/@href",
                    listSelector: ".catalog-chapter a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(contentSelector: ".reader-article@text"),
                explore: SourceExploreRule(
                    urlTemplate: "书库::https://wenxue.iqiyi.com/book/lib-18l2g48o37_0_0-51-0-1.html",
                    listSelector: ".stacksBook",
                    nameSelector: ".stacksBook-tit a@text",
                    detailURLSelector: ".stacksBook-tit a@href",
                    coverSelector: "img@src"
                )
            ),
            makePreset(
                id: "preset-diancang",
                name: "中华典藏",
                kind: .legado,
                summary: "中华典藏分类页和搜索都能列出书。书籍页能打开章节目录，正文在章节区。",
                sourceURL: "https://www.diancang.xyz",
                weight: 7200,
                search: SourceSearchRule(
                    urlTemplate: "https://www.diancang.xyz/e/search/index.php,{\"method\":\"POST\",\"body\":\"tbname=bookname&show=title&tempid=1&keyboard={{key}}\"}",
                    httpMethod: "POST",
                    postBody: "tbname=bookname&show=title&tempid=1&keyboard={{key}}",
                    listSelector: "table.table-striped tbody tr",
                    nameSelector: "td a@text",
                    detailURLSelector: "td a@href"
                ),
                toc: SourceTocRule(
                    listSelector: "li.vv-book a",
                    nameSelector: "text",
                    urlSelector: "href"
                ),
                content: SourceContentRule(
                    contentSelector: "#content@text",
                    replaceRules: ["##0 1 2 3##", "##4 5 6##", "##(?m)^0$##"]
                ),
                explore: SourceExploreRule(
                    urlTemplate: "外国名著::https://www.diancang.xyz/waiguomingzhu/\n诗词戏曲::https://www.diancang.xyz/shicixiqu/",
                    listSelector: "table.table-striped tbody tr",
                    nameSelector: "td a@text",
                    detailURLSelector: "td a@href"
                )
            ),
        ]
    }

    /// 目录页只给出页码时，取当前页后面那一页。
    private static let nextIndexPage = """
    @js:
    var html = String(result);
    var cur = 1;
    var active = html.match(/page-item\\s+active[\\s\\S]{0,180}?index_(\\d+)\\.html/);
    if (active) cur = parseInt(active[1], 10);
    var hit = html.match(new RegExp('href="([^"]*index_' + (cur + 1) + '\\\\.html)"'));
    return hit ? hit[1] : '';
    """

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
