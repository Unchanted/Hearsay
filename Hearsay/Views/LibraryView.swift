import SwiftUI

/// Every story saved on this device, finished or still in progress.
struct LibraryView: View {
    @Environment(StoryStore.self) private var store
    @Environment(StoryViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if store.stories.isEmpty {
                    ContentUnavailableView(
                        "No stories yet",
                        systemImage: "books.vertical",
                        description: Text("Stories are saved here after every chapter.")
                    )
                } else {
                    List {
                        ForEach(store.stories) { story in
                            NavigationLink(value: story) {
                                StoryRow(story: story)
                            }
                            .listRowBackground(Theme.card)
                        }
                        .onDelete(perform: store.delete)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle("Library")
            .navigationDestination(for: SavedStory.self) { story in
                SavedStoryView(story: story) {
                    viewModel.resume(story)
                    dismiss()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct StoryRow: View {
    let story: SavedStory

    private var status: String {
        story.isFinished
            ? "Finished · \(story.chapters.count) chapters"
            : "In progress · chapter \(story.chapters.count) of \(story.totalChapters)"
    }

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let data = story.photoData.first, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.rule
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(.rect(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(story.title)
                    .font(Theme.title(17))
                    .foregroundStyle(Theme.ink)
                Text(status)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(story.isFinished ? Theme.mutedInk : Theme.accent)
                Text("\(story.tone.title) · \(story.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct SavedStoryView: View {
    let story: SavedStory
    let onContinue: () -> Void

    private var images: [UIImage] { story.photoData.compactMap(UIImage.init(data:)) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                ForEach(story.chapters) { chapter in
                    ChapterView(
                        chapter: chapter,
                        image: images.indices.contains(chapter.photoIndex) ? images[chapter.photoIndex] : nil
                    )
                }

                if story.isFinished {
                    Text("Told by \(story.narratorName)")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedInk)
                } else {
                    Button(action: onContinue) {
                        Label("Continue this story", systemImage: "play.fill")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("continueStory")
                }
            }
            .padding(16)
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationTitle(story.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !story.isFinished {
                ToolbarItem(placement: .primaryAction) {
                    Button("Continue", systemImage: "play.fill", action: onContinue)
                }
            }
        }
    }
}
