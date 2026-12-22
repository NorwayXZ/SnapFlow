import AppKit
import Foundation

final class DailyArchiveManager {
    static let shared = DailyArchiveManager()

    let rootURL: URL
    private let ioQueue = DispatchQueue(label: "com.norwayx.snapflow.dailyarchive", qos: .utility)

    private var lastArchivedHash: String = ""
    private var lastArchivedTime: Date = .distantPast
    private var lastCleanupDayKey: String = ""

    init(rootURL: URL? = nil) {
        if let custom = rootURL {
            self.rootURL = custom
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents", isDirectory: true)
            let newArchive = docs.appendingPathComponent("SnapFlow剪贴板归档", isDirectory: true)
            let legacyArchive = docs.appendingPathComponent("秒译剪贴板归档", isDirectory: true)
            if !FileManager.default.fileExists(atPath: newArchive.path),
               FileManager.default.fileExists(atPath: legacyArchive.path) {
                try? FileManager.default.moveItem(at: legacyArchive, to: newArchive)
            }
            self.rootURL = newArchive
        }
    }

    func prepareAndBackfillIfFirstTime(existingItems: [ClipboardItem], imagesDirectory: URL) {
        let fm = FileManager.default
        let isBrandNew = !fm.fileExists(atPath: rootURL.path)
        try? fm.createDirectory(at: rootURL, withIntermediateDirectories: true)

        if isBrandNew && AppSettings.shared.dailyArchiveEnabled {
            let sortedOldestFirst = existingItems.sorted { $0.lastCopiedAt < $1.lastCopiedAt }
            for item in sortedOldestFirst {
                switch item.kind {
                case .text:
                    if let text = item.text, !text.isEmpty {
                        writeTextEntrySync(text: text, sourceApp: item.sourceAppName, date: item.lastCopiedAt)
                    }
                case .image:
                    if let fileName = item.imageFileName,
                       let data = try? Data(contentsOf: imagesDirectory.appendingPathComponent(fileName)) {
                        writeImageEntrySync(
                            pngData: data,
                            width: item.imageWidth,
                            height: item.imageHeight,
                            sourceApp: item.sourceAppName,
                            date: item.lastCopiedAt
                        )
                    }
                }
            }
        }

        cleanupExpiredArchivesAsync()
    }

    func openInFinder() {
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        NSWorkspace.shared.open(rootURL)
    }

    func archiveText(_ text: String, contentHash: String, sourceApp: String?, date: Date = Date()) {
        guard AppSettings.shared.dailyArchiveEnabled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        ioQueue.async { [weak self] in
            guard let self else { return }
            if contentHash == self.lastArchivedHash && date.timeIntervalSince(self.lastArchivedTime) < 3.0 {
                return
            }
            self.lastArchivedHash = contentHash
            self.lastArchivedTime = date
            self.writeTextEntrySync(text: text, sourceApp: sourceApp, date: date)
            self.cleanupIfNeededSync(referenceDate: date)
        }
    }

    func archiveImage(
        pngData: Data,
        contentHash: String,
        width: Int?,
        height: Int?,
        sourceApp: String?,
        date: Date = Date()
    ) {
        guard AppSettings.shared.dailyArchiveEnabled else { return }
        guard !pngData.isEmpty else { return }

        ioQueue.async { [weak self] in
            guard let self else { return }
            if contentHash == self.lastArchivedHash && date.timeIntervalSince(self.lastArchivedTime) < 3.0 {
                return
            }
            self.lastArchivedHash = contentHash
            self.lastArchivedTime = date
            self.writeImageEntrySync(
                pngData: pngData,
                width: width,
                height: height,
                sourceApp: sourceApp,
                date: date
            )
            self.cleanupIfNeededSync(referenceDate: date)
        }
    }

