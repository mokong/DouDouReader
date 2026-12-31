# 豆豆阅读 (DouDouReader)

<p align="center">
  <img src="DouDouReader/Assets.xcassets/AppIcon.appiconset/AppIcon-512@2x.png" width="100" height="100" alt="DouDouReader Icon" style="border-radius: 22px; box-shadow: 0 4px 12px rgba(0,0,0,0.12);" />
</p>

<p align="center">
  <b>一款为沉浸阅读与极速响应而生的多平台小说阅读器</b><br>
  <i>基于 SwiftUI & SwiftData 原生打造 · 适配 iOS / macOS / iPadOS / visionOS</i>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white" alt="Swift">
  <img src="https://img.shields.io/badge/iOS-17.6+-007AFF?logo=apple&logoColor=white" alt="iOS">
  <img src="https://img.shields.io/badge/macOS-15.0+-000000?logo=apple&logoColor=white" alt="macOS">
  <img src="https://img.shields.io/badge/visionOS-1.0+-5856D6?logo=apple&logoColor=white" alt="visionOS">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License">
</p>

---

## 📱 界面预览

| 书架主页 | 沉浸阅读 | 发现与找书 | 书源管理 |
| :---: | :---: | :---: | :---: |
| <img src="docs/images/screenshot_shelf.png" width="220" alt="书架主页" /> | <img src="docs/images/screenshot_reader.png" width="220" alt="沉浸阅读" /> | <img src="docs/images/screenshot_discover.png" width="220" alt="发现与找书" /> | <img src="docs/images/screenshot_sources.png" width="220" alt="书源管理" /> |
| 暖纸色质感 · 置顶追更 · 接着读 | 纸白排版 · 多维定制 · 无扰阅读 | 分类探索 · 多源聚合 · 实时热搜 | 阅读 3.0 / 香色兼容 · 测速调度 |

---

## ✨ 核心特性

### 📖 极度舒适的阅读排版
- **TextKit 原生高保真分页**：精确定位页面边界，翻页迅速，不漏字不溢出。
- **多种翻页动画**：支持仿真翻页、跟手覆盖翻页、左右滑动、真·连续纵向滚屏及无动画极速切页。
- **6 套考究主题配色**：纸白、护眼、羊皮、烟灰、夜间，以及随系统自适应的“自动”外观；支持真实系统屏幕亮度调节与「跟随系统」开关。
- **全方位排版定制**：字号、行距、段间距、首行缩进、字距、对齐方式、四周边距细调。
- **无扰阅读与单手操控**：支持标准、单手、全屏下翻三种点按翻页区域预设、音量键翻页（听书时自动暂停拦截）及轻量触感反馈；长按正文支持复制、书内搜索、系统词典查词与一键净化。
- **独立净化规则管理**：支持全局与单书作用域、普通替换与正则规则开关、实时预览、常见网文去广告预设与 JSON 导入导出。
- **字型自由扩展**：支持直接导入外部 `.ttf` / `.otf` 自定义字体文件。
- **简繁体一键切换与屏蔽词过滤**：内置高效字典映射与预编译屏蔽词正则清洗。

### ⚡ 毫秒级解析与高性能架构
- **智能编码识别**：自动探测并适配 UTF-8（含 BOM）、UTF-16、GB18030 等中文小说常见格式。
- **正则预编译分章池**：内置常用大章、卷、序章、番外智能分章表达式，使用预编译 `NSRegularExpression` 缓存池，几万章巨作毫秒级分发，彻底消除主线程卡顿。
- **轻量 EPUB 流式解压**：仅提取核心元数据、`container.xml`、`content.opf` 及正文 XHTML，跳过海量高清多媒体解压开销，内存占用极低。
- **按提交检索**：发现页与多源搜索在确认关键词后发起检索，避免输入过程中反复打到书源。
- **SwiftData 批量写入调优**：全本缓存采用分批写入（Batch Commit），将百万字数千章的落盘事务合并处理，避免高频 I/O 导致 UI 掉帧。

