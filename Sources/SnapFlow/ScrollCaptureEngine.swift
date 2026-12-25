import AppKit
import Carbon
import CoreGraphics
@preconcurrency import ScreenCaptureKit
import SwiftUI

// MARK: - Pure Swift Scrolling Screenshot Stitcher (Zero External Dependencies)

struct GrayscaleFrame {
    let cgImage: CGImage
    let width: Int
    let height: Int
    let luma: [UInt8] // row-major, top-left origin, width * height bytes

    init?(cgImage: CGImage) {
        let w = cgImage.width
        let h = cgImage.height
        guard w >= 16, h >= 24 else { return nil }

        var buffer = [UInt8](repeating: 0, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        let ok: Bool = buffer.withUnsafeMutableBytes { rawPtr in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .none
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }

        self.cgImage = cgImage
        self.width = w
        self.height = h
        self.luma = buffer
    }
}

enum ScrollAppendOutcome: Equatable {
    case firstFrame
    case stitched(deltaY: Int, totalHeight: Int)
    case unchanged
    case mismatch
    case limitReached
}

final class ScrollStitcher {
    struct CommittedSlice {
        let image: CGImage
        let deltaY: Int
    }

    let maxTotalPixelHeight: Int

    private(set) var frameWidth: Int = 0
    private(set) var frameHeight: Int = 0
    private(set) var firstFrame: GrayscaleFrame?
    private(set) var lastFrame: GrayscaleFrame?
    private(set) var slices: [CommittedSlice] = []

    // Auto-detected static margins (in pixels)
    private(set) var leftMargin: Int = 0
    private(set) var rightMargin: Int = 0
    private(set) var topHeaderHeight: Int = 0
    private(set) var bottomFooterHeight: Int = 0
    private var headerObservedCount: Int = 0
    private var movingFramesSeen: Int = 0

    var totalPixelHeight: Int {
        guard frameHeight > 0 else { return 0 }
        return frameHeight + slices.reduce(0) { $0 + $1.deltaY }
    }

    var matchedSliceCount: Int {
        slices.count
    }

    init(maxTotalPixelHeight: Int = 32_000) {
        self.maxTotalPixelHeight = maxTotalPixelHeight
    }

    func reset() {
        frameWidth = 0
        frameHeight = 0
        firstFrame = nil
        lastFrame = nil
        slices.removeAll()
        leftMargin = 0
        rightMargin = 0
        topHeaderHeight = 0
        bottomFooterHeight = 0
        headerObservedCount = 0
        movingFramesSeen = 0
    }

    @discardableResult
    func appendFrame(_ cgImage: CGImage) -> ScrollAppendOutcome {
        guard let curr = GrayscaleFrame(cgImage: cgImage) else {
            return .mismatch
        }

        if firstFrame == nil {
            firstFrame = curr
            lastFrame = curr
            frameWidth = curr.width
            frameHeight = curr.height
            // Conservative initial scrollbar safety margins before calibration
            leftMargin = min(12, curr.width / 20)
            rightMargin = min(28, curr.width / 10)
            return .firstFrame
        }

        guard let prev = lastFrame,
              let base = firstFrame,
              curr.width == frameWidth,
              curr.height == frameHeight else {
            return .mismatch
        }

        if totalPixelHeight >= maxTotalPixelHeight {
            return .limitReached
        }

        // Fast check: did the screen actually move?
        if isFrameVirtuallyIdentical(prev, curr) {
            return .unchanged
        }

        // Phase 1: Refine static left/right/top/bottom margins across first few moving frames
        if movingFramesSeen < 4 {
            calibrateStaticMargins(base: base, curr: curr)
        }

        // Phase 2: Find vertical pixel displacement deltaY > 0 inside the scrollable region
        guard let deltaY = findScrollDelta(prev: prev, curr: curr) else {
            return .mismatch
        }

        guard deltaY > 0 else {
            return .unchanged
        }

        movingFramesSeen += 1
        slices.append(CommittedSlice(image: curr.cgImage, deltaY: deltaY))
        lastFrame = curr
        return .stitched(deltaY: deltaY, totalHeight: totalPixelHeight)
    }

    /// Builds the final crisp full-resolution stitched CGImage (preserving sticky header once at top and sticky footer once at bottom).
    func buildStitchedImage() -> CGImage? {
        guard let base = firstFrame else { return nil }
        if slices.isEmpty {
            return base.cgImage
        }

        let w = frameWidth
        let h = frameHeight
        let footerH = min(bottomFooterHeight, h / 3)
        let bodyH = max(1, h - footerH)
        let totalH = h + slices.reduce(0) { $0 + $1.deltaY }

        let cs = base.cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: totalH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return base.cgImage
        }

