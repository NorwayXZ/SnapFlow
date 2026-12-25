import AppKit
import Carbon
import CoreGraphics
import SwiftUI

enum ScreenshotEntryMode {
    case full
    case quickOCR
    case quickTranslate
    case directScroll
}

enum AnnotationTool: String, CaseIterable, Identifiable {
    case none
    case rectangle
    case ellipse
    case line
    case arrow
    case pen
    case mosaic
    case text
    case step
    case highlight
    case spotlight
    case magnifier

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .none: return "cursorarrow"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .mosaic: return "checkerboard.rectangle"
        case .text: return "textformat"
        case .step: return "1.circle"
        case .highlight: return "highlighter"
        case .spotlight: return "flashlight.on.fill"
        case .magnifier: return "plus.magnifyingglass"
        }
    }

    var activeSymbolName: String {
        switch self {
        case .step: return "1.circle.fill"
        default: return symbolName
        }
    }

    var shortName: String {
        switch self {
        case .none: return "调整选区"
        case .rectangle: return "方框"
        case .ellipse: return "圆圈"
        case .line: return "直线"
        case .arrow: return "箭头"
        case .pen: return "画笔"
        case .mosaic: return "打码"
        case .text: return "文字"
        case .step: return "序号"
        case .highlight: return "荧光笔"
        case .spotlight: return "聚光灯"
        case .magnifier: return "放大镜"
        }
    }

    var shortcutKey: String {
        switch self {
        case .none: return ""
        case .rectangle: return "1"
        case .ellipse: return "2"
        case .line: return "3"
        case .arrow: return "4"
        case .pen: return "5"
        case .mosaic: return "6"
        case .text: return "7"
        case .step: return "8"
        case .highlight: return "9"
        case .spotlight: return "0"
        case .magnifier: return "M"
        }
    }

    var plainDescription: String {
        switch self {
        case .none: return "拖动选区或挪动已有标注"
        case .rectangle: return "拉出方框，圈出重点区域"
        case .ellipse: return "拉出圆圈，标记细节位置"
        case .line: return "拉出一条利落直线"
        case .arrow: return "画指向箭头，突出说明"
        case .pen: return "自由手绘涂鸦标记"
        case .mosaic: return "拉框或涂抹，遮挡隐私信息"
        case .text: return "点画面直接打字，写完可任意拖动"
        case .step: return "点击画面自动标出 ① ② ③ 步骤号"
        case .highlight: return "半透明荧光笔，像划重点一样"
        case .spotlight: return "框内保持明亮，框外自动压暗"
        case .magnifier: return "圈出细节，旁边弹出实体玻璃放大镜，不挡正文阅读（滚轮调倍率）"
        }
    }

    var tooltip: String {
        if shortcutKey.isEmpty {
            return "\(shortName)：\(plainDescription)"
        }
        return "\(shortName)：\(plainDescription)（快捷键 \(shortcutKey)）"
    }

    var tierControlTitle: String {
        switch self {
        case .text: return "字号"
        case .mosaic: return "颗粒"
        case .spotlight: return "压暗"
        case .magnifier: return "倍率"
        case .step: return "大小"
        default: return "粗细"
        }
    }

    var tierLabels: [String] {
        switch self {
        case .text, .step: return ["小", "中", "大"]
        case .mosaic: return ["细", "中", "粗"]
        case .spotlight: return ["浅暗", "适中", "深暗"]
        case .magnifier: return ["1.8×", "2.2×", "3×"]
        default: return ["细", "中", "粗"]
        }
    }

    var usesTextTierPills: Bool {
        switch self {
        case .text, .mosaic, .spotlight, .magnifier: return true
        default: return false
        }
    }

    var supportsColor: Bool {
        switch self {
        case .none, .mosaic, .spotlight, .magnifier: return false
        default: return true
        }
    }
}

enum MosaicBrushStyle: String, CaseIterable {
    case pixelate = "马赛克"
    case blur = "模糊"
}

enum MosaicDrawShape: String, CaseIterable {
    case rectangle = "框选"
    case brush = "涂抹"
}

enum MagnifierShape: String, CaseIterable {
    case circle = "圆形"
    case roundedRect = "方框"
}

enum MagnifierStyle: String, CaseIterable {
    case calloutGlass = "引出"
    case plainLoupe = "原地"

    var isCallout: Bool { self == .calloutGlass }
    var showsHandle: Bool { false }
}

struct AnnotationColorPreset: Identifiable, Equatable {
    let id: String
    let nsColor: NSColor
    let swiftUIColor: Color

    static let all: [AnnotationColorPreset] = [
        AnnotationColorPreset(id: "red", nsColor: NSColor(srgbRed: 0.96, green: 0.23, blue: 0.23, alpha: 1), swiftUIColor: Color(red: 0.96, green: 0.23, blue: 0.23)),
        AnnotationColorPreset(id: "orange", nsColor: NSColor(srgbRed: 0.98, green: 0.58, blue: 0.08, alpha: 1), swiftUIColor: Color(red: 0.98, green: 0.58, blue: 0.08)),
        AnnotationColorPreset(id: "yellow", nsColor: NSColor(srgbRed: 0.98, green: 0.80, blue: 0.08, alpha: 1), swiftUIColor: Color(red: 0.98, green: 0.80, blue: 0.08)),
        AnnotationColorPreset(id: "green", nsColor: NSColor(srgbRed: 0.14, green: 0.76, blue: 0.36, alpha: 1), swiftUIColor: Color(red: 0.14, green: 0.76, blue: 0.36)),
        AnnotationColorPreset(id: "blue", nsColor: NSColor(srgbRed: 0.16, green: 0.52, blue: 0.98, alpha: 1), swiftUIColor: Color(red: 0.16, green: 0.52, blue: 0.98)),
        AnnotationColorPreset(id: "white", nsColor: NSColor(srgbRed: 0.98, green: 0.98, blue: 0.98, alpha: 1), swiftUIColor: Color(red: 0.98, green: 0.98, blue: 0.98)),
        AnnotationColorPreset(id: "black", nsColor: NSColor(srgbRed: 0.10, green: 0.10, blue: 0.11, alpha: 1), swiftUIColor: Color(red: 0.10, green: 0.10, blue: 0.11))
    ]
}

struct StrokeAnnotation {
    var tool: AnnotationTool
    var color: NSColor
    var lineWidth: CGFloat
    var startPoint: NSPoint
    var endPoint: NSPoint
    var points: [NSPoint]
    var text: String = ""
    var stepNumber: Int = 1
    var mosaicStyle: MosaicBrushStyle = .pixelate
    var mosaicShape: MosaicDrawShape = .rectangle
    var mosaicTier: Int = 1
    var magnifierShape: MagnifierShape = .circle
    var magnifierStyle: MagnifierStyle = .calloutGlass
    var magnifierSourceCenter: NSPoint = .zero
    var magnifierLensCenter: NSPoint = .zero
    var magnifierLensHalfSize: NSSize = NSSize(width: 72, height: 72)
    var magnifierSourceHalfSize: NSSize = NSSize(width: 28, height: 28)
    var magnifierZoom: CGFloat = 2.2
}

// MARK: - Overlay Window & Toolbar State

final class ScreenshotOverlayWindow: NSPanel {
    init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        self.level = .screenSaver
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.acceptsMouseMovedEvents = true
        self.ignoresMouseEvents = false
        self.setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

final class ScreenshotToolbarPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        self.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ScreenshotToolbarState: ObservableObject {
    @Published var activeTool: AnnotationTool = .none
    @Published var selectedColorID: String = "red"
    @Published var strokeTier: Int = 1 // 0 = thin, 1 = medium, 2 = thick
    @Published var mosaicStyle: MosaicBrushStyle = .pixelate
    @Published var mosaicShape: MosaicDrawShape = .rectangle
    @Published var magnifierShape: MagnifierShape = .circle
    @Published var magnifierStyle: MagnifierStyle = .calloutGlass
    @Published var canUndo: Bool = false
    @Published var canRedo: Bool = false
    @Published var roundedShadowEnabled: Bool = AppSettings.shared.screenshotRoundedShadow

    var activeNSColor: NSColor {
        AnnotationColorPreset.all.first(where: { $0.id == selectedColorID })?.nsColor ?? AnnotationColorPreset.all[0].nsColor
    }

    var strokeWidth: CGFloat {
        switch strokeTier {
        case 0: return 2.5
        case 2: return 6.0
        default: return 3.8
        }
    }

    var brushWidth: CGFloat {
        switch strokeTier {
        case 0: return 14
        case 2: return 32
        default: return 22
        }
    }

    var fontSize: CGFloat {
        switch strokeTier {
        case 0: return 15
        case 2: return 26
        default: return 20
        }
    }
}

struct ToolbarHoverHint: Equatable {
    let title: String
    let detail: String
    let shortcut: String?
}

private struct ToolbarDrawButton: View {
    let tool: AnnotationTool?
    let symbol: String
    let isTextGlyph: Bool
    let active: Bool
    let disabled: Bool
    let hint: ToolbarHoverHint
    let helpText: String
    @Binding var hoveredHint: ToolbarHoverHint?
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Group {
                if isTextGlyph {
                    Text("T")
                        .font(.system(size: 14.5, weight: .bold, design: .serif))
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 13.5, weight: active ? .semibold : .medium))
                }
            }
            .foregroundStyle(foregroundColor)
            .frame(width: 32, height: 28)
            .background(backgroundFill)
            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.85)
                    .allowsHitTesting(false)
            )
            .scaleEffect(!disabled && isHovered ? 1.04 : 1.0)
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering && !disabled {
                hoveredHint = hint
            } else if hoveredHint == hint {
                hoveredHint = nil
            }
        }
    }

    private var foregroundColor: Color {
        if disabled { return Color.primary.opacity(0.24) }
        if active { return Color.accentColor }
        return Color.primary.opacity(isHovered ? 1.0 : 0.88)
    }

    private var backgroundFill: Color {
        if disabled { return .clear }
        if active { return Color.accentColor.opacity(isHovered ? 0.24 : 0.18) }
        if isHovered { return Color.primary.opacity(0.11) }
        return .clear
    }

    private var borderColor: Color {
        if active { return Color.accentColor.opacity(0.45) }
        if !disabled && isHovered { return Color.primary.opacity(0.12) }
        return .clear
    }
}

private struct ToolbarActionTile: View {
    let symbol: String
    let activeSymbol: String?
    let label: String
    let active: Bool
    let hint: ToolbarHoverHint
    let helpText: String
    @Binding var hoveredHint: ToolbarHoverHint?
    let action: () -> Void

    @State private var isHovered: Bool = false

    init(
        symbol: String,
        activeSymbol: String? = nil,
        label: String,
        active: Bool = false,
        hint: ToolbarHoverHint,
        helpText: String,
        hoveredHint: Binding<ToolbarHoverHint?>,
        action: @escaping () -> Void
    ) {
        self.symbol = symbol
        self.activeSymbol = activeSymbol
        self.label = label
        self.active = active
        self.hint = hint
        self.helpText = helpText
        self._hoveredHint = hoveredHint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: (active ? (activeSymbol ?? symbol) : symbol))
                    .font(.system(size: 14, weight: active ? .semibold : .medium))
                    .frame(height: 16)
                Text(label)
                    .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? Color.accentColor : Color.primary.opacity(isHovered ? 1.0 : 0.88))
            .frame(width: 48, height: 42)
            .background(backgroundFill)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.85)
                    .allowsHitTesting(false)
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering {
                hoveredHint = hint
            } else if hoveredHint == hint {
                hoveredHint = nil
            }
        }
    }

    private var backgroundFill: Color {
        if active { return Color.accentColor.opacity(isHovered ? 0.24 : 0.17) }
        if isHovered { return Color.primary.opacity(0.11) }
        return .clear
    }

    private var borderColor: Color {
        if active { return Color.accentColor.opacity(0.42) }
        if isHovered { return Color.primary.opacity(0.10) }
        return .clear
    }
}

private struct ToolbarCancelButton: View {
    let hint: ToolbarHoverHint
    @Binding var hoveredHint: ToolbarHoverHint?
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isHovered ? Color.red : Color.primary.opacity(0.75))
                .frame(width: 30, height: 30)
                .background(isHovered ? Color.red.opacity(0.15) : Color.primary.opacity(0.07))
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(isHovered ? Color.red.opacity(0.32) : Color.clear, lineWidth: 0.8)
                        .allowsHitTesting(false)
                )
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("放弃截图并关闭（Esc）")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering {
                hoveredHint = hint
            } else if hoveredHint == hint {
                hoveredHint = nil
            }
        }
    }
}

private struct ToolbarCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct ToolbarPrimaryCopyButton: View {
    let hint: ToolbarHoverHint
    @Binding var hoveredHint: ToolbarHoverHint?
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11.5, weight: .bold))
                Text("复制")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("↩")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                LinearGradient(
                    colors: isHovered
                        ? [Color(red: 0.17, green: 0.77, blue: 0.40), Color(red: 0.12, green: 0.67, blue: 0.34)]
                        : [Color(red: 0.14, green: 0.72, blue: 0.36), Color(red: 0.10, green: 0.62, blue: 0.31)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color(red: 0.10, green: 0.60, blue: 0.30).opacity(isHovered ? 0.40 : 0.22), radius: isHovered ? 6 : 3, y: 1.5)
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(Capsule())
        }
        .buttonStyle(ToolbarCapsuleButtonStyle())
        .help("复制截图到剪贴板（Enter）")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering {
                hoveredHint = hint
            } else if hoveredHint == hint {
                hoveredHint = nil
            }
        }
    }
}

private struct ToolbarPrimaryOCRButton: View {
    let hint: ToolbarHoverHint
    @Binding var hoveredHint: ToolbarHoverHint?
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 12, weight: .semibold))
                Text("识字")
                    .font(.system(size: 12.5, weight: .semibold))
                Text("O")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.84))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11.5)
            .frame(height: 32)
            .background(
                LinearGradient(
                    colors: isHovered
                        ? [Color(red: 0.22, green: 0.61, blue: 1.00), Color(red: 0.11, green: 0.50, blue: 0.96)]
                        : [Color(red: 0.16, green: 0.56, blue: 0.98), Color(red: 0.08, green: 0.45, blue: 0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(Color.white.opacity(0.26), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color(red: 0.08, green: 0.44, blue: 0.90).opacity(isHovered ? 0.40 : 0.22), radius: isHovered ? 6 : 3, y: 1.5)
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(Capsule())
        }
        .buttonStyle(ToolbarCapsuleButtonStyle())
        .help("离线识别图中文字或二维码（O）")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
            if hovering {
                hoveredHint = hint
            } else if hoveredHint == hint {
                hoveredHint = nil
            }
        }
    }
}

private struct ToolbarSegmentedPill: View {
    let symbol: String?
    let title: String
    let selected: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(selected ? Color.primary.opacity(0.18) : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovered = hovering
            }
        }
    }
}

private struct ToolbarColorSwatchButton: View {
    let preset: AnnotationColorPreset
    let selected: Bool
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(preset.swiftUIColor)
                    .frame(width: 15, height: 15)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.primary.opacity(0.24), lineWidth: 0.7)
                    )
                if selected {
                    Circle()
                        .strokeBorder(Color.primary, lineWidth: 1.7)
                        .frame(width: 21, height: 21)
                } else if isHovered {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.35), lineWidth: 1.1)
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: 22, height: 22)
            .scaleEffect(isHovered ? 1.10 : 1.0)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovered = hovering
            }
        }
    }
}

struct ScreenshotToolbarView: View {
    @ObservedObject var state: ScreenshotToolbarState
    let usesNativeGlassContainer: Bool
    let onSelectTool: (AnnotationTool) -> Void
    let onStyleChanged: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onScrollCapture: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onUpscaleHD: () -> Void
    let onToggleRoundedShadow: () -> Void
    let onSavePNG: () -> Void
    let onSavePDF: () -> Void
    let onCancel: () -> Void
    let onConfirmCopy: () -> Void

    @State private var hoveredHint: ToolbarHoverHint? = nil

    private let cornerRadius: CGFloat = 18

    private let shapeTools: [AnnotationTool] = [.rectangle, .ellipse, .line, .arrow]
    private let markupTools: [AnnotationTool] = [.pen, .mosaic, .text, .step]
    private let focusTools: [AnnotationTool] = [.highlight, .spotlight, .magnifier]

    private var activeDisplayHint: ToolbarHoverHint {
        if let hoveredHint {
            return hoveredHint
        }
        if state.activeTool != .none {
            let detail: String
            if state.activeTool == .magnifier {
                switch state.magnifierStyle {
                case .calloutGlass:
                    detail = "按住圈出想放大的区域，旁边自动弹出玻璃放大镜（不挡正文）；拖镜面可挪到空处，滚轮调倍率"
                case .plainLoupe:
                    detail = "按住直接拉出原地玻璃放大镜，拖到哪就放大哪 · 滚轮可无级调倍率"
                }
            } else {
                detail = state.activeTool.plainDescription
            }
            return ToolbarHoverHint(
                title: state.activeTool.shortName,
                detail: detail,
                shortcut: state.activeTool.shortcutKey.isEmpty ? nil : state.activeTool.shortcutKey
            )
        }
        return ToolbarHoverHint(
            title: "小提示",
            detail: "点上排图标标注 · 双击选区直接复制",
            shortcut: "Enter 复制"
        )
    }

    var body: some View {
        let content = VStack(spacing: 6) {
            drawToolsRow

            if state.activeTool != .none {
                hairlineDivider
                contextualInspectorRow
            }

            hairlineDivider

            actionsRow

            hairlineDivider

            footerHintBar
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 536)

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.46),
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

    // MARK: - Row 1: Grouped Annotation Tools + Undo/Redo

