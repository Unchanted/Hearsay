import Foundation
import Observation
import UIKit

/// A photo the user picked, plus what Vision found in it.
struct StoryPhoto: Identifiable, Sendable {
    let id = UUID()
    let image: UIImage
    var insight: PhotoInsight?
    /// Names typed by the user, e.g. "Riya, Om".
    var namesText = ""

    var names: [String] {
        namesText
            .replacingOccurrences(of: " and ", with: ",")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// The Vision description plus the names the user gave.
    var namedInsight: PhotoInsight {
        var insight = insight ?? .empty
        insight.names = names
        return insight
    }
}

/// Drives one playthrough: photos in, chapters out, one choice at a time.
@MainActor
@Observable
final class StoryViewModel {
    nonisolated static let maxPhotos = 5

    enum Stage: Equatable {
        case setup
        case analyzing
        case story
    }

    private(set) var stage: Stage = .setup
    private(set) var photos: [StoryPhoto] = []
    private(set) var chapters: [Chapter] = []
    private(set) var isWriting = false
    private(set) var isLoadingPhotos = false
    var errorMessage: String?

    var tone: StoryTone = .mystery
    var length: StoryLength = .medium

    let modelAvailability = FoundationModelNarrator.availability
    /// Live record of what the on-device model is doing, shown in the app.
    let activity = ModelActivity()

    private var spark = StorySpark.roll()
    private var storyID = UUID()
    private var createdAt = Date.now
    /// Thumbnails saved with the story, encoded once per playthrough.
    private var photoData: [Data] = []
    /// Bumped whenever a playthrough starts or ends, so a chapter that
    /// finishes writing after the reader has left is thrown away.
    private var playthrough = 0
    private let narrator = FoundationModelNarrator()
    private let analyzer = PhotoAnalyzer()
    private let store: StoryStore

    init(store: StoryStore) {
        self.store = store
        switch modelAvailability {
        case .available:
            activity.record(.status, "Apple Intelligence is available on this device",
                            "SystemLanguageModel.default · context window \(FoundationModelNarrator.contextSize) tokens")
        case .unavailable(let reason):
            activity.record(.error, "Apple Intelligence is unavailable", reason)
        }
    }

    var canStart: Bool { !photos.isEmpty && !isLoadingPhotos && isModelAvailable }
    var totalChapters: Int { length.rawValue }
    var isFinished: Bool { chapters.last?.isEnding == true }
    var narratorName: String { narrator.name }
    var isModelAvailable: Bool { modelAvailability == .available }

    func photo(for chapter: Chapter) -> UIImage? {
        photos.indices.contains(chapter.photoIndex) ? photos[chapter.photoIndex].image : nil
    }

    // MARK: Photos

    func setPhotos(from data: [Data]) {
        isLoadingPhotos = true
        Task {
            let images = await Task.detached(priority: .userInitiated) {
                data.prefix(Self.maxPhotos).compactMap { UIImage(data: $0)?.downscaled(maxDimension: 1600) }
            }.value
            photos = images.map { StoryPhoto(image: $0) }
            isLoadingPhotos = false
            // Analyse straight away so the setup screen knows who is in each photo.
            await analyzePhotosIfNeeded()
        }
    }

    func setNames(_ text: String, for id: StoryPhoto.ID) {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[index].namesText = text
    }

    /// Everyone the user named, in photo order, without duplicates.
    var cast: [String] {
        var seen = Set<String>()
        return photos.flatMap(\.names).filter { seen.insert($0.lowercased()).inserted }
    }

    func removePhoto(_ id: StoryPhoto.ID) {
        photos.removeAll { $0.id == id }
    }

    // MARK: Story flow

    func start() {
        guard canStart else { return }
        spark = StorySpark.roll(cast: cast)
        storyID = UUID()
        createdAt = .now
        photoData = []
        chapters = []
        errorMessage = nil
        playthrough += 1
        stage = .analyzing
        activity.record(.status, "New story: \(tone.title), \(totalChapters) chapters, \(photos.count) photos",
                        "Main character: \(spark.protagonist)\nCast: \(cast.isEmpty ? "none named" : cast.joined(separator: ", "))")

        let current = playthrough
        Task {
            await analyzePhotosIfNeeded()
            guard current == playthrough else { return }
            photoData = await Self.encodeThumbnails(photos.map(\.image))
            stage = .story
            await writeNextChapter(choice: nil)
        }
    }

