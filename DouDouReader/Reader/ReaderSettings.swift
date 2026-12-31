import Foundation
import Observation

enum PageTurnMode: String, Codable, CaseIterable, Identifiable {
    case curl
    case cover
    case horizontal
    case vertical
    case none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .curl: "仿真"
        case .cover: "覆盖"
        case .horizontal: "左右"
        case .vertical: "上下"
        case .none: "无"
        }
    }
}

enum SpacingPreset: String, CaseIterable, Identifiable {
    case compact
    case standard
    case relaxed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "紧凑"
        case .standard: "适中"
        case .relaxed: "宽松"
        }
    }

    var values: (line: Double, paragraph: Double, marginX: Double, marginY: Double) {
        switch self {
        case .compact: (4, 8, 16, 2)
        case .standard: (8, 14, 22, 4)
        case .relaxed: (14, 22, 28, 10)
        }
    }
}

nonisolated enum ChineseScript: Int, Codable, CaseIterable, Identifiable {
    case original = 0
    case simplified = 1
    case traditional = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .original: "原文"
        case .simplified: "简体"
        case .traditional: "繁体"
        }
    }
}

nonisolated enum TextAlignmentChoice: Int, Codable, CaseIterable, Identifiable {
    case left = 0
    case center = 1
    case right = 2
    case justified = 3

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .left: "左"
        case .center: "中"
        case .right: "右"
        case .justified: "两端"
        }
    }
}

enum PopGestureMode: Int, Codable, CaseIterable, Identifiable {
    case disabled = 0
    case antiMistouch = 1
    case always = 2

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .disabled: "禁用"
        case .antiMistouch: "防误触"
        case .always: "总是"
        }
    }
}

enum SpeechReadMode: Int, Codable, CaseIterable, Identifiable {
    case page = 0
    case chapter = 1

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .page: "按页"
        case .chapter: "按章"
        }
    }
}

nonisolated enum TapZoneMode: Int, Codable, CaseIterable, Identifiable, Sendable {
    case standard = 0
    case oneHandRight = 1
    case fullNext = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .standard: "标准"
        case .oneHandRight: "单手"
        case .fullNext: "全屏下翻"
        }
    }
}

nonisolated struct PurifyRuleItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var pattern: String
    var replacement: String = ""
    var isRegex: Bool = false
    var enabled: Bool = true
    var scopeBookID: String = "" // 空串表示全局，否则仅对该书生效
}

nonisolated struct LayoutSnapshot: Equatable, Hashable, Sendable {
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double
    var paragraphSpacing: Double
    var indentChars: Int
    var kern: Double
    var alignment: Int
    var script: Int
    var themeID: String
    var blockWords: String
    var interfaceDark: Bool
}

struct ChromeSnapshot: Equatable {
    var showsHeader: Bool
    var showsFooter: Bool
    var marginX: Double
    var marginTop: Double
    var marginBottom: Double
    var pageMode: String
}

@Observable
final class ReaderSettingsStore {
    var fontSize: Double = 20 { didSet { persist() } }
    var fontName: String = "" { didSet { persist() } }
    var lineSpacing: Double = 8 { didSet { persist() } }
    var paragraphSpacing: Double = 14 { didSet { persist() } }
    var indentChars: Int = 2 { didSet { persist() } }
    var horizontalMargin: Double = 22 { didSet { persist() } }
    var topMargin: Double = 4 { didSet { persist() } }
    var bottomMargin: Double = 4 { didSet { persist() } }
    var kern: Double = 0 { didSet { persist() } }
    var alignment: Int = 0 { didSet { persist() } }
    var themeID: String = "auto" { didSet { persist() } }
    /// 点「夜间」之前的主题，再点一次就回到这里。
    var dayThemeID: String = "paper" { didSet { persist() } }
    var pageModeRaw: String = PageTurnMode.curl.rawValue { didSet { persist() } }
    var scriptRaw: Int = 0 { didSet { persist() } }
    var brightness: Double = 1 { didSet { persist() } }
    var followSystemBrightness: Bool = true { didSet { persist() } }
    var tapZoneModeRaw: Int = TapZoneMode.standard.rawValue { didSet { persist() } }
    var keepScreenOn: Bool = false { didSet { persist() } }
    var showTime: Bool = true { didSet { persist() } }
    var showBattery: Bool = true { didSet { persist() } }
    var showChapterTitle: Bool = true { didSet { persist() } }
    var showPageProgress: Bool = true { didSet { persist() } }
    var showBookPercent: Bool = true { didSet { persist() } }
    var popGestureRaw: Int = PopGestureMode.antiMistouch.rawValue { didSet { persist() } }
    var autoInterval: Double = 8 { didSet { persist() } }
    var speechRate: Double = 0.48 { didSet { persist() } }
    var speechModeRaw: Int = 0 { didSet { persist() } }
    /// 用户选择的朗读音色 identifier；空字符串表示系统默认 zh-CN。
    var speechVoiceID: String = "" { didSet { persist() } }
    var sleepMinutes: Int = 0 { didSet { persist() } }
    var blockWords: String = "" { didSet { persist() } }
    var volumeKeyPaging: Bool = false { didSet { persist() } }
    var purifyRules: [PurifyRuleItem] = [] { didSet { persist() } }
    var prefetchChapterCount: Int = 4 { didSet { persist() } }