### 📚 智能书架与追更系统
- **多元管理**：支持置顶小说、按“最近阅读/加入时间/书名”智能排序、自定义书架分组筛选与批量多选管理（置顶、移至分组、删除）。
- **视图与自适应外观**：提供雅致大封面网格与精简列表两种模式，书架、发现与书源管理全面适配系统浅色暖纸与深色暖炭双主题。
- **断点续读与进度管理**：无论本地书目还是网络章节，实时记录最后阅读位置与全本百分比。
- **后台智能追更**：单本或一键全书架后台检查目录更新，有新章节时自动展现醒目更新角标。

### 🌐 强大的开放书源生态
- **多标准兼容**：全面兼容「阅读 3.0」规则与「香色闺阁」源，支持本地 `.xbs`、`.json` 文件导入或网络 URL 一键订阅。
- **香色请求与分类发现**：执行香色 `bookWorld` 分类/筛选，以及 `requestInfo` 的 URL 模板、`@js:` 脚本和 `POST`/`httpHeaders`；目录与正文模板支持 `%@result`，发现地址支持 `%@filter`、`%@pageIndex`、`%@offset`。
- **章节内分页自动拼接**：单章被拆成 `1/2页`、`123_2.html` 的站点自动续抓拼接，剥离翻页提示与交界重复标题，且不会误吞下一章；中间页失败时保留已抓到的正文。
- **详情页规则增强**：支持香色 `bookDetail` 请求模板拼装详情地址，以及直接返回 JSON 的详情页目录提取。
- **书籍元数据清洗**：分类与连载状态的复合文本（如 `"[玄幻奇幻]"`、`"玄幻 · 连载中 · 128万字"`）自动拆分归一，发现与搜索结果卡片不再出现空的重复分隔符。
- **发现与搜索封面**：列表行没有图时，会用同一页里指向同一本书的封面补上；仍然没有时，卡片出现后再从详情页取封面。详情页会识别 `og:image`、常见封面容器，以及和书名一致的图片。
- **内置精品目录**：预设常用精选站点，开箱即搜即读。发现页优先沿用已选书源，否则选择可用的 HTTPS 站点，避免一打开就落到失效的明文站点。2026-12-23 又补入得奇小说网、速读谷、玩文学、笔下之趣、落霞小说、落霞读书、看小说网、笔迷读、全本小说网io、开心文学和酷书阁，这些站点当天都能列出书目并读到章节正文。同日继续补入抖音小说、小说屋、大唐小说、爱书网、追书网、笔趣阁5200（bqg9）、笔趣阁555、手机小说、思兔阅读、梧桐中文、爱奇艺小说和中华典藏，分类或搜索能列出书，并且能打开目录、读到章节正文。
- **在线书窗口懒加载**：仅按阅读进度滑动窗口加载邻近章节正文，万章全本缓存也能毫秒级秒开并突破整本内存上限。
- **灵活的源管理与登录验证**：书源管理独立为一级底部 Tab（切换保活不丢状态），支持分组管理、一键启停、权重调控、一键批量测速校验、异常源停用及交互式网页登录/验证（自动同步 Cookie）。
- **先看详情再阅读与原地切源**：从发现或搜索点开一本书，会先显示封面、简介与可正/倒序切换的目录列表，支持直接加入书架或点击任意章节直接开读；多源聚合命中的书籍可在详情页顶部一键切换候选书源并实时预览各自目录。
- **高并发精准聚合搜索与智能调度**：支持 10 路并发搜索、单源搜索翻页、书名/作者相关性精准排序，并记录书源历史响应速度与连续失败次数，自动优先调度快且稳的书源；JS 脚本采用上下文池化复用，网页验证页支持等待跳转并自动回写 Cookie。
- **章节并发去重与正文刷新**：按章节下标去重并发拉取，取消后台预取与主动跳章间的全局锁阻塞，支持 1~8 章后台预加载与工具栏一键「刷新本章」覆盖脏缓存。
- **目录分页与加密正文**：目录带下一页或页码时会继续拼接；书源脚本可调用 `nativeTool` 做 MD5、缓存和 AES 解密，目录脚本也能读到 `params.queryInfo`。遇到常见网页验证时，会改用系统 WebView 再取一次页面。
- **阅读页目录与换源**：打开目录会向当前书源刷新章节，失败时仍显示已保存的目录。阅读栏可直接换源；换源列表保留当前书源，并按最新章节排序。当前章节在新书源加载成功之前，不会改掉原来的书源。
- **全本离线高速缓存**：4 路并发极速下载，支持断点续传（自动跳过已缓存章节），并在书架提供可视化缓存占用监控与一键清理。