    private var drawToolsRow: some View {
        HStack(spacing: 3) {
            drawToolGroup(shapeTools)
            subtleGroupDot
            drawToolGroup(markupTools)
            subtleGroupDot
            drawToolGroup(focusTools)

            Spacer(minLength: 10)

            barDivider

            ToolbarDrawButton(
                tool: nil,
                symbol: "arrow.uturn.backward",
                isTextGlyph: false,
                active: false,
                disabled: !state.canUndo,
                hint: ToolbarHoverHint(title: "撤销", detail: "撤回上一步标注", shortcut: "⌘Z"),
                helpText: "撤销上一步标注（⌘Z）",
                hoveredHint: $hoveredHint,
                action: onUndo
            )
            ToolbarDrawButton(
                tool: nil,
                symbol: "arrow.uturn.forward",
                isTextGlyph: false,
                active: false,
                disabled: !state.canRedo,
                hint: ToolbarHoverHint(title: "重做", detail: "恢复刚才撤回的标注", shortcut: "⇧⌘Z"),
                helpText: "重做标注（⇧⌘Z）",
                hoveredHint: $hoveredHint,
                action: onRedo
            )
        }
    }

    private func drawToolGroup(_ tools: [AnnotationTool]) -> some View {
        HStack(spacing: 2) {
            ForEach(tools) { tool in
                let isOn = (state.activeTool == tool)
                ToolbarDrawButton(
                    tool: tool,
                    symbol: isOn ? tool.activeSymbolName : tool.symbolName,
                    isTextGlyph: tool == .text,
                    active: isOn,
                    disabled: false,
                    hint: ToolbarHoverHint(
                        title: tool.shortName,
                        detail: tool.plainDescription,
                        shortcut: tool.shortcutKey.isEmpty ? nil : tool.shortcutKey
                    ),
                    helpText: tool.tooltip,
                    hoveredHint: $hoveredHint
                ) {
                    onSelectTool(isOn ? .none : tool)
                }
            }
        }
    }

    // MARK: - Contextual Inspector Bar (Adapts Labels & Controls Per Tool)

