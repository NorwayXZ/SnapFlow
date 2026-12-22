import AppKit
import SwiftUI

final class GlassPanelRootView: NSView {
    weak var activeContentView: NSView?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let activeContentView, activeContentView.frame.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

@available(macOS 26.0, *)
final class FirstMouseGlassView: NSGlassEffectView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}

enum LiquidGlassWindowHelper {
    static let shadowHaloInset: CGFloat = 24

    static func attach<Content: View>(
        hostingView: NSHostingView<Content>,
        to panel: NSPanel,
        contentSize: NSSize,
        cornerRadius: CGFloat
    ) -> (rootView: NSView, glassView: NSView?) {
        let inset = shadowHaloInset
        let fullSize = NSSize(width: contentSize.width + inset * 2, height: contentSize.height + inset * 2)
        let contentRect = NSRect(x: inset, y: inset, width: contentSize.width, height: contentSize.height)

        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.frame = NSRect(origin: .zero, size: contentSize)
        hostingView.autoresizingMask = [.width, .height]

        let root = GlassPanelRootView(frame: NSRect(origin: .zero, size: fullSize))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor

        if #available(macOS 26.0, *) {
            panel.hasShadow = false

            let glass = FirstMouseGlassView(frame: contentRect)
            glass.cornerRadius = cornerRadius
            glass.contentView = hostingView
            applyGlassMode(AppSettings.shared.glassMode, to: glass, panel: panel)

            root.addSubview(glass)
            root.activeContentView = glass
            panel.contentView = root
            return (root, glass)
        } else {
            panel.hasShadow = true
            hostingView.frame = contentRect
            root.addSubview(hostingView)
            root.activeContentView = hostingView
            panel.contentView = root
            return (root, nil)
        }
    }

    static func applyGlassMode(_ mode: GlassAppearanceMode, to glassView: NSView?, panel: NSPanel) {
        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            switch mode {
            case .adaptive:
                // Apple's real-time background-adaptive Liquid Glass:
                // heavy 20-40px optical blur + automatic luminosity adaptation for bright white vs dark backgrounds
                panel.appearance = nil
                glass.style = .regular
                glass.tintColor = nil
            case .clearBalanced:
                panel.appearance = nil
                glass.style = .clear
                glass.tintColor = NSColor.windowBackgroundColor.withAlphaComponent(0.45)
            case .darkSmoked:
                panel.appearance = NSAppearance(named: .darkAqua)
                glass.style = .regular
                glass.tintColor = NSColor.black.withAlphaComponent(0.28)
            }
        } else {
            switch mode {
            case .darkSmoked:
                panel.appearance = NSAppearance(named: .darkAqua)
            default:
                panel.appearance = nil
            }
        }
    }

    static func layout(
        panel: NSPanel,
        rootView: NSView,
        glassView: NSView?,
        hostingView: NSView,
        visualFrame: NSRect
    ) {
        let inset = shadowHaloInset
        let windowFrame = visualFrame.insetBy(dx: -inset, dy: -inset)
        panel.setFrame(windowFrame, display: true)

        let fullBounds = NSRect(origin: .zero, size: windowFrame.size)
        panel.contentView?.frame = fullBounds
        rootView.frame = fullBounds

        let innerFrame = NSRect(x: inset, y: inset, width: visualFrame.width, height: visualFrame.height)
        if let glassView {
            glassView.frame = innerFrame
            hostingView.frame = NSRect(origin: .zero, size: visualFrame.size)
        } else {
            hostingView.frame = innerFrame
            panel.invalidateShadow()
        }
    }
}

final class FloatingBubblePanel: NSPanel {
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
        self.isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        false
    }
}

struct LegacyVisualEffectBackground: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.state = .active
    }
}

struct BubbleContentView: View {
    @ObservedObject var state: BubbleState
    let usesNativeGlassContainer: Bool
    let onReplace: () -> Void
    let onCopy: () -> Void
    let onSelectMode: (BubbleActionMode) -> Void

    private let cornerRadius: CGFloat = 18

    private var needsScroll: Bool {
        state.translatedText.count > 220 || state.translatedText.components(separatedBy: "\n").count > 6
    }