        ctx.interpolationQuality = .none
        var cursorFromTop = 0

        // 1. Draw frame 0 from top down to bottomFooterH (includes sticky header once!)
        if let firstBody = base.cgImage.cropping(to: CGRect(x: 0, y: 0, width: w, height: bodyH)) {
            let destY = totalH - (cursorFromTop + bodyH)
            ctx.draw(firstBody, in: CGRect(x: 0, y: destY, width: w, height: bodyH))
            cursorFromTop += bodyH
        }

        // 2. Append each slice's newly revealed bottom strip (right above bottomFooterH)
        for slice in slices {
            let dy = min(slice.deltaY, bodyH)
            let cropTop = bodyH - dy
            if let strip = slice.image.cropping(to: CGRect(x: 0, y: cropTop, width: w, height: dy)) {
                let destY = totalH - (cursorFromTop + dy)
                ctx.draw(strip, in: CGRect(x: 0, y: destY, width: w, height: dy))
                cursorFromTop += dy
            }
        }

        // 3. Append sticky bottom footer once at the very bottom (from the final frame)
        if footerH > 0, let finalImg = lastFrame?.cgImage ?? slices.last?.image {
            if let footer = finalImg.cropping(to: CGRect(x: 0, y: h - footerH, width: w, height: footerH)) {
                ctx.draw(footer, in: CGRect(x: 0, y: 0, width: w, height: footerH))
            }
        }

        return ctx.makeImage()
    }

