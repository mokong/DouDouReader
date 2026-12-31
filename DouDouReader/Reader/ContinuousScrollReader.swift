#if os(iOS) || os(visionOS)
import SwiftUI
import UIKit

struct ContinuousScrollReader: UIViewControllerRepresentable {
    var engine: ReaderEngine
    var settings: ReaderSettingsStore
    var theme: ReadingTheme
    var safeTop: CGFloat
    var safeBottom: CGFloat
    var onSearchSelectedText: ((String) -> Void)? = nil
    var onSwitchSource: (() -> Void)? = nil

    func makeUIViewController(context: Context) -> ContinuousScrollViewController {
        let controller = ContinuousScrollViewController(engine: engine, settings: settings)
        controller.theme = theme
        controller.safeTop = safeTop
        controller.safeBottom = safeBottom
        controller.onSearchSelectedText = onSearchSelectedText
        controller.onSwitchSource = onSwitchSource
        return controller
    }

    func updateUIViewController(_ controller: ContinuousScrollViewController, context: Context) {
        controller.engine = engine
        controller.settings = settings
        controller.theme = theme
        controller.safeTop = safeTop
        controller.safeBottom = safeBottom
        controller.onSearchSelectedText = onSearchSelectedText
        controller.onSwitchSource = onSwitchSource
        controller.sync()
    }
}