    private var loadingText: String {
        switch state.activeMode {
        case .translate:
            return state.autoReplaceQueued ? "译完自动替换原文…" : "正在翻译…"
        case .rewrite(let style):
            return state.autoReplaceQueued ? "改写完自动替换原文…" : "AI 正在\(style.buttonTitle)…"
        }
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 11) {
            if state.isToast {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 14))
                    Text(state.translatedText)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if state.isLoading {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)
                    Text(loadingText)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text("Esc")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            } else if let error = state.errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.system(size: 13))
                        Text(state.activeMode == .translate ? "翻译暂时没成功" : "改写暂时没成功")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                    }
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if state.activeMode != .translate {
                        modeBar
                    }
                }
            } else {
                Group {
                    if needsScroll {
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(state.translatedText)
                                .font(.system(size: 14.5))
                                .foregroundStyle(.primary)
                                .lineSpacing(3.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        .frame(height: 210)
                    } else {
                        Text(state.translatedText)
                            .font(.system(size: 14.5))
                            .foregroundStyle(.primary)
                            .lineSpacing(3.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }

                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(height: 0.75)

                // Quick AI rewrite / polish capsules right inside the bubble (press R to replace!)
                modeBar

                HStack(spacing: 8) {
                    Text(state.badgeText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Button(action: onReplace) {
                        HStack(spacing: 5) {
                            Text("R")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Color.primary.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                            Text("替换")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.13))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)

                    Button(action: onCopy) {
                        Text(state.copiedFeedback ? "已复制 ✓" : "复制")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(state.copiedFeedback ? Color.green : Color.primary.opacity(0.88))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)

                    Text("Esc")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: preferredWidth, alignment: .leading)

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
                )
        }
    }

    private var modeBar: some View {
        HStack(spacing: 5) {
            modePill("翻译", mode: .translate, symbol: "translate")
            ForEach(RewriteStyle.allCases) { style in
                modePill(style.buttonTitle, mode: .rewrite(style), symbol: "sparkles")
            }
            Spacer(minLength: 0)
        }
    }

    private func modePill(_ title: String, mode: BubbleActionMode, symbol: String) -> some View {
        let isActive = (state.activeMode == mode)
        return Button {
            onSelectMode(mode)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: isActive ? .semibold : .medium))
            }
            .foregroundStyle(isActive ? .primary : .secondary)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(isActive ? 0.19 : 0.06))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.primary.opacity(isActive ? 0.28 : 0.12), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var preferredWidth: CGFloat {
        if state.isLoading {
            return 280
        }
        if state.isToast {
            return 340
        }
        let len = state.translatedText.count
        if len < 22 {
            return 350
        } else if len < 70 {
            return 385
        } else {
            return 440
        }
    }
}

@MainActor
final class BubblePanelController {
    let state = BubbleState()

    var onRequestReplace: (() -> Void)?
    var onRequestCopy: (() -> Void)?
    var onRequestSwitchMode: ((BubbleActionMode) -> Void)?
    var onVisibilityChanged: ((Bool, NSRect) -> Void)?

    private let panel: FloatingBubblePanel
    private let hostingView: FirstMouseHostingView<BubbleContentView>
    private let rootView: NSView
    private let glassView: NSView?
    private var anchorPoint: NSPoint = NSEvent.mouseLocation
    private var autoDismissTimer: Timer?
    private var lastVisualFrame: NSRect = .zero

    init() {
        let initialSize = NSSize(width: 300, height: 80)
        let inset = LiquidGlassWindowHelper.shadowHaloInset
        self.panel = FloatingBubblePanel(
            contentRect: NSRect(x: 0, y: 0, width: initialSize.width + inset * 2, height: initialSize.height + inset * 2)
        )

        var replaceHandler: (() -> Void)?
        var copyHandler: (() -> Void)?
        var modeHandler: ((BubbleActionMode) -> Void)?

        let useNativeGlass: Bool
        if #available(macOS 26.0, *) {
            useNativeGlass = true
        } else {
            useNativeGlass = false
        }

        let rootSwiftUIView = BubbleContentView(
            state: state,
            usesNativeGlassContainer: useNativeGlass,
            onReplace: { replaceHandler?() },
            onCopy: { copyHandler?() },
            onSelectMode: { mode in modeHandler?(mode) }
        )
        let hosting = FirstMouseHostingView(rootView: rootSwiftUIView)
        self.hostingView = hosting

        let attached = LiquidGlassWindowHelper.attach(
            hostingView: hosting,
            to: panel,
            contentSize: initialSize,
            cornerRadius: 18
        )
        self.rootView = attached.rootView
        self.glassView = attached.glassView

