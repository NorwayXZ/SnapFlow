import AppKit
import Carbon
import Foundation

// MARK: - Floating Always-On-Top Pin Window

final class PinImageWindow: NSPanel {
    let pinID = UUID()
    let image: NSImage
    let naturalSize: NSSize

    var onRequestOCR: ((CGImage, NSPoint, Bool) -> Void)?
    var onRequestUpscale: ((CGImage, NSSize) -> Void)?
    var onToast: ((String) -> Void)?
    var onClosed: ((UUID) -> Void)?

    private var currentScale: CGFloat = 1.0
    private var currentOpacity: CGFloat = 1.0
    private var roundedAndShadowed: Bool = true
    private let contentContainer: PinContentView

    init(image: NSImage, screenRect: NSRect) {
        self.image = image
        self.naturalSize = NSSize(
            width: max(40, image.size.width),
            height: max(40, image.size.height)
        )
        self.contentContainer = PinContentView(image: image, frame: NSRect(origin: .zero, size: screenRect.size))

        super.init(
            contentRect: screenRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 5)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.acceptsMouseMovedEvents = true
        self.contentView = contentContainer

        contentContainer.onDoubleClick = { [weak self] in self?.closePin() }
        contentContainer.onScrollZoom = { [weak self] deltaY, isOptionHeld in
            guard let self else { return }
            if isOptionHeld {
                self.adjustOpacity(deltaY: deltaY)
            } else {
                self.adjustZoom(deltaY: deltaY)
            }
        }
        contentContainer.onCopy = { [weak self] in self?.copyImage() }
        contentContainer.onOCR = { [weak self] autoTranslate in self?.runOCR(autoTranslate: autoTranslate) }
        contentContainer.onUpscale = { [weak self] in self?.runUpscale() }
        contentContainer.onSavePNG = { [weak self] in self?.save(asPDF: false) }
        contentContainer.onSavePDF = { [weak self] in self?.save(asPDF: true) }
        contentContainer.onSetScale = { [weak self] s in self?.setZoomScale(s) }
        contentContainer.onSetOpacity = { [weak self] a in self?.setOpacity(a) }
        contentContainer.onToggleStyle = { [weak self] in self?.toggleRoundedStyle() }
        contentContainer.onCloseAll = { PinImageManager.shared.closeAllPins() }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) {
            closePin()
            return
        }
        if event.modifierFlags.contains(.command) && event.keyCode == UInt16(kVK_ANSI_C) {
            copyImage()
            return
        }
        if event.modifierFlags.contains(.command) && event.keyCode == UInt16(kVK_ANSI_W) {
            closePin()
            return
        }
        super.keyDown(with: event)
    }

    func closePin() {
        orderOut(nil)
        onClosed?(pinID)
    }

    private func adjustZoom(deltaY: CGFloat) {
        let step: CGFloat = deltaY > 0 ? 1.06 : 0.94
        setZoomScale(currentScale * step)
    }

    private func setZoomScale(_ target: CGFloat) {
        let clamped = max(0.20, min(4.0, target))
        guard abs(clamped - currentScale) > 0.001 else { return }
        currentScale = clamped

        let oldCenter = NSPoint(x: frame.midX, y: frame.midY)
        let newW = max(60, (naturalSize.width * clamped).rounded())
        let newH = max(48, (naturalSize.height * clamped).rounded())
        let newRect = NSRect(
            x: (oldCenter.x - newW * 0.5).rounded(),
            y: (oldCenter.y - newH * 0.5).rounded(),
            width: newW,
            height: newH
        )
        setFrame(newRect, display: true)
        contentContainer.showBadge("\(Int((clamped * 100).rounded()))%")
    }

    private func adjustOpacity(deltaY: CGFloat) {
        let delta: CGFloat = deltaY > 0 ? 0.06 : -0.06
        setOpacity(currentOpacity + delta)
    }

    private func setOpacity(_ target: CGFloat) {
        let clamped = max(0.20, min(1.0, target))
        currentOpacity = clamped
        alphaValue = clamped
        contentContainer.showBadge("透明度 \(Int((clamped * 100).rounded()))%")
    }

    private func toggleRoundedStyle() {
        roundedAndShadowed.toggle()
        hasShadow = roundedAndShadowed
        contentContainer.setRoundedCorners(roundedAndShadowed)
        invalidateShadow()
    }

    private func copyImage() {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        ScreenCaptureService.shared.copyToPasteboard(cg, pointSize: naturalSize)
        ClipboardHistoryStore.shared.checkPasteboard()
        onToast?("贴图已复制到剪贴板 ✓")
    }

    private func runOCR(autoTranslate: Bool) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let anchor = NSPoint(x: frame.midX, y: frame.midY)
        onRequestOCR?(cg, anchor, autoTranslate)
    }

    private func runUpscale() {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        onRequestUpscale?(cg, naturalSize)
    }

    private func save(asPDF: Bool) {
        let forcePanel = NSEvent.modifierFlags.contains(.option)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        if let url = ScreenCaptureService.shared.saveImage(
            cg,
            pointSize: naturalSize,
            defaultAsPDF: asPDF,
            filePrefix: "SnapFlow贴图",
            forceSavePanel: forcePanel
        ) {
            let folderName = url.deletingLastPathComponent().lastPathComponent
            onToast?("已保存到「\(folderName)」/\(url.lastPathComponent) ✓")
        }
    }
}