final class ContinuousScrollViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    var engine: ReaderEngine
    var settings: ReaderSettingsStore
    var theme: ReadingTheme = ReadingThemes.paper
    var safeTop: CGFloat = 0
    var safeBottom: CGFloat = 0
    var onSearchSelectedText: ((String) -> Void)?
    var onSwitchSource: (() -> Void)?

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let footerView = ContinuousFooterView()
    private var attributedCache: [Int: NSAttributedString] = [:]

    private var appliedRevision: Int = -1
    private var appliedChapterCount: Int = 0
    private var appliedThemeID: String = ""
    private var appliedWidth: CGFloat = 0
    private var lastSyncedChapter: Int = -1
    private var hasInitialScrolled = false

    private var lastAdoptAt: CFTimeInterval = 0
    private var lastRequestedRemote: Int?
    private var didRequestCatalogRefresh = false

    init(engine: ReaderEngine, settings: ReaderSettingsStore) {
        self.engine = engine
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.dataSource = self
        tableView.delegate = self
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.estimatedRowHeight = 600
        tableView.rowHeight = UITableView.automaticDimension
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.backgroundColor = .clear
        tableView.register(ContinuousChapterCell.self, forCellReuseIdentifier: ContinuousChapterCell.reuseID)
        tableView.frame = view.bounds
        tableView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tableView)

        footerView.onRetry = { [weak self] in
            guard let self else { return }
            if self.engine.isChapterLoadFailed {
                self.engine.retryCurrentChapter()
            } else if let lastRemote = self.engine.chapters.last?.remoteIndex,
                      self.engine.remoteChapterCount > 0,
                      lastRemote + 1 < self.engine.remoteChapterCount {
                self.lastRequestedRemote = lastRemote + 1
                self.engine.onNeedRemoteChapter?(lastRemote + 1)
            } else {
                self.engine.retryCatalogRefresh()
            }
        }
        footerView.onSwitchSource = { [weak self] in
            self?.onSwitchSource?()
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        tableView.addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        longPress.cancelsTouchesInView = true
        tableView.addGestureRecognizer(longPress)
        tap.require(toFail: longPress)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sync()
    }

    func sync() {
        guard isViewLoaded else { return }
        view.backgroundColor = theme.background.platform
        updateContentInsets()
        updatePageSizeForEngine()

        let width = view.bounds.width
        let revision = engine.layoutRevision
        let chapterCount = engine.chapters.count
        let themeKey = "\(theme.id)-\(theme.isDark)"

        let needsReload = appliedRevision != revision
            || appliedChapterCount != chapterCount
            || appliedThemeID != themeKey
            || abs(appliedWidth - width) > 0.5

        if chapterCount > appliedChapterCount {
            didRequestCatalogRefresh = false
        }

        if needsReload {
            appliedRevision = revision
            appliedChapterCount = chapterCount
            appliedThemeID = themeKey
            appliedWidth = width
            attributedCache.removeAll(keepingCapacity: true)
            tableView.reloadData()
        }

        updateFooter()

        let targetChapter = min(max(0, engine.position.chapterIndex), max(0, chapterCount - 1))
        if chapterCount > 0 {
            if !hasInitialScrolled {
                hasInitialScrolled = true
                lastSyncedChapter = targetChapter
                DispatchQueue.main.async { [weak self] in
                    self?.scrollToChapter(targetChapter, animated: false)
                }
            } else if targetChapter != lastSyncedChapter {
                lastSyncedChapter = targetChapter
                scrollToChapter(targetChapter, animated: true)
            }
        }
    }

    private func updateContentInsets() {
        let topPad = safeTop + CGFloat(settings.topMargin) + (settings.showsHeader ? 26 : 0)
        let bottomPad = safeBottom + CGFloat(settings.bottomMargin) + (settings.showsFooter ? 26 : 0)
        let newInset = UIEdgeInsets(top: topPad, left: 0, bottom: bottomPad, right: 0)
        if tableView.contentInset != newInset {
            tableView.contentInset = newInset
            tableView.scrollIndicatorInsets = newInset
        }
    }

    private func updatePageSizeForEngine() {
        let placement = PageMetrics.placement(
            bounds: view.bounds.size,
            safeTop: safeTop,
            safeBottom: safeBottom,
            marginX: CGFloat(settings.horizontalMargin),
            marginTop: CGFloat(settings.topMargin),
            marginBottom: CGFloat(settings.bottomMargin),
            showsHeader: settings.showsHeader,
            showsFooter: settings.showsFooter
        )
        engine.setPageSize(placement.pageSize)
    }

    private func scrollToChapter(_ chapterIndex: Int, animated: Bool) {
        guard chapterIndex >= 0, chapterIndex < engine.chapters.count else { return }
        let indexPath = IndexPath(row: chapterIndex, section: 0)
        tableView.scrollToRow(at: indexPath, at: .top, animated: animated)
    }

    private func updateFooter() {
        let isRemote = engine.remoteChapterCount > 0
        let lastRemote = engine.chapters.last?.remoteIndex ?? -1
        let hasMoreRemote = isRemote && lastRemote + 1 < engine.remoteChapterCount

        let mode: ContinuousFooterView.Mode
        if engine.isChapterLoadFailed || engine.catalogRefreshFailed {
            mode = .failed(
                title: engine.endTitle,
                detail: engine.endDetail,
                canSwitchSource: onSwitchSource != nil && isRemote
            )
        } else if engine.catalogRefreshing || engine.hasUnloadedChapters || hasMoreRemote {
            mode = .loading(title: engine.catalogRefreshing ? "正在检查更新…" : "正在加载下一章…")
        } else if engine.chapters.isEmpty {
            mode = .loading(title: "正在加载正文…")
        } else {
            mode = .end(
                title: isRemote ? "已经读到最新章节" : "全书完",
                detail: isRemote ? "可点重试检查更新，或切换书源" : "已全部读完",
                showActions: isRemote,
                canSwitchSource: onSwitchSource != nil && isRemote
            )
        }

        footerView.configure(mode: mode, theme: theme)
        let width = max(view.bounds.width, 320)
        let size = footerView.sizeThatFits(CGSize(width: width, height: 220))
        if footerView.frame.size != size {
            footerView.frame = CGRect(origin: .zero, size: size)
            tableView.tableFooterView = footerView
        } else if tableView.tableFooterView !== footerView {
            tableView.tableFooterView = footerView
        }
    }

    // MARK: - UITableViewDataSource

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        engine.chapters.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ContinuousChapterCell.reuseID,
            for: indexPath
        ) as? ContinuousChapterCell else {
            return UITableViewCell()
        }
        let chapterIndex = indexPath.row
        let attributed = attributedString(for: chapterIndex)
        let isLast = chapterIndex == engine.chapters.count - 1
        cell.configure(
            attributedText: attributed,
            horizontalMargin: CGFloat(settings.horizontalMargin),
            separatorColor: theme.secondary.platform.withAlphaComponent(0.18),
            showsSeparator: !isLast
        )
        return cell
    }

    private func attributedString(for chapterIndex: Int) -> NSAttributedString {
        if let cached = attributedCache[chapterIndex] {
            return cached
        }
        guard engine.chapters.indices.contains(chapterIndex) else {
            return NSAttributedString()
        }
        let slice = engine.chapters[chapterIndex]
        let rawBody = engine.chapterBody(at: chapterIndex)
        let snapshot = engine.currentAppliedLayout
        let script = ChineseScript(rawValue: snapshot.script) ?? .original
        let title = ChineseConverter.convert(slice.title, to: script)
        let body = ChineseConverter.convert(rawBody, to: script)
        let alignment = TextAlignmentChoice(rawValue: snapshot.alignment) ?? .left

        let built = ChapterTextBuilder.make(
            title: title,
            body: body,
            fontName: snapshot.fontName,
            fontSize: CGFloat(snapshot.fontSize),
            lineSpacing: CGFloat(snapshot.lineSpacing),
            paragraphSpacing: CGFloat(snapshot.paragraphSpacing),
            indentChars: snapshot.indentChars,
            kern: CGFloat(snapshot.kern),
            alignment: alignment,
            color: theme.text.platform,
            blockWords: snapshot.blockWords
        )
        attributedCache[chapterIndex] = built.text
        return built.text
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateVisibleTopChapter(throttled: true)
        triggerNextChapterLoadIfNeeded()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        updateVisibleTopChapter(throttled: false)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            updateVisibleTopChapter(throttled: false)
        }
    }

    private func updateVisibleTopChapter(throttled: Bool) {
        guard !engine.chapters.isEmpty else { return }
        let now = CACurrentMediaTime()
        if throttled, now - lastAdoptAt < 0.35 { return }

        guard let visible = tableView.indexPathsForVisibleRows, !visible.isEmpty else { return }
        let topLimit = tableView.contentOffset.y + tableView.adjustedContentInset.top + 24
        let sorted = visible.sorted { $0.row < $1.row }
        let chosen = sorted.first { tableView.rectForRow(at: $0).maxY > topLimit } ?? sorted[0]
        let chapterIndex = chosen.row

        lastAdoptAt = now
        if chapterIndex != engine.position.chapterIndex {
            lastSyncedChapter = chapterIndex
            engine.adopt(position: ReaderPosition(chapterIndex: chapterIndex, pageIndex: 0))
        }
    }

    private func triggerNextChapterLoadIfNeeded() {
        guard !engine.chapters.isEmpty else { return }
        let distanceToBottom = tableView.contentSize.height - (tableView.contentOffset.y + tableView.bounds.height)
        guard distanceToBottom < 320 else { return }

        if engine.remoteChapterCount > 0 {
            let lastRemote = engine.chapters.last?.remoteIndex ?? -1
            let nextRemote = lastRemote + 1
            if nextRemote < engine.remoteChapterCount {
                if lastRequestedRemote != nextRemote {
                    lastRequestedRemote = nextRemote
                    engine.onNeedRemoteChapter?(nextRemote)
                }
            } else if !engine.catalogRefreshing && !didRequestCatalogRefresh {
                didRequestCatalogRefresh = true
                engine.onNeedRefreshCatalog?()
            }
        } else if engine.hasUnloadedChapters {
            engine.onNeedNextChapter?()
        }
    }

    // MARK: - Gestures

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if touch.view is UIControl { return false }
        return true
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let width = max(view.bounds.width, 1)
        let xFraction = gesture.location(in: view).x / width
        let action = ReaderEngine.tapAction(xFraction: xFraction, mode: settings.tapZoneMode)
        switch action {
        case .toggleChrome:
            engine.showsChrome.toggle()
        case .nextPage:
            scrollOneScreen(forward: true)
        case .prevPage:
            scrollOneScreen(forward: false)
        }
    }

    private func scrollOneScreen(forward: Bool) {
        if engine.showsChrome {
            engine.showsChrome = false
            return
        }
        let insets = tableView.adjustedContentInset
        let visibleHeight = max(120, tableView.bounds.height - insets.top - insets.bottom - 48)
        let minY = -insets.top
        let maxY = max(minY, tableView.contentSize.height - tableView.bounds.height + insets.bottom)
        let delta = forward ? visibleHeight : -visibleHeight
        let targetY = min(maxY, max(minY, tableView.contentOffset.y + delta))
        tableView.setContentOffset(CGPoint(x: 0, y: targetY), animated: true)
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        let point = gesture.location(in: tableView)
        guard let indexPath = tableView.indexPathForRow(at: point),
              let cell = tableView.cellForRow(at: indexPath) as? ContinuousChapterCell,
              let sentence = cell.sentence(at: gesture.location(in: cell.textView)) else { return }

        let preview = sentence.count > 26 ? String(sentence.prefix(26)) + "…" : sentence
        let sheet = UIAlertController(title: "选中句子", message: "「\(preview)」", preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "复制句子", style: .default) { _ in
            UIPasteboard.general.string = sentence
        })
        sheet.addAction(UIAlertAction(title: "在书中搜索", style: .default) { [weak self] _ in
            self?.onSearchSelectedText?(sentence)
        })
        #if os(iOS)
        sheet.addAction(UIAlertAction(title: "查词典", style: .default) { [weak self] _ in
            let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let lookupTerm = trimmed.count > 24 ? String(trimmed.prefix(24)) : (trimmed.isEmpty ? sentence : trimmed)
            guard !lookupTerm.isEmpty else { return }
            self?.present(UIReferenceLibraryViewController(term: lookupTerm), animated: true)
        })
        #endif
        sheet.addAction(UIAlertAction(title: "净化此句广告词", style: .destructive) { [weak self] _ in
            self?.settings.appendBlockWord(sentence)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = tableView
            popover.sourceRect = CGRect(origin: point, size: CGSize(width: 2, height: 2))
        }
        present(sheet, animated: true)
    }
}