        replaceHandler = { [weak self] in
            self?.onRequestReplace?()
        }
        copyHandler = { [weak self] in
            self?.onRequestCopy?()
        }
        modeHandler = { [weak self] mode in
            self?.onRequestSwitchMode?(mode)
        }
    }

    var currentFrame: NSRect {
        lastVisualFrame
    }

    func showLoading(sourceText: String, near point: NSPoint, mode: BubbleActionMode = .translate) {
        cancelAutoDismiss()
        anchorPoint = point
        state.isToast = false
        state.activeMode = mode
        state.sourceText = sourceText
        state.translatedText = ""
        state.errorMessage = nil
        state.badgeText = ""
        state.copiedFeedback = false
        state.autoReplaceQueued = false
        state.isLoading = true
        state.isVisible = true
        presentPanel()
    }

    func switchToLoading(mode: BubbleActionMode) {
        cancelAutoDismiss()
        state.isToast = false
        state.activeMode = mode
        state.errorMessage = nil
        state.copiedFeedback = false
        state.autoReplaceQueued = false
        state.isLoading = true
        state.isVisible = true
        presentPanel()
    }

    func markAutoReplaceQueued() {
        state.autoReplaceQueued = true
        resizeAndPlace()
    }

    func showResult(_ result: TranslationResult) {
        state.isToast = false
        state.isLoading = false
        state.errorMessage = nil
        state.translatedText = result.translatedText
        state.badgeText = "\(result.directionBadge) · \(result.providerLabel)"
        state.copiedFeedback = false
        state.isVisible = true
        presentPanel()
        scheduleAutoDismiss(after: 12.0)
    }

    func showError(_ message: String) {
        state.isToast = false
        state.isLoading = false
        state.autoReplaceQueued = false
        state.errorMessage = message
        state.isVisible = true
        presentPanel()
        scheduleAutoDismiss(after: 5.0)
    }

    func showToast(_ message: String) {
        cancelAutoDismiss()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        anchorPoint = NSPoint(x: visible.maxX - 180, y: visible.maxY - 24)
        state.isToast = true
        state.isLoading = false
        state.autoReplaceQueued = false
        state.errorMessage = nil
        state.translatedText = message
        state.isVisible = true
        presentPanel()
        scheduleAutoDismiss(after: 3.5)
    }

    func showCopiedFeedbackAndDismissSoon() {
        state.copiedFeedback = true
        scheduleAutoDismiss(after: 0.75)
    }

    func hide() {
        cancelAutoDismiss()
        state.isVisible = false
        state.isLoading = false
        state.autoReplaceQueued = false
        lastVisualFrame = .zero
        panel.orderOut(nil)
        onVisibilityChanged?(false, .zero)
    }

    func refreshGlassAppearance() {
        LiquidGlassWindowHelper.applyGlassMode(AppSettings.shared.glassMode, to: glassView, panel: panel)
    }

    private func presentPanel() {
        refreshGlassAppearance()
        resizeAndPlace()
        panel.orderFrontRegardless()
        onVisibilityChanged?(true, lastVisualFrame)
    }

    private func resizeAndPlace() {
        hostingView.layoutSubtreeIfNeeded()
        let fit = hostingView.fittingSize
        let width = max(280, min(450, ceil(fit.width)))
        let height = max(50, min(370, ceil(fit.height)))

        let screen = NSScreen.screens.first(where: { $0.frame.contains(anchorPoint) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 12, dy: 12)

        var x = anchorPoint.x - width * 0.22
        var y = anchorPoint.y - height - 18

        if y < visible.minY {
            y = anchorPoint.y + 22
        }

        x = min(max(x, visible.minX), max(visible.minX, visible.maxX - width))
        y = min(max(y, visible.minY), max(visible.minY, visible.maxY - height))

        let visualFrame = NSRect(x: x, y: y, width: width, height: height)
        lastVisualFrame = visualFrame
        LiquidGlassWindowHelper.layout(
            panel: panel,
            rootView: rootView,
            glassView: glassView,
            hostingView: hostingView,
            visualFrame: visualFrame
        )
        onVisibilityChanged?(state.isVisible, visualFrame)
    }

    private func scheduleAutoDismiss(after seconds: TimeInterval) {
        cancelAutoDismiss()
        autoDismissTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.isVisible else { return }
                if !self.state.isToast && self.lastVisualFrame.contains(NSEvent.mouseLocation) {
                    self.scheduleAutoDismiss(after: 3.0)
                } else {
                    self.hide()
                }
            }
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTimer?.invalidate()
        autoDismissTimer = nil
    }
}
