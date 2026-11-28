import Foundation

struct NoteStorage {
    let url: URL

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DesktopStickyNotes", isDirectory: true).appendingPathComponent("notes.json")
    }

    func load() throws -> NoteLibrary? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        let library: NoteLibrary
        do {
            library = try decoder.decode(NoteLibrary.self, from: data)
        } catch DecodingError.typeMismatch(_, let context) where context.codingPath.isEmpty {
            library = NoteLibrary(notes: try decoder.decode([StickyNote].self, from: data))
        }
        guard library.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return library
    }

    func save(_ library: NoteLibrary) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(library).write(to: url, options: .atomic)
    }
}