    /// Generates a downscaled preview NSImage for the live sidebar without heavy memory overhead.
    func buildPreviewImage(maxWidth: CGFloat = 180) -> NSImage? {
        guard let cg = buildStitchedImage() else { return nil }
        let ratio = min(1.0, maxWidth / CGFloat(cg.width))
        let outW = max(20, Int((CGFloat(cg.width) * ratio).rounded()))
        let outH = max(20, Int((CGFloat(cg.height) * ratio).rounded()))
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let small = ctx.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: outW, height: outH))
    }

    // MARK: - Internal Calibration & Matching

    private var matchRangeX: Range<Int> {
        let lo = min(max(0, leftMargin), frameWidth / 3)
        let hi = max(lo + 16, frameWidth - min(max(0, rightMargin), frameWidth / 3))
        return lo..<min(frameWidth, hi)
    }

    private func isFrameVirtuallyIdentical(_ a: GrayscaleFrame, _ b: GrayscaleFrame) -> Bool {
        let xRange = matchRangeX
        let yStart = min(topHeaderHeight, frameHeight / 3)
        let yEnd = max(yStart + 16, frameHeight - min(bottomFooterHeight, frameHeight / 3))

        var samples = 0
        var diffSum = 0
        var nearExact = 0

        let stepY = max(2, (yEnd - yStart) / 60)
        let stepX = max(2, xRange.count / 60)

        var y = yStart
        while y < yEnd {
            let rowOff = y * frameWidth
            var x = xRange.lowerBound
            while x < xRange.upperBound {
                let d = abs(Int(a.luma[rowOff + x]) - Int(b.luma[rowOff + x]))
                diffSum += d
                if d <= 4 { nearExact += 1 }
                samples += 1
                x += stepX
            }
            y += stepY
        }

        guard samples > 0 else { return true }
        let mad = Double(diffSum) / Double(samples)
        let exactRatio = Double(nearExact) / Double(samples)
        return mad < 1.3 && exactRatio > 0.985
    }

    private func calibrateStaticMargins(base: GrayscaleFrame, curr: GrayscaleFrame) {
        let w = frameWidth
        let h = frameHeight

        // 1. Detect unchanged left/right columns (scrollbars, fixed borders)
        let maxSide = w / 4
        var staticLeft = 0
        while staticLeft < maxSide && columnsMatch(base, curr, x: staticLeft, tolerance: 5) {
            staticLeft += 1
        }
        var staticRight = 0
        while staticRight < maxSide && columnsMatch(base, curr, x: w - 1 - staticRight, tolerance: 5) {
            staticRight += 1
        }

        let extraRightScrollbarPad = min(24, w / 12)
        let extraLeftPad = min(10, w / 24)
        let candidateLeft = min(w / 3, staticLeft + extraLeftPad)
        let candidateRight = min(w / 3, staticRight + extraRightScrollbarPad)

        if headerObservedCount == 0 {
            leftMargin = candidateLeft
            rightMargin = candidateRight
        } else {
            leftMargin = min(leftMargin, candidateLeft)
            rightMargin = min(rightMargin, candidateRight)
        }

        let xRange = matchRangeX

        // 2. Detect unchanged sticky top header rows (monotonic min across moving frames)
        // Row `topUnchanged` is the first row that actually changed between base & curr,
        // so `topUnchanged` never leaves stationary header padding inside the matching zone.
        let maxTop = (h * 35) / 100
        var topUnchanged = 0
        while topUnchanged < maxTop && rowsMatch(base, curr, yA: topUnchanged, yB: topUnchanged, xRange: xRange, tolerance: 6) {
            topUnchanged += 1
        }

        // 3. Detect unchanged sticky bottom footer rows (monotonic min across moving frames)
        let maxBot = (h * 30) / 100
        var botUnchanged = 0
        while botUnchanged < maxBot && rowsMatch(base, curr, yA: h - 1 - botUnchanged, yB: h - 1 - botUnchanged, xRange: xRange, tolerance: 6) {
            botUnchanged += 1
        }

        if headerObservedCount == 0 {
            topHeaderHeight = topUnchanged
            bottomFooterHeight = botUnchanged
        } else {
            topHeaderHeight = min(topHeaderHeight, topUnchanged)
            bottomFooterHeight = min(bottomFooterHeight, botUnchanged)
        }
        headerObservedCount += 1
    }

    private func columnsMatch(_ a: GrayscaleFrame, _ b: GrayscaleFrame, x: Int, tolerance: Int) -> Bool {
        let h = frameHeight
        var mismatches = 0
        var samples = 0
        let stepY = max(1, h / 120)
        var y = 0
        while y < h {
            let idx = y * frameWidth + x
            if abs(Int(a.luma[idx]) - Int(b.luma[idx])) > tolerance {
                mismatches += 1
            }
            samples += 1
            y += stepY
        }
        return samples > 0 && Double(mismatches) / Double(samples) <= 0.02
    }

    private func rowsMatch(_ a: GrayscaleFrame, _ b: GrayscaleFrame, yA: Int, yB: Int, xRange: Range<Int>, tolerance: Int) -> Bool {
        let rowA = yA * frameWidth
        let rowB = yB * frameWidth
        let stepX = max(1, xRange.count / 180)
        var mismatches = 0
        var samples = 0
        var x = xRange.lowerBound
        while x < xRange.upperBound {
            if abs(Int(a.luma[rowA + x]) - Int(b.luma[rowB + x])) > tolerance {
                mismatches += 1
            }
            samples += 1
            x += stepX
        }
        return samples > 0 && Double(mismatches) / Double(samples) <= 0.02
    }

    private func isFlatSolidRow(_ frame: GrayscaleFrame, y: Int, xRange: Range<Int>) -> Bool {
        let rowOff = y * frameWidth
        guard xRange.count >= 4 else { return true }
        let stepX = max(1, xRange.count / 96)
        let firstVal = Int(frame.luma[rowOff + xRange.lowerBound])
        var x = xRange.lowerBound + stepX
        while x < xRange.upperBound {
            if abs(Int(frame.luma[rowOff + x]) - firstVal) > 8 {
                return false
            }
            x += stepX
        }
        return true
    }

    private func stripDetailScore(_ frame: GrayscaleFrame, yStart: Int, stripH: Int, xRange: Range<Int>) -> Int {
        var energy = 0
        let stepX = max(2, xRange.count / 96)
        for dy in 0..<stripH {
            let rowOff = (yStart + dy) * frameWidth
            let nextOff = (yStart + dy + 1) * frameWidth
            var x = xRange.lowerBound
            while x + stepX < xRange.upperBound {
                let c = Int(frame.luma[rowOff + x])
                let r = Int(frame.luma[rowOff + x + stepX])
                energy += abs(c - r)
                if dy + 1 < stripH {
                    let d = Int(frame.luma[nextOff + x])
                    energy += abs(c - d)
                }
                x += stepX
            }
        }
        return energy
    }

    private func stripMAD(_ a: GrayscaleFrame, yA: Int, _ b: GrayscaleFrame, yB: Int, stripH: Int, xRange: Range<Int>, stepX: Int, stepY: Int) -> Double {
        var diffSum = 0
        var count = 0
        var dy = 0
        while dy < stripH {
            let offA = (yA + dy) * frameWidth
            let offB = (yB + dy) * frameWidth
            var x = xRange.lowerBound
            while x < xRange.upperBound {
                diffSum += abs(Int(a.luma[offA + x]) - Int(b.luma[offB + x]))
                count += 1
                x += stepX
            }
            dy += stepY
        }
        return count > 0 ? Double(diffSum) / Double(count) : 999.0
    }

    private func verifyFullOverlap(prev: GrayscaleFrame, curr: GrayscaleFrame, deltaY: Int, scrollTop: Int, scrollBottom: Int, xRange: Range<Int>) -> (mad: Double, matchRatio: Double) {
        let overlapH = (scrollBottom - scrollTop) - deltaY
        guard overlapH >= 12 else { return (999.0, 0.0) }

        let checkH = min(overlapH, 160)
        let stepY = max(1, checkH / 40)
        let stepX = max(1, xRange.count / 120)

        var diffSum = 0
        var goodPixels = 0
        var count = 0

        var dy = 0
        while dy < checkH {
            let currRow = (scrollTop + dy) * frameWidth
            let prevRow = (scrollTop + deltaY + dy) * frameWidth
            var x = xRange.lowerBound
            while x < xRange.upperBound {
                let d = abs(Int(prev.luma[prevRow + x]) - Int(curr.luma[currRow + x]))
                diffSum += d
                if d <= 16 { goodPixels += 1 }
                count += 1
                x += stepX
            }
            dy += stepY
        }

        guard count > 0 else { return (999.0, 0.0) }
        return (Double(diffSum) / Double(count), Double(goodPixels) / Double(count))
    }

    private func findScrollDelta(prev: GrayscaleFrame, curr: GrayscaleFrame) -> Int? {
        let xRange = matchRangeX
        let scrollTop = min(topHeaderHeight, frameHeight / 3)
        let scrollBottom = max(scrollTop + 32, frameHeight - min(bottomFooterHeight, frameHeight / 3))
        let scrollH = scrollBottom - scrollTop
        guard scrollH >= 32, xRange.count >= 16 else { return nil }

        let stripH = min(20, max(8, scrollH / 10))
        let searchLimitY = scrollTop + max(4, (scrollH * 45) / 100)

        // 1. Find high-detail anchor strips in the upper half of `curr`'s scrollable zone
        var candidates: [(y: Int, energy: Int)] = []
        var y = scrollTop + 2
        while y + stripH <= min(scrollBottom - 8, searchLimitY) {
            let e = stripDetailScore(curr, yStart: y, stripH: stripH, xRange: xRange)
            if e > 0 {
                candidates.append((y, e))
            }
            y += max(3, stripH / 3)
        }
        candidates.sort { $0.energy > $1.energy }
        let topAnchors = Array(candidates.prefix(3))
        guard !topAnchors.isEmpty else { return nil }

        let coarseStepX = max(3, xRange.count / 64)
        let coarseStepY = max(1, stripH / 6)

        var bestDelta: Int?
        var bestScore: Double = .greatestFiniteMagnitude

        // 2. For each strong anchor strip in `curr`, locate its exact original Y in `prev`
        for anchor in topAnchors {
            let maxPrevY = scrollBottom - stripH
            guard anchor.y + 1 <= maxPrevY else { continue }

            // Coarse sweep across all possible downward scroll offsets
            var topMatches: [(prevY: Int, mad: Double)] = []
            for prevY in (anchor.y + 1)...maxPrevY {
                let mad = stripMAD(
                    prev, yA: prevY,
                    curr, yB: anchor.y,
                    stripH: stripH,
                    xRange: xRange,
                    stepX: coarseStepX,
                    stepY: coarseStepY
                )
                if mad < 14.0 {
                    if topMatches.count < 5 {
                        topMatches.append((prevY, mad))
                        topMatches.sort { $0.mad < $1.mad }
                    } else if mad < topMatches[4].mad {
                        topMatches[4] = (prevY, mad)
                        topMatches.sort { $0.mad < $1.mad }
                    }
                }
            }

            // Fine full-overlap verification on the top coarse candidates
            for match in topMatches {
                let deltaY = match.prevY - anchor.y
                let ver = verifyFullOverlap(
                    prev: prev,
                    curr: curr,
                    deltaY: deltaY,
                    scrollTop: scrollTop,
                    scrollBottom: scrollBottom,
                    xRange: xRange
                )
                if ver.mad <= 7.5 && ver.matchRatio >= 0.88 {
                    if ver.mad < bestScore {
                        bestScore = ver.mad
                        bestDelta = deltaY
                    }
                }
            }
        }

        return bestDelta
    }
}

