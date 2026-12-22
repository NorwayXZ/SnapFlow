import AppKit
import CoreGraphics
import CoreImage
import Foundation
import PDFKit
@preconcurrency import ScreenCaptureKit

struct DetectedWindowInfo {
    let windowID: CGWindowID
    let ownerName: String
    let appKitFrame: NSRect
    let layer: Int
}

struct CapturedScreenSnapshot {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    let backingScale: CGFloat
    let cgImage: CGImage
    let nsImage: NSImage
    let windows: [DetectedWindowInfo]
}

enum ScreenCaptureError: LocalizedError {
    case permissionDenied
    case displayNotFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未开启「录屏与系统录音」权限，请在系统设置中勾选「SnapFlow」"
        case .displayNotFound:
            return "未能找到当前显示器"
        case .captureFailed(let detail):
            return "截图失败：\(detail)"
        }
    }
}

final class ScreenCaptureService {
    static let shared = ScreenCaptureService()

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private init() {}

    func hasScreenCapturePermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    func requestScreenCapturePermission() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        return CGRequestScreenCaptureAccess()
    }

    func openScreenCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Primary display height used to convert Quartz (top-left origin) <-> AppKit (bottom-left origin).
    static func primaryDisplayMaxY() -> CGFloat {
        if let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) {
            return primary.frame.height
        }
        return NSScreen.screens.first?.frame.height ?? 900
    }

    /// Convert AppKit global coordinates (bottom-left origin) to Quartz global coordinates (top-left origin).
    static func appKitToQuartzRect(_ rect: NSRect) -> CGRect {
        let primaryH = primaryDisplayMaxY()
        return CGRect(
            x: rect.origin.x,
            y: primaryH - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Convert Quartz global coordinates (top-left origin) to AppKit global coordinates (bottom-left origin).
    static func quartzToAppKitRect(_ rect: CGRect) -> NSRect {
        let primaryH = primaryDisplayMaxY()
        return NSRect(
            x: rect.origin.x,
            y: primaryH - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) } ?? CGMainDisplayID()
    }

    /// Captures the full Retina image of the screen under the mouse, plus visible window bounds for snap-to-window.
    @MainActor
    func captureActiveScreen(for targetScreen: NSScreen? = nil) async throws -> CapturedScreenSnapshot {
        guard hasScreenCapturePermission() else {
            _ = requestScreenCapturePermission()
            throw ScreenCaptureError.permissionDenied
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = targetScreen
            ?? NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first else {
            throw ScreenCaptureError.displayNotFound
        }

        let dispID = Self.displayID(for: screen)
        let screenFrame = screen.frame
        let scale = screen.backingScaleFactor

        let windows = listVisibleWindows(on: screen)

        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = shareable.displays.first(where: { $0.displayID == dispID }) ?? shareable.displays.first else {
            throw ScreenCaptureError.displayNotFound
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareable.applications.filter { $0.processID == myPID }
        let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.width = max(1, Int((screenFrame.width * scale).rounded()))
        config.height = max(1, Int((screenFrame.height * scale).rounded()))
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let nsImage = NSImage(cgImage: cgImage, size: screenFrame.size)

        return CapturedScreenSnapshot(
            screen: screen,
            displayID: dispID,
            backingScale: scale,
            cgImage: cgImage,
            nsImage: nsImage,
            windows: windows
        )
    }

    /// Reusable filter for high-frequency scrolling region capture (excludes SnapTranslate's own overlay windows).
    func makeScrollCaptureFilter(for screen: NSScreen) async throws -> (SCContentFilter, NSScreen, CGFloat) {
        guard hasScreenCapturePermission() else {
            _ = requestScreenCapturePermission()
            throw ScreenCaptureError.permissionDenied
        }
        let dispID = Self.displayID(for: screen)
        let scale = screen.backingScaleFactor
        let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = shareable.displays.first(where: { $0.displayID == dispID }) ?? shareable.displays.first else {
            throw ScreenCaptureError.displayNotFound
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let excludedApps = shareable.applications.filter { $0.processID == myPID }
        let filter = SCContentFilter(display: scDisplay, excludingApplications: excludedApps, exceptingWindows: [])
        return (filter, screen, scale)
    }

    /// Captures only a specific AppKit-global subrect on `screen` via a cached `SCContentFilter` (~10ms per frame!).
    func captureSubRect(
        appKitRect: NSRect,
        on screen: NSScreen,
        scale: CGFloat,
        filter: SCContentFilter
    ) async throws -> CGImage {
        let screenFrame = screen.frame
        // SCStreamConfiguration.sourceRect is in display-local points with TOP-LEFT origin
        let localX = max(0, appKitRect.origin.x - screenFrame.origin.x)
        let localTopY = max(0, screenFrame.maxY - appKitRect.maxY)
        let localW = min(screenFrame.width - localX, appKitRect.width)
        let localH = min(screenFrame.height - localTopY, appKitRect.height)

        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: localX, y: localTopY, width: max(2, localW), height: max(2, localH))
        config.width = max(2, Int((localW * scale).rounded()))
        config.height = max(2, Int((localH * scale).rounded()))
        config.showsCursor = false
        config.scalesToFit = true
        config.captureResolution = .best
        config.pixelFormat = kCVPixelFormatType_32BGRA

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    func listVisibleWindows(on screen: NSScreen) -> [DetectedWindowInfo] {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        let screenFrame = screen.frame
        let screenArea = max(1, screenFrame.width * screenFrame.height)

        let ignoredBundleIDs: Set<String> = [
            "com.apple.dock",
            "com.apple.controlcenter",
            "com.apple.notificationcenterui",
            "com.apple.WindowManager",
            "com.apple.SystemUIServer",
            "com.apple.screencaptureui",
            "com.apple.wallpaper.agent",
            "com.apple.Spotlight"
        ]
        let ignoredOwnerNames: Set<String> = [
            "Window Server", "Dock", "程序坞", "控制中心", "Control Center", "通知中心", "Notification Center"
        ]

        var pidBundleCache: [pid_t: String] = [:]
        var results: [DetectedWindowInfo] = []

        for info in rawList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID else { continue }
            guard let layer = info[kCGWindowLayer as String] as? Int, layer >= 0, layer <= 10 else { continue }
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 { continue }
            if let onscreen = info[kCGWindowIsOnscreen as String] as? Bool, !onscreen { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let qRect = CGRect(dictionaryRepresentation: boundsDict),
                  qRect.width >= 60, qRect.height >= 48 else {
                continue
            }

            let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
            if ignoredOwnerNames.contains(owner) { continue }

            let bundleID: String
            if let cached = pidBundleCache[pid] {
                bundleID = cached
            } else {
                let resolved = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
                pidBundleCache[pid] = resolved
                bundleID = resolved
            }
            if ignoredBundleIDs.contains(bundleID) { continue }

            // Exclude Finder's hidden full-screen desktop backdrop if ever listed
            let winName = (info[kCGWindowName as String] as? String) ?? ""
            let appKitRect = Self.quartzToAppKitRect(qRect)
            let clipped = appKitRect.intersection(screenFrame)
            guard !clipped.isNull, clipped.width >= 60, clipped.height >= 48 else { continue }

            let areaRatio = (clipped.width * clipped.height) / screenArea
            // Floating/helper layers (layer > 0) that cover most of the screen are invisible companion overlays (e.g. ChatGPT overlay)
            if layer > 0 && areaRatio >= 0.72 { continue }
            if bundleID == "com.apple.finder" && winName.isEmpty && areaRatio >= 0.90 { continue }

            let winID = (info[kCGWindowNumber as String] as? CGWindowID) ?? 0
            results.append(DetectedWindowInfo(
                windowID: winID,
                ownerName: owner,
                appKitFrame: clipped,
                layer: layer
            ))
        }
        return results
    }

    // MARK: - Image Filters & Export Helpers

    func makeMosaicImage(from cgImage: CGImage, blockScale: CGFloat = 14) -> CGImage? {
        let input = CIImage(cgImage: cgImage)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(max(4, blockScale), forKey: kCIInputScaleKey)
        guard let output = filter.outputImage else { return nil }
        return ciContext.createCGImage(output.cropped(to: input.extent), from: input.extent)
    }

    func makeBlurredImage(from cgImage: CGImage, radius: CGFloat = 16) -> CGImage? {
        let input = CIImage(cgImage: cgImage).clampedToExtent()
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(max(2, radius), forKey: kCIInputRadiusKey)
        let extent = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
        guard let output = filter.outputImage?.cropped(to: extent) else { return nil }
        return ciContext.createCGImage(output, from: extent)
    }

    /// Applies optional rounded corners + soft macOS window drop shadow for polished export.
    func applyRoundedShadow(to cgImage: CGImage, scale: CGFloat, cornerRadiusPt: CGFloat = 14, shadowPadPt: CGFloat = 20) -> CGImage? {
        let imgW = CGFloat(cgImage.width)
        let imgH = CGFloat(cgImage.height)
        let pad = (shadowPadPt * scale).rounded()
        let radius = (cornerRadiusPt * scale).rounded()
        let outW = Int(imgW + pad * 2)
        let outH = Int(imgH + pad * 2)

        guard let cs = cgImage.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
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

        ctx.interpolationQuality = .high
        let drawRect = CGRect(x: pad, y: pad, width: imgW, height: imgH)
        let roundedPath = CGPath(roundedRect: drawRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -(4 * scale)),
            blur: 14 * scale,
            color: NSColor.black.withAlphaComponent(0.32).cgColor
        )
        ctx.addPath(roundedPath)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()
        ctx.draw(cgImage, in: drawRect)
        ctx.restoreGState()

        // Subtle crisp 1px edge highlight
        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.10).cgColor)
        ctx.setLineWidth(max(1, scale * 0.5))
        ctx.strokePath()
        ctx.restoreGState()

        return ctx.makeImage()
    }

    func pngData(from cgImage: CGImage) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .png, properties: [:])
    }

    func pdfData(from image: NSImage) -> Data? {
        guard let page = PDFPage(image: image) else { return nil }
        let doc = PDFDocument()
        doc.insert(page, at: 0)
        return doc.dataRepresentation()
    }

    func copyToPasteboard(_ cgImage: CGImage, pointSize: NSSize) {
        let nsImage = NSImage(cgImage: cgImage, size: pointSize)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let png = pngData(from: cgImage) {
            pb.setData(png, forType: .png)
        }
        if let tiff = nsImage.tiffRepresentation {
            pb.setData(tiff, forType: .tiff)
        }
    }

    @MainActor
    func saveImage(
        _ cgImage: CGImage,
        pointSize: NSSize,
        defaultAsPDF: Bool = false,
        filePrefix: String = "SnapFlow截图",
        forceSavePanel: Bool = false
    ) -> URL? {
        let saveDir = AppSettings.shared.screenshotSaveDirectoryURL
        try? FileManager.default.createDirectory(at: saveDir, withIntermediateDirectories: true)

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = fmt.string(from: Date())
        let ext = defaultAsPDF ? "pdf" : "png"

        // Quick direct save without modal panel when enabled (unless Option-clicked or forceSavePanel)
        if AppSettings.shared.screenshotDirectSaveWithoutPanel && !forceSavePanel {
            var candidate = saveDir.appendingPathComponent("\(filePrefix)_\(stamp).\(ext)")
            var idx = 2
            while FileManager.default.fileExists(atPath: candidate.path) {
                candidate = saveDir.appendingPathComponent("\(filePrefix)_\(stamp)_\(idx).\(ext)")
                idx += 1
            }
            if writeImage(cgImage, pointSize: pointSize, to: candidate, asPDF: defaultAsPDF) {
                return candidate
            }
            return nil
        }

        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "\(filePrefix)_\(stamp).\(ext)"
        panel.allowedContentTypes = defaultAsPDF ? [.pdf] : [.png, .pdf]
        panel.directoryURL = saveDir

        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        let isPDF = url.pathExtension.lowercased() == "pdf"
        if writeImage(cgImage, pointSize: pointSize, to: url, asPDF: isPDF) {
            return url
        }
        return nil
    }

    private func writeImage(_ cgImage: CGImage, pointSize: NSSize, to url: URL, asPDF: Bool) -> Bool {
        if asPDF {
            let nsImage = NSImage(cgImage: cgImage, size: pointSize)
            if let data = pdfData(from: nsImage) {
                return (try? data.write(to: url, options: .atomic)) != nil
            }
            return false
        } else if let png = pngData(from: cgImage) {
            return (try? png.write(to: url, options: .atomic)) != nil
        }
        return false
    }
}