    private var contextualInspectorRow: some View {
        let tool = state.activeTool
        return HStack(spacing: 8) {
            Text(tool.tierControlTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            if tool.usesTextTierPills {
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { tier in
                        let label = tool.tierLabels[tier]
                        ToolbarSegmentedPill(
                            symbol: nil,
                            title: label,
                            selected: state.strokeTier == tier,
                            helpText: "\(tool.tierControlTitle)：\(label)"
                        ) {
                            state.strokeTier = tier
                            onStyleChanged()
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())
            } else {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { tier in
                        let dotSize: CGFloat = tier == 0 ? 6 : (tier == 1 ? 9.5 : 13)
                        let selected = (state.strokeTier == tier)
                        let label = tool.tierLabels[tier]
                        Button {
                            state.strokeTier = tier
                            onStyleChanged()
                        } label: {
                            Circle()
                                .fill(Color.primary.opacity(selected ? 0.92 : 0.42))
                                .frame(width: dotSize, height: dotSize)
                                .frame(width: 22, height: 22)
                                .background(selected ? Color.primary.opacity(0.16) : Color.clear)
                                .clipShape(Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("\(tool.tierControlTitle)：\(label)")
                    }
                }
            }

            if tool == .mosaic {
                barDivider
                HStack(spacing: 2) {
                    ForEach(MosaicDrawShape.allCases, id: \.self) { shape in
                        ToolbarSegmentedPill(
                            symbol: shape == .rectangle ? "rectangle.dashed" : "scribble.variable",
                            title: shape.rawValue,
                            selected: state.mosaicShape == shape,
                            helpText: shape == .rectangle ? "拉框直接打码（精准）" : "画笔自由涂抹打码"
                        ) {
                            state.mosaicShape = shape
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())

                HStack(spacing: 2) {
                    ForEach(MosaicBrushStyle.allCases, id: \.self) { style in
                        ToolbarSegmentedPill(
                            symbol: nil,
                            title: style.rawValue,
                            selected: state.mosaicStyle == style,
                            helpText: style == .pixelate ? "像素格马赛克" : "柔和毛玻璃模糊"
                        ) {
                            state.mosaicStyle = style
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())
            }

            if tool == .magnifier {
                barDivider
                HStack(spacing: 2) {
                    ForEach(MagnifierShape.allCases, id: \.self) { shape in
                        ToolbarSegmentedPill(
                            symbol: shape == .circle ? "circle" : "rectangle",
                            title: shape.rawValue,
                            selected: state.magnifierShape == shape,
                            helpText: shape == .circle ? "圆形玻璃放大镜" : "圆角方框放大镜（适合放大一行文字或按钮）"
                        ) {
                            state.magnifierShape = shape
                            onStyleChanged()
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())

                HStack(spacing: 2) {
                    ForEach(MagnifierStyle.allCases, id: \.self) { style in
                        let sym: String = (style == .calloutGlass) ? "plus.magnifyingglass" : "scope"
                        let help: String = (style == .calloutGlass)
                            ? "圈一个小地方，旁边弹出玻璃放大镜（不挡正文阅读）"
                            : "直接盖在细节上方原地放大"
                        ToolbarSegmentedPill(
                            symbol: sym,
                            title: style.rawValue,
                            selected: state.magnifierStyle == style,
                            helpText: help
                        ) {
                            state.magnifierStyle = style
                            onStyleChanged()
                        }
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())
            }

            if tool.supportsColor {
                barDivider
                HStack(spacing: 5) {
                    ForEach(AnnotationColorPreset.all) { preset in
                        ToolbarColorSwatchButton(
                            preset: preset,
                            selected: state.selectedColorID == preset.id
                        ) {
                            state.selectedColorID = preset.id
                            onStyleChanged()
                        }
                    }
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Row 2: Clean Icon+Label Actions, Export, and Single Primary CTA

    private var actionsRow: some View {
        HStack(spacing: 2) {
            // Group 1: Smart tools
            ToolbarActionTile(
                symbol: "rectangle.expand.vertical",
                label: "长截图",
                hint: ToolbarHoverHint(title: "长截图", detail: "自动或手动向下滚动，拼接完整长图", shortcut: "S"),
                helpText: "滚动拼接长截图（S）",
                hoveredHint: $hoveredHint,
                action: onScrollCapture
            )
            ToolbarActionTile(
                symbol: "pin",
                label: "贴桌面",
                hint: ToolbarHoverHint(title: "贴桌面", detail: "把截图钉在屏幕最上层，随时对照看", shortcut: "P"),
                helpText: "把截图钉在桌面置顶（P）",
                hoveredHint: $hoveredHint,
                action: onPin
            )
            ToolbarActionTile(
                symbol: "translate",
                label: "翻译",
                hint: ToolbarHoverHint(title: "翻译", detail: "自动识别图里外语并翻译成中文", shortcut: "T"),
                helpText: "识别图中文字并直接翻译（T）",
                hoveredHint: $hoveredHint,
                action: onTranslate
            )
            ToolbarActionTile(
                symbol: "wand.and.sparkles",
                label: "变高清",
                hint: ToolbarHoverHint(title: "变高清", detail: "本地 AI 糊图变清晰 / 文字锐化，带对比滑块", shortcut: "E"),
                helpText: "本地 AI 超分变高清 / 文字锐化（E）",
                hoveredHint: $hoveredHint,
                action: onUpscaleHD
            )

            barDivider

            // Group 2: Polish & Save
            ToolbarActionTile(
                symbol: "app.dashed",
                activeSymbol: "app.badge.checkmark.fill",
                label: "圆角",
                active: state.roundedShadowEnabled,
                hint: ToolbarHoverHint(
                    title: state.roundedShadowEnabled ? "圆角阴影 · 已开启" : "圆角阴影 · 未开启",
                    detail: state.roundedShadowEnabled ? "复制或保存时自动加上苹果风圆角与柔影（点此关闭）" : "点此为截图自动加上苹果风圆角与柔和阴影",
                    shortcut: nil
                ),
                helpText: state.roundedShadowEnabled ? "已开启圆角与柔和阴影（点击关闭）" : "为截图加上苹果风圆角与柔和阴影",
                hoveredHint: $hoveredHint,
                action: onToggleRoundedShadow
            )
            ToolbarActionTile(
                symbol: "square.and.arrow.down",
                label: "保存",
                hint: ToolbarHoverHint(title: "保存图片", detail: "存 PNG 到默认文件夹（按住 ⌥ 点击可自选位置）", shortcut: "⌘S"),
                helpText: "保存 PNG 到默认文件夹（⌘S；按住 ⌥ 点击可另存）",
                hoveredHint: $hoveredHint,
                action: onSavePNG
            )
            ToolbarActionTile(
                symbol: "doc.richtext",
                label: "存PDF",
                hint: ToolbarHoverHint(title: "存为 PDF", detail: "将截图直接导出为高清 PDF 文件", shortcut: nil),
                helpText: "导出为 PDF 文件",
                hoveredHint: $hoveredHint,
                action: onSavePDF
            )

            Spacer(minLength: 6)

            barDivider

            // Group 3: Dismiss + Trailing Primary Actions (Copy + Rightmost OCR)
            HStack(spacing: 6) {
                ToolbarCancelButton(
                    hint: ToolbarHoverHint(title: "取消", detail: "放弃本次截图并退出", shortcut: "Esc"),
                    hoveredHint: $hoveredHint,
                    action: onCancel
                )
                ToolbarPrimaryCopyButton(
                    hint: ToolbarHoverHint(title: "复制截图", detail: "写入剪贴板，随时 ⌘V 粘贴", shortcut: "Enter"),
                    hoveredHint: $hoveredHint,
                    action: onConfirmCopy
                )
                ToolbarPrimaryOCRButton(
                    hint: ToolbarHoverHint(title: "识字", detail: "离线提取图片里的文字和二维码", shortcut: "O"),
                    hoveredHint: $hoveredHint,
                    action: onOCR
                )
            }
            .padding(.leading, 2)
        }
    }

    // MARK: - Live 0ms Hover Caption Footer

    private var footerHintBar: some View {
        let hint = activeDisplayHint
        return HStack(spacing: 5) {
            Text(hint.title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.86))
                .fixedSize()
            Text("·")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.secondary.opacity(0.55))
            Text(hint.detail)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            if let key = hint.shortcut, !key.isEmpty {
                Text(key)
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .fixedSize()
            }
        }
        .frame(height: 17)
        .padding(.horizontal, 3)
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.11))
            .frame(height: 0.75)
    }

    private var subtleGroupDot: some View {
        Circle()
            .fill(Color.primary.opacity(0.22))
            .frame(width: 2.5, height: 2.5)
            .padding(.horizontal, 4)
    }

    private var barDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.14))
            .frame(width: 0.75, height: 20)
            .padding(.horizontal, 3)
    }
}

// MARK: - Interactive Fullscreen Selection + Magnifier + Vector Annotation Canvas

@MainActor
final class ScreenshotCanvasView: NSView, NSTextFieldDelegate {
    private enum MagnifierHandle: Equatable {
        case sourceTarget
        case sourceCircleRadius
        case sourceRectCorner(ResizeHandle)
        case lensCircleRadius
        case lensRectCorner(ResizeHandle)
    }

    private enum InteractionMode {
        case idle
        case creatingSelection(anchor: NSPoint)
        case movingSelection(offset: NSPoint)
        case resizingSelection(handle: ResizeHandle, originalRect: NSRect, anchor: NSPoint)
        case drawingAnnotation
        case movingAnnotation(index: Int, lastPoint: NSPoint, originalSnapshot: [StrokeAnnotation], didMove: Bool)
        case draggingMagnifierHandle(index: Int, handle: MagnifierHandle, anchorCorner: NSPoint, originalSnapshot: [StrokeAnnotation], didMove: Bool)
    }

    private enum ResizeHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    let snapshot: CapturedScreenSnapshot
    let toolbarState: ScreenshotToolbarState
    let entryMode: ScreenshotEntryMode

    var onSelectionFinalized: ((NSRect) -> Void)?
    var onSelectionChanged: ((NSRect?) -> Void)?
    var onAnnotationsChanged: ((Bool, Bool) -> Void)?
    var onQuickCompleteSelection: ((NSRect) -> Void)?
    var onCopyColor: ((String) -> Void)?
    var onDoubleClickCopy: (() -> Void)?
    var onCancel: (() -> Void)?

    private(set) var selectionRect: NSRect?
    private var hoveredWindowRect: NSRect?
    private var hoveredWindowOwner: String?
    private var mouseLocationInView: NSPoint = .zero
    private var interaction: InteractionMode = .idle

    private var annotations: [StrokeAnnotation] = []
    private var undoHistory: [[StrokeAnnotation]] = []
    private var redoHistory: [[StrokeAnnotation]] = []
    private var activeStroke: StrokeAnnotation?
    private var nextStepNumber: Int = 1
    private var hoveredAnnotationIndex: Int?
    private var selectedAnnotationIndex: Int?

    private var activeTextField: NSTextField?
    private var activeTextOrigin: NSPoint = .zero
    private var editingTextIndex: Int?
    private var editingOriginalAnnotation: StrokeAnnotation?

    var hasActiveTextEditor: Bool {
        activeTextField != nil
    }

    private var bitmapRep: NSBitmapImageRep?
    private var mosaicCache: [Int: CGImage] = [:]
    private var blurCache: [Int: CGImage] = [:]

    private func filteredMosaicImage(style: MosaicBrushStyle, tier: Int) -> CGImage? {
        let clampedTier = max(0, min(2, tier))
        switch style {
        case .pixelate:
            if let cached = mosaicCache[clampedTier] { return cached }
            let scaleFactor: CGFloat = clampedTier == 0 ? 9 : (clampedTier == 2 ? 24 : 15)
            if let img = ScreenCaptureService.shared.makeMosaicImage(from: snapshot.cgImage, blockScale: scaleFactor * snapshot.backingScale) {
                mosaicCache[clampedTier] = img
                return img
            }
            return nil
        case .blur:
            if let cached = blurCache[clampedTier] { return cached }
            let radius: CGFloat = clampedTier == 0 ? 8 : (clampedTier == 2 ? 24 : 15)
            if let img = ScreenCaptureService.shared.makeBlurredImage(from: snapshot.cgImage, radius: radius * snapshot.backingScale) {
                blurCache[clampedTier] = img
                return img
            }
            return nil
        }
    }

    init(snapshot: CapturedScreenSnapshot, toolbarState: ScreenshotToolbarState, entryMode: ScreenshotEntryMode) {
        self.snapshot = snapshot
        self.toolbarState = toolbarState
        self.entryMode = entryMode
        super.init(frame: NSRect(origin: .zero, size: snapshot.screen.frame.size))
        self.bitmapRep = NSBitmapImageRep(cgImage: snapshot.cgImage)

        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(tracking)
        let initialMouse = currentLocalMousePoint()
        self.mouseLocationInView = initialMouse
        updateHoverWindow(at: initialMouse)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }

    func currentLocalMousePoint() -> NSPoint {
        let global = NSEvent.mouseLocation
        let origin = snapshot.screen.frame.origin
        return NSPoint(x: global.x - origin.x, y: global.y - origin.y)
    }

    func selectFullScreen() {
        commitActiveTextFieldIfNeeded()
        selectionRect = bounds
        hoveredWindowRect = nil
        onSelectionChanged?(bounds)
        onSelectionFinalized?(bounds)
        needsDisplay = true
    }

    func selectRect(_ rect: NSRect) {
        commitActiveTextFieldIfNeeded()
        let clamped = rect.intersection(bounds)
        guard clamped.width >= 10, clamped.height >= 10 else { return }
        selectionRect = clamped
        hoveredWindowRect = nil
        onSelectionChanged?(clamped)
        onSelectionFinalized?(clamped)
        needsDisplay = true
    }

    private func pushUndoSnapshot(_ snapshot: [StrokeAnnotation]) {
        undoHistory.append(snapshot)
        if undoHistory.count > 60 {
            undoHistory.removeFirst()
        }
        redoHistory.removeAll()
        notifyUndoState()
    }

    func undo() {
        commitActiveTextFieldIfNeeded()
        guard let previous = undoHistory.popLast() else { return }
        redoHistory.append(annotations)
        annotations = previous
        selectedAnnotationIndex = nil
        hoveredAnnotationIndex = nil
        recomputeNextStepNumber()
        notifyUndoState()
        needsDisplay = true
    }

    func redo() {
        commitActiveTextFieldIfNeeded()
        guard let next = redoHistory.popLast() else { return }
        undoHistory.append(annotations)
        annotations = next
        selectedAnnotationIndex = nil
        hoveredAnnotationIndex = nil
        recomputeNextStepNumber()
        notifyUndoState()
        needsDisplay = true
    }

    func deleteSelectedAnnotation() -> Bool {
        guard !hasActiveTextEditor,
              let idx = selectedAnnotationIndex,
              idx >= 0, idx < annotations.count else {
            return false
        }
        pushUndoSnapshot(annotations)
        annotations.remove(at: idx)
        selectedAnnotationIndex = nil
        hoveredAnnotationIndex = nil
        recomputeNextStepNumber()
        needsDisplay = true
        return true
    }

    func commitActiveTextFieldIfNeeded() {
        guard let tf = activeTextField else { return }
        let raw = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let color = tf.textColor ?? toolbarState.activeNSColor
        let fontSize = tf.font?.pointSize ?? toolbarState.fontSize
        tf.removeFromSuperview()
        activeTextField = nil

        if let editIdx = editingTextIndex, let orig = editingOriginalAnnotation {
            editingTextIndex = nil
            editingOriginalAnnotation = nil
            let priorList = annotations
            if !raw.isEmpty {
                var updated = orig
                updated.text = raw
                updated.color = color
                updated.lineWidth = fontSize
                updated.startPoint = activeTextOrigin
                updated.endPoint = activeTextOrigin
                if editIdx >= 0 && editIdx < annotations.count {
                    annotations[editIdx] = updated
                    selectedAnnotationIndex = editIdx
                } else {
                    annotations.append(updated)
                    selectedAnnotationIndex = annotations.count - 1
                }
                pushUndoSnapshot(priorList)
            } else if editIdx >= 0 && editIdx < annotations.count {
                annotations.remove(at: editIdx)
                selectedAnnotationIndex = nil
                pushUndoSnapshot(priorList)
            }
        } else if !raw.isEmpty {
            let priorList = annotations
            let stroke = StrokeAnnotation(
                tool: .text,
                color: color,
                lineWidth: fontSize,
                startPoint: activeTextOrigin,
                endPoint: activeTextOrigin,
                points: [],
                text: raw
            )
            annotations.append(stroke)
            selectedAnnotationIndex = annotations.count - 1
            pushUndoSnapshot(priorList)
        }
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func copyHoveredPixelColor(asHex: Bool) -> Bool {
        guard let color = sampleColor(at: mouseLocationInView) else { return false }
        let r = Int((color.redComponent * 255).rounded())
        let g = Int((color.greenComponent * 255).rounded())
        let b = Int((color.blueComponent * 255).rounded())
        let str = asHex
            ? String(format: "#%02X%02X%02X", r, g, b)
            : "rgb(\(r), \(g), \(b))"
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(str, forType: .string)
        onCopyColor?(str)
        return true
    }

    // MARK: - Rendering Export

    func renderCroppedImage(applyRoundedShadow: Bool) -> (cgImage: CGImage, pointSize: NSSize)? {
        commitActiveTextFieldIfNeeded()
        guard let sel = selectionRect?.standardized, sel.width >= 2, sel.height >= 2 else { return nil }

        let scale = snapshot.backingScale
        let pxW = max(2, Int((sel.width * scale).rounded()))
        let pxH = max(2, Int((sel.height * scale).rounded()))

        // Crop base image in CGImage top-left pixel coordinates
        let cropX = max(0, min(CGFloat(snapshot.cgImage.width - 1), (sel.minX * scale).rounded()))
        let cropY = max(0, min(CGFloat(snapshot.cgImage.height - 1), ((bounds.height - sel.maxY) * scale).rounded()))
        let cropW = min(CGFloat(snapshot.cgImage.width) - cropX, CGFloat(pxW))
        let cropH = min(CGFloat(snapshot.cgImage.height) - cropY, CGFloat(pxH))
        guard let croppedBase = snapshot.cgImage.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH)) else {
            return nil
        }

        let cs = snapshot.cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: Int(cropW),
            height: Int(cropH),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (croppedBase, sel.size)
        }

        ctx.interpolationQuality = .high
        ctx.draw(croppedBase, in: CGRect(x: 0, y: 0, width: cropW, height: cropH))

        // Replay vector annotations in crisp Retina scale, shifted to selection origin
        if !annotations.isEmpty {
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx

            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -sel.minX, y: -sel.minY)
            drawSpotlightOverlay(items: annotations, live: nil, in: sel, ctx: ctx)
            for item in annotations where item.tool != .spotlight {
                drawAnnotation(item, in: ctx)
            }
            ctx.restoreGState()

            NSGraphicsContext.restoreGraphicsState()
        }

        guard let finalBase = ctx.makeImage() else {
            return (croppedBase, sel.size)
        }

        if applyRoundedShadow, let shadowed = ScreenCaptureService.shared.applyRoundedShadow(to: finalBase, scale: scale) {
            return (shadowed, NSSize(width: CGFloat(shadowed.width) / scale, height: CGFloat(shadowed.height) / scale))
        }
        return (finalBase, sel.size)
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        mouseLocationInView = p
        if selectionRect == nil {
            updateHoverWindow(at: p)
            hoveredAnnotationIndex = nil
            NSCursor.crosshair.set()
        } else {
            if (toolbarState.activeTool == .none || toolbarState.activeTool == .magnifier),
               let magHit = hitTestMagnifierHandle(at: p) {
                hoveredAnnotationIndex = magHit.index
            } else {
                hoveredAnnotationIndex = hitTestDraggableAnnotation(at: p)
            }
            updateCursor(at: p)
        }
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }

    override func scrollWheel(with event: NSEvent) {
        guard selectionRect != nil,
              toolbarState.activeTool == .magnifier || toolbarState.activeTool == .none else {
            super.scrollWheel(with: event)
            return
        }
        let p = convert(event.locationInWindow, from: nil)
        let targetIdx: Int? = {
            if let hit = hitTestDraggableAnnotation(at: p), annotations[hit].tool == .magnifier {
                return hit
            }
            if let sel = selectedAnnotationIndex, sel >= 0, sel < annotations.count, annotations[sel].tool == .magnifier {
                return sel
            }
            return nil
        }()
        guard let idx = targetIdx else {
            super.scrollWheel(with: event)
            return
        }
        let rawDelta = event.scrollingDeltaY
        guard abs(rawDelta) > 0.01 else { return }
        let step = event.hasPreciseScrollingDeltas ? (rawDelta * 0.012) : (rawDelta * 0.14)
        let nextZoom = max(1.3, min(4.5, annotations[idx].magnifierZoom + step))
        if abs(nextZoom - annotations[idx].magnifierZoom) > 0.005 {
            annotations[idx].magnifierZoom = nextZoom
            selectedAnnotationIndex = idx
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        mouseLocationInView = p

        // Commit any active inline text field first
        if activeTextField != nil {
            commitActiveTextFieldIfNeeded()
            return
        }

        // If no selection yet, start dragging a new selection (or clicking hovered window on mouseUp!)
        guard let sel = selectionRect else {
            interaction = .creatingSelection(anchor: p)
            needsDisplay = true
            return
        }

        // Check resize handles first (even if a tool is active if grabbing handle outside)
        if let handle = hitTestHandle(at: p, for: sel) {
            selectedAnnotationIndex = nil
            interaction = .resizingSelection(handle: handle, originalRect: sel, anchor: p)
            return
        }

        // Check interactive magnifier handles (resize knobs + source target ring) when in arrow or magnifier mode
        if sel.contains(p),
           (toolbarState.activeTool == .none || toolbarState.activeTool == .magnifier),
           let hit = hitTestMagnifierHandle(at: p) {
            selectedAnnotationIndex = hit.index
            syncToolbarStateToMagnifier(annotations[hit.index])
            let anchor = magnifierOppositeCorner(for: annotations[hit.index], handle: hit.handle)
            interaction = .draggingMagnifierHandle(
                index: hit.index,
                handle: hit.handle,
                anchorCorner: anchor,
                originalSnapshot: annotations,
                didMove: false
            )
            if case .sourceTarget = hit.handle {
                NSCursor.closedHand.set()
            } else {
                NSCursor.crosshair.set()
            }
            needsDisplay = true
            return
        }

        // Hit-test existing annotations (text/step/magnifier draggable in their own tools; all annotations draggable in arrow mode!)
        if sel.contains(p), let hitIdx = hitTestDraggableAnnotation(at: p) {
            selectedAnnotationIndex = hitIdx
            if annotations[hitIdx].tool == .magnifier {
                syncToolbarStateToMagnifier(annotations[hitIdx])
            }
            if event.clickCount == 2 && annotations[hitIdx].tool == .text {
                beginReeditingTextAnnotation(at: hitIdx)
                return
            }
            interaction = .movingAnnotation(
                index: hitIdx,
                lastPoint: p,
                originalSnapshot: annotations,
                didMove: false
            )
            NSCursor.closedHand.set()
            needsDisplay = true
            return
        }

        selectedAnnotationIndex = nil

        // Double click empty area inside selection when no drawing tool active -> instant copy!
        if event.clickCount == 2 && toolbarState.activeTool == .none && sel.contains(p) {
            onDoubleClickCopy?()
            return
        }

        // If a drawing tool is active and click is inside selection -> draw annotation!
        if toolbarState.activeTool != .none && sel.contains(p) {
            let tool = toolbarState.activeTool
            if tool == .text {
                beginInlineTextInput(at: p)
                return
            }
            if tool == .step {
                let prior = annotations
                let stroke = StrokeAnnotation(
                    tool: .step,
                    color: toolbarState.activeNSColor,
                    lineWidth: toolbarState.strokeWidth,
                    startPoint: p,
                    endPoint: p,
                    points: [],
                    stepNumber: nextStepNumber
                )
                annotations.append(stroke)
                selectedAnnotationIndex = annotations.count - 1
                nextStepNumber += 1
                pushUndoSnapshot(prior)
                needsDisplay = true
                return
            }
            if tool == .magnifier {
                let shape = toolbarState.magnifierShape
                let style = toolbarState.magnifierStyle
                let zoom = magnifierZoomForTier(toolbarState.strokeTier)
                let initialSourceHalf = NSSize(width: 14, height: 14)
                let initialLensHalf = NSSize(width: 24, height: 24)
                var stroke = StrokeAnnotation(
                    tool: .magnifier,
                    color: toolbarState.activeNSColor,
                    lineWidth: toolbarState.strokeWidth,
                    startPoint: p,
                    endPoint: p,
                    points: [p],
                    mosaicTier: toolbarState.strokeTier,
                    magnifierShape: shape,
                    magnifierStyle: style,
                    magnifierSourceCenter: p,
                    magnifierLensCenter: p,
                    magnifierLensHalfSize: initialLensHalf,
                    magnifierSourceHalfSize: initialSourceHalf,
                    magnifierZoom: zoom
                )
                if style.isCallout {
                    let lensRect = magnifierLensRect(for: stroke)
                    stroke.magnifierLensCenter = smartCalloutLensCenter(
                        from: p,
                        sourceHalfSize: initialSourceHalf,
                        lensHalfSize: NSSize(width: lensRect.width * 0.5, height: lensRect.height * 0.5),
                        in: sel
                    )
                }
                activeStroke = stroke
                interaction = .drawingAnnotation
                needsDisplay = true
                return
            }
            let width: CGFloat = (tool == .mosaic || tool == .highlight) ? toolbarState.brushWidth : toolbarState.strokeWidth
            activeStroke = StrokeAnnotation(
                tool: tool,
                color: toolbarState.activeNSColor,
                lineWidth: width,
                startPoint: p,
                endPoint: p,
                points: [p],
                mosaicStyle: toolbarState.mosaicStyle,
                mosaicShape: toolbarState.mosaicShape,
                mosaicTier: toolbarState.strokeTier
            )
            interaction = .drawingAnnotation
            needsDisplay = true
            return
        }

        // Move selection if clicking empty area inside while tool == .none
        if sel.contains(p) && toolbarState.activeTool == .none {
            interaction = .movingSelection(offset: NSPoint(x: p.x - sel.origin.x, y: p.y - sel.origin.y))
            return
        }

        // Clicking outside selection when no annotations yet lets user redraw selection
        if annotations.isEmpty {
            selectionRect = nil
            onSelectionChanged?(nil)
            interaction = .creatingSelection(anchor: p)
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = clampPointToBounds(convert(event.locationInWindow, from: nil))
        mouseLocationInView = p

        switch interaction {
        case .idle:
            break
        case .creatingSelection(let anchor):
            let rect = NSRect(
                x: min(anchor.x, p.x),
                y: min(anchor.y, p.y),
                width: abs(p.x - anchor.x),
                height: abs(p.y - anchor.y)
            )
            if rect.width >= 4 || rect.height >= 4 {
                selectionRect = rect
                hoveredWindowRect = nil
                onSelectionChanged?(rect)
            }
        case .movingSelection(let offset):
            guard var sel = selectionRect else { break }
            var newX = p.x - offset.x
            var newY = p.y - offset.y
            newX = max(0, min(bounds.width - sel.width, newX))
            newY = max(0, min(bounds.height - sel.height, newY))
            sel.origin = NSPoint(x: newX.rounded(), y: newY.rounded())
            selectionRect = sel
            onSelectionChanged?(sel)
        case .resizingSelection(let handle, let orig, _):
            let resized = computeResizedRect(original: orig, handle: handle, to: p)
            selectionRect = resized
            onSelectionChanged?(resized)
        case .drawingAnnotation:
            if var stroke = activeStroke {
                stroke.endPoint = p
                if stroke.tool == .magnifier {
                    if stroke.magnifierStyle.isCallout {
                        // Directly draw custom-sized source circle or rounded-rect while live-previewing the popped-out lens!
                        if stroke.magnifierShape == .circle {
                            let r = max(12, min(110, hypot(p.x - stroke.startPoint.x, p.y - stroke.startPoint.y)))
                            stroke.magnifierSourceCenter = stroke.startPoint
                            stroke.magnifierSourceHalfSize = NSSize(width: r, height: r)
                        } else {
                            let rect = NSRect(
                                x: min(stroke.startPoint.x, p.x),
                                y: min(stroke.startPoint.y, p.y),
                                width: abs(p.x - stroke.startPoint.x),
                                height: abs(p.y - stroke.startPoint.y)
                            )
                            stroke.magnifierSourceCenter = NSPoint(x: rect.midX, y: rect.midY)
                            stroke.magnifierSourceHalfSize = NSSize(
                                width: max(12, min(140, rect.width * 0.5)),
                                height: max(10, min(100, rect.height * 0.5))
                            )
                        }
                        let lensRect = magnifierLensRect(for: stroke)
                        stroke.magnifierLensCenter = smartCalloutLensCenter(
                            from: stroke.magnifierSourceCenter,
                            sourceHalfSize: stroke.magnifierSourceHalfSize,
                            lensHalfSize: NSSize(width: lensRect.width * 0.5, height: lensRect.height * 0.5),
                            in: selectionRect ?? bounds
                        )
                    } else if stroke.magnifierShape == .circle {
                        let lensR = max(28, min(200, hypot(p.x - stroke.startPoint.x, p.y - stroke.startPoint.y)))
                        stroke.magnifierSourceCenter = stroke.startPoint
                        stroke.magnifierLensCenter = stroke.startPoint
                        stroke.magnifierLensHalfSize = NSSize(width: lensR, height: lensR)
                    } else {
                        let rect = NSRect(
                            x: min(stroke.startPoint.x, p.x),
                            y: min(stroke.startPoint.y, p.y),
                            width: abs(p.x - stroke.startPoint.x),
                            height: abs(p.y - stroke.startPoint.y)
                        )
                        let mid = NSPoint(x: rect.midX, y: rect.midY)
                        let lensHW = max(32, min(240, rect.width * 0.5))
                        let lensHH = max(24, min(190, rect.height * 0.5))
                        stroke.magnifierSourceCenter = mid
                        stroke.magnifierLensCenter = mid
                        stroke.magnifierLensHalfSize = NSSize(width: lensHW, height: lensHH)
                    }
                    activeStroke = stroke
                    break
                }
                let isFreehand = (stroke.tool == .pen || stroke.tool == .highlight || (stroke.tool == .mosaic && stroke.mosaicShape == .brush))
                if isFreehand {
                    if let last = stroke.points.last, hypot(last.x - p.x, last.y - p.y) >= 2.0 {
                        stroke.points.append(p)
                    }
                }
                activeStroke = stroke
            }
        case .movingAnnotation(let idx, let lastPt, let origSnapshot, _):
            guard idx >= 0 && idx < annotations.count else { break }
            let dx = p.x - lastPt.x
            let dy = p.y - lastPt.y
            if abs(dx) >= 0.5 || abs(dy) >= 0.5 {
                if annotations[idx].tool == .magnifier {
                    let moveWhole = !annotations[idx].magnifierStyle.isCallout || event.modifierFlags.contains(.option)
                    annotations[idx].magnifierLensCenter.x += dx
                    annotations[idx].magnifierLensCenter.y += dy
                    if moveWhole {
                        annotations[idx].magnifierSourceCenter.x += dx
                        annotations[idx].magnifierSourceCenter.y += dy
                    }
                    annotations[idx].startPoint = annotations[idx].magnifierLensCenter
                    annotations[idx].endPoint = annotations[idx].magnifierLensCenter
                } else {
                    annotations[idx].startPoint.x += dx
                    annotations[idx].startPoint.y += dy
                    annotations[idx].endPoint.x += dx
                    annotations[idx].endPoint.y += dy
                    for i in 0..<annotations[idx].points.count {
                        annotations[idx].points[i].x += dx
                        annotations[idx].points[i].y += dy
                    }
                }
                interaction = .movingAnnotation(index: idx, lastPoint: p, originalSnapshot: origSnapshot, didMove: true)
            }
        case .draggingMagnifierHandle(let idx, let handle, let anchorCorner, let origSnapshot, _):
            guard idx >= 0 && idx < annotations.count, annotations[idx].tool == .magnifier else { break }
            let clamped = selectionRect.map { clampPoint($0, point: p) } ?? p
            switch handle {
            case .sourceTarget:
                annotations[idx].magnifierSourceCenter = clamped
            case .sourceCircleRadius:
                let c = annotations[idx].magnifierSourceCenter
                let r = max(10, min(145, hypot(clamped.x - c.x, clamped.y - c.y)))
                annotations[idx].magnifierSourceHalfSize = NSSize(width: r, height: r)
            case .sourceRectCorner:
                let minX = min(anchorCorner.x, clamped.x)
                let maxX = max(anchorCorner.x, clamped.x)
                let minY = min(anchorCorner.y, clamped.y)
                let maxY = max(anchorCorner.y, clamped.y)
                let w = max(20, min(340, maxX - minX))
                let h = max(18, min(260, maxY - minY))
                let cx = clamped.x >= anchorCorner.x ? (anchorCorner.x + w * 0.5) : (anchorCorner.x - w * 0.5)
                let cy = clamped.y >= anchorCorner.y ? (anchorCorner.y + h * 0.5) : (anchorCorner.y - h * 0.5)
                annotations[idx].magnifierSourceCenter = NSPoint(x: cx, y: cy)
                annotations[idx].magnifierSourceHalfSize = NSSize(width: w * 0.5, height: h * 0.5)
            case .lensCircleRadius:
                let c = annotations[idx].magnifierLensCenter
                let newLensR = max(28, min(240, hypot(clamped.x - c.x, clamped.y - c.y)))
                if annotations[idx].magnifierStyle.isCallout {
                    let srcR = max(10, annotations[idx].magnifierSourceHalfSize.width)
                    annotations[idx].magnifierZoom = max(1.15, min(5.0, newLensR / srcR))
                } else {
                    annotations[idx].magnifierLensHalfSize = NSSize(width: newLensR, height: newLensR)
                }
            case .lensRectCorner:
                if annotations[idx].magnifierStyle.isCallout {
                    // Scale zoom smoothly while keeping exact source aspect ratio (zero distortion!) and anchoring opposite corner
                    let src = magnifierSourceRect(for: annotations[idx])
                    let rawW = max(48, abs(clamped.x - anchorCorner.x))
                    let rawH = max(36, abs(clamped.y - anchorCorner.y))
                    let zW = rawW / max(10, src.width)
                    let zH = rawH / max(10, src.height)
                    let newZoom = max(1.15, min(5.0, max(zW, zH)))
                    annotations[idx].magnifierZoom = newZoom
                    let effZoom = magnifierEffectiveZoom(for: annotations[idx])
                    let finalW = src.width * effZoom
                    let finalH = src.height * effZoom
                    let cx = clamped.x >= anchorCorner.x ? (anchorCorner.x + finalW * 0.5) : (anchorCorner.x - finalW * 0.5)
                    let cy = clamped.y >= anchorCorner.y ? (anchorCorner.y + finalH * 0.5) : (anchorCorner.y - finalH * 0.5)
                    annotations[idx].magnifierLensCenter = NSPoint(x: cx, y: cy)
                    annotations[idx].startPoint = annotations[idx].magnifierLensCenter
                } else {
                    let minX = min(anchorCorner.x, clamped.x)
                    let maxX = max(anchorCorner.x, clamped.x)
                    let minY = min(anchorCorner.y, clamped.y)
                    let maxY = max(anchorCorner.y, clamped.y)
                    let w = max(60, min(480, maxX - minX))
                    let h = max(44, min(380, maxY - minY))
                    let cx = clamped.x >= anchorCorner.x ? (anchorCorner.x + w * 0.5) : (anchorCorner.x - w * 0.5)
                    let cy = clamped.y >= anchorCorner.y ? (anchorCorner.y + h * 0.5) : (anchorCorner.y - h * 0.5)
                    let newCenter = NSPoint(x: cx, y: cy)
                    annotations[idx].magnifierLensCenter = newCenter
                    annotations[idx].magnifierSourceCenter = newCenter
                    annotations[idx].magnifierLensHalfSize = NSSize(width: w * 0.5, height: h * 0.5)
                    annotations[idx].startPoint = newCenter
                }
            }
            interaction = .draggingMagnifierHandle(
                index: idx,
                handle: handle,
                anchorCorner: anchorCorner,
                originalSnapshot: origSnapshot,
                didMove: true
            )
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let p = clampPointToBounds(convert(event.locationInWindow, from: nil))
        mouseLocationInView = p

        switch interaction {
        case .creatingSelection(let anchor):
            let dist = hypot(p.x - anchor.x, p.y - anchor.y)
            if dist < 6, let winRect = hoveredWindowRect {
                selectionRect = winRect
                hoveredWindowRect = nil
                finalizeOrQuickAction(winRect)
            } else if let sel = selectionRect, sel.width >= 10, sel.height >= 10 {
                finalizeOrQuickAction(sel)
            } else {
                selectionRect = nil
                onSelectionChanged?(nil)
            }
        case .movingSelection, .resizingSelection:
            if let sel = selectionRect {
                onSelectionFinalized?(sel)
            }
        case .drawingAnnotation:
            if var stroke = activeStroke {
                if stroke.tool == .magnifier {
                    let dragDist = hypot(stroke.endPoint.x - stroke.startPoint.x, stroke.endPoint.y - stroke.startPoint.y)
                    if dragDist < 10 {
                        // Quick single-click places a clean, comfortable default magnifying glass right on the spot
                        if stroke.magnifierStyle.isCallout {
                            stroke.magnifierSourceHalfSize = defaultMagnifierSourceHalfSize(for: stroke.magnifierShape)
                            let lensRect = magnifierLensRect(for: stroke)
                            stroke.magnifierLensCenter = smartCalloutLensCenter(
                                from: stroke.magnifierSourceCenter,
                                sourceHalfSize: stroke.magnifierSourceHalfSize,
                                lensHalfSize: NSSize(width: lensRect.width * 0.5, height: lensRect.height * 0.5),
                                in: selectionRect ?? bounds
                            )
                        } else {
                            stroke.magnifierLensHalfSize = defaultMagnifierLensHalfSize(for: stroke.magnifierShape)
                        }
                    }
                    stroke.startPoint = stroke.magnifierLensCenter
                    stroke.endPoint = stroke.magnifierLensCenter
                    let prior = annotations
                    annotations.append(stroke)
                    selectedAnnotationIndex = annotations.count - 1
                    pushUndoSnapshot(prior)
                    activeStroke = nil
                    break
                }
                let isFreehand = (stroke.tool == .pen || stroke.tool == .highlight || (stroke.tool == .mosaic && stroke.mosaicShape == .brush))
                let isMeaningful: Bool
                if isFreehand {
                    isMeaningful = stroke.points.count >= 2
                } else if stroke.tool == .mosaic && stroke.mosaicShape == .rectangle {
                    isMeaningful = abs(stroke.endPoint.x - stroke.startPoint.x) >= 4 && abs(stroke.endPoint.y - stroke.startPoint.y) >= 4
                } else {
                    isMeaningful = hypot(stroke.endPoint.x - stroke.startPoint.x, stroke.endPoint.y - stroke.startPoint.y) >= 4
                }
                if isMeaningful {
                    let prior = annotations
                    annotations.append(stroke)
                    selectedAnnotationIndex = annotations.count - 1
                    pushUndoSnapshot(prior)
                }
                activeStroke = nil
            }
        case .movingAnnotation(_, _, let origSnapshot, let didMove):
            if didMove {
                pushUndoSnapshot(origSnapshot)
            }
            updateCursor(at: p)
        case .draggingMagnifierHandle(_, _, _, let origSnapshot, let didMove):
            if didMove {
                pushUndoSnapshot(origSnapshot)
            }
            updateCursor(at: p)
        case .idle:
            break
        }

        interaction = .idle
        needsDisplay = true
    }

    private func finalizeOrQuickAction(_ rect: NSRect) {
        let globalRect = NSRect(
            x: snapshot.screen.frame.origin.x + rect.origin.x,
            y: snapshot.screen.frame.origin.y + rect.origin.y,
            width: rect.width,
            height: rect.height
        )
        AppSettings.shared.lastScreenshotRect = globalRect

        if entryMode != .full {
            onQuickCompleteSelection?(rect)
        } else {
            onSelectionFinalized?(rect)
        }
    }

    // MARK: - Inline Text Input

    private func beginInlineTextInput(at point: NSPoint, initialText: String = "", color: NSColor? = nil, fontSize: CGFloat? = nil) {
        commitActiveTextFieldIfNeeded()
        activeTextOrigin = point

        let effectiveFontSize = fontSize ?? toolbarState.fontSize
        let effectiveColor = color ?? toolbarState.activeNSColor
        let boxWidth: CGFloat = min(360, max(180, (selectionRect?.maxX ?? bounds.width) - point.x - 8))
        let boxHeight: CGFloat = max(effectiveFontSize + 18, 36)
        let originY = max(4, min(bounds.height - boxHeight - 4, point.y - boxHeight * 0.5))
        let originX = max(4, min(bounds.width - boxWidth - 4, point.x - 4))

        let tf = NSTextField(frame: NSRect(x: originX, y: originY, width: boxWidth, height: boxHeight))
        tf.font = NSFont.systemFont(ofSize: effectiveFontSize, weight: .semibold)
        tf.textColor = effectiveColor
        tf.stringValue = initialText
        tf.backgroundColor = NSColor.black.withAlphaComponent(0.45)
        tf.drawsBackground = true
        tf.isEditable = true
        tf.isSelectable = true
        tf.isBordered = false
        tf.focusRingType = .none
        tf.usesSingleLineMode = false
        tf.lineBreakMode = .byWordWrapping
        tf.cell?.wraps = true
        tf.cell?.isScrollable = false
        tf.wantsLayer = true
        tf.layer?.cornerRadius = 6
        tf.layer?.borderWidth = 1.2
        tf.layer?.borderColor = NSColor(srgbRed: 0.25, green: 0.68, blue: 1.0, alpha: 0.95).cgColor
        tf.placeholderString = "输入文字（回车确认 · ⇧回车换行）"
        tf.delegate = self
        addSubview(tf)
        activeTextField = tf
        resizeActiveTextFieldToFit()
        window?.makeKey()
        window?.makeFirstResponder(tf)
    }

    private func beginReeditingTextAnnotation(at index: Int) {
        guard index >= 0 && index < annotations.count else { return }
        let existing = annotations[index]
        guard existing.tool == .text else { return }
        editingTextIndex = index
        editingOriginalAnnotation = existing
        beginInlineTextInput(
            at: existing.startPoint,
            initialText: existing.text,
            color: existing.color,
            fontSize: existing.lineWidth
        )
        needsDisplay = true
    }

    func refreshActiveTextEditorStyle() {
        if let tf = activeTextField {
            tf.textColor = toolbarState.activeNSColor
            tf.font = NSFont.systemFont(ofSize: toolbarState.fontSize, weight: .semibold)
            resizeActiveTextFieldToFit()
            return
        }
        guard let idx = selectedAnnotationIndex, idx >= 0, idx < annotations.count else { return }
        if annotations[idx].tool == .text {
            let prior = annotations
            annotations[idx].color = toolbarState.activeNSColor
            annotations[idx].lineWidth = toolbarState.fontSize
            pushUndoSnapshot(prior)
            needsDisplay = true
        } else if annotations[idx].tool == .magnifier {
            var updated = annotations[idx]
            var changed = false

            let targetZoom = magnifierZoomForTier(toolbarState.strokeTier)
            if updated.mosaicTier != toolbarState.strokeTier || abs(updated.magnifierZoom - targetZoom) > 0.01 {
                updated.mosaicTier = toolbarState.strokeTier
                updated.magnifierZoom = targetZoom
                changed = true
            }
            if updated.magnifierShape != toolbarState.magnifierShape {
                updated.magnifierShape = toolbarState.magnifierShape
                if updated.magnifierStyle.isCallout {
                    if updated.magnifierShape == .roundedRect {
                        let r = max(updated.magnifierSourceHalfSize.width, updated.magnifierSourceHalfSize.height)
                        updated.magnifierSourceHalfSize = NSSize(
                            width: max(22, min(140, r * 1.25)),
                            height: max(16, min(100, r * 0.80))
                        )
                    } else {
                        let r = max(14, min(110, (updated.magnifierSourceHalfSize.width + updated.magnifierSourceHalfSize.height) * 0.5))
                        updated.magnifierSourceHalfSize = NSSize(width: r, height: r)
                    }
                } else {
                    if updated.magnifierShape == .roundedRect {
                        let r = max(updated.magnifierLensHalfSize.width, updated.magnifierLensHalfSize.height)
                        updated.magnifierLensHalfSize = NSSize(
                            width: max(56, min(220, r * 1.28)),
                            height: max(38, min(160, r * 0.78))
                        )
                    } else {
                        let r = max(36, min(180, (updated.magnifierLensHalfSize.width + updated.magnifierLensHalfSize.height) * 0.5))
                        updated.magnifierLensHalfSize = NSSize(width: r, height: r)
                    }
                }
                changed = true
            }
            if updated.magnifierStyle != toolbarState.magnifierStyle {
                let wasCallout = updated.magnifierStyle.isCallout
                let nowCallout = toolbarState.magnifierStyle.isCallout
                let currentLens = magnifierLensRect(for: updated)
                updated.magnifierStyle = toolbarState.magnifierStyle

                if !wasCallout && nowCallout {
                    updated.magnifierSourceHalfSize = NSSize(
                        width: max(14, min(95, (currentLens.width * 0.5) / updated.magnifierZoom)),
                        height: max(12, min(80, (currentLens.height * 0.5) / updated.magnifierZoom))
                    )
                    let nextLens = magnifierLensRect(for: updated)
                    updated.magnifierLensCenter = smartCalloutLensCenter(
                        from: updated.magnifierSourceCenter,
                        sourceHalfSize: updated.magnifierSourceHalfSize,
                        lensHalfSize: NSSize(width: nextLens.width * 0.5, height: nextLens.height * 0.5),
                        in: selectionRect ?? bounds
                    )
                    updated.startPoint = updated.magnifierLensCenter
                } else if wasCallout && !nowCallout {
                    updated.magnifierLensHalfSize = NSSize(
                        width: max(36, min(180, currentLens.width * 0.5)),
                        height: max(28, min(150, currentLens.height * 0.5))
                    )
                    updated.magnifierLensCenter = updated.magnifierSourceCenter
                    updated.startPoint = updated.magnifierSourceCenter
                }
                changed = true
            }

            if changed {
                let prior = annotations
                annotations[idx] = updated
                pushUndoSnapshot(prior)
                needsDisplay = true
            }
        }
    }

    private func resizeActiveTextFieldToFit() {
        guard let tf = activeTextField else { return }
        let currentWidth = tf.frame.width
        let cellSize = tf.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: currentWidth, height: 600)) ?? tf.frame.size
        let newH = max(toolbarState.fontSize + 18, min(280, ceil(cellSize.height) + 10))
        if abs(newH - tf.frame.height) > 2 {
            let topY = tf.frame.maxY
            tf.frame = NSRect(x: tf.frame.origin.x, y: max(4, topY - newH), width: currentWidth, height: newH)
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        resizeActiveTextFieldToFit()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if textView.hasMarkedText() {
                return false
            }
            let mods = NSApp.currentEvent?.modifierFlags.intersection([.shift, .option]) ?? []
            if !mods.isEmpty {
                textView.insertNewlineIgnoringFieldEditor(nil)
                resizeActiveTextFieldToFit()
                return true
            }
            commitActiveTextFieldIfNeeded()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if textView.hasMarkedText() {
                return false
            }
            activeTextField?.removeFromSuperview()
            activeTextField = nil
            editingTextIndex = nil
            editingOriginalAnnotation = nil
            window?.makeFirstResponder(self)
            needsDisplay = true
            return true
        }
        return false
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Frozen full-screen Retina screenshot (1:1 exact CGImage draw, zero subpixel drift)
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.draw(snapshot.cgImage, in: bounds)
        ctx.restoreGState()

        // 2. Dim mask outside active selection / hovered window
        let cutoutRect = selectionRect ?? hoveredWindowRect
        ctx.saveGState()
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.38).cgColor)
        if let cutout = cutoutRect {
            let path = CGMutablePath()
            path.addRect(bounds)
            path.addRect(cutout)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
        } else {
            ctx.fill(bounds)
        }
        ctx.restoreGState()

        // 3. Draw committed + live annotations clipped inside selectionRect
        if let sel = selectionRect {
            ctx.saveGState()
            ctx.clip(to: sel)
            drawSpotlightOverlay(items: annotations, live: activeStroke, in: sel, ctx: ctx)
            for (idx, item) in annotations.enumerated() {
                if item.tool == .spotlight { continue }
                // Hide original text temporarily while re-editing it in-place
                if editingTextIndex == idx { continue }
                drawAnnotation(item, in: ctx, isLivePreview: false)
            }
            if let live = activeStroke, live.tool != .spotlight {
                drawAnnotation(live, in: ctx, isLivePreview: true)
            }
            // Subtle selection chrome around hovered or selected draggable annotation (UI-only, never exported!)
            let highlightIdx = selectedAnnotationIndex ?? hoveredAnnotationIndex
            if let hIdx = highlightIdx, hIdx >= 0, hIdx < annotations.count, editingTextIndex != hIdx {
                if annotations[hIdx].tool == .magnifier {
                    drawMagnifierEditingHandles(for: annotations[hIdx], in: ctx)
                } else {
                    let box = annotationBounds(for: annotations[hIdx]).insetBy(dx: -4, dy: -4)
                    ctx.saveGState()
                    ctx.setStrokeColor(NSColor(srgbRed: 0.25, green: 0.72, blue: 1.0, alpha: 0.92).cgColor)
                    ctx.setLineWidth(1.2)
                    ctx.setLineDash(phase: 0, lengths: [4, 3])
                    ctx.stroke(box)
                    ctx.restoreGState()
                }
            }
            ctx.restoreGState()
        }

        // 4. Draw crisp selection border, resize handles & size badge
        if let cutout = cutoutRect {
            let isConfirmed = (selectionRect != nil)
            let accent = isConfirmed
                ? NSColor(srgbRed: 0.20, green: 0.62, blue: 1.0, alpha: 0.96)
                : NSColor(srgbRed: 0.26, green: 0.72, blue: 1.0, alpha: 0.85)

            ctx.saveGState()
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(isConfirmed ? 1.5 : 2.0)
            ctx.stroke(cutout.insetBy(dx: -0.75, dy: -0.75))
            ctx.restoreGState()

            if isConfirmed {
                drawHandles(for: cutout, in: ctx, accent: accent)
            }

            drawDimensionBadge(for: cutout, isHoverWindow: !isConfirmed)
        }

        // 5. Magnifier loupe + color picker (visible before selection is finalized or while dragging selection)
        let shouldShowLoupe: Bool = {
            if selectionRect == nil { return true }
            if case .creatingSelection = interaction { return true }
            if case .resizingSelection = interaction { return true }
            return false
        }()
        if shouldShowLoupe {
            drawMagnifierLoupe(at: mouseLocationInView, in: ctx)
        }
    }

    private func drawAnnotation(_ item: StrokeAnnotation, in ctx: CGContext, isLivePreview: Bool = false) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch item.tool {
        case .none:
            break
        case .rectangle:
            let r = NSRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(item.lineWidth)
            let path = CGPath(roundedRect: r, cornerWidth: 3, cornerHeight: 3, transform: nil)
            ctx.addPath(path)
            ctx.strokePath()

        case .ellipse:
            let r = NSRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.strokeEllipse(in: r)

        case .line:
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.move(to: item.startPoint)
            ctx.addLine(to: item.endPoint)
            ctx.strokePath()

        case .arrow:
            drawArrow(from: item.startPoint, to: item.endPoint, color: item.color, width: item.lineWidth, in: ctx)

        case .pen:
            guard item.points.count >= 2 else { break }
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.beginPath()
            ctx.move(to: item.points[0])
            for i in 1..<item.points.count {
                let prev = item.points[i - 1]
                let curr = item.points[i]
                let mid = NSPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                ctx.addQuadCurve(to: mid, control: prev)
            }
            if let last = item.points.last {
                ctx.addLine(to: last)
            }
            ctx.strokePath()

        case .highlight:
            guard item.points.count >= 2 else { break }
            ctx.setStrokeColor(item.color.withAlphaComponent(0.38).cgColor)
            ctx.setLineWidth(item.lineWidth)
            ctx.beginPath()
            ctx.move(to: item.points[0])
            for pt in item.points.dropFirst() {
                ctx.addLine(to: pt)
            }
            ctx.strokePath()

        case .mosaic:
            guard let filteredCG = filteredMosaicImage(style: item.mosaicStyle, tier: item.mosaicTier) else { break }
            if item.mosaicShape == .rectangle {
                let rect = NSRect(
                    x: min(item.startPoint.x, item.endPoint.x),
                    y: min(item.startPoint.y, item.endPoint.y),
                    width: abs(item.endPoint.x - item.startPoint.x),
                    height: abs(item.endPoint.y - item.startPoint.y)
                )
                guard rect.width >= 2, rect.height >= 2 else { break }
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.draw(filteredCG, in: bounds)
                ctx.restoreGState()

                if isLivePreview {
                    ctx.saveGState()
                    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
                    ctx.setLineWidth(1.25)
                    ctx.setLineDash(phase: 0, lengths: [4, 3])
                    ctx.stroke(rect)
                    ctx.restoreGState()
                }
            } else {
                guard item.points.count >= 2 else { break }
                let strokePath = CGMutablePath()
                strokePath.move(to: item.points[0])
                for pt in item.points.dropFirst() {
                    strokePath.addLine(to: pt)
                }
                let maskPath = strokePath.copy(
                    strokingWithWidth: item.lineWidth,
                    lineCap: .round,
                    lineJoin: .round,
                    miterLimit: 4
                )
                ctx.addPath(maskPath)
                ctx.clip()
                ctx.draw(filteredCG, in: bounds)
            }

        case .text:
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: item.lineWidth, weight: .semibold),
                .foregroundColor: item.color,
                .strokeColor: NSColor.black.withAlphaComponent(0.45),
                .strokeWidth: -1.5,
                .paragraphStyle: paragraph
            ]
            let attrStr = NSAttributedString(string: item.text, attributes: attrs)
            let drawBounds = attrStr.boundingRect(
                with: NSSize(width: 480, height: 1000),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            let drawRect = NSRect(
                x: item.startPoint.x,
                y: item.startPoint.y - drawBounds.height + item.lineWidth * 0.65,
                width: ceil(drawBounds.width) + 4,
                height: ceil(drawBounds.height) + 4
            )
            attrStr.draw(with: drawRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

        case .step:
            let radius: CGFloat = max(12, item.lineWidth * 3.4)
            let circleRect = NSRect(
                x: item.startPoint.x - radius,
                y: item.startPoint.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 4, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(item.color.cgColor)
            ctx.fillEllipse(in: circleRect)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
            ctx.setLineWidth(1.6)
            ctx.strokeEllipse(in: circleRect)

            let numStr = "\(item.stepNumber)"
            let numColor: NSColor = (item.color.brightnessComponent > 0.85) ? .black : .white
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: radius * 1.1, weight: .bold),
                .foregroundColor: numColor
            ]
            let size = numStr.size(withAttributes: attrs)
            numStr.draw(
                at: NSPoint(x: item.startPoint.x - size.width * 0.5, y: item.startPoint.y - size.height * 0.5),
                withAttributes: attrs
            )

        case .spotlight:
            // Handled cohesively by drawSpotlightOverlay so multiple spotlights brighten cleanly
            break

        case .magnifier:
            drawMagnifierAnnotation(item, in: ctx)
        }

        ctx.restoreGState()
    }

    private func drawSpotlightOverlay(items: [StrokeAnnotation], live: StrokeAnnotation?, in selRect: NSRect, ctx: CGContext) {
        var spots = items.filter { $0.tool == .spotlight }
        if let live, live.tool == .spotlight {
            spots.append(live)
        }
        guard !spots.isEmpty else { return }

        // Darken everything inside selection except the spotlight cutouts
        let path = CGMutablePath()
        path.addRect(selRect)
        var cutoutRects: [NSRect] = []
        for s in spots {
            let r = NSRect(
                x: min(s.startPoint.x, s.endPoint.x),
                y: min(s.startPoint.y, s.endPoint.y),
                width: abs(s.endPoint.x - s.startPoint.x),
                height: abs(s.endPoint.y - s.startPoint.y)
            )
            if r.width >= 4 && r.height >= 4 {
                let corner = min(10, min(r.width, r.height) * 0.2)
                path.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
                cutoutRects.append(r)
            }
        }
        guard !cutoutRects.isEmpty else { return }

        // Dim level controlled by last spotlight's strokeTier: 0=light(0.45), 1=medium(0.60), 2=deep(0.76)
        let tier = spots.last?.mosaicTier ?? 1
        let dimAlpha: CGFloat = tier == 0 ? 0.45 : (tier == 2 ? 0.76 : 0.60)

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(NSColor.black.withAlphaComponent(dimAlpha).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Subtle luminous white border around each spotlight cutout so focus pops cleanly
        for r in cutoutRects {
            let corner = min(10, min(r.width, r.height) * 0.2)
            let border = CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil)
            ctx.addPath(border)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawArrow(from start: NSPoint, to end: NSPoint, color: NSColor, width: CGFloat, in ctx: CGContext) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = hypot(dx, dy)
        guard len >= 4 else { return }

        let angle = atan2(dy, dx)
        let headLen = min(len * 0.48, max(14, width * 4.4))
        let headHalfW = headLen * 0.48
        let neckHalfW = max(1.6, width * 0.55)
        let tailHalfW = max(0.9, width * 0.24)

        let cosA = cos(angle)
        let sinA = sin(angle)
        let perpX = -sinA
        let perpY = cosA

        let neckBase = NSPoint(x: end.x - cosA * headLen * 0.78, y: end.y - sinA * headLen * 0.78)
        let wingBase = NSPoint(x: end.x - cosA * headLen, y: end.y - sinA * headLen)

        let path = CGMutablePath()
        path.move(to: NSPoint(x: start.x + perpX * tailHalfW, y: start.y + perpY * tailHalfW))
        path.addLine(to: NSPoint(x: neckBase.x + perpX * neckHalfW, y: neckBase.y + perpY * neckHalfW))
        path.addLine(to: NSPoint(x: wingBase.x + perpX * headHalfW, y: wingBase.y + perpY * headHalfW))
        path.addLine(to: end)
        path.addLine(to: NSPoint(x: wingBase.x - perpX * headHalfW, y: wingBase.y - perpY * headHalfW))
        path.addLine(to: NSPoint(x: neckBase.x - perpX * neckHalfW, y: neckBase.y - perpY * neckHalfW))
        path.addLine(to: NSPoint(x: start.x - perpX * tailHalfW, y: start.y - perpY * tailHalfW))
        path.closeSubpath()

        ctx.setFillColor(color.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
    }

    private func drawHandles(for rect: NSRect, in ctx: CGContext, accent: NSColor) {
        for handle in ResizeHandle.allCases {
            let pt = handleCenter(handle, for: rect)
            let hr = NSRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: hr)
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: hr)
        }
    }

    private func drawDimensionBadge(for rect: NSRect, isHoverWindow: Bool) {
        let w = Int((rect.width * snapshot.backingScale).rounded())
        let h = Int((rect.height * snapshot.backingScale).rounded())
        let prefix: String
        switch entryMode {
        case .quickOCR: prefix = "截图识字 · "
        case .quickTranslate: prefix = "截图翻译 · "
        case .directScroll: prefix = "框选滚动区 · "
        case .full:
            if isHoverWindow {
                if let owner = hoveredWindowOwner, !owner.isEmpty {
                    prefix = "单击截「\(owner)」· "
                } else {
                    prefix = "单击截窗口 · "
                }
            } else {
                prefix = ""
            }
        }
        let suffix = (entryMode == .full && isHoverWindow) ? "（拖动自定义区域）" : ""
        let label = "\(prefix)\(w) × \(h)\(suffix)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = label.size(withAttributes: attrs)
        let padX: CGFloat = 9
        let padY: CGFloat = 4
        let badgeW = textSize.width + padX * 2
        let badgeH = textSize.height + padY * 2

        var bx = rect.minX
        var by = rect.maxY + 8
        if by + badgeH > bounds.height - 6 {
            by = max(6, rect.maxY - badgeH - 8)
        }
        bx = max(6, min(bounds.width - badgeW - 6, bx))

        let badgeRect = NSRect(x: bx, y: by, width: badgeW, height: badgeH)
        let path = NSBezierPath(roundedRect: badgeRect, xRadius: 7, yRadius: 7)
        NSColor.black.withAlphaComponent(0.72).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.18).setStroke()
        path.lineWidth = 0.75
        path.stroke()

        label.draw(at: NSPoint(x: bx + padX, y: by + padY), withAttributes: attrs)
    }