// MARK: - Live Scrolling Capture Border & Liquid Glass Control Bar

final class ScrollFrameHighlightWindow: NSWindow {
    init(rect: NSRect) {
        let padded = rect.insetBy(dx: -4, dy: -4)
        super.init(
            contentRect: padded,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.animationBehavior = .none
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.ignoresMouseEvents = true // Critical: scrolls & clicks fall straight through to the app underneath!

        let borderView = ScrollBorderDrawingView(frame: NSRect(origin: .zero, size: padded.size))
        self.contentView = borderView
    }
}

private final class ScrollBorderDrawingView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let insetRect = bounds.insetBy(dx: 2, dy: 2)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 4, yRadius: 4)
        NSColor(srgbRed: 0.18, green: 0.64, blue: 1.0, alpha: 0.95).setStroke()
        path.lineWidth = 2.5
        path.stroke()
    }
}

final class ScrollControlPanel: NSPanel {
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
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 6)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ScrollCaptureState: ObservableObject {
    @Published var isAutoScrolling: Bool = false
    @Published var widthPx: Int = 0
    @Published var heightPx: Int = 0
    @Published var sliceCount: Int = 0
    @Published var statusText: String = "往下滚鼠标，或点「自动滚动」"
    @Published var previewImage: NSImage? = nil
}

