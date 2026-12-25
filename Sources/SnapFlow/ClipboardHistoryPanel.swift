import AppKit
import Combine
import Carbon
import SwiftUI

extension StarTag {
    var swiftUIColor: Color {
        switch self {
        case .red: return Color(red: 0.94, green: 0.25, blue: 0.25)
        case .yellow: return Color(red: 0.93, green: 0.66, blue: 0.04)
        case .green: return Color(red: 0.16, green: 0.72, blue: 0.34)
        case .blue: return Color(red: 0.16, green: 0.50, blue: 0.96)
        }
    }
}

enum ClipboardFilterMode: String, CaseIterable, Identifiable {
    case all = "全部"
    case text = "文字"
    case image = "图片"

    var id: String { rawValue }
}

enum StarFilterSelection: Equatable {
    case none
    case anyStar
    case color(StarTag)
}

final class ClipboardFloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class ClipboardPreviewPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.level = .popUpMenu
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ClipboardPanelViewModel: ObservableObject {
    @Published var searchText: String = "" {
        didSet {
            guard searchText != oldValue else { return }
            lastSelectionWasHover = false
            if selectedIndex != 0 { selectedIndex = 0 }
            if confirmClear { confirmClear = false }
            if starPickerItemID != nil { starPickerItemID = nil }
            recomputeDisplayedItemsSilently(from: .shared)
            scrollToTopTrigger &+= 1
        }
    }
    @Published var filterMode: ClipboardFilterMode = .all {
        didSet {
            guard filterMode != oldValue else { return }
            lastSelectionWasHover = false
            if selectedIndex != 0 { selectedIndex = 0 }
            if confirmClear { confirmClear = false }
            if starPickerItemID != nil { starPickerItemID = nil }
            recomputeDisplayedItemsSilently(from: .shared)
            scrollToTopTrigger &+= 1
        }
    }
    @Published var starFilter: StarFilterSelection = .none {
        didSet {
            guard starFilter != oldValue else { return }
            lastSelectionWasHover = false
            if selectedIndex != 0 { selectedIndex = 0 }
            if confirmClear { confirmClear = false }
            if starPickerItemID != nil { starPickerItemID = nil }
            recomputeDisplayedItemsSilently(from: .shared)
            scrollToTopTrigger &+= 1
        }
    }
    @Published var selectedIndex: Int = 0
    @Published var keyboardScrollTrigger: Int = 0
    @Published var scrollToTopTrigger: Int = 0
    @Published var autoPasteEnabled: Bool = AppSettings.shared.clipboardAutoPaste
    @Published var confirmClear: Bool = false
    @Published var starPickerItemID: UUID? = nil
    @Published var focusTrigger: Int = 0
    @Published var collageMode: Bool = false
    @Published var collageSelectedIDs: [UUID] = []
    private(set) var lastSelectionWasHover: Bool = false
    private(set) var displayedItems: [ClipboardItem] = []

    func selectByHover(_ index: Int) {
        guard selectedIndex != index else { return }
        lastSelectionWasHover = true
        selectedIndex = index
        if starPickerItemID != nil {
            starPickerItemID = nil
        }
    }

    func selectByKeyboard(_ index: Int) {
        lastSelectionWasHover = false
        if selectedIndex != index {
            selectedIndex = index
        }
        keyboardScrollTrigger &+= 1
    }

    func toggleCollageSelection(for id: UUID) {
        if let idx = collageSelectedIDs.firstIndex(of: id) {
            collageSelectedIDs.remove(at: idx)
        } else if collageSelectedIDs.count < 8 {
            collageSelectedIDs.append(id)
        }
    }

    private func recomputeDisplayedItemsSilently(from store: ClipboardHistoryStore) {
        displayedItems = filteredItems(from: store.cachedSortedItems, store: store)
        let clamped: Int
        if displayedItems.isEmpty {
            clamped = 0
        } else if selectedIndex >= displayedItems.count {
            clamped = displayedItems.count - 1
        } else if selectedIndex < 0 {
            clamped = 0
        } else {
            clamped = selectedIndex
        }
        if selectedIndex != clamped {
            selectedIndex = clamped
        }
    }

    func refreshDisplayedItems(from store: ClipboardHistoryStore) {
        objectWillChange.send()
        recomputeDisplayedItemsSilently(from: store)
    }

    func filteredItems(from storeItems: [ClipboardItem], store: ClipboardHistoryStore? = nil) -> [ClipboardItem] {
        let activeStore = store ?? ClipboardHistoryStore.shared
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasQuery = !query.isEmpty
        var result: [ClipboardItem] = []
        result.reserveCapacity(storeItems.count)

        for item in storeItems {
            switch filterMode {
            case .all:
                break
            case .text:
                if item.kind != .text { continue }
            case .image:
                if item.kind != .image { continue }
            }

            switch starFilter {
            case .none:
                break
            case .anyStar:
                if item.starTag == nil { continue }
            case .color(let tag):
                if item.starTag != tag { continue }
            }

            if hasQuery && !activeStore.matchesQuery(query, item: item) {
                continue
            }
            result.append(item)
        }
        return result
    }

    func clampSelection(count: Int) {
        let target: Int
        if count <= 0 {
            target = 0
        } else if selectedIndex >= count {
            target = count - 1
        } else if selectedIndex < 0 {
            target = 0
        } else {
            target = selectedIndex
        }
        if selectedIndex != target {
            selectedIndex = target
        }
    }
}

private struct ClipboardRowThumbnailView: View {
    let item: ClipboardItem
    let store: ClipboardHistoryStore
    @State private var thumb: NSImage? = nil