    private func drawMagnifierLoupe(at point: NSPoint, in ctx: CGContext) {
        let loupeW: CGFloat = 136
        let loupeH: CGFloat = 166
        let gridSize: CGFloat = 110
        let offset: CGFloat = 22

        var lx = point.x + offset
        var ly = point.y - loupeH - offset
        if lx + loupeW > bounds.width - 10 {
            lx = point.x - loupeW - offset
        }
        if ly < 10 {
            ly = point.y + offset
        }
        lx = max(10, min(bounds.width - loupeW - 10, lx))
        ly = max(10, min(bounds.height - loupeH - 10, ly))

        let loupeRect = NSRect(x: lx, y: ly, width: loupeW, height: loupeH)
        let bgPath = NSBezierPath(roundedRect: loupeRect, xRadius: 12, yRadius: 12)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        NSColor(srgbRed: 0.11, green: 0.11, blue: 0.13, alpha: 0.90).setFill()
        bgPath.fill()
        ctx.restoreGState()

        NSColor.white.withAlphaComponent(0.24).setStroke()
        bgPath.lineWidth = 0.9
        bgPath.stroke()

        // Pixel grid area (11x11 pixels around cursor)
        let gridRect = NSRect(x: lx + (loupeW - gridSize) * 0.5, y: ly + loupeH - gridSize - 9, width: gridSize, height: gridSize)
        let gridClip = CGPath(roundedRect: gridRect, cornerWidth: 8, cornerHeight: 8, transform: nil)

        let scale = snapshot.backingScale
        let pxCenterX = Int((point.x * scale).rounded())
        let pxCenterY = Int(((bounds.height - point.y) * scale).rounded())
        let sampleSpan = 11
        let halfSpan = sampleSpan / 2
        let cropRect = CGRect(
            x: max(0, min(snapshot.cgImage.width - sampleSpan, pxCenterX - halfSpan)),
            y: max(0, min(snapshot.cgImage.height - sampleSpan, pxCenterY - halfSpan)),
            width: sampleSpan,
            height: sampleSpan
        )

        ctx.saveGState()
        ctx.addPath(gridClip)
        ctx.clip()
        if let zoomed = snapshot.cgImage.cropping(to: cropRect) {
            ctx.interpolationQuality = .none
            ctx.draw(zoomed, in: gridRect)
        }
        // Center pixel crosshair
        let cell = gridSize / CGFloat(sampleSpan)
        let centerRect = NSRect(
            x: gridRect.minX + cell * CGFloat(halfSpan),
            y: gridRect.minY + cell * CGFloat(halfSpan),
            width: cell,
            height: cell
        )
        ctx.setStrokeColor(NSColor(srgbRed: 0.25, green: 0.72, blue: 1.0, alpha: 0.95).cgColor)
        ctx.setLineWidth(1.4)
        ctx.stroke(centerRect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(gridClip)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.restoreGState()

        // Pixel HEX + RGB info
        let sampled = sampleColor(at: point) ?? .black
        let r = Int((sampled.redComponent * 255).rounded())
        let g = Int((sampled.greenComponent * 255).rounded())
        let b = Int((sampled.blueComponent * 255).rounded())
        let hexStr = String(format: "#%02X%02X%02X", r, g, b)

        let swatchRect = NSRect(x: lx + 12, y: ly + 28, width: 12, height: 12)
        sampled.setFill()
        NSBezierPath(roundedRect: swatchRect, xRadius: 3, yRadius: 3).fill()
        NSColor.white.withAlphaComponent(0.4).setStroke()
        NSBezierPath(roundedRect: swatchRect, xRadius: 3, yRadius: 3).stroke()

        let hexAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        hexStr.draw(at: NSPoint(x: lx + 29, y: ly + 27), withAttributes: hexAttrs)

        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.72)
        ]
        "H 复制HEX · R 复制RGB".draw(at: NSPoint(x: lx + 12, y: ly + 9), withAttributes: hintAttrs)
    }

    // MARK: - Helpers

    private func sampleColor(at point: NSPoint) -> NSColor? {
        guard let rep = bitmapRep else { return nil }
        let scale = snapshot.backingScale
        let pxX = max(0, min(rep.pixelsWide - 1, Int((point.x * scale).rounded())))
        let pxY = max(0, min(rep.pixelsHigh - 1, Int(((bounds.height - point.y) * scale).rounded())))
        return rep.colorAt(x: pxX, y: pxY)?.usingColorSpace(.sRGB)
    }

    private func updateHoverWindow(at localPoint: NSPoint) {
        let origin = snapshot.screen.frame.origin
        let globalPoint = NSPoint(x: origin.x + localPoint.x, y: origin.y + localPoint.y)
        if let hit = snapshot.windows.first(where: { $0.appKitFrame.contains(globalPoint) }) {
            hoveredWindowRect = NSRect(
                x: hit.appKitFrame.origin.x - origin.x,
                y: hit.appKitFrame.origin.y - origin.y,
                width: hit.appKitFrame.width,
                height: hit.appKitFrame.height
            )
            hoveredWindowOwner = hit.ownerName
        } else {
            hoveredWindowRect = nil
            hoveredWindowOwner = nil
        }
    }

    private func handleCenter(_ handle: ResizeHandle, for rect: NSRect) -> NSPoint {
        switch handle {
        case .topLeft: return NSPoint(x: rect.minX, y: rect.maxY)
        case .top: return NSPoint(x: rect.midX, y: rect.maxY)
        case .topRight: return NSPoint(x: rect.maxX, y: rect.maxY)
        case .right: return NSPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return NSPoint(x: rect.maxX, y: rect.minY)
        case .bottom: return NSPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: return NSPoint(x: rect.minX, y: rect.minY)
        case .left: return NSPoint(x: rect.minX, y: rect.midY)
        }
    }

    private func hitTestHandle(at point: NSPoint, for rect: NSRect) -> ResizeHandle? {
        for handle in ResizeHandle.allCases {
            let c = handleCenter(handle, for: rect)
            if hypot(point.x - c.x, point.y - c.y) <= 9 {
                return handle
            }
        }
        return nil
    }

    private func computeResizedRect(original: NSRect, handle: ResizeHandle, to pt: NSPoint) -> NSRect {
        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        switch handle {
        case .topLeft: minX = pt.x; maxY = pt.y
        case .top: maxY = pt.y
        case .topRight: maxX = pt.x; maxY = pt.y
        case .right: maxX = pt.x
        case .bottomRight: maxX = pt.x; minY = pt.y
        case .bottom: minY = pt.y
        case .bottomLeft: minX = pt.x; minY = pt.y
        case .left: minX = pt.x
        }

        let x1 = min(minX, maxX)
        let x2 = max(minX, maxX)
        let y1 = min(minY, maxY)
        let y2 = max(minY, maxY)
        return NSRect(x: x1, y: y1, width: max(12, x2 - x1), height: max(12, y2 - y1))
    }

    private func updateCursor(at point: NSPoint) {
        if let sel = selectionRect {
            if hitTestHandle(at: point, for: sel) != nil {
                NSCursor.crosshair.set()
                return
            }
            if sel.contains(point) {
                if (toolbarState.activeTool == .none || toolbarState.activeTool == .magnifier),
                   let magHit = hitTestMagnifierHandle(at: point) {
                    if case .sourceTarget = magHit.handle {
                        NSCursor.openHand.set()
                    } else {
                        NSCursor.crosshair.set()
                    }
                    return
                }
                if hitTestDraggableAnnotation(at: point) != nil {
                    NSCursor.openHand.set()
                    return
                }
                if toolbarState.activeTool == .none {
                    NSCursor.openHand.set()
                } else if toolbarState.activeTool == .text {
                    NSCursor.iBeam.set()
                } else {
                    NSCursor.crosshair.set()
                }
                return
            }
        }
        NSCursor.arrow.set()
    }

    private func annotationBounds(for item: StrokeAnnotation) -> NSRect {
        switch item.tool {
        case .text:
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: item.lineWidth, weight: .semibold),
                .paragraphStyle: paragraph
            ]
            let attrStr = NSAttributedString(string: item.text, attributes: attrs)
            let rect = attrStr.boundingRect(
                with: NSSize(width: 480, height: 1000),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            return NSRect(
                x: item.startPoint.x,
                y: item.startPoint.y - rect.height + item.lineWidth * 0.65,
                width: max(24, ceil(rect.width) + 4),
                height: max(item.lineWidth + 4, ceil(rect.height) + 4)
            )
        case .step:
            let r = max(12, item.lineWidth * 3.4)
            return NSRect(x: item.startPoint.x - r, y: item.startPoint.y - r, width: r * 2, height: r * 2)
        case .rectangle, .ellipse, .line, .arrow, .spotlight:
            return NSRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: max(8, abs(item.endPoint.x - item.startPoint.x)),
                height: max(8, abs(item.endPoint.y - item.startPoint.y))
            )
        case .magnifier:
            return magnifierLensRect(for: item)
        case .mosaic:
            if item.mosaicShape == .rectangle {
                return NSRect(
                    x: min(item.startPoint.x, item.endPoint.x),
                    y: min(item.startPoint.y, item.endPoint.y),
                    width: max(8, abs(item.endPoint.x - item.startPoint.x)),
                    height: max(8, abs(item.endPoint.y - item.startPoint.y))
                )
            }
            fallthrough
        case .pen, .highlight:
            guard let first = item.points.first else {
                return NSRect(origin: item.startPoint, size: NSSize(width: 10, height: 10))
            }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for pt in item.points {
                minX = min(minX, pt.x); maxX = max(maxX, pt.x)
                minY = min(minY, pt.y); maxY = max(maxY, pt.y)
            }
            return NSRect(x: minX, y: minY, width: max(10, maxX - minX), height: max(10, maxY - minY))
        case .none:
            return .zero
        }
    }

    private func pointToSegmentDistance(_ p: NSPoint, _ a: NSPoint, _ b: NSPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.001 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = NSPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }

    private func hitTestDraggableAnnotation(at point: NSPoint) -> Int? {
        let active = toolbarState.activeTool
        for idx in stride(from: annotations.count - 1, through: 0, by: -1) {
            let item = annotations[idx]
            // Decide which annotation types are grabbable in the current tool mode:
            // - Text tool: grab any existing text (move or double-click edit)
            // - Step tool: grab any existing step badge
            // - Arrow/none tool: grab ANY annotation on canvas!
            let eligible: Bool
            switch active {
            case .none:
                eligible = true
            case .text:
                eligible = (item.tool == .text)
            case .step:
                eligible = (item.tool == .step)
            case .magnifier:
                eligible = (item.tool == .magnifier)
            default:
                eligible = false
            }
            guard eligible else { continue }

            let box = annotationBounds(for: item)
            switch item.tool {
            case .text, .step:
                if box.insetBy(dx: -8, dy: -8).contains(point) {
                    return idx
                }
            case .line, .arrow:
                if pointToSegmentDistance(point, item.startPoint, item.endPoint) <= max(10, item.lineWidth + 6) {
                    return idx
                }
            case .magnifier:
                let lens = magnifierLensRect(for: item)
                if item.magnifierShape == .circle {
                    let r = lens.width * 0.5
                    if hypot(point.x - item.magnifierLensCenter.x, point.y - item.magnifierLensCenter.y) <= r + 5 {
                        return idx
                    }
                } else {
                    if lens.insetBy(dx: -5, dy: -5).contains(point) {
                        return idx
                    }
                }
                if item.magnifierStyle.showsHandle,
                   let seg = magnifierHandleSegment(for: item, lensRect: lens),
                   pointToSegmentDistance(point, seg.start, seg.end) <= seg.hitRadius {
                    return idx
                }
            case .rectangle, .ellipse, .spotlight:
                if box.insetBy(dx: -8, dy: -8).contains(point) {
                    return idx
                }
            case .mosaic:
                if item.mosaicShape == .rectangle {
                    if box.insetBy(dx: -4, dy: -4).contains(point) { return idx }
                } else {
                    let tol = max(12, item.lineWidth * 0.6)
                    if item.points.contains(where: { hypot($0.x - point.x, $0.y - point.y) <= tol }) {
                        return idx
                    }
                }
            case .pen, .highlight:
                let tol = max(10, item.lineWidth * 0.65)
                if item.points.contains(where: { hypot($0.x - point.x, $0.y - point.y) <= tol }) {
                    return idx
                }
            case .none:
                break
            }
        }
        return nil
    }

    private func clampPointToBounds(_ point: NSPoint) -> NSPoint {
        NSPoint(
            x: max(0, min(bounds.width, point.x)),
            y: max(0, min(bounds.height, point.y))
        )
    }

    private func clampPoint(_ rect: NSRect, point: NSPoint) -> NSPoint {
        NSPoint(
            x: max(rect.minX, min(rect.maxX, point.x)),
            y: max(rect.minY, min(rect.maxY, point.y))
        )
    }

    // MARK: - Pro Callout Magnifier Helpers & Rendering

    private func magnifierZoomForTier(_ tier: Int) -> CGFloat {
        switch tier {
        case 0: return 1.8
        case 2: return 3.0
        default: return 2.2
        }
    }

    private func defaultMagnifierLensHalfSize(for shape: MagnifierShape) -> NSSize {
        switch shape {
        case .circle: return NSSize(width: 72, height: 72)
        case .roundedRect: return NSSize(width: 96, height: 58)
        }
    }

    private func defaultMagnifierSourceHalfSize(for shape: MagnifierShape) -> NSSize {
        switch shape {
        case .circle: return NSSize(width: 28, height: 28)
        case .roundedRect: return NSSize(width: 40, height: 24)
        }
    }

    private func magnifierSourceRect(for item: StrokeAnnotation) -> NSRect {
        if item.magnifierStyle.isCallout {
            let hw = max(10, item.magnifierSourceHalfSize.width)
            let hh = max(10, item.magnifierShape == .circle ? hw : item.magnifierSourceHalfSize.height)
            return NSRect(
                x: item.magnifierSourceCenter.x - hw,
                y: item.magnifierSourceCenter.y - hh,
                width: hw * 2,
                height: hh * 2
            )
        } else {
            let lens = magnifierLensRect(for: item)
            let zoom = max(1.1, item.magnifierZoom)
            let hw = max(8, (lens.width * 0.5) / zoom)
            let hh = max(8, (lens.height * 0.5) / zoom)
            return NSRect(
                x: item.magnifierSourceCenter.x - hw,
                y: item.magnifierSourceCenter.y - hh,
                width: hw * 2,
                height: hh * 2
            )
        }
    }

    private func magnifierEffectiveZoom(for item: StrokeAnnotation) -> CGFloat {
        guard item.magnifierStyle.isCallout else { return max(1.1, item.magnifierZoom) }
        let hw0 = max(10, item.magnifierSourceHalfSize.width)
        let hh0 = max(10, item.magnifierShape == .circle ? hw0 : item.magnifierSourceHalfSize.height)
        let rawHW = hw0 * item.magnifierZoom
        let rawHH = hh0 * item.magnifierZoom
        let selW = selectionRect?.width ?? bounds.width
        let selH = selectionRect?.height ?? bounds.height
        // Keep popped-out magnifying glass + sleek handle comfortably inside selection without clipping or overwhelming the text!
        let maxHW = max(62, min(145, selW * 0.28))
        let maxHH = max(54, min(128, selH * 0.34))
        let scale = min(1.0, min(maxHW / max(1, rawHW), maxHH / max(1, rawHH)))
        return max(1.12, item.magnifierZoom * scale)
    }

    private func magnifierLensRect(for item: StrokeAnnotation) -> NSRect {
        if item.magnifierStyle.isCallout {
            let hw0 = max(10, item.magnifierSourceHalfSize.width)
            let hh0 = max(10, item.magnifierShape == .circle ? hw0 : item.magnifierSourceHalfSize.height)
            let effZoom = magnifierEffectiveZoom(for: item)
            let hw = max(24, hw0 * effZoom)
            let hh = max(20, hh0 * effZoom)
            return NSRect(
                x: item.magnifierLensCenter.x - hw,
                y: item.magnifierLensCenter.y - hh,
                width: hw * 2,
                height: hh * 2
            )
        } else {
            let hw = max(28, item.magnifierLensHalfSize.width)
            let hh = max(24, item.magnifierShape == .circle ? hw : item.magnifierLensHalfSize.height)
            return NSRect(
                x: item.magnifierLensCenter.x - hw,
                y: item.magnifierLensCenter.y - hh,
                width: hw * 2,
                height: hh * 2
            )
        }
    }

    private func magnifierHandleSegment(for item: StrokeAnnotation, lensRect: NSRect) -> (start: NSPoint, end: NSPoint, hitRadius: CGFloat)? {
        guard item.magnifierStyle.showsHandle else { return nil }
        let angle: CGFloat = -.pi / 4
        let dir = NSPoint(x: cos(angle), y: sin(angle))
        let half = NSSize(width: lensRect.width * 0.5, height: lensRect.height * 0.5)
        let farTarget = NSPoint(
            x: item.magnifierLensCenter.x + dir.x * 1000,
            y: item.magnifierLensCenter.y + dir.y * 1000
        )
        let rimPt = shapeBoundaryPoint(
            from: item.magnifierLensCenter,
            toward: farTarget,
            halfSize: half,
            shape: item.magnifierShape
        )
        let refR = min(half.width, half.height)
        let neckLen = max(7, min(14, refR * 0.17))
        let gripLen = max(28, min(72, refR * 0.78))
        let gripW = max(10, min(19, refR * 0.23))
        let totalLen = neckLen + gripLen
        let endPt = NSPoint(x: rimPt.x + dir.x * totalLen, y: rimPt.y + dir.y * totalLen)
        return (rimPt, endPt, gripW * 0.6 + 6)
    }

    private func magnifierCornerRadius(for rect: NSRect) -> CGFloat {
        min(16, min(rect.width, rect.height) * 0.16)
    }

    private func magnifierPath(for rect: NSRect, shape: MagnifierShape) -> CGPath {
        switch shape {
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .roundedRect:
            let cr = magnifierCornerRadius(for: rect)
            return CGPath(roundedRect: rect, cornerWidth: cr, cornerHeight: cr, transform: nil)
        }
    }

    private func smartCalloutLensCenter(
        from source: NSPoint,
        sourceHalfSize: NSSize,
        lensHalfSize: NSSize,
        in sel: NSRect
    ) -> NSPoint {
        let hw = lensHalfSize.width
        let hh = lensHalfSize.height
        let safe = sel.insetBy(dx: 10, dy: 10)
        let dx = sourceHalfSize.width + hw + 30
        let dy = sourceHalfSize.height + hh + 18
        let candidates: [NSPoint] = [
            NSPoint(x: source.x + dx, y: source.y + dy * 0.35),
            NSPoint(x: source.x - dx, y: source.y + dy * 0.35),
            NSPoint(x: source.x + dx, y: source.y + dy),
            NSPoint(x: source.x - dx, y: source.y + dy),
            NSPoint(x: source.x + dx, y: source.y - dy * 0.6),
            NSPoint(x: source.x - dx, y: source.y - dy * 0.6),
            NSPoint(x: source.x, y: source.y + dy),
            NSPoint(x: source.x, y: source.y - dy)
        ]
        for c in candidates {
            let r = NSRect(x: c.x - hw, y: c.y - hh, width: hw * 2, height: hh * 2)
            if safe.contains(r) {
                return c
            }
        }
        let minX = min(safe.maxX - hw, safe.minX + hw)
        let maxX = max(safe.minX + hw, safe.maxX - hw)
        let minY = min(safe.maxY - hh, safe.minY + hh)
        let maxY = max(safe.minY + hh, safe.maxY - hh)
        let fallbackX = (source.x > sel.midX) ? (source.x - dx) : (source.x + dx)
        let fallbackY = (source.y > sel.midY) ? (source.y - dy * 0.5) : (source.y + dy * 0.5)
        return NSPoint(
            x: max(minX, min(maxX, fallbackX)),
            y: max(minY, min(maxY, fallbackY))
        )
    }

    private func shapeBoundaryPoint(
        from center: NSPoint,
        toward target: NSPoint,
        halfSize: NSSize,
        shape: MagnifierShape
    ) -> NSPoint {
        let dx = target.x - center.x
        let dy = target.y - center.y
        let dist = hypot(dx, dy)
        guard dist > 0.001 else { return center }
        let ux = dx / dist
        let uy = dy / dist
        switch shape {
        case .circle:
            let r = max(halfSize.width, halfSize.height)
            return NSPoint(x: center.x + ux * r, y: center.y + uy * r)
        case .roundedRect:
            let hw = max(1, halfSize.width)
            let hh = max(1, halfSize.height)
            let tx = abs(ux) > 1e-6 ? hw / abs(ux) : CGFloat.greatestFiniteMagnitude
            let ty = abs(uy) > 1e-6 ? hh / abs(uy) : CGFloat.greatestFiniteMagnitude
            let tBox = min(tx, ty)
            let px = ux * tBox
            let py = uy * tBox
            let cr = min(16, min(hw * 2, hh * 2) * 0.16)
            let innerW = max(0, hw - cr)
            let innerH = max(0, hh - cr)
            if cr > 0.5 && abs(px) > innerW && abs(py) > innerH {
                let cx = (px >= 0 ? innerW : -innerW)
                let cy = (py >= 0 ? innerH : -innerH)
                // Solve |(t*u) - c|^2 = cr^2 for largest positive t
                let b = -(ux * cx + uy * cy)
                let cVal = (cx * cx + cy * cy) - cr * cr
                let disc = b * b - cVal
                if disc >= 0 {
                    let tArc = -b + sqrt(disc)
                    if tArc > 0 {
                        return NSPoint(x: center.x + ux * tArc, y: center.y + uy * tArc)
                    }
                }
            }
            return NSPoint(x: center.x + px, y: center.y + py)
        }
    }

    private func drawMagnifierHandle(for item: StrokeAnnotation, lensRect: NSRect, in ctx: CGContext) {
        let angle: CGFloat = -.pi / 4
        let dir = NSPoint(x: cos(angle), y: sin(angle))
        let half = NSSize(width: lensRect.width * 0.5, height: lensRect.height * 0.5)
        let farTarget = NSPoint(
            x: item.magnifierLensCenter.x + dir.x * 1000,
            y: item.magnifierLensCenter.y + dir.y * 1000
        )
        let rimPt = shapeBoundaryPoint(
            from: item.magnifierLensCenter,
            toward: farTarget,
            halfSize: half,
            shape: item.magnifierShape
        )

        let refR = min(half.width, half.height)
        let neckLen = max(7, min(14, refR * 0.17))
        let neckW = max(7, min(13, refR * 0.16))
        let gripLen = max(28, min(72, refR * 0.78))
        let gripW = max(10, min(19, refR * 0.23))
        let cs = CGColorSpaceCreateDeviceRGB()

        ctx.saveGState()
        ctx.translateBy(x: rimPt.x, y: rimPt.y)
        ctx.rotate(by: angle)

        // 1. Soft elevation shadow behind handle
        let fullGripRect = CGRect(x: neckLen - 1, y: -gripW * 0.5, width: gripLen, height: gripW)
        let fullGripPath = CGPath(roundedRect: fullGripRect, cornerWidth: gripW * 0.5, cornerHeight: gripW * 0.5, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 2, height: -5), blur: 11, color: NSColor.black.withAlphaComponent(0.36).cgColor)
        ctx.addPath(fullGripPath)
        ctx.setFillColor(NSColor(srgbRed: 0.16, green: 0.18, blue: 0.22, alpha: 1.0).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // 2. Machined brushed-silver collar ferrule
        let neckRect = CGRect(x: -2, y: -neckW * 0.5, width: neckLen + 3, height: neckW)
        let neckPath = CGPath(roundedRect: neckRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
        ctx.saveGState()
        ctx.addPath(neckPath)
        ctx.clip()
        if let neckGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                NSColor(srgbRed: 0.96, green: 0.97, blue: 0.99, alpha: 1).cgColor,
                NSColor(srgbRed: 0.78, green: 0.82, blue: 0.87, alpha: 1).cgColor,
                NSColor(srgbRed: 0.45, green: 0.50, blue: 0.57, alpha: 1).cgColor,
                NSColor(srgbRed: 0.68, green: 0.72, blue: 0.78, alpha: 1).cgColor
            ] as CFArray,
            locations: [0.0, 0.35, 0.78, 1.0]
        ) {
            ctx.drawLinearGradient(
                neckGrad,
                start: CGPoint(x: 0, y: neckW * 0.5),
                end: CGPoint(x: 0, y: -neckW * 0.5),
                options: []
            )
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(neckPath)
        ctx.setStrokeColor(NSColor(srgbRed: 0.20, green: 0.24, blue: 0.30, alpha: 0.45).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokePath()
        ctx.restoreGState()

        // 3. Space-gray anodized cylindrical grip with 3D specular band
        ctx.saveGState()
        ctx.addPath(fullGripPath)
        ctx.clip()
        if let gripGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                NSColor(srgbRed: 0.36, green: 0.40, blue: 0.46, alpha: 1).cgColor,
                NSColor(srgbRed: 0.62, green: 0.67, blue: 0.74, alpha: 1).cgColor,
                NSColor(srgbRed: 0.22, green: 0.25, blue: 0.30, alpha: 1).cgColor,
                NSColor(srgbRed: 0.11, green: 0.13, blue: 0.16, alpha: 1).cgColor,
                NSColor(srgbRed: 0.22, green: 0.25, blue: 0.30, alpha: 1).cgColor
            ] as CFArray,
            locations: [0.0, 0.24, 0.56, 0.86, 1.0]
        ) {
            ctx.drawLinearGradient(
                gripGrad,
                start: CGPoint(x: 0, y: gripW * 0.5),
                end: CGPoint(x: 0, y: -gripW * 0.5),
                options: []
            )
        }
        // Subtle metallic accent collar band near neck
        let accentBand = CGRect(x: neckLen + 2.5, y: -gripW * 0.5, width: 2.2, height: gripW)
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.32).cgColor)
        ctx.fill(accentBand)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(fullGripPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.restoreGState()
    }

    private func opticalTangentPair(
        srcCenter: NSPoint,
        srcRect: NSRect,
        lensCenter: NSPoint,
        lensRect: NSRect,
        shape: MagnifierShape
    ) -> (a1: NSPoint, a2: NSPoint, b1: NSPoint, b2: NSPoint)? {
        let dx = lensCenter.x - srcCenter.x
        let dy = lensCenter.y - srcCenter.y
        let d = hypot(dx, dy)
        guard d > 8 else { return nil }

        switch shape {
        case .circle:
            let r1 = srcRect.width * 0.5
            let r2 = lensRect.width * 0.5
            guard d > abs(r2 - r1) + 4 else { return nil }
            let theta = atan2(dy, dx)
            let cosPhi = max(-0.992, min(0.992, (r1 - r2) / d))
            let phi = acos(cosPhi)
            let angA = theta + phi
            let angB = theta - phi
            let a1 = NSPoint(x: srcCenter.x + cos(angA) * r1, y: srcCenter.y + sin(angA) * r1)
            let a2 = NSPoint(x: lensCenter.x + cos(angA) * r2, y: lensCenter.y + sin(angA) * r2)
            let b1 = NSPoint(x: srcCenter.x + cos(angB) * r1, y: srcCenter.y + sin(angB) * r1)
            let b2 = NSPoint(x: lensCenter.x + cos(angB) * r2, y: lensCenter.y + sin(angB) * r2)
            return (a1, a2, b1, b2)

        case .roundedRect:
            // Pick silhouette extreme corners perpendicular to the source->lens axis so the projection beam never cuts across either box
            let ux = dx / d
            let uy = dy / d
            let px = -uy
            let py = ux
            let srcInset = min(4, min(srcRect.width, srcRect.height) * 0.12)
            let lensInset = min(6, min(lensRect.width, lensRect.height) * 0.12)
            let sr = srcRect.insetBy(dx: srcInset, dy: srcInset)
            let lr = lensRect.insetBy(dx: lensInset, dy: lensInset)

            let srcCorners = [
                NSPoint(x: sr.minX, y: sr.minY),
                NSPoint(x: sr.maxX, y: sr.minY),
                NSPoint(x: sr.maxX, y: sr.maxY),
                NSPoint(x: sr.minX, y: sr.maxY)
            ]
            let lensCorners = [
                NSPoint(x: lr.minX, y: lr.minY),
                NSPoint(x: lr.maxX, y: lr.minY),
                NSPoint(x: lr.maxX, y: lr.maxY),
                NSPoint(x: lr.minX, y: lr.maxY)
            ]

            // Sort by perpendicular projection; break ties toward the facing side
            let a1 = srcCorners.max {
                let p0 = ($0.x - srcCenter.x) * px + ($0.y - srcCenter.y) * py
                let p1 = ($1.x - srcCenter.x) * px + ($1.y - srcCenter.y) * py
                if abs(p0 - p1) > 0.5 { return p0 < p1 }
                let u0 = ($0.x - srcCenter.x) * ux + ($0.y - srcCenter.y) * uy
                let u1 = ($1.x - srcCenter.x) * ux + ($1.y - srcCenter.y) * uy
                return u0 < u1
            }!
            let b1 = srcCorners.min {
                let p0 = ($0.x - srcCenter.x) * px + ($0.y - srcCenter.y) * py
                let p1 = ($1.x - srcCenter.x) * px + ($1.y - srcCenter.y) * py
                if abs(p0 - p1) > 0.5 { return p0 < p1 }
                let u0 = ($0.x - srcCenter.x) * ux + ($0.y - srcCenter.y) * uy
                let u1 = ($1.x - srcCenter.x) * ux + ($1.y - srcCenter.y) * uy
                return u0 > u1
            }!
            let a2 = lensCorners.max {
                let p0 = ($0.x - lensCenter.x) * px + ($0.y - lensCenter.y) * py
                let p1 = ($1.x - lensCenter.x) * px + ($1.y - lensCenter.y) * py
                if abs(p0 - p1) > 0.5 { return p0 < p1 }
                let u0 = ($0.x - lensCenter.x) * ux + ($0.y - lensCenter.y) * uy
                let u1 = ($1.x - lensCenter.x) * ux + ($1.y - lensCenter.y) * uy
                return u0 > u1
            }!
            let b2 = lensCorners.min {
                let p0 = ($0.x - lensCenter.x) * px + ($0.y - lensCenter.y) * py
                let p1 = ($1.x - lensCenter.x) * px + ($1.y - lensCenter.y) * py
                if abs(p0 - p1) > 0.5 { return p0 < p1 }
                let u0 = ($0.x - lensCenter.x) * ux + ($0.y - lensCenter.y) * uy
                let u1 = ($1.x - lensCenter.x) * ux + ($1.y - lensCenter.y) * uy
                return u0 < u1
            }!
            return (a1, a2, b1, b2)
        }
    }

    private func drawMagnifierAnnotation(_ item: StrokeAnnotation, in ctx: CGContext) {
        let srcRect = magnifierSourceRect(for: item)
        let lensRect = magnifierLensRect(for: item)
        let lensPath = magnifierPath(for: lensRect, shape: item.magnifierShape)
        let centerDist = hypot(
            item.magnifierLensCenter.x - item.magnifierSourceCenter.x,
            item.magnifierLensCenter.y - item.magnifierSourceCenter.y
        )
        let showCallout = item.magnifierStyle.isCallout && centerDist > 6.0
        let cs = CGColorSpaceCreateDeviceRGB()

        // 1. Clean dual external tangent lines + crisp transparent source focus ring (zero blue fill/shading!)
        if showCallout {
            let srcPath = magnifierPath(for: srcRect, shape: item.magnifierShape)

            if let tangents = opticalTangentPair(
                srcCenter: item.magnifierSourceCenter,
                srcRect: srcRect,
                lensCenter: item.magnifierLensCenter,
                lensRect: lensRect,
                shape: item.magnifierShape
            ) {
                // Two crisp outer tangent lines (subtle white halo + clean thin core, completely transparent between lines)
                ctx.saveGState()
                ctx.setLineCap(.round)
                ctx.move(to: tangents.a1); ctx.addLine(to: tangents.a2)
                ctx.move(to: tangents.b1); ctx.addLine(to: tangents.b2)
                ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
                ctx.setLineWidth(2.4)
                ctx.strokePath()

                ctx.move(to: tangents.a1); ctx.addLine(to: tangents.a2)
                ctx.move(to: tangents.b1); ctx.addLine(to: tangents.b2)
                ctx.setStrokeColor(NSColor(srgbRed: 0.42, green: 0.48, blue: 0.58, alpha: 0.68).cgColor)
                ctx.setLineWidth(1.25)
                ctx.strokePath()
                ctx.restoreGState()
            }

            // Crisp, completely transparent source focus circle/box matching the machined silver-slate lens bezel
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.20).cgColor)
            ctx.addPath(srcPath)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
            ctx.setLineWidth(2.6)
            ctx.strokePath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(srcPath)
            ctx.setStrokeColor(NSColor(srgbRed: 0.36, green: 0.42, blue: 0.52, alpha: 0.88).cgColor)
            ctx.setLineWidth(1.45)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 2. Machined sleek metallic handle (drawn cleanly behind the elevated glass bezel!)
        if item.magnifierStyle.showsHandle {
            drawMagnifierHandle(for: item, lensRect: lensRect, in: ctx)
        }

        // 2. Realistic dual elevation shadow (wide ambient lift + crisp contact depth)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: NSColor.black.withAlphaComponent(0.34).cgColor)
        ctx.addPath(lensPath)
        ctx.setFillColor(NSColor(srgbRed: 0.10, green: 0.10, blue: 0.12, alpha: 0.90).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        ctx.addPath(lensPath)
        ctx.setFillColor(NSColor(srgbRed: 0.10, green: 0.10, blue: 0.12, alpha: 0.90).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // 3. Aspect-ratio-preserving Retina crystal zoomed crop (exact 1:1 match with srcRect!)
        let srcHalfW = srcRect.width * 0.5
        let srcHalfH = srcRect.height * 0.5
        let srcC = item.magnifierSourceCenter
        let scale = snapshot.backingScale

        let pxLeft = (srcC.x - srcHalfW) * scale
        let pxRight = (srcC.x + srcHalfW) * scale
        let pxTop = (bounds.height - (srcC.y + srcHalfH)) * scale
        let pxBottom = (bounds.height - (srcC.y - srcHalfH)) * scale

        let imgW = CGFloat(snapshot.cgImage.width)
        let imgH = CGFloat(snapshot.cgImage.height)
        let cLeft = max(0, min(imgW, pxLeft))
        let cRight = max(0, min(imgW, pxRight))
        let cTop = max(0, min(imgH, pxTop))
        let cBottom = max(0, min(imgH, pxBottom))

        ctx.saveGState()
        ctx.addPath(lensPath)
        ctx.clip()
        ctx.setFillColor(NSColor(srgbRed: 0.14, green: 0.14, blue: 0.16, alpha: 1.0).cgColor)
        ctx.fill(lensRect)

        let pxSpanW = max(0.001, pxRight - pxLeft)
        let pxSpanH = max(0.001, pxBottom - pxTop)
        if cRight - cLeft >= 1, cBottom - cTop >= 1 {
            let u0 = (cLeft - pxLeft) / pxSpanW
            let u1 = (cRight - pxLeft) / pxSpanW
            let vTop = (cTop - pxTop) / pxSpanH
            let vBot = (cBottom - pxTop) / pxSpanH
            let destX = lensRect.minX + u0 * lensRect.width
            let destW = (u1 - u0) * lensRect.width
            let destMaxY = lensRect.maxY - vTop * lensRect.height
            let destMinY = lensRect.maxY - vBot * lensRect.height
            let destRect = CGRect(x: destX, y: destMinY, width: destW, height: destMaxY - destMinY)
            ctx.interpolationQuality = .high
            if let zoomedCG = snapshot.cgImage.cropping(
                to: CGRect(x: cLeft, y: cTop, width: cRight - cLeft, height: cBottom - cTop)
            ) {
                ctx.draw(zoomedCG, in: destRect)
            }
        }

        // 3b. Optical convex glass inner curvature depth (subtle cool refraction & inner bevel shadow along perimeter!)
        if item.magnifierShape == .circle {
            let r = lensRect.width * 0.5
            if let innerGrad = CGGradient(
                colorsSpace: cs,
                colors: [
                    NSColor.clear.cgColor,
                    NSColor.clear.cgColor,
                    NSColor(srgbRed: 0.65, green: 0.80, blue: 0.98, alpha: 0.08).cgColor,
                    NSColor(srgbRed: 0.06, green: 0.10, blue: 0.18, alpha: 0.22).cgColor
                ] as CFArray,
                locations: [0.0, 0.72, 0.91, 1.0]
            ) {
                ctx.drawRadialGradient(
                    innerGrad,
                    startCenter: item.magnifierLensCenter,
                    startRadius: 0,
                    endCenter: item.magnifierLensCenter,
                    endRadius: r,
                    options: []
                )
            }
        } else {
            ctx.saveGState()
            ctx.addPath(lensPath)
            ctx.setStrokeColor(NSColor(srgbRed: 0.06, green: 0.10, blue: 0.18, alpha: 0.18).cgColor)
            ctx.setLineWidth(5.5)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 3c. Delicate curved crystal specular sheen in upper-left quadrant (unmistakable glass reflection without hurting readability!)
        let sheenRect = NSRect(
            x: lensRect.minX + lensRect.width * 0.08,
            y: lensRect.midY + lensRect.height * 0.06,
            width: lensRect.width * 0.84,
            height: lensRect.height * 0.44
        )
        let sheenPath = CGPath(ellipseIn: sheenRect, transform: nil)
        ctx.saveGState()
        ctx.addPath(sheenPath)
        ctx.clip()
        if let sheenGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                NSColor.white.withAlphaComponent(0.26).cgColor,
                NSColor.white.withAlphaComponent(0.05).cgColor,
                NSColor.white.withAlphaComponent(0.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.52, 1.0]
        ) {
            ctx.drawLinearGradient(
                sheenGrad,
                start: CGPoint(x: sheenRect.midX, y: sheenRect.maxY),
                end: CGPoint(x: sheenRect.midX, y: sheenRect.minY),
                options: []
            )
        }
        ctx.restoreGState()

        ctx.restoreGState() // End lens clip

        // 4. Precision 3D machined metallic silver/titanium glass bezel (pops crisply on BOTH pure white & pure black!)
        let bezelWidth: CGFloat = 3.8
        let strokedBezel = lensPath.copy(
            strokingWithWidth: bezelWidth,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 4
        )
        ctx.saveGState()
        ctx.addPath(strokedBezel)
        ctx.clip()
        if let metalGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                NSColor(srgbRed: 0.99, green: 0.99, blue: 1.00, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.82, green: 0.86, blue: 0.91, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.54, green: 0.59, blue: 0.67, alpha: 1.0).cgColor,
                NSColor(srgbRed: 0.74, green: 0.79, blue: 0.85, alpha: 1.0).cgColor
            ] as CFArray,
            locations: [0.0, 0.34, 0.76, 1.0]
        ) {
            ctx.drawLinearGradient(
                metalGrad,
                start: CGPoint(x: lensRect.minX, y: lensRect.maxY + bezelWidth),
                end: CGPoint(x: lensRect.maxX, y: lensRect.minY - bezelWidth),
                options: []
            )
        }
        ctx.restoreGState()

        // Outer crisp dark-steel contrast hairline (ensures razor-sharp edge on pure white pages!)
        let outerRect = lensRect.insetBy(dx: -bezelWidth * 0.5, dy: -bezelWidth * 0.5)
        let outerPath = magnifierPath(for: outerRect, shape: item.magnifierShape)
        ctx.saveGState()
        ctx.addPath(outerPath)
        ctx.setStrokeColor(NSColor(srgbRed: 0.16, green: 0.20, blue: 0.28, alpha: 0.45).cgColor)
        ctx.setLineWidth(0.95)
        ctx.strokePath()

        // Inner luminous glass bevel lip
        let innerRect = lensRect.insetBy(dx: bezelWidth * 0.5, dy: bezelWidth * 0.5)
        let innerPath = magnifierPath(for: innerRect, shape: item.magnifierShape)
        ctx.addPath(innerPath)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.72).cgColor)
        ctx.setLineWidth(0.9)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func magnifierLensKnobCenters(for item: StrokeAnnotation) -> [(MagnifierHandle, NSPoint)] {
        let rect = magnifierLensRect(for: item)
        switch item.magnifierShape {
        case .circle:
            let r = rect.width * 0.5
            // Place resize knob at top-right +45° when bottom-right handle is shown so they never overlap!
            let angle: CGFloat = item.magnifierStyle.showsHandle ? (.pi / 4) : (-.pi / 4)
            let pt = NSPoint(
                x: item.magnifierLensCenter.x + cos(angle) * r,
                y: item.magnifierLensCenter.y + sin(angle) * r
            )
            return [(.lensCircleRadius, pt)]
        case .roundedRect:
            return [
                (.lensRectCorner(.topLeft), NSPoint(x: rect.minX, y: rect.maxY)),
                (.lensRectCorner(.topRight), NSPoint(x: rect.maxX, y: rect.maxY)),
                (.lensRectCorner(.bottomRight), NSPoint(x: rect.maxX, y: rect.minY)),
                (.lensRectCorner(.bottomLeft), NSPoint(x: rect.minX, y: rect.minY))
            ]
        }
    }

    private func magnifierSourceKnobCenters(for item: StrokeAnnotation) -> [(MagnifierHandle, NSPoint)] {
        guard item.magnifierStyle.isCallout else { return [] }
        let rect = magnifierSourceRect(for: item)
        switch item.magnifierShape {
        case .circle:
            let r = rect.width * 0.5
            let angle: CGFloat = -.pi / 4 // bottom-right 45°
            let pt = NSPoint(
                x: item.magnifierSourceCenter.x + cos(angle) * r,
                y: item.magnifierSourceCenter.y + sin(angle) * r
            )
            return [(.sourceCircleRadius, pt)]
        case .roundedRect:
            if min(rect.width, rect.height) < 34 {
                return [(.sourceRectCorner(.bottomRight), NSPoint(x: rect.maxX, y: rect.minY))]
            }
            return [
                (.sourceRectCorner(.topLeft), NSPoint(x: rect.minX, y: rect.maxY)),
                (.sourceRectCorner(.topRight), NSPoint(x: rect.maxX, y: rect.maxY)),
                (.sourceRectCorner(.bottomRight), NSPoint(x: rect.maxX, y: rect.minY)),
                (.sourceRectCorner(.bottomLeft), NSPoint(x: rect.minX, y: rect.minY))
            ]
        }
    }

    private func magnifierOppositeCorner(for item: StrokeAnnotation, handle: MagnifierHandle) -> NSPoint {
        switch handle {
        case .lensRectCorner(let corner):
            let rect = magnifierLensRect(for: item)
            switch corner {
            case .topLeft: return NSPoint(x: rect.maxX, y: rect.minY)
            case .topRight: return NSPoint(x: rect.minX, y: rect.minY)
            case .bottomRight: return NSPoint(x: rect.minX, y: rect.maxY)
            case .bottomLeft: return NSPoint(x: rect.maxX, y: rect.maxY)
            default: return item.magnifierLensCenter
            }
        case .sourceRectCorner(let corner):
            let rect = magnifierSourceRect(for: item)
            switch corner {
            case .topLeft: return NSPoint(x: rect.maxX, y: rect.minY)
            case .topRight: return NSPoint(x: rect.minX, y: rect.minY)
            case .bottomRight: return NSPoint(x: rect.minX, y: rect.maxY)
            case .bottomLeft: return NSPoint(x: rect.maxX, y: rect.maxY)
            default: return item.magnifierSourceCenter
            }
        case .sourceTarget, .sourceCircleRadius:
            return item.magnifierSourceCenter
        case .lensCircleRadius:
            return item.magnifierLensCenter
        }
    }

    private func hitTestMagnifierHandle(at point: NSPoint) -> (index: Int, handle: MagnifierHandle)? {
        // Prioritize currently selected magnifier first, then top-most to bottom-most
        var order: [Int] = []
        if let selIdx = selectedAnnotationIndex, selIdx >= 0, selIdx < annotations.count, annotations[selIdx].tool == .magnifier {
            order.append(selIdx)
        }
        for idx in stride(from: annotations.count - 1, through: 0, by: -1) {
            if annotations[idx].tool == .magnifier && !order.contains(idx) {
                order.append(idx)
            }
        }
        for idx in order {
            let item = annotations[idx]
            // 1. Lens blue resize knob(s)
            for (handle, center) in magnifierLensKnobCenters(for: item) {
                if hypot(point.x - center.x, point.y - center.y) <= 11 {
                    return (idx, handle)
                }
            }
            // 2. Source orange resize knob(s) (customizes selection circle/box size!)
            for (handle, center) in magnifierSourceKnobCenters(for: item) {
                if hypot(point.x - center.x, point.y - center.y) <= 11 {
                    return (idx, handle)
                }
            }
            // 3. Source interior / rim drag (moves what detail is magnified)
            if item.magnifierStyle.isCallout {
                let srcRect = magnifierSourceRect(for: item)
                let dist = hypot(point.x - item.magnifierSourceCenter.x, point.y - item.magnifierSourceCenter.y)
                let minHitRadius: CGFloat = 14
                if item.magnifierShape == .circle {
                    if dist <= max(minHitRadius, srcRect.width * 0.5 + 5) {
                        return (idx, .sourceTarget)
                    }
                } else {
                    let hitRect = srcRect.insetBy(dx: -5, dy: -5)
                    if hitRect.contains(point) || dist <= minHitRadius {
                        return (idx, .sourceTarget)
                    }
                }
            }
        }
        return nil
    }

    private func drawMagnifierEditingHandles(for item: StrokeAnnotation, in ctx: CGContext) {
        // Blue-bordered white resize knobs on lens rim/corners (adjusts display zoom / size)
        for (_, center) in magnifierLensKnobCenters(for: item) {
            let knob = NSRect(x: center.x - 5.5, y: center.y - 5.5, width: 11, height: 11)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: knob)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setStrokeColor(NSColor(srgbRed: 0.16, green: 0.56, blue: 1.0, alpha: 1.0).cgColor)
            ctx.setLineWidth(1.9)
            ctx.strokeEllipse(in: knob)
            ctx.restoreGState()
        }

        // Orange-bordered white resize knobs on source selection ring/box (customizes selected circle/box size without obstructing the center!)
        for (_, center) in magnifierSourceKnobCenters(for: item) {
            let knob = NSRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: knob)
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setStrokeColor(NSColor(srgbRed: 1.0, green: 0.45, blue: 0.12, alpha: 1.0).cgColor)
            ctx.setLineWidth(2.0)
            ctx.strokeEllipse(in: knob)
            ctx.restoreGState()
        }
    }

    private func syncToolbarStateToMagnifier(_ item: StrokeAnnotation) {
        guard item.tool == .magnifier else { return }
        if toolbarState.strokeTier != item.mosaicTier {
            toolbarState.strokeTier = item.mosaicTier
        }
        if toolbarState.magnifierShape != item.magnifierShape {
            toolbarState.magnifierShape = item.magnifierShape
        }
        if toolbarState.magnifierStyle != item.magnifierStyle {
            toolbarState.magnifierStyle = item.magnifierStyle
        }
    }

    private func recomputeNextStepNumber() {
        let maxExisting = annotations.filter { $0.tool == .step }.map(\.stepNumber).max() ?? 0
        nextStepNumber = maxExisting + 1
    }

    private func notifyUndoState() {
        onAnnotationsChanged?(!undoHistory.isEmpty, !redoHistory.isEmpty)
    }
}