// MARK: - Pin Window View with Hover Pill, Zoom Badge & Context Menu

private final class PinContentView: NSView {
    private let imageView: NSImageView
    private let hoverBar: NSVisualEffectView
    private let badgeField: NSTextField
    private var badgeTimer: Timer?

    var onDoubleClick: (() -> Void)?
    var onScrollZoom: ((CGFloat, Bool) -> Void)?
    var onCopy: (() -> Void)?
    var onOCR: ((Bool) -> Void)?
    var onUpscale: (() -> Void)?
    var onSavePNG: (() -> Void)?
    var onSavePDF: (() -> Void)?
    var onSetScale: ((CGFloat) -> Void)?
    var onSetOpacity: ((CGFloat) -> Void)?
    var onToggleStyle: (() -> Void)?
    var onCloseAll: (() -> Void)?

    init(image: NSImage, frame: NSRect) {
        self.imageView = NSImageView(frame: NSRect(origin: .zero, size: frame.size))
        self.hoverBar = NSVisualEffectView()
        self.badgeField = NSTextField(labelWithString: "")

        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor.white.withAlphaComponent(0.32).cgColor

        imageView.image = image
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        addSubview(imageView)

        setupHoverBar()
        setupBadge()

        let track = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(track)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setRoundedCorners(_ enabled: Bool) {
        layer?.cornerRadius = enabled ? 10 : 0
        layer?.borderWidth = enabled ? 1.0 : 0
    }

    func showBadge(_ text: String) {
        badgeField.stringValue = " \(text) "
        badgeField.sizeToFit()
        badgeField.frame = NSRect(
            x: 10,
            y: 10,
            width: badgeField.frame.width + 10,
            height: badgeField.frame.height + 6
        )
        badgeField.isHidden = false
        badgeTimer?.invalidate()
        badgeTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.badgeField.isHidden = true
            }
        }
    }

    override func layout() {
        super.layout()
        let barW: CGFloat = 114
        let barH: CGFloat = 26
        hoverBar.frame = NSRect(
            x: max(6, bounds.width - barW - 8),
            y: max(6, bounds.height - barH - 8),
            width: barW,
            height: barH
        )
    }

    override func mouseEntered(with event: NSEvent) {
        hoverBar.isHidden = false
    }

    override func mouseExited(with event: NSEvent) {
        hoverBar.isHidden = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        super.mouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        guard abs(dy) > 0.1 else { return }
        onScrollZoom?(dy, event.modifierFlags.contains(.option))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(makeItem("拷贝图片（⌘C）", action: #selector(handleCopy)))
        menu.addItem(makeItem("AI 糊图变高清 / 文字锐化…", action: #selector(handleUpscale)))
        menu.addItem(makeItem("识别图中文字 / 二维码 (OCR)", action: #selector(handleOCR)))
        menu.addItem(makeItem("识字并直接翻译", action: #selector(handleTranslate)))
        menu.addItem(.separator())

        let scaleMenu = NSMenu()
        scaleMenu.addItem(makeItem("50%", action: #selector(handleScale50)))
        scaleMenu.addItem(makeItem("100%（原始大小）", action: #selector(handleScale100)))
        scaleMenu.addItem(makeItem("150%", action: #selector(handleScale150)))
        scaleMenu.addItem(makeItem("200%", action: #selector(handleScale200)))
        let scaleParent = NSMenuItem(title: "缩放比例（滚轮可无级缩放）", action: nil, keyEquivalent: "")
        scaleParent.submenu = scaleMenu
        menu.addItem(scaleParent)

        let alphaMenu = NSMenu()
        alphaMenu.addItem(makeItem("100%（不透明）", action: #selector(handleAlpha100)))
        alphaMenu.addItem(makeItem("75%", action: #selector(handleAlpha75)))
        alphaMenu.addItem(makeItem("50%", action: #selector(handleAlpha50)))
        alphaMenu.addItem(makeItem("30%", action: #selector(handleAlpha30)))
        let alphaParent = NSMenuItem(title: "透明度（⌥ + 滚轮调节）", action: nil, keyEquivalent: "")
        alphaParent.submenu = alphaMenu
        menu.addItem(alphaParent)

        menu.addItem(makeItem("切换圆角与阴影", action: #selector(handleToggleStyle)))
        menu.addItem(.separator())
        menu.addItem(makeItem("另存为 PNG…", action: #selector(handleSavePNG)))
        menu.addItem(makeItem("导出为 PDF…", action: #selector(handleSavePDF)))
        menu.addItem(.separator())
        menu.addItem(makeItem("关闭此贴图（双击或 Esc）", action: #selector(handleClose)))
        menu.addItem(makeItem("关闭全部贴图", action: #selector(handleCloseAll)))
        return menu
    }

    private func makeItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func setupHoverBar() {
        hoverBar.material = .hudWindow
        hoverBar.blendingMode = .withinWindow
        hoverBar.state = .active
        hoverBar.wantsLayer = true
        hoverBar.layer?.cornerRadius = 13
        hoverBar.layer?.masksToBounds = true
        hoverBar.isHidden = true

        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 4, bottom: 2, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(miniButton(symbol: "doc.on.doc", tooltip: "拷贝图片", action: #selector(handleCopy)))
        stack.addArrangedSubview(miniButton(symbol: "text.viewfinder", tooltip: "OCR 识字", action: #selector(handleOCR)))
        stack.addArrangedSubview(miniButton(symbol: "translate", tooltip: "识字翻译", action: #selector(handleTranslate)))
        stack.addArrangedSubview(miniButton(symbol: "xmark", tooltip: "关闭（双击）", action: #selector(handleClose)))

        hoverBar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: hoverBar.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: hoverBar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: hoverBar.topAnchor),
            stack.bottomAnchor.constraint(equalTo: hoverBar.bottomAnchor)
        ])
        addSubview(hoverBar)
    }

    private func miniButton(symbol: String, tooltip: String, action: Selector) -> NSButton {
        let btn = NSButton()
        btn.isBordered = false
        btn.bezelStyle = .inline
        btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)
        btn.contentTintColor = .white
        btn.toolTip = tooltip
        btn.target = self
        btn.action = action
        btn.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 24),
            btn.heightAnchor.constraint(equalToConstant: 22)
        ])
        return btn
    }

    private func setupBadge() {
        badgeField.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        badgeField.textColor = .white
        badgeField.backgroundColor = NSColor.black.withAlphaComponent(0.72)
        badgeField.drawsBackground = true
        badgeField.wantsLayer = true
        badgeField.layer?.cornerRadius = 6
        badgeField.layer?.masksToBounds = true
        badgeField.isHidden = true
        addSubview(badgeField)
    }

    @objc private func handleCopy() { onCopy?() }
    @objc private func handleUpscale() { onUpscale?() }
    @objc private func handleOCR() { onOCR?(false) }
    @objc private func handleTranslate() { onOCR?(true) }
    @objc private func handleSavePNG() { onSavePNG?() }
    @objc private func handleSavePDF() { onSavePDF?() }
    @objc private func handleScale50() { onSetScale?(0.5) }
    @objc private func handleScale100() { onSetScale?(1.0) }
    @objc private func handleScale150() { onSetScale?(1.5) }
    @objc private func handleScale200() { onSetScale?(2.0) }
    @objc private func handleAlpha100() { onSetOpacity?(1.0) }
    @objc private func handleAlpha75() { onSetOpacity?(0.75) }
    @objc private func handleAlpha50() { onSetOpacity?(0.50) }
    @objc private func handleAlpha30() { onSetOpacity?(0.30) }
    @objc private func handleToggleStyle() { onToggleStyle?() }
    @objc private func handleClose() { onDoubleClick?() }
    @objc private func handleCloseAll() { onCloseAll?() }
}

// MARK: - Pin Image Manager

@MainActor
final class PinImageManager {
    static let shared = PinImageManager()

    var onRequestOCR: ((CGImage, NSPoint, Bool) -> Void)?
    var onRequestUpscale: ((CGImage, NSSize) -> Void)?
    var onToast: ((String) -> Void)?

    private var windows: [PinImageWindow] = []
    private(set) var pinsHidden: Bool = false

    var pinCount: Int { windows.count }

    private init() {}

    func pin(image: NSImage, at preferredRect: NSRect? = nil) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 24, dy: 24)

        let targetRect: NSRect
        if let preferredRect, preferredRect.width >= 30, preferredRect.height >= 30 {
            targetRect = preferredRect
        } else {
            // Fit sensibly inside visible screen while keeping aspect ratio
            var w = max(80, image.size.width)
            var h = max(60, image.size.height)
            let maxW = min(visible.width * 0.72, 760)
            let maxH = min(visible.height * 0.72, 580)
            if w > maxW || h > maxH {
                let s = min(maxW / w, maxH / h)
                w = (w * s).rounded()
                h = (h * s).rounded()
            }
            let mouse = NSEvent.mouseLocation
            let x = max(visible.minX, min(visible.maxX - w, (mouse.x - w * 0.5).rounded()))
            let y = max(visible.minY, min(visible.maxY - h, (mouse.y - h * 0.5).rounded()))
            targetRect = NSRect(x: x, y: y, width: w, height: h)
        }

        let win = PinImageWindow(image: image, screenRect: targetRect)
        win.onRequestOCR = { [weak self] cg, pt, autoTrans in
            self?.onRequestOCR?(cg, pt, autoTrans)
        }
        win.onRequestUpscale = { [weak self] cg, size in
            self?.onRequestUpscale?(cg, size)
        }
        win.onToast = { [weak self] msg in
            self?.onToast?(msg)
        }
        win.onClosed = { [weak self] id in
            self?.windows.removeAll(where: { $0.pinID == id })
        }

        windows.append(win)
        pinsHidden = false
        win.orderFrontRegardless()
    }

    func pinFromPasteboard() {
        let pb = NSPasteboard.general
        let candidates: [NSPasteboard.PasteboardType] = [
            .png,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic"),
            .tiff
        ]
        for type in candidates {
            if let data = pb.data(forType: type), let img = NSImage(data: data) {
                pin(image: img, at: nil)
                return
            }
        }
        // Fallback: latest image in ClipboardHistoryStore
        if let latest = ClipboardHistoryStore.shared.sortedItems.first(where: { $0.kind == .image }),
           let img = ClipboardHistoryStore.shared.fullImage(for: latest) {
            pin(image: img, at: nil)
            return
        }
        onToast?("剪贴板里当前没有图片可贴图")
    }

    func toggleHideAllPins() {
        guard !windows.isEmpty else {
            onToast?("当前没有桌面贴图")
            return
        }
        pinsHidden.toggle()
        for win in windows {
            if pinsHidden {
                win.orderOut(nil)
            } else {
                win.orderFrontRegardless()
            }
        }
        onToast?(pinsHidden ? "已隐藏全部 \(windows.count) 张贴图" : "已恢复显示全部贴图")
    }

    func closeAllPins() {
        let copy = windows
        windows.removeAll()
        pinsHidden = false
        for win in copy {
            win.orderOut(nil)
        }
    }
}