    private(set) var revision = 0
    private var ready = false
    /// 落盘去抖用的在途写入。
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?

    var pageMode: PageTurnMode {
        get { PageTurnMode(rawValue: pageModeRaw) ?? .curl }
        set { pageModeRaw = newValue.rawValue }
    }

    var script: ChineseScript {
        get { ChineseScript(rawValue: scriptRaw) ?? .original }
        set { scriptRaw = newValue.rawValue }
    }

    var alignmentChoice: TextAlignmentChoice {
        get { TextAlignmentChoice(rawValue: alignment) ?? .left }
        set { alignment = newValue.rawValue }
    }

    var popGesture: PopGestureMode {
        get { PopGestureMode(rawValue: popGestureRaw) ?? .antiMistouch }
        set { popGestureRaw = newValue.rawValue }
    }

    var speechMode: SpeechReadMode {
        get { SpeechReadMode(rawValue: speechModeRaw) ?? .page }
        set { speechModeRaw = newValue.rawValue }
    }

    var tapZoneMode: TapZoneMode {
        get { TapZoneMode(rawValue: tapZoneModeRaw) ?? .standard }
        set { tapZoneModeRaw = newValue.rawValue }
    }

    var showsHeader: Bool { showTime || showBattery || showChapterTitle }
    var showsFooter: Bool { showPageProgress || showBookPercent }

    convenience init() {
        self.init(loadSaved: true)
    }

