import Foundation

/// Remembers which conversion the user last picked for a reading, so it comes first the next time.
/// The converter's own learning is only a hint that the neural model may overrule. Stored on the device only.
public struct ChoiceMemory {
    private struct Entry: Codable { let reading: String; let text: String }
    /// Oldest first.
    private var entries: [Entry]
    private let url: URL
    private static let limit = 2000

    public init(url: URL) {
        self.url = url
        entries = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))) ?? []
    }

    public subscript(reading: String) -> String? { entries.last { $0.reading == reading }?.text }

    public mutating func remember(_ text: String, for reading: String) {
        entries.removeAll { $0.reading == reading }
        entries.append(Entry(reading: reading, text: text))
        entries.removeFirst(max(0, entries.count - Self.limit))
        save()
    }

    public mutating func forget(_ reading: String) {
        entries.removeAll { $0.reading == reading }
        save()
    }

    public mutating func forgetAll() {
        entries = []
        save()
    }

    private func save() {
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }
}