private struct ScrollHoverActionButton: View {
    let symbol: String
    let label: String
    let helpText: String
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .medium))
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .foregroundStyle(Color.primary.opacity(isHovered ? 1.0 : 0.88))
            .padding(.horizontal, 8.5)
            .padding(.vertical, 5.5)
            .background(isHovered ? Color.primary.opacity(0.11) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(isHovered ? Color.primary.opacity(0.12) : Color.clear, lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct ScrollCancelCircleButton: View {
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isHovered ? Color.red : Color.primary.opacity(0.75))
                .frame(width: 28, height: 28)
                .background(isHovered ? Color.red.opacity(0.15) : Color.primary.opacity(0.07))
                .clipShape(Circle())
                .scaleEffect(isHovered ? 1.05 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("取消长截图（Esc）")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct ScrollCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct ScrollPrimaryCopyButton: View {
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                Text("复制")
                    .font(.system(size: 12, weight: .semibold))
                Text("↩")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.82))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.white.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(height: 30)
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
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(Capsule())
        }
        .buttonStyle(ScrollCapsuleButtonStyle())
        .help("结束并复制长截图（Enter）")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

private struct ScrollPrimaryOCRButton: View {
    let action: () -> Void
    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: "text.viewfinder")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("识字")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(height: 30)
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
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color(red: 0.08, green: 0.44, blue: 0.90).opacity(isHovered ? 0.36 : 0.18), radius: isHovered ? 5 : 2.5, y: 1.5)
            .scaleEffect(isHovered ? 1.03 : 1.0)
            .contentShape(Capsule())
        }
        .buttonStyle(ScrollCapsuleButtonStyle())
        .help("离线提取长截图里的文字")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
    }
}

struct ScrollControlBarView: View {
    @ObservedObject var state: ScrollCaptureState
    let usesNativeGlassContainer: Bool
    let onToggleAutoScroll: () -> Void
    let onCopyDone: () -> Void
    let onPinDone: () -> Void
    let onOCRDone: () -> Void
    let onSaveDone: () -> Void
    let onCancel: () -> Void

    private let cornerRadius: CGFloat = 18

    var body: some View {
        let content = HStack(spacing: 6) {
            Circle()
                .fill(state.isAutoScrolling ? Color.green : Color(red: 0.20, green: 0.62, blue: 1.0))
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("\(state.widthPx) × \(state.heightPx) px")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                Text(state.statusText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minWidth: 142, alignment: .leading)

            Button(action: onToggleAutoScroll) {
                HStack(spacing: 4) {
                    Image(systemName: state.isAutoScrolling ? "stop.fill" : "arrow.down.circle.fill")
                        .font(.system(size: 11.5))
                    Text(state.isAutoScrolling ? "停止滚动" : "自动滚动")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(state.isAutoScrolling ? Color.orange : Color.accentColor)
                .clipShape(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(state.isAutoScrolling ? "停止自动滚动" : "自动向下滚动拼接长图")

            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(width: 0.75, height: 20)
                .padding(.horizontal, 2)

            ScrollHoverActionButton(symbol: "pin", label: "贴桌面", helpText: "把长截图钉在桌面最上层", action: onPinDone)
            ScrollHoverActionButton(symbol: "square.and.arrow.down", label: "保存", helpText: "保存长截图 PNG 到默认文件夹", action: onSaveDone)

            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(width: 0.75, height: 20)
                .padding(.horizontal, 2)

            ScrollCancelCircleButton(action: onCancel)
            ScrollPrimaryCopyButton(action: onCopyDone)
            ScrollPrimaryOCRButton(action: onOCRDone)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.46), Color.white.opacity(0.10), Color.white.opacity(0.24)],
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
}

struct ScrollLivePreviewStripView: View {
    @ObservedObject var state: ScrollCaptureState
    let usesNativeGlassContainer: Bool
    private let cornerRadius: CGFloat = 14

    var body: some View {
        let content = VStack(spacing: 4) {
            Text("实时拼图预览")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            if let img = state.previewImage {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(spacing: 0) {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.medium)
                                .aspectRatio(contentMode: .fit)
                                .frame(maxWidth: .infinity)
                            Color.clear.frame(height: 1).id("scrollBottomAnchor")
                        }
                    }
                    .onChange(of: state.heightPx) { _, _ in
                        proxy.scrollTo("scrollBottomAnchor", anchor: .bottom)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                Spacer()
                ProgressView().controlSize(.small)
                Spacer()
            }
        }
        .padding(8)
        .frame(width: 148, height: 320)

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.30), lineWidth: 0.85)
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
}

// MARK: - Live Scroll Capture Controller

@MainActor
final class ScrollCaptureController {
    var onActiveStateChanged: ((Bool) -> Void)?
    var onToast: ((String) -> Void)?
    var onRequestPin: ((NSImage, NSRect) -> Void)?
    var onRequestOCR: ((CGImage, NSPoint) -> Void)?