### 🎧 语音听书（TTS）与后台播放
- **系统级朗读**：基于 `AVSpeechSynthesizer`，支持后台锁屏播放、线控与控制中心联动。
- **多音色与精准调速**：系统中文音色随意切换，支持 0.32–0.80 倍速无极调节。
- **双维度切段**：支持“按页”或“按章”无缝跳转段落。
- **音频中断保护**：朗读过程中音频会话被中断（蓝牙断开、来电、其他 App 抢占）时自动暂停（不停止、不自动恢复），并弹窗「朗读被中断，是否退出朗读？」，用户可选择「继续朗读」或「退出朗读」；中断结束仅重新激活音频会话，不自动恢复朗读；仅 iOS/visionOS 注册 AVAudioSession 中断监听（macOS 不适用）。

---

## 🛠️ 环境要求

| 项目 | 要求 |
| :--- | :--- |
| **开发环境** | Xcode 16.0+ |
| **编程语言** | Swift 5.10 / Swift 6 兼容 |
| **支持平台** | iOS 17.6+ / macOS 15.0+ / visionOS 1.0+ |
| **工程文件** | `DouDouReader.xcodeproj`（采用 Xcode 现代化同步目录结构） |

---

## 🚀 编译与运行

### 1. 使用 Xcode 打开
1. 双击打开 `DouDouReader.xcodeproj`。
2. 在顶部 Scheme 中选择 `DouDouReader`。
3. 目标设备选择 **iPhone 模拟器 / 真机**、**My Mac** 或 **visionOS 模拟器**。
4. 按 `Cmd + R` 即可运行。

### 2. 命令行快速构建
```bash
# 构建 macOS 目标
xcodebuild -project DouDouReader.xcodeproj -scheme DouDouReader -destination 'platform=macOS' -configuration Debug build
```

### 3. 自动化测试与诊断
DouDouReader 内置了完备的自动化自检工具：

- **基础逻辑自检**（校验分章、分页、编码、简繁、ATS、书源解析器）：
  ```bash
  /path/to/DouDouReader.app/Contents/MacOS/DouDouReader -selfTest
  # 校验通过控制台打印：LOGIC_OK
  ```
- **生成高保真预览截图**：
  ```bash
  /path/to/DouDouReader.app/Contents/MacOS/DouDouReader -renderScreenshots
  ```
- **直接进入发现页**：
  ```bash
  /path/to/DouDouReader.app/Contents/MacOS/DouDouReader -openSources
  ```

---

## 📂 项目结构

```text
DouDouReader/
├── App/                # 应用程序生命周期、入口与全局外观
├── Library/            # 书架模型、书籍存储 (BookStorage)、示例图书、本地文件导入
├── Text/               # 正文解码 (EncodingDetector)、分章器 (ChapterSplitter)、简繁转换、TextKit 分页引擎
├── Reader/             # 阅读器主界面、排版菜单、主题色彩、TTS 听书控制器
├── BookSource/         # 书源规则引擎 (BookSourceEngine)、XPath/JSONPath 抓取器、内置源与订阅管理器
├── Diagnostics/        # 自动化自检 (-selfTest) 与高保真截图生成器 (-renderScreenshots)
└── Assets.xcassets/    # 图标、色板与应用素材
```

---

## 🔒 隐私与数据存储

- **完全本地化**：用户的书架、书签、书源配置均保存在本地 `SwiftData` 容器中。
- **文件沙盒存储**：书籍文件与导入的外部字体均安全保存在系统沙盒的 `Application Support/DouDouReader/` 目录下，不产生冗余残留。
- **网络安全性 (ATS)**：应用支持 HTTPS 书源及经用户许可的自定义/内置网络源请求，无多余隐私追踪与第三方 SDK 依赖。

---

## 📄 开源协议

本项目采用 [MIT License](LICENSE) 开源协议，欢迎交流学习与提交 PR！
