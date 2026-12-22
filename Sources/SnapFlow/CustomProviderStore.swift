import Foundation
import Combine

@MainActor
final class CustomProviderStore: ObservableObject {
    static let shared = CustomProviderStore()

    @Published private(set) var providers: [CustomProvider] = []

    private let fileURL: URL

    private init() {
        let secretsDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".secrets", isDirectory: true)
        let newURL = secretsDir.appendingPathComponent("snapflow-providers.json")
        let legacyURL = secretsDir.appendingPathComponent("snaptranslate-providers.json")
        if !FileManager.default.fileExists(atPath: newURL.path),
           FileManager.default.fileExists(atPath: legacyURL.path) {
            try? FileManager.default.copyItem(at: legacyURL, to: newURL)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: newURL.path)
        }
        self.fileURL = newURL
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([CustomProvider].self, from: data) else {
            providers = []
            return
        }
        providers = decoded
    }

    func provider(for id: UUID) -> CustomProvider? {
        providers.first(where: { $0.id == id })
    }

    func upsert(_ provider: CustomProvider) {
        if let idx = providers.firstIndex(where: { $0.id == provider.id }) {
            providers[idx] = provider
        } else {
            providers.append(provider)
        }
        save()
    }

    func delete(id: UUID) {
        providers.removeAll(where: { $0.id == id })
        save()
        if AppSettings.shared.engineChoice == .custom(id) {
            AppSettings.shared.engineChoice = .googleBuiltin
        }
    }

    private func save() {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(providers) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            return
        }
    }
}