    private(set) var isActive: Bool = false

    private let state = ScrollCaptureState()
    private let stitcher = ScrollStitcher()

    private var targetScreen: NSScreen?
    private var captureRect: NSRect = .zero
    private var captureScale: CGFloat = 2.0
    private var captureFilter: SCContentFilter?

    private var borderWindow: ScrollFrameHighlightWindow?
    private var controlPanel: ScrollControlPanel?
    private var previewPanel: ScrollControlPanel?

    private var globalScrollMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var captureTimer: Timer?
    private var autoScrollTimer: Timer?

    private var isCapturingFrame: Bool = false
    private var autoScrollTicks: Int = 0
    private var consecutiveUnchangedAutoTicks: Int = 0
    private var lastPreviewBuildSliceCount: Int = -1

    func start(on screen: NSScreen, appKitRect: NSRect) {
        stop()

        guard appKitRect.width >= 60, appKitRect.height >= 60 else {
            onToast?("选区太小，请框选需要滚动的内容区域")
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let (filter, scr, scale) = try await ScreenCaptureService.shared.makeScrollCaptureFilter(for: screen)
                self.captureFilter = filter
                self.targetScreen = scr
                self.captureRect = appKitRect
                self.captureScale = scale
                self.stitcher.reset()
                self.lastPreviewBuildSliceCount = -1

                self.state.isAutoScrolling = false
                self.state.sliceCount = 0
                self.state.widthPx = Int((appKitRect.width * scale).rounded())
                self.state.heightPx = Int((appKitRect.height * scale).rounded())
                self.state.statusText = "往下滚鼠标，或点「自动滚动」"
                self.state.previewImage = nil

                self.presentUI()
                self.isActive = true
                self.onActiveStateChanged?(true)

                // Capture initial frame immediately
                await self.captureAndStitchOnce()
                self.installMonitors()
            } catch {
                self.onToast?(error.localizedDescription)
            }
        }
    }

    func stop() {
        stopAutoScroll()
        captureTimer?.invalidate()
        captureTimer = nil

        if let m = globalScrollMonitor { NSEvent.removeMonitor(m); globalScrollMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }

        borderWindow?.orderOut(nil)
        borderWindow = nil
        controlPanel?.orderOut(nil)
        controlPanel = nil
        previewPanel?.orderOut(nil)
        previewPanel = nil

        captureFilter = nil
        targetScreen = nil
        isCapturingFrame = false

        if isActive {
            isActive = false
            onActiveStateChanged?(false)
        }
    }

