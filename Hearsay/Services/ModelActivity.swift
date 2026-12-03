import Foundation
import Observation

/// In-app record of everything the on-device model is asked and answers,
/// so the app itself shows Apple Intelligence at work: no Console needed.
@MainActor
@Observable
final class ModelActivity {
    struct Entry: Identifiable, Hashable {
        enum Kind { case status, prompt, output, error }

        let id = UUID()
        let date = Date.now
        let kind: Kind
        let title: String
        let detail: String
    }

    private(set) var entries: [Entry] = []
    /// The raw output streaming out of the model right now.
    private(set) var liveOutput = ""
    private(set) var liveStartedAt: Date?
    var isGenerating: Bool { liveStartedAt != nil }

    func record(_ kind: Entry.Kind, _ title: String, _ detail: String = "") {
        entries.insert(Entry(kind: kind, title: title, detail: detail), at: 0)
        if entries.count > 200 { entries.removeLast(entries.count - 200) }
    }

    func beginStreaming() {
        liveOutput = ""
        liveStartedAt = .now
    }

    func stream(_ text: String) {
        liveOutput = text
    }

    func endStreaming() {
        liveStartedAt = nil
    }
}