    var body: some View {
        Group {
            if let img = thumb ?? store.cachedThumbnail(for: item.id) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.08))
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary.opacity(0.6))
                    )
            }
        }
        .frame(width: 50, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.6)
                .allowsHitTesting(false)
        )
        .task(id: item.id) {
            if let cached = store.cachedThumbnail(for: item.id) {
                thumb = cached
                return
            }
            let loaded = await store.loadThumbnailAsync(for: item)
            if !Task.isCancelled {
                thumb = loaded
            }
        }
    }
}

@MainActor
final class ClipboardPreviewState: ObservableObject {
    @Published var item: ClipboardItem? = nil
    @Published var image: NSImage? = nil
}

struct ClipboardSidePreviewView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var state: ClipboardPreviewState
    let usesNativeGlassContainer: Bool
    let onTranslate: (ClipboardItem) -> Void
    let onPlainPaste: (ClipboardItem) -> Void
    let onPinImage: (ClipboardItem) -> Void
    let onOCRImage: (ClipboardItem) -> Void
    let onUpscaleImage: (ClipboardItem) -> Void

    private let cornerRadius: CGFloat = 20

    private var liveItem: ClipboardItem? {
        guard let current = state.item else { return nil }
        return store.items.first(where: { $0.id == current.id }) ?? current
    }

    var body: some View {
        let content = Group {
            if let item = liveItem {
                if item.kind == .image {
                    VStack(spacing: 0) {
                        if let img = state.image {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                                        .allowsHitTesting(false)
                                )
                                .padding(10)
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 0.75)

                        HStack(spacing: 8) {
                            Text(item.formattedImageMeta)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if let app = item.sourceAppName, !app.isEmpty {
                                Text("· \(app)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)

                            Button {
                                onPinImage(item)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 10))
                                    Text("贴图")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.11))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("把这张图钉到桌面上置顶对照")

                            Button {
                                onOCRImage(item)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "text.viewfinder")
                                        .font(.system(size: 10.5))
                                    Text("识字")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.11))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("识别图片中的文字或二维码，并可一键翻译")

                            Button {
                                onUpscaleImage(item)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 10.5))
                                    Text("变清晰")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.13))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("本地 AI 超分变高清 / 文字锐化")

                            previewStarBar(for: item)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        let rawText = (item.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let previewText: String = {
                            if rawText.count > 12_000 {
                                return String(rawText.prefix(12_000)) + "\n\n…（预览仅显示前 12,000 字，全文共 \(rawText.count) 字，粘贴时完整输出）"
                            }
                            return rawText
                        }()
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(previewText)
                                .font(.system(size: 13.5))
                                .foregroundStyle(.primary)
                                .lineSpacing(3.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .padding(14)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(height: 0.75)

                        HStack(spacing: 8) {
                            previewStarBar(for: item)

                            Spacer(minLength: 6)

                            Button {
                                onPlainPaste(item)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("⌥↵")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    Text("纯文本粘贴")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.10))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                        .allowsHitTesting(false)
                                )
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("清除网页字体颜色背景，以干净纯文本粘贴（快捷键 ⌥↵）")

                            Button {
                                onTranslate(item)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("⌘T")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    Text("翻译")
                                        .font(.system(size: 11.5, weight: .semibold))
                                }
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.10))
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                                        .allowsHitTesting(false)
                                )
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.45),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                )
        } else {
            content
                .background(LegacyVisualEffectBackground(material: .popover))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
        }
    }

    private func previewStarBar(for item: ClipboardItem) -> some View {
        HStack(spacing: 4) {
            ForEach(StarTag.allCases) { tag in
                let isActive = (item.starTag == tag)
                Button {
                    store.setStarTag(tag, for: item.id)
                } label: {
                    Image(systemName: isActive ? "star.fill" : "star")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isActive ? tag.swiftUIColor : tag.swiftUIColor.opacity(0.75))
                        .frame(width: 22, height: 22)
                        .background(isActive ? tag.swiftUIColor.opacity(0.18) : Color.primary.opacity(0.06))
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(isActive ? tag.swiftUIColor.opacity(0.55) : Color.clear, lineWidth: 1)
                                .allowsHitTesting(false)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("\(tag.label)（\(tag.shortcutHint)）")
            }
        }
    }
}

private func formatRelativeTime(from date: Date) -> String {
    let diff = max(0, Int(Date().timeIntervalSince(date)))
    if diff < 60 { return "刚刚" }
    if diff < 3600 { return "\(diff / 60) 分钟前" }
    if diff < 86400 { return "\(diff / 3600) 小时前" }
    return "\(diff / 86400) 天前"
}