    private func presentUI() {
        guard let screen = targetScreen else { return }

        // 1. Hollow glowing border around capture rect (click-through!)
        let border = ScrollFrameHighlightWindow(rect: captureRect)
        border.orderFrontRegardless()
        self.borderWindow = border

        let useNativeGlass: Bool
        if #available(macOS 26.0, *) { useNativeGlass = true } else { useNativeGlass = false }
        let inset = LiquidGlassWindowHelper.shadowHaloInset

        // 2. Floating Liquid Glass control bar below/above capture rect
        let ctrlSize = NSSize(width: 560, height: 48)
        let ctrlPanel = ScrollControlPanel(
            contentRect: NSRect(x: 0, y: 0, width: ctrlSize.width + inset * 2, height: ctrlSize.height + inset * 2)
        )
        let ctrlView = ScrollControlBarView(
            state: state,
            usesNativeGlassContainer: useNativeGlass,
            onToggleAutoScroll: { [weak self] in self?.toggleAutoScroll() },
            onCopyDone: { [weak self] in self?.finishCopy() },
            onPinDone: { [weak self] in self?.finishPin() },
            onOCRDone: { [weak self] in self?.finishOCR() },
            onSaveDone: { [weak self] in self?.finishSave() },
            onCancel: { [weak self] in self?.stop() }
        )
        let ctrlHosting = FirstMouseHostingView(rootView: ctrlView)
        let ctrlAttached = LiquidGlassWindowHelper.attach(
            hostingView: ctrlHosting,
            to: ctrlPanel,
            contentSize: ctrlSize,
            cornerRadius: 18
        )
        ctrlHosting.layoutSubtreeIfNeeded()
        let fit = ctrlHosting.fittingSize
        let cw = max(520, ceil(fit.width))
        let ch = max(46, ceil(fit.height))

        let visible = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        var cx = captureRect.midX - cw * 0.5
        cx = max(visible.minX, min(visible.maxX - cw, cx))
        var cy = captureRect.minY - ch - 12
        if cy < visible.minY {
            cy = captureRect.maxY + 12
        }
        if cy + ch > visible.maxY {
            cy = visible.minY + 12
        }
        LiquidGlassWindowHelper.layout(
            panel: ctrlPanel,
            rootView: ctrlAttached.rootView,
            glassView: ctrlAttached.glassView,
            hostingView: ctrlHosting,
            visualFrame: NSRect(x: cx, y: cy, width: cw, height: ch)
        )
        ctrlPanel.orderFrontRegardless()
        self.controlPanel = ctrlPanel

        // 3. Slim live stitched preview strip to the right (or left) of capture box if room exists
        let previewW: CGFloat = 148
        let previewH: CGFloat = min(340, max(200, captureRect.height))
        let spaceRight = visible.maxX - captureRect.maxX - 14
        let spaceLeft = captureRect.minX - visible.minX - 14
        if spaceRight >= previewW || spaceLeft >= previewW {
            let px = (spaceRight >= previewW) ? (captureRect.maxX + 12) : (captureRect.minX - previewW - 12)
            let py = max(visible.minY, min(visible.maxY - previewH, captureRect.maxY - previewH))

            let pPanel = ScrollControlPanel(
                contentRect: NSRect(x: 0, y: 0, width: previewW + inset * 2, height: previewH + inset * 2)
            )
            let pView = ScrollLivePreviewStripView(state: state, usesNativeGlassContainer: useNativeGlass)
            let pHosting = FirstMouseHostingView(rootView: pView)
            let pAttached = LiquidGlassWindowHelper.attach(
                hostingView: pHosting,
                to: pPanel,
                contentSize: NSSize(width: previewW, height: previewH),
                cornerRadius: 14
            )
            LiquidGlassWindowHelper.layout(
                panel: pPanel,
                rootView: pAttached.rootView,
                glassView: pAttached.glassView,
                hostingView: pHosting,
                visualFrame: NSRect(x: px, y: py, width: previewW, height: previewH)
            )
            pPanel.orderFrontRegardless()
            self.previewPanel = pPanel
        }
    }

