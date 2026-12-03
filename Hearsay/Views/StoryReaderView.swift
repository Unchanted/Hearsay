import SwiftUI

/// The playthrough: chapters stack up as the reader makes choices.
struct StoryReaderView: View {
    @Environment(StoryViewModel.self) private var viewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 24) {
                    StoryHeader(
                        tone: viewModel.tone,
                        narrator: viewModel.narratorName,
                        progress: "\(viewModel.chapters.count) of \(viewModel.totalChapters)"
                    )

                    ForEach(viewModel.chapters) { chapter in
                        ChapterView(
                            chapter: chapter,
                            image: viewModel.photo(for: chapter),
                            animateText: chapter.id == viewModel.chapters.last?.id,
                            onChoose: chapter.id == viewModel.chapters.last?.id ? { viewModel.choose($0) } : nil
                        )
                        .id(chapter.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if viewModel.isWriting {
                        WritingIndicator(chapterNumber: viewModel.chapters.count + 1, activity: viewModel.activity)
                            .id("writing")
                    }

                    if let message = viewModel.errorMessage {
                        ErrorCard(message: message, onRetry: viewModel.retry)
                    }

                    if viewModel.isFinished {
                        EndCard(onReplay: viewModel.replay, onNewPhotos: viewModel.reset)
                            .id("end")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .animation(.smooth, value: viewModel.chapters)
            }
            .onChange(of: viewModel.chapters.count) {
                guard let last = viewModel.chapters.last else { return }
                withAnimation { proxy.scrollTo(last.id, anchor: .top) }
            }
            .onChange(of: viewModel.isWriting) { _, writing in
                if writing { withAnimation { proxy.scrollTo("writing", anchor: .bottom) } }
            }
        }
    }
}

private struct StoryHeader: View {
    let tone: StoryTone
    let narrator: String
    let progress: String

    var body: some View {
        VStack(spacing: 6) {
            Label(tone.title, systemImage: tone.symbol)
                .font(Theme.caption)
                .foregroundStyle(Theme.accent)
            Text("Chapter \(progress)")
                .font(.footnote)
                .foregroundStyle(Theme.mutedInk)
            Text("Told by \(narrator)")
                .font(.caption2)
                .foregroundStyle(Theme.mutedInk)
        }
        .padding(.top, 8)
    }
}

/// Shows the on-device model writing the chapter live, token by token.
private struct WritingIndicator: View {
    let chapterNumber: Int
    let activity: ModelActivity

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "apple.intelligence")
                    .symbolEffect(.pulse, options: .repeating)
                    .foregroundStyle(Theme.accent)
                Text("Apple Intelligence is writing chapter \(chapterNumber)…")
                    .font(Theme.prose.italic())
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                if let start = activity.liveStartedAt {
                    TimelineView(.periodic(from: start, by: 0.1)) { context in
                        Text(String(format: "%.1f s", context.date.timeIntervalSince(start)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.mutedInk)
                    }
                }
            }
            Text("On-device · streaming from the model as it writes")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            LiveOutputText(text: activity.liveOutput, lines: 8)
                .padding(10)
                .background(Theme.paper, in: .rect(cornerRadius: 10))
        }
        .padding(16)
        .card()
    }
}

private struct ErrorCard: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Label("This chapter didn't come out", systemImage: "exclamationmark.bubble")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text(message)
                .font(.footnote)
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            Button("Try again", action: onRetry)
                .buttonStyle(.borderedProminent)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .card()
    }
}

private struct EndCard: View {
    let onReplay: () -> Void
    let onNewPhotos: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("The End")
                .font(Theme.title(30))
                .foregroundStyle(Theme.ink)
            Text("Saved in your Library. Play again and the same photos will tell a different story.")
                .font(Theme.prose.italic())
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
            Button(action: onReplay) {
                Label("Replay these photos", systemImage: "shuffle")
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("Choose new photos", action: onNewPhotos)
                .font(.subheadline.weight(.medium))
        }
        .padding(24)
        .card()
    }
}