    /// `loadSaved == false` keeps the in-memory defaults and never writes UserDefaults.
    /// Logic checks use it so a test run cannot replace the reader's saved settings.
    init(loadSaved: Bool) {
        if loadSaved,
           let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            fontSize = stored.fontSize
            fontName = stored.fontName
            lineSpacing = stored.lineSpacing
            paragraphSpacing = stored.paragraphSpacing
            indentChars = stored.indentChars
            horizontalMargin = stored.horizontalMargin
            topMargin = stored.topMargin
            bottomMargin = stored.bottomMargin
            kern = stored.kern
            alignment = stored.alignment
            themeID = stored.themeID
            dayThemeID = stored.dayThemeID
            pageModeRaw = stored.pageModeRaw
            scriptRaw = stored.scriptRaw
            brightness = stored.brightness
            followSystemBrightness = stored.followSystemBrightness
            tapZoneModeRaw = stored.tapZoneModeRaw
            keepScreenOn = stored.keepScreenOn
            showTime = stored.showTime
            showBattery = stored.showBattery
            showChapterTitle = stored.showChapterTitle
            showPageProgress = stored.showPageProgress
            showBookPercent = stored.showBookPercent
            popGestureRaw = stored.popGestureRaw
            autoInterval = stored.autoInterval
            speechRate = stored.speechRate
            speechModeRaw = stored.speechModeRaw
            speechVoiceID = stored.speechVoiceID
            sleepMinutes = stored.sleepMinutes
            blockWords = stored.blockWords
            volumeKeyPaging = stored.volumeKeyPaging
            purifyRules = stored.purifyRules
            prefetchChapterCount = stored.prefetchChapterCount
        }
        clamp()
        ready = loadSaved
    }

    func effectiveBlockWords(forBookID bookID: String = "") -> String {
        var parts: [String] = []
        let trimmedBase = blockWords.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBase.isEmpty {
            parts.append(trimmedBase)
        }
        for rule in purifyRules where rule.enabled {
            guard rule.scopeBookID.isEmpty || rule.scopeBookID == bookID else { continue }
            let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !pattern.isEmpty else { continue }
            let replacement = rule.replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            if rule.isRegex {
                parts.append("re:\(pattern)=>\(replacement)")
            } else if !replacement.isEmpty {
                parts.append("\(pattern)=>\(replacement)")
            } else {
                parts.append(pattern)
            }
        }
        return parts.joined(separator: "\n")
    }

    func layoutSnapshot(interfaceDark: Bool, bookID: String = "") -> LayoutSnapshot {
        LayoutSnapshot(
            fontName: fontName,
            fontSize: fontSize,
            lineSpacing: lineSpacing,
            paragraphSpacing: paragraphSpacing,
            indentChars: indentChars,
            kern: kern,
            alignment: alignment,
            script: scriptRaw,
            themeID: themeID,
            blockWords: effectiveBlockWords(forBookID: bookID),
            interfaceDark: interfaceDark
        )
    }

    func chromeSnapshot() -> ChromeSnapshot {
        ChromeSnapshot(
            showsHeader: showsHeader,
            showsFooter: showsFooter,
            marginX: horizontalMargin,
            marginTop: topMargin,
            marginBottom: bottomMargin,
            pageMode: pageModeRaw
        )
    }

    func theme(interfaceDark: Bool) -> ReadingTheme {
        ReadingThemes.resolve(id: themeID, interfaceDark: interfaceDark)
    }

    var activeSpacingPreset: SpacingPreset? {
        for preset in SpacingPreset.allCases {
            let v = preset.values
            if abs(lineSpacing - v.line) < 0.5,
               abs(paragraphSpacing - v.paragraph) < 0.5,
               abs(horizontalMargin - v.marginX) < 0.5,
               abs(topMargin - v.marginY) < 0.5,
               abs(bottomMargin - v.marginY) < 0.5 {
                return preset
            }
        }
        return nil
    }

    func apply(preset: SpacingPreset) {
        let v = preset.values
        lineSpacing = v.line
        paragraphSpacing = v.paragraph
        horizontalMargin = v.marginX
        topMargin = v.marginY
        bottomMargin = v.marginY
    }

    func resetTypography() {
        fontSize = 20
        fontName = ""
        lineSpacing = 8
        paragraphSpacing = 14
        indentChars = 2
        horizontalMargin = 22
        topMargin = 4
        bottomMargin = 4
        kern = 0
        alignment = 0
    }

    func appendBlockWord(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = blockWords
            .split { " ,，;；\n".contains($0) }
            .map(String.init)
        guard !existing.contains(trimmed) else { return }
        if blockWords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            blockWords = trimmed
        } else {
            blockWords += "\n" + trimmed
        }
    }

    private func clamp() {
        fontSize = min(40, max(14, fontSize))
        lineSpacing = min(36, max(0, lineSpacing))
        paragraphSpacing = min(48, max(0, paragraphSpacing))
        indentChars = min(4, max(0, indentChars))
        horizontalMargin = min(56, max(12, horizontalMargin))
        topMargin = min(36, max(0, topMargin))
        bottomMargin = min(36, max(0, bottomMargin))
        brightness = min(1, max(0.15, brightness))
        autoInterval = min(30, max(3, autoInterval))
        speechRate = min(0.8, max(0.32, speechRate))
        prefetchChapterCount = min(8, max(1, prefetchChapterCount))
    }

    /// 滑块拖动时每 tick 都会改值，但只有停下来那一次值得写盘。
    /// revision 仍然每次都涨，重排与重绘的节奏不变。
    private func persist() {
        guard ready else { return }
        revision += 1
        pendingWrite?.cancel()
        pendingWrite = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.writeNow()
        }
    }

    /// 立刻落盘。去抖窗口内的改动不能丢：退到后台时由 App 调一次。
    func flush() {
        pendingWrite?.cancel()
        pendingWrite = nil
        guard ready else { return }
        writeNow()
    }

    private func writeNow() {
        let stored = Stored(store: self)
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static let storageKey = "doudou.reader.settings.v1"

    private struct Stored: Codable {
        var fontSize: Double
        var fontName: String
        var lineSpacing: Double
        var paragraphSpacing: Double
        var indentChars: Int
        var horizontalMargin: Double
        var topMargin: Double
        var bottomMargin: Double
        var kern: Double
        var alignment: Int
        var themeID: String
        var dayThemeID: String
        var pageModeRaw: String
        var scriptRaw: Int
        var brightness: Double
        var followSystemBrightness: Bool
        var tapZoneModeRaw: Int
        var keepScreenOn: Bool
        var showTime: Bool
        var showBattery: Bool
        var showChapterTitle: Bool
        var showPageProgress: Bool
        var showBookPercent: Bool
        var popGestureRaw: Int
        var autoInterval: Double
        var speechRate: Double
        var speechModeRaw: Int
        var speechVoiceID: String
        var sleepMinutes: Int
        var blockWords: String
        var volumeKeyPaging: Bool
        var purifyRules: [PurifyRuleItem]
        var prefetchChapterCount: Int

        init(store: ReaderSettingsStore) {
            fontSize = store.fontSize
            fontName = store.fontName
            lineSpacing = store.lineSpacing
            paragraphSpacing = store.paragraphSpacing
            indentChars = store.indentChars
            horizontalMargin = store.horizontalMargin
            topMargin = store.topMargin
            bottomMargin = store.bottomMargin
            kern = store.kern
            alignment = store.alignment
            themeID = store.themeID
            dayThemeID = store.dayThemeID
            pageModeRaw = store.pageModeRaw
            scriptRaw = store.scriptRaw
            brightness = store.brightness
            followSystemBrightness = store.followSystemBrightness
            tapZoneModeRaw = store.tapZoneModeRaw
            keepScreenOn = store.keepScreenOn
            showTime = store.showTime
            showBattery = store.showBattery
            showChapterTitle = store.showChapterTitle
            showPageProgress = store.showPageProgress
            showBookPercent = store.showBookPercent
            popGestureRaw = store.popGestureRaw
            autoInterval = store.autoInterval
            speechRate = store.speechRate
            speechModeRaw = store.speechModeRaw
            speechVoiceID = store.speechVoiceID
            sleepMinutes = store.sleepMinutes
            blockWords = store.blockWords
            volumeKeyPaging = store.volumeKeyPaging
            purifyRules = store.purifyRules
            prefetchChapterCount = store.prefetchChapterCount
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 20
            fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? ""
            lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? 8
            paragraphSpacing = try c.decodeIfPresent(Double.self, forKey: .paragraphSpacing) ?? 14
            indentChars = try c.decodeIfPresent(Int.self, forKey: .indentChars) ?? 2
            horizontalMargin = try c.decodeIfPresent(Double.self, forKey: .horizontalMargin) ?? 22
            topMargin = try c.decodeIfPresent(Double.self, forKey: .topMargin) ?? 4
            bottomMargin = try c.decodeIfPresent(Double.self, forKey: .bottomMargin) ?? 4
            kern = try c.decodeIfPresent(Double.self, forKey: .kern) ?? 0
            alignment = try c.decodeIfPresent(Int.self, forKey: .alignment) ?? 0
            themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? "auto"
            dayThemeID = try c.decodeIfPresent(String.self, forKey: .dayThemeID) ?? "paper"
            pageModeRaw = try c.decodeIfPresent(String.self, forKey: .pageModeRaw) ?? PageTurnMode.curl.rawValue
            scriptRaw = try c.decodeIfPresent(Int.self, forKey: .scriptRaw) ?? 0
            brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 1
            followSystemBrightness = try c.decodeIfPresent(Bool.self, forKey: .followSystemBrightness) ?? true
            tapZoneModeRaw = try c.decodeIfPresent(Int.self, forKey: .tapZoneModeRaw) ?? 0
            keepScreenOn = try c.decodeIfPresent(Bool.self, forKey: .keepScreenOn) ?? false
            showTime = try c.decodeIfPresent(Bool.self, forKey: .showTime) ?? true
            showBattery = try c.decodeIfPresent(Bool.self, forKey: .showBattery) ?? true
            showChapterTitle = try c.decodeIfPresent(Bool.self, forKey: .showChapterTitle) ?? true
            showPageProgress = try c.decodeIfPresent(Bool.self, forKey: .showPageProgress) ?? true
            showBookPercent = try c.decodeIfPresent(Bool.self, forKey: .showBookPercent) ?? true
            popGestureRaw = try c.decodeIfPresent(Int.self, forKey: .popGestureRaw) ?? 1
            autoInterval = try c.decodeIfPresent(Double.self, forKey: .autoInterval) ?? 8
            speechRate = try c.decodeIfPresent(Double.self, forKey: .speechRate) ?? 0.48
            speechModeRaw = try c.decodeIfPresent(Int.self, forKey: .speechModeRaw) ?? 0
            speechVoiceID = try c.decodeIfPresent(String.self, forKey: .speechVoiceID) ?? ""
            sleepMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepMinutes) ?? 0
            blockWords = try c.decodeIfPresent(String.self, forKey: .blockWords) ?? ""
            volumeKeyPaging = try c.decodeIfPresent(Bool.self, forKey: .volumeKeyPaging) ?? false
            purifyRules = try c.decodeIfPresent([PurifyRuleItem].self, forKey: .purifyRules) ?? []
            prefetchChapterCount = try c.decodeIfPresent(Int.self, forKey: .prefetchChapterCount) ?? 4
        }
    }
}