// MARK: - Screenshot Overlay Controller

@MainActor
final class ScreenshotOverlayController {
    var onActiveStateChanged: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?
    var onRequestOCR: ((CGImage, NSPoint, Bool) -> Void)?
    var onRequestPin: ((NSImage, NSRect) -> Void)?
    var onRequestScrollCapture: ((NSScreen, NSRect) -> Void)?
    var onRequestUpscale: ((CGImage, NSSize) -> Void)?

    private(set) var isActive: Bool = false

    private var overlayWindow: ScreenshotOverlayWindow?
    private var canvasView: ScreenshotCanvasView?
    private var toolbarPanel: ScreenshotToolbarPanel?
    private var toolbarRootView: NSView?
    private var toolbarGlassView: NSView?
    private var toolbarHostingView: FirstMouseHostingView<ScreenshotToolbarView>?
    private var toolbarState = ScreenshotToolbarState()
    private var localKeyMonitor: Any?
    private var currentScreen: NSScreen?

    func beginCapture(mode: ScreenshotEntryMode = .full) {
        if isActive {
            cancel()
        }

        if !ScreenCaptureService.shared.hasScreenCapturePermission() {
            _ = ScreenCaptureService.shared.requestScreenCapturePermission()
            onToast?("请先在「系统设置 → 录屏与系统录音」勾选「SnapFlow」")
            ScreenCaptureService.shared.openScreenCaptureSettings()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let snapshot = try await ScreenCaptureService.shared.captureActiveScreen()
                self.presentOverlay(snapshot: snapshot, mode: mode)
            } catch {
                self.onToast?(error.localizedDescription)
            }
        }
    }

    func cancel() {
        teardown()
    }

    private func presentOverlay(snapshot: CapturedScreenSnapshot, mode: ScreenshotEntryMode) {
        teardown()

        currentScreen = snapshot.screen
        toolbarState = ScreenshotToolbarState()

        let win = ScreenshotOverlayWindow(screen: snapshot.screen)
        let canvas = ScreenshotCanvasView(snapshot: snapshot, toolbarState: toolbarState, entryMode: mode)
        canvas.frame = NSRect(origin: .zero, size: snapshot.screen.frame.size)
        win.contentView = canvas

        canvas.onSelectionChanged = { [weak self] rect in
            guard let self else { return }
            if let rect, self.toolbarPanel?.isVisible == true {
                self.positionToolbar(for: rect)
            }
        }
        canvas.onSelectionFinalized = { [weak self] rect in
            self?.showToolbar(for: rect)
        }
        canvas.onAnnotationsChanged = { [weak self] canUndo, canRedo in
            self?.toolbarState.canUndo = canUndo
            self?.toolbarState.canRedo = canRedo
        }
        canvas.onQuickCompleteSelection = { [weak self] rect in
            guard let self else { return }
            switch mode {
            case .quickOCR:
                self.performOCR(autoTranslate: false)
            case .quickTranslate:
                self.performOCR(autoTranslate: true)
            case .directScroll:
                self.beginScrollCapture(fromLocalRect: rect)
            case .full:
                self.showToolbar(for: rect)
            }
        }
        canvas.onCopyColor = { [weak self] colorStr in
            self?.teardown()
            self?.onToast?("已复制颜色 \(colorStr) ✓")
        }
        canvas.onDoubleClickCopy = { [weak self] in
            self?.performCopyAndFinish()
        }
        canvas.onCancel = { [weak self] in
            self?.teardown()
        }

        self.overlayWindow = win
        self.canvasView = canvas
        self.isActive = true
        onActiveStateChanged?(true)

        // Pre-paint the full-screen frozen bitmap before ordering front, with all animations disabled,
        // so the screen stays 100% rock-steady with zero zoom/bounce/flash!
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        win.setFrame(snapshot.screen.frame, display: true)
        canvas.displayIfNeeded()
        win.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        win.makeKey()
        win.makeFirstResponder(canvas)
        NSAnimationContext.endGrouping()
        CATransaction.commit()
        installKeyMonitor()
    }

    private func showToolbar(for localRect: NSRect) {
        if toolbarPanel == nil {
            let initialSize = NSSize(width: 556, height: 114)
            let inset = LiquidGlassWindowHelper.shadowHaloInset
            let panel = ScreenshotToolbarPanel(
                contentRect: NSRect(x: 0, y: 0, width: initialSize.width + inset * 2, height: initialSize.height + inset * 2)
            )

            let useNativeGlass: Bool
            if #available(macOS 26.0, *) {
                useNativeGlass = true
            } else {
                useNativeGlass = false
            }

            let view = ScreenshotToolbarView(
                state: toolbarState,
                usesNativeGlassContainer: useNativeGlass,
                onSelectTool: { [weak self] tool in
                    guard let self else { return }
                    self.canvasView?.commitActiveTextFieldIfNeeded()
                    self.toolbarState.activeTool = tool
                    if let sel = self.canvasView?.selectionRect {
                        DispatchQueue.main.async { [weak self] in
                            self?.positionToolbar(for: sel)
                        }
                    }
                },
                onStyleChanged: { [weak self] in
                    self?.canvasView?.refreshActiveTextEditorStyle()
                },
                onUndo: { [weak self] in self?.canvasView?.undo() },
                onRedo: { [weak self] in self?.canvasView?.redo() },
                onScrollCapture: { [weak self] in
                    if let sel = self?.canvasView?.selectionRect {
                        self?.beginScrollCapture(fromLocalRect: sel)
                    }
                },
                onPin: { [weak self] in self?.performPin() },
                onOCR: { [weak self] in self?.performOCR(autoTranslate: false) },
                onTranslate: { [weak self] in self?.performOCR(autoTranslate: true) },
                onUpscaleHD: { [weak self] in self?.performUpscale() },
                onToggleRoundedShadow: { [weak self] in
                    guard let self else { return }
                    self.toolbarState.roundedShadowEnabled.toggle()
                    AppSettings.shared.screenshotRoundedShadow = self.toolbarState.roundedShadowEnabled
                },
                onSavePNG: { [weak self] in self?.performSave(asPDF: false) },
                onSavePDF: { [weak self] in self?.performSave(asPDF: true) },
                onCancel: { [weak self] in self?.teardown() },
                onConfirmCopy: { [weak self] in self?.performCopyAndFinish() }
            )

            let hosting = FirstMouseHostingView(rootView: view)
            let attached = LiquidGlassWindowHelper.attach(
                hostingView: hosting,
                to: panel,
                contentSize: initialSize,
                cornerRadius: 18
            )
            self.toolbarPanel = panel
            self.toolbarHostingView = hosting
            self.toolbarRootView = attached.rootView
            self.toolbarGlassView = attached.glassView
        }

        positionToolbar(for: localRect)
        toolbarPanel?.orderFrontRegardless()
    }

    private func positionToolbar(for localRect: NSRect) {
        guard let panel = toolbarPanel,
              let hosting = toolbarHostingView,
              let rootView = toolbarRootView,
              let screen = currentScreen else { return }

        hosting.invalidateIntrinsicContentSize()
        hosting.layoutSubtreeIfNeeded()
        let fit = hosting.fittingSize
        let width = max(536, ceil(fit.width))
        let height = max(96, ceil(fit.height))

        let sOrigin = screen.frame.origin
        let globalSel = NSRect(
            x: sOrigin.x + localRect.origin.x,
            y: sOrigin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )

        let bounds = screen.frame.insetBy(dx: 10, dy: 10)
        var x = globalSel.maxX - width
        x = max(bounds.minX, min(bounds.maxX - width, x))

        var y = globalSel.minY - height - 10
        if y < bounds.minY {
            y = globalSel.maxY + 10
        }
        if y + height > bounds.maxY {
            y = bounds.minY + 12
        }

        let visualFrame = NSRect(x: x, y: y, width: width, height: height)
        LiquidGlassWindowHelper.layout(
            panel: panel,
            rootView: rootView,
            glassView: toolbarGlassView,
            hostingView: hosting,
            visualFrame: visualFrame
        )
    }

    // MARK: - Actions

    private func performCopyAndFinish() {
        guard let result = canvasView?.renderCroppedImage(applyRoundedShadow: toolbarState.roundedShadowEnabled) else {
            teardown()
            return
        }
        teardown()
        ScreenCaptureService.shared.copyToPasteboard(result.cgImage, pointSize: result.pointSize)
        ClipboardHistoryStore.shared.checkPasteboard()
        onToast?("截图已复制到剪贴板 ✓")
    }

    private func performPin() {
        guard let canvas = canvasView,
              let sel = canvas.selectionRect,
              let screen = currentScreen,
              let result = canvas.renderCroppedImage(applyRoundedShadow: false) else {
            teardown()
            return
        }
        let globalRect = NSRect(
            x: screen.frame.origin.x + sel.origin.x,
            y: screen.frame.origin.y + sel.origin.y,
            width: sel.width,
            height: sel.height
        )
        let nsImage = NSImage(cgImage: result.cgImage, size: result.pointSize)
        teardown()
        onRequestPin?(nsImage, globalRect)
    }

    private func performOCR(autoTranslate: Bool) {
        guard let canvas = canvasView,
              let sel = canvas.selectionRect,
              let screen = currentScreen,
              let result = canvas.renderCroppedImage(applyRoundedShadow: false) else {
            teardown()
            return
        }
        let anchor = NSPoint(
            x: screen.frame.origin.x + sel.midX,
            y: screen.frame.origin.y + sel.midY
        )
        teardown()
        onRequestOCR?(result.cgImage, anchor, autoTranslate)
    }

    private func performUpscale() {
        guard let result = canvasView?.renderCroppedImage(applyRoundedShadow: false) else {
            teardown()
            return
        }
        teardown()
        onRequestUpscale?(result.cgImage, result.pointSize)
    }

    private func performSave(asPDF: Bool) {
        let forcePanel = NSEvent.modifierFlags.contains(.option)
        guard let result = canvasView?.renderCroppedImage(applyRoundedShadow: toolbarState.roundedShadowEnabled) else {
            teardown()
            return
        }
        teardown()
        if let url = ScreenCaptureService.shared.saveImage(
            result.cgImage,
            pointSize: result.pointSize,
            defaultAsPDF: asPDF,
            filePrefix: "SnapFlow截图",
            forceSavePanel: forcePanel
        ) {
            let folderName = url.deletingLastPathComponent().lastPathComponent
            onToast?("已保存到「\(folderName)」/\(url.lastPathComponent) ✓")
        }
    }

    private func beginScrollCapture(fromLocalRect localRect: NSRect) {
        guard let screen = currentScreen else {
            teardown()
            return
        }
        let globalRect = NSRect(
            x: screen.frame.origin.x + localRect.origin.x,
            y: screen.frame.origin.y + localRect.origin.y,
            width: localRect.width,
            height: localRect.height
        )
        teardown()
        onRequestScrollCapture?(screen, globalRect)
    }

    // MARK: - Keyboard Shortcuts Inside Overlay

    private func installKeyMonitor() {
        removeKeyMonitor()
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isActive else { return event }

            // If user is typing inside inline text box, let NSTextField / IME handle all keys cleanly
            if self.canvasView?.hasActiveTextEditor == true || self.overlayWindow?.firstResponder is NSTextView {
                return event
            }

            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let keyCode = event.keyCode

            if keyCode == UInt16(kVK_Escape) {
                self.teardown()
                return nil
            }

            if keyCode == UInt16(kVK_Return) || keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                if self.canvasView?.selectionRect != nil {
                    self.performCopyAndFinish()
                }
                return nil
            }

            if (keyCode == UInt16(kVK_Delete) || keyCode == UInt16(kVK_ForwardDelete)) && mods.isEmpty {
                if self.canvasView?.deleteSelectedAnnotation() == true {
                    return nil
                }
            }

            // Undo / Redo / Save
            if mods == [.command] && keyCode == UInt16(kVK_ANSI_Z) {
                self.canvasView?.undo()
                return nil
            }
            if mods == [.command, .shift] && keyCode == UInt16(kVK_ANSI_Z) {
                self.canvasView?.redo()
                return nil
            }
            if mods == [.command] && keyCode == UInt16(kVK_ANSI_S) {
                if self.canvasView?.selectionRect != nil {
                    self.performSave(asPDF: false)
                }
                return nil
            }

            guard mods.isEmpty else { return event }

            // Before selection finalized: Color Picker + Fullscreen + Previous area
            if self.canvasView?.selectionRect == nil {
                switch keyCode {
                case UInt16(kVK_ANSI_H):
                    _ = self.canvasView?.copyHoveredPixelColor(asHex: true)
                    return nil
                case UInt16(kVK_ANSI_R):
                    _ = self.canvasView?.copyHoveredPixelColor(asHex: false)
                    return nil
                case UInt16(kVK_ANSI_F):
                    self.canvasView?.selectFullScreen()
                    return nil
                case UInt16(kVK_ANSI_D):
                    if let last = AppSettings.shared.lastScreenshotRect, let screen = self.currentScreen {
                        let local = NSRect(
                            x: last.origin.x - screen.frame.origin.x,
                            y: last.origin.y - screen.frame.origin.y,
                            width: last.width,
                            height: last.height
                        )
                        self.canvasView?.selectRect(local)
                    }
                    return nil
                default:
                    return event
                }
            }

            // Selection finalized: quick tool & action keys
            switch keyCode {
            case UInt16(kVK_ANSI_1): self.toggleTool(.rectangle); return nil
            case UInt16(kVK_ANSI_2): self.toggleTool(.ellipse); return nil
            case UInt16(kVK_ANSI_3): self.toggleTool(.line); return nil
            case UInt16(kVK_ANSI_4): self.toggleTool(.arrow); return nil
            case UInt16(kVK_ANSI_5): self.toggleTool(.pen); return nil
            case UInt16(kVK_ANSI_6): self.toggleTool(.mosaic); return nil
            case UInt16(kVK_ANSI_7): self.toggleTool(.text); return nil
            case UInt16(kVK_ANSI_8): self.toggleTool(.step); return nil
            case UInt16(kVK_ANSI_9): self.toggleTool(.highlight); return nil
            case UInt16(kVK_ANSI_0): self.toggleTool(.spotlight); return nil
            case UInt16(kVK_ANSI_M): self.toggleTool(.magnifier); return nil
            case UInt16(kVK_ANSI_E): self.performUpscale(); return nil
            case UInt16(kVK_ANSI_P): self.performPin(); return nil
            case UInt16(kVK_ANSI_O): self.performOCR(autoTranslate: false); return nil
            case UInt16(kVK_ANSI_T): self.performOCR(autoTranslate: true); return nil
            case UInt16(kVK_ANSI_S):
                if let sel = self.canvasView?.selectionRect {
                    self.beginScrollCapture(fromLocalRect: sel)
                }
                return nil
            default:
                return event
            }
        }
    }

    private func toggleTool(_ tool: AnnotationTool) {
        toolbarState.activeTool = (toolbarState.activeTool == tool) ? .none : tool
        if let sel = canvasView?.selectionRect {
            DispatchQueue.main.async { [weak self] in
                self?.positionToolbar(for: sel)
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    private func teardown() {
        removeKeyMonitor()
        toolbarPanel?.orderOut(nil)
        toolbarPanel = nil
        toolbarRootView = nil
        toolbarGlassView = nil
        toolbarHostingView = nil
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
        canvasView = nil
        currentScreen = nil
        NSCursor.arrow.set()
        if isActive {
            isActive = false
            onActiveStateChanged?(false)
        }
    }
}
