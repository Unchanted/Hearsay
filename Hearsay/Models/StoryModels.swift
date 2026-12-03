import Foundation

/// What the on-device Vision pass learned about a single photo.
/// This is the only thing about a photo that ever reaches the language model.
struct PhotoInsight: Hashable, Codable, Sendable {
    var labels: [String]
    var recognizedText: [String]
    var faceCount: Int
    /// Average luminance, 0 (black) ... 1 (white).
    var brightness: Double
    /// Red minus blue balance, -1 (cold) ... 1 (warm).
    var warmth: Double
    /// Names the user typed for the people in this photo.
    var names: [String] = []

    static let empty = PhotoInsight(labels: [], recognizedText: [], faceCount: 0, brightness: 0.5, warmth: 0)

    var lightDescription: String {
        let light: String
        switch brightness {
        case ..<0.25: light = "dark and shadowy"
        case ..<0.45: light = "dim"
        case ..<0.7: light = "softly lit"
        default: light = "bright"
        }
        switch warmth {
        case ..<(-0.12): return "\(light), with cool blue tones"
        case 0.12...: return "\(light), with warm golden tones"
        default: return light
        }
    }

    var peopleDescription: String {
        if !names.isEmpty { return names.formatted(.list(type: .and)) }
        switch faceCount {
        case 0: return "no people visible"
        case 1: return "one person"
        case 2: return "two people"
        default: return "a group of \(faceCount) people"
        }
    }

    /// Compact, human-readable description used inside prompts.
    var promptDescription: String {
        var parts: [String] = []
        parts.append(labels.isEmpty ? "an ambiguous scene" : "shows " + labels.prefix(5).joined(separator: ", "))
        parts.append(names.isEmpty ? peopleDescription : "people here: " + peopleDescription)
        parts.append(lightDescription)
        if !recognizedText.isEmpty {
            let words = recognizedText.prefix(3).map { "\"\($0)\"" }.joined(separator: ", ")
            parts.append("visible text: \(words)")
        }
        return parts.joined(separator: "; ")
    }
}

/// The genre / voice the user picks before starting.
enum StoryTone: String, CaseIterable, Identifiable, Codable, Sendable {
    case mystery, adventure, fantasy, sciFi, heartfelt, comedy, spooky

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mystery: "Mystery"
        case .adventure: "Adventure"
        case .fantasy: "Fantasy"
        case .sciFi: "Sci-Fi"
        case .heartfelt: "Heartfelt"
        case .comedy: "Comedy"
        case .spooky: "Spooky"
        }
    }

    var symbol: String {
        switch self {
        case .mystery: "magnifyingglass"
        case .adventure: "map"
        case .fantasy: "wand.and.stars"
        case .sciFi: "sparkles.tv"
        case .heartfelt: "heart"
        case .comedy: "theatermasks"
        case .spooky: "moon.stars"
        }
    }

    /// Voice guidance handed to the model.
    var styleGuide: String {
        switch self {
        case .mystery: "a quiet, clue-driven mystery with a curious narrator and a secret slowly coming to light"
        case .adventure: "a brisk adventure full of motion, small dangers and discoveries"
        case .fantasy: "a gentle fantasy where ordinary places hide old magic"
        case .sciFi: "a grounded science-fiction story where something about the world is subtly off"
        case .heartfelt: "a warm, reflective story about connection, memory and small kindnesses"
        case .comedy: "a light comedy of escalating misunderstandings with a playful narrator"
        case .spooky: "an eerie, atmospheric tale that is unsettling but never graphic"
        }
    }
}

enum StoryLength: Int, CaseIterable, Identifiable, Codable, Sendable {
    case short = 3, medium = 4, long = 5

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .short: "Short"
        case .medium: "Medium"
        case .long: "Long"
        }
    }
}

/// One finished chapter of a playthrough.
struct Chapter: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var number: Int
    var photoIndex: Int
    var title: String
    var text: String
    var summary: String
    var choices: [String]
    var chosenIndex: Int?
    /// How Apple Intelligence produced this chapter.
    var trace: GenerationTrace?

    var isEnding: Bool { choices.isEmpty }
    var chosenChoice: String? { chosenIndex.map { choices[$0] } }
}

/// Evidence of one on-device generation: what went in, what came out, and
/// how long it took. Shown in the chapter's "Apple Intelligence trace".
struct GenerationTrace: Codable, Hashable, Sendable {
    var model: String
    var startedAt: Date
    var duration: TimeInterval
    var temperature: Double
    var instructions: String
    var prompt: String
    /// The structured output exactly as the model returned it, as JSON.
    var rawOutput: String
    /// Entries in the session transcript (instructions, prompt, response).
    var transcriptEntries: Int
    var contextSize: Int?
    var promptTokens: Int?
    var outputTokens: Int?
    /// Errors from attempts that were retried before this one succeeded.
    var failedAttempts: [String] = []
}

/// A story kept on device, finished or still in progress, so the user can
/// reread it or pick up where they left off.
struct SavedStory: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var tone: StoryTone
    var totalChapters: Int
    var narratorName: String
    var spark: StorySpark
    /// What Vision found in each photo, including the names the user gave.
    var insights: [PhotoInsight]
    var chapters: [Chapter]
    /// JPEG thumbnails of the photos the story was built from.
    var photoData: [Data]

    var title: String { chapters.first?.title ?? "Untitled story" }
    var isFinished: Bool { chapters.last?.isEnding == true }
}