private final class ContinuousChapterCell: UITableViewCell {
    static let reuseID = "ContinuousChapterCell"

    let textView = UITextView()
    private let separator = UIView()
    private var leadingConstraint: NSLayoutConstraint?
    private var trailingConstraint: NSLayoutConstraint?
    private var sepLeadingConstraint: NSLayoutConstraint?
    private var sepTrailingConstraint: NSLayoutConstraint?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.isScrollEnabled = false
        textView.isEditable = false
        textView.isSelectable = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        contentView.addSubview(textView)

        separator.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(separator)

        let lead = textView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22)
        let trail = textView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22)
        let sLead = separator.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 22)
        let sTrail = separator.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -22)
        leadingConstraint = lead
        trailingConstraint = trail
        sepLeadingConstraint = sLead
        sepTrailingConstraint = sTrail

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
            lead,
            trail,
            separator.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 22),
            sLead,
            sTrail,
            separator.heightAnchor.constraint(equalToConstant: 0.5),
            separator.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -4),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(
        attributedText: NSAttributedString,
        horizontalMargin: CGFloat,
        separatorColor: UIColor,
        showsSeparator: Bool
    ) {
        textView.attributedText = attributedText
        leadingConstraint?.constant = horizontalMargin
        trailingConstraint?.constant = -horizontalMargin
        sepLeadingConstraint?.constant = horizontalMargin
        sepTrailingConstraint?.constant = -horizontalMargin
        separator.backgroundColor = separatorColor
        separator.isHidden = !showsSeparator
    }

    func sentence(at point: CGPoint) -> String? {
        let text = textView.attributedText.string as NSString
        guard text.length > 0 else { return nil }
        guard let pos = textView.closestPosition(to: point) else { return nil }
        let offset = textView.offset(from: textView.beginningOfDocument, to: pos)
        guard offset >= 0 && offset < text.length else { return nil }
        let lineRange = text.lineRange(for: NSRange(location: offset, length: 0))
        let line = text.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }
}

