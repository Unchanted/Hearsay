import Foundation
import Observation

/// Keeps finished stories in a JSON file inside the app's Application Support
/// folder. Nothing is synced or uploaded.
@MainActor
@Observable
final class StoryStore {
    private(set) var stories: [SavedStory] = []

    private let fileURL: URL

    init(fileURL: URL = URL.applicationSupportDirectory.appending(path: "Hearsay/stories.json")) {
        self.fileURL = fileURL
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        load()
    }

    /// Inserts a new story or replaces the saved copy, newest first.
    func save(_ story: SavedStory) {
        stories.removeAll { $0.id == story.id }
        stories.insert(story, at: 0)
        writeToDisk()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.reversed() { stories.remove(at: index) }
        writeToDisk()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        stories = (try? JSONDecoder().decode([SavedStory].self, from: data)) ?? []
    }

    private func writeToDisk() {
        do {
            let data = try JSONEncoder().encode(stories)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            print("Hearsay: failed to save stories: \(error)")
        }
    }
}