    private func installMonitors() {
        // Periodic sampling timer while scrolling session is open (~10 fps lightweight check)
        captureTimer?.invalidate()
        captureTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.captureAndStitchOnce()
            }
        }

        // Immediate capture nudge on manual wheel scroll
        globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isActive else { return }
                await self.captureAndStitchOnce()
            }
        }

        // Esc cancels, Enter finishes & copies from anywhere
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKey(event.keyCode)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) || event.keyCode == UInt16(kVK_Return) {
                self?.handleKey(event.keyCode)
                return nil
            }
            return event
        }
    }

    private func handleKey(_ keyCode: UInt16) {
        guard isActive else { return }
        if keyCode == UInt16(kVK_Escape) {
            stop()
        } else if keyCode == UInt16(kVK_Return) || keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            finishCopy()
        }
    }

    private func toggleAutoScroll() {
        if state.isAutoScrolling {
            stopAutoScroll()
            state.statusText = "已暂停滚动（可继续手滚或点完成）"
            return
        }

        guard AXIsProcessTrusted() else {
            onToast?("自动滚动需要开启「辅助功能」权限，你也可以直接手动滚动")
            return
        }

        state.isAutoScrolling = true
        state.statusText = "自动滚动拼接中… 滚到底会自动停"
        autoScrollTicks = 0
        consecutiveUnchangedAutoTicks = 0

        // Warp cursor smoothly to the center of the capture rect so synthetic wheel events scroll the right view!
        let quartzRect = ScreenCaptureService.appKitToQuartzRect(captureRect)
        let centerQuartz = CGPoint(x: quartzRect.midX, y: quartzRect.midY)
        CGWarpMouseCursorPosition(centerQuartz)

        autoScrollTimer?.invalidate()
        autoScrollTimer = Timer.scheduledTimer(withTimeInterval: 0.045, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.fireAutoScrollTick()
            }
        }
    }

    private func stopAutoScroll() {
        autoScrollTimer?.invalidate()
        autoScrollTimer = nil
        state.isAutoScrolling = false
    }

    private func fireAutoScrollTick() {
        guard isActive, state.isAutoScrolling else { return }

        // If user moved mouse outside capture rect, stop auto scroll safely
        if !captureRect.insetBy(dx: -30, dy: -30).contains(NSEvent.mouseLocation) {
            stopAutoScroll()
            state.statusText = "鼠标移出区域，已停止自动滚动"
            return
        }

        autoScrollTicks += 1
        // Gentle ramp-up on first 8 ticks so static header/footer calibration locks cleanly
        let wheelDelta: Int32 = (autoScrollTicks <= 8) ? -18 : -42

        if let scrollEvent = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 1,
            wheel1: wheelDelta,
            wheel2: 0,
            wheel3: 0
        ) {
            scrollEvent.post(tap: .cghidEventTap)
        }
    }

    private func captureAndStitchOnce() async {
        guard isActive, !isCapturingFrame,
              let screen = targetScreen,
              let filter = captureFilter else { return }

        isCapturingFrame = true
        defer { isCapturingFrame = false }

        do {
            let cgImage = try await ScreenCaptureService.shared.captureSubRect(
                appKitRect: captureRect,
                on: screen,
                scale: captureScale,
                filter: filter
            )
            guard isActive else { return }

            let outcome = stitcher.appendFrame(cgImage)
            switch outcome {
            case .firstFrame:
                state.widthPx = stitcher.frameWidth
                state.heightPx = stitcher.totalPixelHeight
                updatePreviewIfNeeded(force: true)

            case .stitched(_, let totalH):
                consecutiveUnchangedAutoTicks = 0
                state.heightPx = totalH
                state.sliceCount = stitcher.matchedSliceCount
                state.statusText = state.isAutoScrolling
                    ? "自动拼接中（已拼 \(stitcher.matchedSliceCount + 1) 段）"
                    : "拼接顺利（已拼 \(stitcher.matchedSliceCount + 1) 段）"
                updatePreviewIfNeeded(force: false)

            case .unchanged:
                if state.isAutoScrolling {
                    consecutiveUnchangedAutoTicks += 1
                    if consecutiveUnchangedAutoTicks >= 12 {
                        stopAutoScroll()
                        state.statusText = "已滚到底部，点击「复制」完成！"
                    }
                }

            case .mismatch:
                if !state.isAutoScrolling {
                    state.statusText = "滚得稍快或画面有动画，请慢一点滚"
                }

            case .limitReached:
                stopAutoScroll()
                state.statusText = "已达到最大长图高度限制，可点完成"
            }
        } catch {
            return
        }
    }

    private func updatePreviewIfNeeded(force: Bool) {
        let count = stitcher.matchedSliceCount
        if !force && count - lastPreviewBuildSliceCount < 2 {
            return
        }
        lastPreviewBuildSliceCount = count
        state.previewImage = stitcher.buildPreviewImage(maxWidth: 160)
    }

    // MARK: - Finalize Actions

    private func buildFinalImage() -> (cgImage: CGImage, pointSize: NSSize)? {
        guard let cg = stitcher.buildStitchedImage() else { return nil }
        let scale = max(1.0, captureScale)
        return (cg, NSSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale))
    }

    private func finishCopy() {
        let built = buildFinalImage()
        stop()
        guard let built else { return }
        ScreenCaptureService.shared.copyToPasteboard(built.cgImage, pointSize: built.pointSize)
        ClipboardHistoryStore.shared.checkPasteboard()
        onToast?("长截图（\(built.cgImage.width) × \(built.cgImage.height)）已复制 ✓")
    }

    private func finishPin() {
        let built = buildFinalImage()
        let rect = captureRect
        stop()
        guard let built else { return }
        let nsImage = NSImage(cgImage: built.cgImage, size: built.pointSize)
        onRequestPin?(nsImage, rect)
    }

    private func finishOCR() {
        let built = buildFinalImage()
        let anchor = NSPoint(x: captureRect.midX, y: captureRect.midY)
        stop()
        guard let built else { return }
        onRequestOCR?(built.cgImage, anchor)
    }

    private func finishSave() {
        let forcePanel = NSEvent.modifierFlags.contains(.option)
        let built = buildFinalImage()
        stop()
        guard let built else { return }
        if let url = ScreenCaptureService.shared.saveImage(
            built.cgImage,
            pointSize: built.pointSize,
            defaultAsPDF: false,
            filePrefix: "SnapFlow长截图",
            forceSavePanel: forcePanel
        ) {
            let folderName = url.deletingLastPathComponent().lastPathComponent
            onToast?("长截图已保存到「\(folderName)」/\(url.lastPathComponent) ✓")
        }
    }
}