private final class ContinuousFooterView: UIView {
    enum Mode {
        case loading(title: String)
        case failed(title: String, detail: String, canSwitchSource: Bool)
        case end(title: String, detail: String, showActions: Bool, canSwitchSource: Bool)
    }

    var onRetry: (() -> Void)?
    var onSwitchSource: (() -> Void)?

    private let stack = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let buttonRow = UIStackView()
    private let retryButton = UIButton(type: .system)
    private let switchButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        titleLabel.font = .preferredFont(forTextStyle: .subheadline)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        detailLabel.font = .preferredFont(forTextStyle: .caption1)
        detailLabel.textAlignment = .center
        detailLabel.numberOfLines = 0

        buttonRow.axis = .horizontal
        buttonRow.spacing = 12

        retryButton.setTitle("重试", for: .normal)
        retryButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        retryButton.addTarget(self, action: #selector(didTapRetry), for: .touchUpInside)

        switchButton.setTitle("换源", for: .normal)
        switchButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        switchButton.addTarget(self, action: #selector(didTapSwitch), for: .touchUpInside)

        buttonRow.addArrangedSubview(retryButton)
        buttonRow.addArrangedSubview(switchButton)

        stack.addArrangedSubview(spinner)
        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(detailLabel)
        stack.addArrangedSubview(buttonRow)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func configure(mode: Mode, theme: ReadingTheme) {
        titleLabel.textColor = theme.text.platform
        detailLabel.textColor = theme.secondary.platform
        spinner.color = theme.secondary.platform

        switch mode {
        case .loading(let title):
            spinner.isHidden = false
            spinner.startAnimating()
            titleLabel.text = title
            detailLabel.isHidden = true
            buttonRow.isHidden = true
        case .failed(let title, let detail, let canSwitch):
            spinner.stopAnimating()
            spinner.isHidden = true
            titleLabel.text = title
            detailLabel.text = detail
            detailLabel.isHidden = detail.isEmpty
            buttonRow.isHidden = false
            retryButton.isHidden = false
            switchButton.isHidden = !canSwitch
        case .end(let title, let detail, let showActions, let canSwitch):
            spinner.stopAnimating()
            spinner.isHidden = true
            titleLabel.text = title
            detailLabel.text = detail
            detailLabel.isHidden = detail.isEmpty
            buttonRow.isHidden = !showActions
            retryButton.isHidden = !showActions
            switchButton.isHidden = !(showActions && canSwitch)
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let targetWidth = max(size.width, 320)
        let fitted = systemLayoutSizeFitting(
            CGSize(width: targetWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return CGSize(width: targetWidth, height: max(84, fitted.height))
    }

    @objc private func didTapRetry() {
        onRetry?()
    }

    @objc private func didTapSwitch() {
        onSwitchSource?()
    }
}
#endif
