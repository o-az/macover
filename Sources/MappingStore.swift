import Foundation

struct IconMapping: Codable, Identifiable {
    var id = UUID()
    var appPath: String
    var icnsPath: String
    var originalIconName: String

    var appName: String {
        URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
    }
}

@MainActor
class MappingStore: ObservableObject {
    @Published var mappings: [IconMapping] = []

    private static let storeURL: URL = {
        let baseDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = baseDirectory.appendingPathComponent("Macover")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("mappings.json")
    }()

    init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: Self.storeURL),
              let decoded = try? JSONDecoder().decode([IconMapping].self, from: data) else { return }
        mappings = decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(mappings) {
            try? data.write(to: Self.storeURL)
        }
    }

    func add(_ mapping: IconMapping) {
        mappings.append(mapping)
        save()
    }

    func remove(_ mapping: IconMapping) {
        mappings.removeAll { $0.id == mapping.id }
        save()
    }

    func remove(ids: Set<UUID>) {
        mappings.removeAll { ids.contains($0.id) }
        save()
    }

    func clear() {
        mappings.removeAll()
        save()
    }
}
