import Foundation

/// Everything a narrator needs to write the next chapter.
struct ChapterRequest: Sendable {
    struct Recap: Sendable {
        var title: String
        var summary: String
        var choiceTaken: String?
    }

    var tone: StoryTone
    var chapterNumber: Int
    var totalChapters: Int
    /// Description of the photo this chapter is built around.
    var photo: PhotoInsight
    /// Descriptions of every photo in the set, in order.
    var allPhotos: [PhotoInsight]
    /// Summaries of the chapters written so far.
    var recap: [Recap]
    /// The full text of the previous chapter, for continuity.
    var previousText: String?
    /// The option the reader picked at the end of the previous chapter.
    var choice: String?
    /// Per-playthrough randomness so the same photos give a different story.
    var spark: StorySpark

    var isOpening: Bool { chapterNumber == 1 }
    var isEnding: Bool { chapterNumber == totalChapters }
}

/// Random ingredients rolled once per playthrough.
struct StorySpark: Codable, Hashable, Sendable {
    var protagonist: String
    var motive: String
    var twist: String
    /// People the user named in their photos. The first one is the protagonist.
    var cast: [String] = []

    /// The main character's name without their description.
    var protagonistName: String { protagonist.components(separatedBy: ",").first ?? protagonist }

    static func roll(cast: [String] = []) -> StorySpark {
        var protagonist = protagonists.randomElement()!
        if let lead = cast.first {
            // Keep a random role so the same people still get a new story.
            let role = protagonist.split(separator: ",", maxSplits: 1).last.map(String.init) ?? " a traveller"
            protagonist = lead + "," + role
        }
        return StorySpark(
            protagonist: protagonist,
            motive: motives.randomElement()!,
            twist: twists.randomElement()!,
            cast: cast
        )
    }

    private static let protagonists = [
        "Mira, a night-shift baker", "Theo, a retired lighthouse keeper", "Asha, a courier who never takes the same road twice",
        "Jonah, a street photographer", "Lena, a botanist with a borrowed key", "Ravi, a radio host with one loyal listener",
        "Noor, a cartographer of forgotten alleys", "Felix, a substitute teacher", "Ines, a locksmith's apprentice",
        "Kai, a stranger who woke up with no luggage",
    ]

    private static let motives = [
        "was looking for someone who had left without saying goodbye",
        "had found a note addressed to them in their own handwriting",
        "had to return something they should never have taken",
        "was trying to keep a promise made years ago",
        "had one day to prove a rumour wrong",
        "kept seeing the same stranger in every place they visited",
    ]

    private static let twists = [
        "every place on this journey is connected by a single hidden route",
        "someone has been arranging these moments on purpose",
        "the protagonist has been here before but cannot remember it",
        "an ordinary object from the very first place turns out to matter most",
        "the person they are chasing is trying to help them",
        "time behaves strangely whenever the light changes",
    ]
}

/// The structured output the narrator produces for one chapter.
struct ChapterDraft: Sendable, Equatable {
    var title: String
    var text: String
    var summary: String
    var choices: [String]
}