    func cleanupExpiredArchivesAsync() {
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.cleanupExpiredArchivesSync(retention: AppSettings.shared.archiveRetention, referenceDate: Date())
        }
    }

    // MARK: - Synchronous Core (also used by --selftest)

    @discardableResult
    func writeTextEntrySync(text: String, sourceApp: String?, date: Date) -> URL? {
        let dayDir = ensureDayDirectory(for: date)
        let mdURL = dayDir.appendingPathComponent("文字记录.md")
        ensureMarkdownHeaderIfNeeded(at: mdURL, date: date)

        let timeStr = formatTime(date)
        let appLabel = cleanAppLabel(sourceApp)
        let entry = "\n### \(timeStr)\(appLabel.isEmpty ? "" : " · \(appLabel)")\n\n\(text.trimmingCharacters(in: .newlines))\n\n---\n"
        appendUTF8(entry, to: mdURL)
        return mdURL
    }

    @discardableResult
    func writeImageEntrySync(
        pngData: Data,
        width: Int?,
        height: Int?,
        sourceApp: String?,
        date: Date
    ) -> URL? {
        let dayDir = ensureDayDirectory(for: date)
        let timeToken = formatFileTime(date)
        let appSlug = sanitizeFileSlug(sourceApp)
        let baseName = "\(timeToken)_\(appSlug)"

        let fm = FileManager.default
        var candidateURL = dayDir.appendingPathComponent("\(baseName).png")
        var counter = 2
        while fm.fileExists(atPath: candidateURL.path) {
            candidateURL = dayDir.appendingPathComponent("\(baseName)-\(counter).png")
            counter += 1
        }

        do {
            try pngData.write(to: candidateURL, options: .atomic)
        } catch {
            return nil
        }

        let mdURL = dayDir.appendingPathComponent("文字记录.md")
        ensureMarkdownHeaderIfNeeded(at: mdURL, date: date)

        let timeStr = formatTime(date)
        let appLabel = cleanAppLabel(sourceApp)
        var metaParts: [String] = []
        if let w = width, let h = height {
            metaParts.append("\(w)×\(h)")
        }
        metaParts.append(ByteCountFormatter.string(fromByteCount: Int64(pngData.count), countStyle: .file))
        let metaText = metaParts.joined(separator: " · ")

        let fileName = candidateURL.lastPathComponent
        let entry = "\n### \(timeStr)\(appLabel.isEmpty ? "" : " · \(appLabel)") [图片]\n\n![\(fileName)](\(fileName)) (\(metaText))\n\n---\n"
        appendUTF8(entry, to: mdURL)
        return candidateURL
    }

    func cleanupExpiredArchivesSync(retention: ArchiveRetention, referenceDate: Date) {
        let days = retention.rawValue
        guard days > 0 else { return } // .forever

        let calendar = Calendar.current
        guard let cutoffDate = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: referenceDate)) else {
            return
        }

        let fm = FileManager.default
        guard let monthFolders = try? fm.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"

        for monthURL in monthFolders {
            guard isMatches(monthURL.lastPathComponent, pattern: "^\\d{4}-\\d{2}$") else { continue }
            guard let dayFolders = try? fm.contentsOfDirectory(
                at: monthURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for dayURL in dayFolders {
                let name = dayURL.lastPathComponent
                guard isMatches(name, pattern: "^\\d{4}-\\d{2}-\\d{2}$"),
                      let dayDate = dayFormatter.date(from: name) else {
                    continue
                }
                if dayDate < cutoffDate {
                    try? fm.removeItem(at: dayURL)
                }
            }

            if let remaining = try? fm.contentsOfDirectory(atPath: monthURL.path),
               remaining.filter({ !$0.hasPrefix(".") }).isEmpty {
                try? fm.removeItem(at: monthURL)
            }
        }
    }

    // MARK: - Helpers

    private func cleanupIfNeededSync(referenceDate: Date) {
        let todayKey = formatDay(referenceDate)
        guard todayKey != lastCleanupDayKey else { return }
        lastCleanupDayKey = todayKey
        cleanupExpiredArchivesSync(retention: AppSettings.shared.archiveRetention, referenceDate: referenceDate)
    }

    private func ensureDayDirectory(for date: Date) -> URL {
        let monthStr = formatMonth(date)
        let dayStr = formatDay(date)
        let dir = rootURL
            .appendingPathComponent(monthStr, isDirectory: true)
            .appendingPathComponent(dayStr, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func ensureMarkdownHeaderIfNeeded(at url: URL, date: Date) {
        if !FileManager.default.fileExists(atPath: url.path) {
            let header = "# \(formatDay(date)) 剪贴板记录\n"
            try? header.data(using: .utf8)?.write(to: url, options: .atomic)
        }
    }

    private func appendUTF8(_ text: String, to url: URL) {
        guard let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func formatMonth(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f.string(from: date)
    }

    private func formatDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func formatTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }

    private func formatFileTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH-mm-ss"
        return f.string(from: date)
    }

    private func cleanAppLabel(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sanitizeFileSlug(_ raw: String?) -> String {
        let trimmed = cleanAppLabel(raw)
        guard !trimmed.isEmpty else { return "截图" }
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|\n\r\t")
        let replaced = trimmed.components(separatedBy: forbidden).joined(separator: "-")
            .replacingOccurrences(of: " ", with: "-")
        let collapsed = replaced.trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        guard !collapsed.isEmpty else { return "截图" }
        return String(collapsed.prefix(20))
    }

    private func isMatches(_ value: String, pattern: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range) != nil
    }
}