    /// Reopens a saved story and carries on from where it stopped.
    func resume(_ story: SavedStory) {
        let images = story.photoData.compactMap(UIImage.init(data:))
        guard !images.isEmpty else { return }
        photos = images.enumerated().map { index, image in
            let insight = story.insights.indices.contains(index) ? story.insights[index] : nil
            var photo = StoryPhoto(image: image, insight: insight)
            photo.namesText = insight?.names.joined(separator: ", ") ?? ""
            return photo
        }
        tone = story.tone
        length = StoryLength(rawValue: story.totalChapters) ?? .medium
        spark = story.spark
        storyID = story.id
        createdAt = story.createdAt
        photoData = story.photoData
        chapters = story.chapters
        errorMessage = nil
        playthrough += 1
        stage = .story

        // A chapter whose choice was made but whose next chapter never
        // arrived (the app closed, or writing failed) is written now.
        if !isFinished, chapters.last?.chosenIndex != nil || chapters.isEmpty {
            let choice = chapters.last?.chosenChoice
            Task { await writeNextChapter(choice: choice) }
        }
    }

    func choose(_ index: Int) {
        guard let last = chapters.indices.last, !isWriting, chapters[last].chosenIndex == nil,
              chapters[last].choices.indices.contains(index) else { return }
        chapters[last].chosenIndex = index
        persist()
        let choice = chapters[last].choices[index]
        Task { await writeNextChapter(choice: choice) }
    }


    /// Retries the chapter that failed, keeping the reader's last choice.
    func retry() {
        errorMessage = nil
        let choice = chapters.last?.chosenChoice
        Task { await writeNextChapter(choice: choice) }
    }

    /// Plays the same photos again with a freshly rolled story.
    func replay() {
        start()
    }

    func reset() {
        playthrough += 1
        stage = .setup
        chapters = []
        errorMessage = nil
    }

    private func analyzePhotosIfNeeded() async {
        for photo in photos where photo.insight == nil {
            let insight = await analyzer.analyze(photo.image)
            // The user may have removed or replaced photos meanwhile.
            if let index = photos.firstIndex(where: { $0.id == photo.id }) {
                photos[index].insight = insight
            }
        }
    }

    private func writeNextChapter(choice: String?) async {
        let number = chapters.count + 1
        guard number <= totalChapters else { return }

        let photoIndex = Self.photoIndex(forChapter: number, total: totalChapters, photoCount: photos.count)
        let request = ChapterRequest(
            tone: tone,
            chapterNumber: number,
            totalChapters: totalChapters,
            photo: photos[photoIndex].namedInsight,
            allPhotos: photos.map(\.namedInsight),
            recap: chapters.map { .init(title: $0.title, summary: $0.summary, choiceTaken: $0.chosenChoice) },
            previousText: chapters.last?.text,
            choice: choice,
            spark: spark
        )

        let current = playthrough
        isWriting = true
        defer { if current == playthrough { isWriting = false } }
        do {
            let result = try await narrator.writeChapter(request, activity: activity)
            let draft = result.draft
            guard current == playthrough else { return }
            var choices = request.isEnding ? [] : draft.choices.filter { !$0.isEmpty }
            if !request.isEnding && choices.count < 2 {
                choices = ["Press on", "Turn back"]
            }
            chapters.append(Chapter(
                number: number,
                photoIndex: photoIndex,
                title: draft.title,
                text: draft.text,
                summary: draft.summary,
                choices: choices,
                trace: result.trace
            ))
            persist()
        } catch {
            guard current == playthrough else { return }
            errorMessage = Self.describe(error)
        }
    }

    /// Saves the story after every chapter and every choice, so it can be
    /// continued from the Library at any point.
    private func persist() {
        guard !chapters.isEmpty, !photoData.isEmpty else { return }
        store.save(SavedStory(
            id: storyID,
            createdAt: createdAt,
            updatedAt: .now,
            tone: tone,
            totalChapters: totalChapters,
            narratorName: narrator.name,
            spark: spark,
            insights: photos.map(\.namedInsight),
            chapters: chapters,
            photoData: photoData
        ))
    }

    private static func encodeThumbnails(_ images: [UIImage]) async -> [Data] {
        await Task.detached(priority: .utility) {
            images.compactMap { $0.downscaled(maxDimension: 900).jpegData(compressionQuality: 0.75) }
        }.value
    }

    /// Spreads chapters across photos so the first chapter uses the first
    /// photo and the last chapter uses the last one.
    static func photoIndex(forChapter number: Int, total: Int, photoCount: Int) -> Int {
        guard photoCount > 1, total > 1 else { return 0 }
        let position = Double(number - 1) / Double(total - 1)
        return min(photoCount - 1, Int((position * Double(photoCount - 1)).rounded()))
    }

    private static func describe(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