struct ClipboardHistoryView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var vm: ClipboardPanelViewModel
    let usesNativeGlassContainer: Bool
    let onSelectItem: (ClipboardItem) -> Void
    let onPlainPasteItem: (ClipboardItem) -> Void
    let onTranslateItem: (ClipboardItem) -> Void
    let onPinImageItem: (ClipboardItem) -> Void
    let onOCRImageItem: (ClipboardItem) -> Void
    let onUpscaleImageItem: (ClipboardItem) -> Void
    let onCollageImages: ([UUID], ClipboardHistoryStore.CollageDirection) -> Void
    let onHighlightChanged: (ClipboardItem?, Bool) -> Void
    let onClose: () -> Void

    @FocusState private var isSearchFocused: Bool
    private let cornerRadius: CGFloat = 22

    private var displayedItems: [ClipboardItem] {
        vm.displayedItems
    }

    private var selectedItem: ClipboardItem? {
        let list = vm.displayedItems
        guard vm.selectedIndex >= 0, vm.selectedIndex < list.count else { return nil }
        return list[vm.selectedIndex]
    }

    var body: some View {
        let content = VStack(spacing: 0) {
            searchHeader
            thinDivider
            listSection
            thinDivider
            footerBar
        }
        .frame(width: 420, height: 560)
        .onChange(of: vm.focusTrigger) { _, _ in
            isSearchFocused = true
            onHighlightChanged(selectedItem, true)
        }
        .onChange(of: vm.searchText) { _, _ in
            onHighlightChanged(selectedItem, false)
        }
        .onChange(of: vm.filterMode) { _, _ in
            onHighlightChanged(selectedItem, true)
        }
        .onChange(of: vm.starFilter) { _, _ in
            onHighlightChanged(selectedItem, true)
        }
        .onChange(of: vm.selectedIndex) { _, _ in
            onHighlightChanged(selectedItem, !vm.lastSelectionWasHover)
        }
        .onChange(of: store.items) { _, _ in
            vm.refreshDisplayedItems(from: store)
            onHighlightChanged(selectedItem, true)
        }

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.45),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                )
        } else {
            content
                .background(LegacyVisualEffectBackground(material: .popover))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
        }
    }

    private var thinDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.14))
            .frame(height: 0.75)
    }

    private var searchHeader: some View {
        VStack(spacing: 8) {
            // Search box
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("搜索文字、图片里的字、来源或标签…", text: $vm.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary)
                    .focused($isSearchFocused)

                if !vm.searchText.isEmpty {
                    Button {
                        vm.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onClose) {
                    Text("Esc")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )

            // Type filter row: 全部 / 文字 / 图片
            HStack(spacing: 6) {
                let counts = store.counts
                ForEach(ClipboardFilterMode.allCases) { mode in
                    let isSelected = (vm.filterMode == mode)
                    let count: Int = {
                        switch mode {
                        case .all: return counts.all
                        case .text: return counts.text
                        case .image: return counts.image
                        }
                    }()
                    Button {
                        vm.filterMode = mode
                    } label: {
                        Text(count > 0 ? "\(mode.rawValue) \(count)" : mode.rawValue)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(Color.primary.opacity(isSelected ? 0.20 : 0.06))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.primary.opacity(isSelected ? 0.30 : 0.10), lineWidth: 0.75)
                                    .allowsHitTesting(false)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if counts.image >= 2 {
                    Button {
                        vm.collageMode.toggle()
                        vm.collageSelectedIDs.removeAll()
                        if vm.collageMode {
                            vm.filterMode = .image
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: vm.collageMode ? "xmark" : "rectangle.split.2x1")
                                .font(.system(size: 10, weight: .semibold))
                            Text(vm.collageMode ? "退出拼图" : "多图拼图")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(vm.collageMode ? .white : .primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(vm.collageMode ? Color.accentColor : Color.primary.opacity(0.09))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("勾选 2~8 张图片，一键竖拼长图或横拼对比图")
                }

                Text("\(displayedItems.count) 条")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            // Star tag filter row: 全部星标 / 红·重要 / 黄·较重要 / 绿·常用 / 蓝·备忘
            HStack(spacing: 5) {
                let totalStarred = store.counts.starred
                let isAnyStarSelected = (vm.starFilter == .anyStar)
                Button {
                    vm.starFilter = isAnyStarSelected ? .none : .anyStar
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isAnyStarSelected ? "star.fill" : "star")
                            .font(.system(size: 10))
                        Text(totalStarred > 0 ? "星标 \(totalStarred)" : "星标")
                            .font(.system(size: 11, weight: isAnyStarSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isAnyStarSelected ? .primary : .secondary)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(isAnyStarSelected ? 0.18 : 0.05))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.primary.opacity(isAnyStarSelected ? 0.28 : 0.10), lineWidth: 0.75)
                            .allowsHitTesting(false)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("筛选所有已打星标的记录（再点取消）")

                ForEach(StarTag.allCases) { tag in
                    let isSelected = (vm.starFilter == .color(tag))
                    let tagCount = store.counts.count(for: tag)
                    Button {
                        vm.starFilter = isSelected ? .none : .color(tag)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(tag.swiftUIColor)
                            Text(tagCount > 0 ? "\(tag.label)\(tagCount)" : tag.label)
                                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(isSelected ? tag.swiftUIColor.opacity(0.20) : Color.primary.opacity(0.05))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(isSelected ? tag.swiftUIColor.opacity(0.55) : Color.primary.opacity(0.10), lineWidth: 0.75)
                                .allowsHitTesting(false)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("只看「\(tag.label)」星标（快捷键 \(tag.shortcutHint) 可给当前项打星）")
                }

                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var listSection: some View {
        let items = displayedItems
        let hasActiveFilter = !vm.searchText.isEmpty || vm.filterMode != .all || vm.starFilter != .none

        return Group {
            if items.isEmpty {
                VStack(spacing: 9) {
                    Spacer()
                    Image(systemName: vm.starFilter != .none ? "star" : (vm.filterMode == .image ? "photo.on.rectangle" : "clipboard"))
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text(hasActiveFilter ? "当前筛选下没有记录" : "剪贴板历史还是空的")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                    if hasActiveFilter {
                        Button {
                            vm.searchText = ""
                            vm.filterMode = .all
                            vm.starFilter = .none
                        } label: {
                            Text("显示全部记录")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.12))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("平时复制文字或截图后，会自动保存在这里")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(spacing: 3) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                rowView(item: item, index: index, isSelected: index == vm.selectedIndex)
                                    .id(item.id)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    }
                    .onChange(of: vm.keyboardScrollTrigger) { _, _ in
                        let currentList = displayedItems
                        let idx = vm.selectedIndex
                        if idx >= 0, idx < currentList.count {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(currentList[idx].id)
                            }
                        }
                    }
                    .onChange(of: vm.scrollToTopTrigger) { _, _ in
                        if let first = displayedItems.first {
                            proxy.scrollTo(first.id, anchor: .top)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func rowView(item: ClipboardItem, index: Int, isSelected: Bool) -> some View {
        let isShowingStarPicker = (vm.starPickerItemID == item.id)
        let collageOrder = vm.collageSelectedIDs.firstIndex(of: item.id).map { $0 + 1 }

        return HStack(spacing: 9) {
            ZStack {
                if vm.collageMode && item.kind == .image {
                    if let order = collageOrder {
                        Text("\(order)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: "circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                } else if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.primary)
                } else if index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: item.kind == .image ? "photo" : "text.alignleft")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 26, height: 22)
            .background(
                (vm.collageMode && collageOrder != nil)
                    ? Color.accentColor
                    : Color.primary.opacity(item.isPinned ? 0.14 : 0.07)
            )
            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))

            if item.kind == .image {
                ClipboardRowThumbnailView(item: item, store: store)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if let tag = item.starTag {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(tag.swiftUIColor)
                        }
                        Text(store.cachedPreviewText(for: item))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(metaLine(for: item))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if let tag = item.starTag {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(tag.swiftUIColor)
                        }
                        Text(store.cachedPreviewText(for: item))
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(metaLine(for: item))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if isShowingStarPicker {
                // Inline 4-color star selector right on the row
                HStack(spacing: 4) {
                    ForEach(StarTag.allCases) { tag in
                        let isCurrent = (item.starTag == tag)
                        Button {
                            store.setStarTag(tag, for: item.id)
                            vm.starPickerItemID = nil
                        } label: {
                            Image(systemName: "star.fill")
                                .font(.system(size: 11.5))
                                .foregroundStyle(tag.swiftUIColor)
                                .frame(width: 22, height: 22)
                                .background(isCurrent ? tag.swiftUIColor.opacity(0.24) : Color.primary.opacity(0.08))
                                .clipShape(Circle())
                                .overlay(
                                    Circle()
                                        .strokeBorder(isCurrent ? tag.swiftUIColor : Color.clear, lineWidth: 1)
                                        .allowsHitTesting(false)
                                )
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("\(tag.label)（\(tag.shortcutHint)）")
                    }

                    if item.starTag != nil {
                        Button {
                            store.setStarTag(nil, for: item.id)
                            vm.starPickerItemID = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .background(Color.primary.opacity(0.08))
                                .clipShape(Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("取消星标（⌥0）")
                    }
                }
            } else if isSelected {
                HStack(spacing: 4) {
                    Button {
                        vm.starPickerItemID = item.id
                    } label: {
                        Image(systemName: item.starTag != nil ? "star.fill" : "star")
                            .font(.system(size: 10.5))
                            .foregroundStyle(item.starTag?.swiftUIColor ?? .primary)
                            .frame(width: 22, height: 20)
                            .background(Color.primary.opacity(0.11))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("打彩色星标（⌥1 红 / ⌥2 黄 / ⌥3 绿 / ⌥4 蓝）")

                    if item.kind == .text {
                        Button {
                            onTranslateItem(item)
                        } label: {
                            Text("译")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 22, height: 20)
                                .background(Color.primary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("翻译这条文字（⌘T）")
                    } else {
                        Button {
                            onPinImageItem(item)
                        } label: {
                            Image(systemName: "macwindow.on.rectangle")
                                .font(.system(size: 10))
                                .foregroundStyle(.primary)
                                .frame(width: 22, height: 20)
                                .background(Color.primary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("贴图到桌面置顶")

                        Button {
                            onOCRImageItem(item)
                        } label: {
                            Image(systemName: "text.viewfinder")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.primary)
                                .frame(width: 22, height: 20)
                                .background(Color.primary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("离线识字 / 翻译")
                    }

                    Button {
                        store.togglePin(id: item.id)
                    } label: {
                        Image(systemName: item.isPinned ? "pin.slash" : "pin")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.primary)
                            .frame(width: 22, height: 20)
                            .background(Color.primary.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? "取消置顶（⌥P）" : "置顶（⌥P）")

                    Button {
                        store.delete(id: item.id)
                        vm.clampSelection(count: displayedItems.count)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.primary)
                            .frame(width: 22, height: 20)
                            .background(Color.primary.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("删除（⌥⌫）")
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, item.kind == .image ? 6 : 7)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isSelected ? 0.14 : 0.0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(isSelected ? 0.22 : 0.0), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .onHover { hovering in
            if hovering {
                vm.selectByHover(index)
            }
        }
        .onTapGesture {
            vm.selectedIndex = index
            if vm.collageMode && item.kind == .image {
                vm.toggleCollageSelection(for: item.id)
            } else {
                onSelectItem(item)
            }
        }
    }

    private var footerBar: some View {
        Group {
            if vm.collageMode {
                HStack(spacing: 8) {
                    Text(vm.collageSelectedIDs.isEmpty ? "请点选 2 张以上图片" : "已选 \(vm.collageSelectedIDs.count) 张")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    Button {
                        onCollageImages(vm.collageSelectedIDs, .vertical)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "rectangle.split.1x2")
                                .font(.system(size: 10.5))
                            Text("竖拼长图")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(vm.collageSelectedIDs.count >= 2 ? Color(red: 0.14, green: 0.68, blue: 0.34) : Color.gray.opacity(0.4))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.collageSelectedIDs.count < 2)

                    Button {
                        onCollageImages(vm.collageSelectedIDs, .horizontal)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "rectangle.split.2x1")
                                .font(.system(size: 10.5))
                            Text("横拼对比")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(vm.collageSelectedIDs.count >= 2 ? Color.accentColor : Color.gray.opacity(0.4))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(vm.collageSelectedIDs.count < 2)
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        vm.autoPasteEnabled.toggle()
                        AppSettings.shared.clipboardAutoPaste = vm.autoPasteEnabled
                    } label: {
                        HStack(spacing: 4) {
                            Text("↵")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            Text(vm.autoPasteEnabled ? "直接粘贴" : "仅复制")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.primary.opacity(0.11))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("点击切换：选中记录后自动粘贴 / 仅复制到剪贴板")

                    Text("⌥↵ 纯文本 · ⌥1~4 星标")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer()

                    if vm.confirmClear {
                        Button {
                            store.clearUnpinned()
                            vm.confirmClear = false
                            vm.selectedIndex = 0
                        } label: {
                            Text("确认清空?")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.orange.opacity(0.30))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            vm.confirmClear = true
                        } label: {
                            Text("清空普通")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Color.primary.opacity(0.07))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.counts.allProtected)
                        .help("清空未置顶、未打星标的普通记录")
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func metaLine(for item: ClipboardItem) -> String {
        var parts: [String] = []
        if let tag = item.starTag {
            parts.append(tag.label)
        }
        if item.kind == .image {
            let meta = store.cachedImageMeta(for: item)
            if !meta.isEmpty { parts.append(meta) }
            if let ocr = item.ocrText, !ocr.isEmpty {
                parts.append("可搜图内字")
            }
        } else if let len = item.text?.count {
            parts.append("\(len) 字")
        }
        if let app = item.sourceAppName, !app.isEmpty {
            parts.append(app)
        }
        parts.append(formatRelativeTime(from: item.lastCopiedAt))
        return parts.joined(separator: " · ")
    }
}

@MainActor
final class ClipboardHistoryPanelController {
    let viewModel = ClipboardPanelViewModel()
    private let previewState = ClipboardPreviewState()

    var onPasteItem: ((ClipboardItem, NSRunningApplication?, Bool) -> Void)?
    var onTranslateItem: ((ClipboardItem, NSPoint) -> Void)?
    var onPinImageItem: ((ClipboardItem) -> Void)?
    var onOCRImageItem: ((ClipboardItem, NSPoint) -> Void)?
    var onUpscaleImageItem: ((ClipboardItem) -> Void)?
    var onCollageImages: (([UUID], ClipboardHistoryStore.CollageDirection) -> Void)?
    var onVisibilityChanged: ((Bool, [NSRect]) -> Void)?

    private let mainContentSize = NSSize(width: 420, height: 560)

    private let panel: ClipboardFloatingPanel
    private let hostingView: FirstMouseHostingView<ClipboardHistoryView>
    private let mainRootView: NSView
    private let mainGlassView: NSView?

    private let previewPanel: ClipboardPreviewPanel
    private let previewHostingView: FirstMouseHostingView<ClipboardSidePreviewView>
    private let previewRootView: NSView
    private let previewGlassView: NSView?

    private var lastPreviewVisualFrame: NSRect = .zero
    private var previewDebounceWorkItem: DispatchWorkItem?
    private var previewImageLoadTask: Task<Void, Never>?
    private var localKeyMonitor: Any?
    private var moveObserver: NSObjectProtocol?
    private var previousApp: NSRunningApplication?
    private(set) var isVisible: Bool = false
    private var isPreviewVisible: Bool = false

    private let numberKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    private var mainVisualFrame: NSRect {
        let inset = LiquidGlassWindowHelper.shadowHaloInset
        return panel.frame.insetBy(dx: inset, dy: inset)
    }

    init() {
        let inset = LiquidGlassWindowHelper.shadowHaloInset
        let mainWinRect = NSRect(
            x: 0, y: 0,
            width: mainContentSize.width + inset * 2,
            height: mainContentSize.height + inset * 2
        )
        self.panel = ClipboardFloatingPanel(contentRect: mainWinRect)

        let previewInitialSize = NSSize(width: 520, height: 400)
        let previewWinRect = NSRect(
            x: 0, y: 0,
            width: previewInitialSize.width + inset * 2,
            height: previewInitialSize.height + inset * 2
        )
        self.previewPanel = ClipboardPreviewPanel(contentRect: previewWinRect)

        var selectHandler: ((ClipboardItem) -> Void)?
        var plainPasteHandler: ((ClipboardItem) -> Void)?
        var translateHandler: ((ClipboardItem) -> Void)?
        var pinImageHandler: ((ClipboardItem) -> Void)?
        var ocrImageHandler: ((ClipboardItem) -> Void)?
        var upscaleImageHandler: ((ClipboardItem) -> Void)?
        var collageHandler: (([UUID], ClipboardHistoryStore.CollageDirection) -> Void)?
        var highlightHandler: ((ClipboardItem?, Bool) -> Void)?
        var closeHandler: (() -> Void)?

        let useNativeGlass: Bool
        if #available(macOS 26.0, *) {
            useNativeGlass = true
        } else {
            useNativeGlass = false
        }

        let rootView = ClipboardHistoryView(
            store: ClipboardHistoryStore.shared,
            vm: viewModel,
            usesNativeGlassContainer: useNativeGlass,
            onSelectItem: { item in selectHandler?(item) },
            onPlainPasteItem: { item in plainPasteHandler?(item) },
            onTranslateItem: { item in translateHandler?(item) },
            onPinImageItem: { item in pinImageHandler?(item) },
            onOCRImageItem: { item in ocrImageHandler?(item) },
            onUpscaleImageItem: { item in upscaleImageHandler?(item) },
            onCollageImages: { ids, dir in collageHandler?(ids, dir) },
            onHighlightChanged: { item, immediate in highlightHandler?(item, immediate) },
            onClose: { closeHandler?() }
        )

        let hosting = FirstMouseHostingView(rootView: rootView)
        self.hostingView = hosting

        let mainAttached = LiquidGlassWindowHelper.attach(
            hostingView: hosting,
            to: panel,
            contentSize: mainContentSize,
            cornerRadius: 22
        )
        self.mainRootView = mainAttached.rootView
        self.mainGlassView = mainAttached.glassView

        let previewView = ClipboardSidePreviewView(
            store: ClipboardHistoryStore.shared,
            state: previewState,
            usesNativeGlassContainer: useNativeGlass,
            onTranslate: { item in translateHandler?(item) },
            onPlainPaste: { item in plainPasteHandler?(item) },
            onPinImage: { item in pinImageHandler?(item) },
            onOCRImage: { item in ocrImageHandler?(item) },
            onUpscaleImage: { item in upscaleImageHandler?(item) }
        )
        let previewHosting = FirstMouseHostingView(rootView: previewView)
        self.previewHostingView = previewHosting

        let previewAttached = LiquidGlassWindowHelper.attach(
            hostingView: previewHosting,
            to: previewPanel,
            contentSize: previewInitialSize,
            cornerRadius: 20
        )
        self.previewRootView = previewAttached.rootView
        self.previewGlassView = previewAttached.glassView

        selectHandler = { [weak self] item in
            self?.commitSelection(item, plainTextOnly: false)
        }
        plainPasteHandler = { [weak self] item in
            self?.commitSelection(item, plainTextOnly: true)
        }
        translateHandler = { [weak self] item in
            self?.commitTranslate(item)
        }
        pinImageHandler = { [weak self] item in
            self?.commitPinImage(item)
        }
        ocrImageHandler = { [weak self] item in
            self?.commitOCRImage(item)
        }
        upscaleImageHandler = { [weak self] item in
            self?.commitUpscaleImage(item)
        }
        collageHandler = { [weak self] ids, dir in
            self?.commitCollage(ids: ids, direction: dir)
        }
        highlightHandler = { [weak self] item, immediate in
            self?.scheduleSidePreview(for: item, immediate: immediate)
        }
        closeHandler = { [weak self] in
            self?.hide(restorePreviousApp: true)
        }

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisible, self.isPreviewVisible else { return }
                self.repositionPreviewPanel(for: self.previewState.item, image: self.previewState.image)
            }
        }
    }

    func toggle() {
        if isVisible {
            hide(restorePreviousApp: true)
        } else {
            show()
        }
    }

    func refreshGlassAppearance() {
        let mode = AppSettings.shared.glassMode
        LiquidGlassWindowHelper.applyGlassMode(mode, to: mainGlassView, panel: panel)
        LiquidGlassWindowHelper.applyGlassMode(mode, to: previewGlassView, panel: previewPanel)
    }

    func show() {
        refreshGlassAppearance()
        if let front = NSWorkspace.shared.frontmostApplication,
           front != NSRunningApplication.current {
            previousApp = front
        }

        ClipboardHistoryStore.shared.checkPasteboard()

        viewModel.searchText = ""
        viewModel.filterMode = .all
        viewModel.starFilter = .none
        viewModel.selectedIndex = 0
        viewModel.confirmClear = false
        viewModel.starPickerItemID = nil
        viewModel.collageMode = false
        viewModel.collageSelectedIDs.removeAll()
        viewModel.autoPasteEnabled = AppSettings.shared.clipboardAutoPaste

        viewModel.refreshDisplayedItems(from: ClipboardHistoryStore.shared)
        ClipboardHistoryStore.shared.prewarmThumbnails(for: viewModel.displayedItems)

        positionNearMouse()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        isVisible = true
        installLocalKeyMonitor()

        updateSidePreview(for: viewModel.displayedItems.first)

        DispatchQueue.main.async { [weak self] in
            self?.viewModel.scrollToTopTrigger &+= 1
            self?.viewModel.focusTrigger += 1
        }
    }

    func hide(restorePreviousApp: Bool = false) {
        guard isVisible else { return }
        previewDebounceWorkItem?.cancel()
        previewDebounceWorkItem = nil
        previewImageLoadTask?.cancel()
        previewImageLoadTask = nil
        removeLocalKeyMonitor()
        previewPanel.orderOut(nil)
        isPreviewVisible = false
        lastPreviewVisualFrame = .zero
        panel.orderOut(nil)
        isVisible = false
        onVisibilityChanged?(false, [])
        if restorePreviousApp, let prev = previousApp, prev != NSRunningApplication.current {
            prev.activate(options: [])
        }
    }

    private func notifyFrames() {
        var frames = [mainVisualFrame]
        if isPreviewVisible {
            frames.append(lastPreviewVisualFrame)
        }
        onVisibilityChanged?(isVisible, frames)
    }

    private func scheduleSidePreview(for item: ClipboardItem?, immediate: Bool) {
        previewDebounceWorkItem?.cancel()
        previewDebounceWorkItem = nil

        if immediate {
            updateSidePreview(for: item)
            return
        }

        // Debounce side preview panel relayout & async image decode briefly while typing or fast-hovering/scrolling
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.updateSidePreview(for: item)
            }
        }
        previewDebounceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    private func updateSidePreview(for item: ClipboardItem?) {
        previewImageLoadTask?.cancel()
        previewImageLoadTask = nil

        guard isVisible, let item else {
            if isPreviewVisible {
                previewPanel.orderOut(nil)
                isPreviewVisible = false
                lastPreviewVisualFrame = .zero
                previewState.item = nil
                previewState.image = nil
                notifyFrames()
            }
            return
        }

        let sameItem = (previewState.item?.id == item.id && isPreviewVisible)
        previewState.item = item

        if item.kind == .image {
            let store = ClipboardHistoryStore.shared
            if let cached = store.cachedPreviewImage(for: item.id) {
                previewState.image = cached
            } else {
                // Show already-cached tiny thumbnail immediately (0ms, zero disk I/O), then upgrade async off main thread!
                previewState.image = store.cachedThumbnail(for: item.id)
                let targetID = item.id
                previewImageLoadTask = Task { @MainActor [weak self] in
                    let decoded = await store.loadPreviewImageAsync(for: item)
                    guard !Task.isCancelled, let self, self.isVisible, self.previewState.item?.id == targetID else { return }
                    if let decoded {
                        self.previewState.image = decoded
                    }
                }
            }
        } else {
            previewState.image = nil
        }

        if !sameItem {
            repositionPreviewPanel(for: item, image: previewState.image)
            previewPanel.orderFrontRegardless()
            isPreviewVisible = true
            notifyFrames()
        }
    }

    private func repositionPreviewPanel(for item: ClipboardItem?, image: NSImage?) {
        guard let item else { return }

        let mainFrame = mainVisualFrame
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(mainFrame) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 12, dy: 12)

        let gap: CGFloat = 12
        let spaceRight = visible.maxX - mainFrame.maxX - gap
        let spaceLeft = mainFrame.minX - visible.minX - gap
        let placeOnRight = (spaceRight >= 360 || spaceRight >= spaceLeft)
        let availableWidth = max(280, placeOnRight ? spaceRight : spaceLeft)

        let previewSize: NSSize
        if item.kind == .image {
            let maxW = min(640, availableWidth)
            let maxH = min(540, visible.height - 16)
            let footerAndPadH: CGFloat = 58
            let padW: CGFloat = 20

            let imgW = CGFloat(item.imageWidth ?? Int(image?.size.width ?? 600))
            let imgH = CGFloat(item.imageHeight ?? Int(image?.size.height ?? 400))
            let aspect = (imgH > 0) ? (imgW / imgH) : 1.5

            let maxImgW = max(240, maxW - padW)
            let maxImgH = max(180, maxH - footerAndPadH)
            var drawW = maxImgW
            var drawH = drawW / max(0.25, aspect)
            if drawH > maxImgH {
                drawH = maxImgH
                drawW = drawH * aspect
            }
            let naturalCapW = max(260, imgW)
            let naturalCapH = max(180, imgH)
            if drawW > naturalCapW && drawH > naturalCapH {
                let s = min(naturalCapW / drawW, naturalCapH / drawH)
                drawW *= s
                drawH *= s
            }

            let finalW = max(320, min(maxW, ceil(drawW + padW)))
            let finalH = max(220, min(maxH, ceil(drawH + footerAndPadH)))
            previewSize = NSSize(width: finalW, height: finalH)
        } else {
            let textCount = item.text?.count ?? 0
            let finalW = min(400, availableWidth)
            let finalH: CGFloat = textCount < 120 ? 150 : (textCount < 400 ? 240 : 340)
            previewSize = NSSize(width: max(280, finalW), height: min(finalH, visible.height - 20))
        }

        var x = placeOnRight
            ? (mainFrame.maxX + gap)
            : (mainFrame.minX - gap - previewSize.width)
        x = min(max(x, visible.minX), max(visible.minX, visible.maxX - previewSize.width))

        var y = mainFrame.maxY - previewSize.height
        y = min(max(y, visible.minY), max(visible.minY, visible.maxY - previewSize.height))

        let visualFrame = NSRect(x: x, y: y, width: previewSize.width, height: previewSize.height)
        let frameChanged = abs(visualFrame.origin.x - lastPreviewVisualFrame.origin.x) > 0.5
            || abs(visualFrame.origin.y - lastPreviewVisualFrame.origin.y) > 0.5
            || abs(visualFrame.width - lastPreviewVisualFrame.width) > 0.5
            || abs(visualFrame.height - lastPreviewVisualFrame.height) > 0.5
        if frameChanged {
            lastPreviewVisualFrame = visualFrame
            LiquidGlassWindowHelper.layout(
                panel: previewPanel,
                rootView: previewRootView,
                glassView: previewGlassView,
                hostingView: previewHostingView,
                visualFrame: visualFrame
            )
            notifyFrames()
        }
    }

    private func positionNearMouse() {
        let mouse = NSEvent.mouseLocation
        let width = mainContentSize.width
        let height = mainContentSize.height

        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 16, dy: 16)

        var x = mouse.x - width * 0.5
        var y = mouse.y - height + 40

        if y < visible.minY {
            y = max(visible.minY, (visible.height - height) * 0.5 + visible.minY)
        }
        x = min(max(x, visible.minX), max(visible.minX, visible.maxX - width))
        y = min(max(y, visible.minY), max(visible.minY, visible.maxY - height))

        let visualFrame = NSRect(x: x, y: y, width: width, height: height)
        LiquidGlassWindowHelper.layout(
            panel: panel,
            rootView: mainRootView,
            glassView: mainGlassView,
            hostingView: hostingView,
            visualFrame: visualFrame
        )
    }

    private func commitSelection(_ item: ClipboardItem, plainTextOnly: Bool) {
        let targetApp = previousApp
        hide(restorePreviousApp: false)
        onPasteItem?(item, targetApp, plainTextOnly)
    }

    private func commitTranslate(_ item: ClipboardItem) {
        let anchor = NSEvent.mouseLocation
        hide(restorePreviousApp: false)
        onTranslateItem?(item, anchor)
    }

    private func commitPinImage(_ item: ClipboardItem) {
        hide(restorePreviousApp: false)
        onPinImageItem?(item)
    }

    private func commitOCRImage(_ item: ClipboardItem) {
        let anchor = NSEvent.mouseLocation
        hide(restorePreviousApp: false)
        onOCRImageItem?(item, anchor)
    }

    private func commitUpscaleImage(_ item: ClipboardItem) {
        hide(restorePreviousApp: false)
        onUpscaleImageItem?(item)
    }

    private func commitCollage(ids: [UUID], direction: ClipboardHistoryStore.CollageDirection) {
        hide(restorePreviousApp: false)
        onCollageImages?(ids, direction)
    }

    private func installLocalKeyMonitor() {
        removeLocalKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }

            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let keyCode = event.keyCode

            // Fast-path: let ALL normal typing keys (letters, pinyin, space, backspace) pass straight to TextField in <0.001ms!
            let isNavigationOrShortcut: Bool = {
                if keyCode == UInt16(kVK_Escape)
                    || keyCode == UInt16(kVK_DownArrow)
                    || keyCode == UInt16(kVK_UpArrow)
                    || keyCode == UInt16(kVK_Return)
                    || keyCode == UInt16(kVK_ANSI_KeypadEnter)
                    || (keyCode == UInt16(kVK_Tab) && mods.isEmpty) {
                    return true
                }
                if mods == [.option] {
                    return keyCode == UInt16(kVK_ANSI_1) || keyCode == UInt16(kVK_ANSI_2)
                        || keyCode == UInt16(kVK_ANSI_3) || keyCode == UInt16(kVK_ANSI_4)
                        || keyCode == UInt16(kVK_ANSI_0) || keyCode == UInt16(kVK_ANSI_P)
                        || keyCode == UInt16(kVK_Delete)
                }
                if mods == [.command] {
                    return keyCode == UInt16(kVK_ANSI_T) || self.numberKeyCodes.contains(keyCode)
                }
                return false
            }()
            guard isNavigationOrShortcut else { return event }

            if let textView = self.panel.firstResponder as? NSTextView, textView.hasMarkedText() {
                return event
            }

            let list = self.viewModel.displayedItems

            if keyCode == UInt16(kVK_Escape) {
                self.hide(restorePreviousApp: true)
                return nil
            }

            if keyCode == UInt16(kVK_Tab) && mods.isEmpty {
                let all = ClipboardFilterMode.allCases
                if let idx = all.firstIndex(of: self.viewModel.filterMode) {
                    self.viewModel.filterMode = all[(idx + 1) % all.count]
                }
                return nil
            }

            if keyCode == UInt16(kVK_DownArrow) {
                if !list.isEmpty {
                    self.viewModel.selectByKeyboard(min(list.count - 1, self.viewModel.selectedIndex + 1))
                }
                return nil
            }

            if keyCode == UInt16(kVK_UpArrow) {
                if !list.isEmpty {
                    self.viewModel.selectByKeyboard(max(0, self.viewModel.selectedIndex - 1))
                }
                return nil
            }

            if keyCode == UInt16(kVK_Return) || keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                if self.viewModel.selectedIndex >= 0, self.viewModel.selectedIndex < list.count {
                    let item = list[self.viewModel.selectedIndex]
                    if self.viewModel.collageMode && item.kind == .image {
                        self.viewModel.toggleCollageSelection(for: item.id)
                    } else {
                        let plainOnly = mods.contains(.option)
                        self.commitSelection(item, plainTextOnly: plainOnly)
                    }
                }
                return nil
            }

            if mods == [.option] {
                if self.viewModel.selectedIndex >= 0, self.viewModel.selectedIndex < list.count {
                    let currentItem = list[self.viewModel.selectedIndex]
                    switch keyCode {
                    case UInt16(kVK_ANSI_1):
                        ClipboardHistoryStore.shared.setStarTag(.red, for: currentItem.id)
                        return nil
                    case UInt16(kVK_ANSI_2):
                        ClipboardHistoryStore.shared.setStarTag(.yellow, for: currentItem.id)
                        return nil
                    case UInt16(kVK_ANSI_3):
                        ClipboardHistoryStore.shared.setStarTag(.green, for: currentItem.id)
                        return nil
                    case UInt16(kVK_ANSI_4):
                        ClipboardHistoryStore.shared.setStarTag(.blue, for: currentItem.id)
                        return nil
                    case UInt16(kVK_ANSI_0):
                        ClipboardHistoryStore.shared.setStarTag(nil, for: currentItem.id)
                        return nil
                    case UInt16(kVK_ANSI_P):
                        ClipboardHistoryStore.shared.togglePin(id: currentItem.id)
                        return nil
                    case UInt16(kVK_Delete):
                        ClipboardHistoryStore.shared.delete(id: currentItem.id)
                        self.viewModel.refreshDisplayedItems(from: ClipboardHistoryStore.shared)
                        return nil
                    default:
                        break
                    }
                }
            }

            if mods == [.command] && keyCode == UInt16(kVK_ANSI_T) {
                if self.viewModel.selectedIndex >= 0, self.viewModel.selectedIndex < list.count {
                    let item = list[self.viewModel.selectedIndex]
                    if item.kind == .text {
                        self.commitTranslate(item)
                    }
                }
                return nil
            }

            if mods == [.command], let idx = self.numberKeyCodes.firstIndex(of: keyCode) {
                if idx < list.count {
                    self.commitSelection(list[idx], plainTextOnly: false)
                }
                return nil
            }

            return event
        }
    }

    private func removeLocalKeyMonitor() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
