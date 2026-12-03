import SwiftUI

/// One chapter card: the photo it grew from, the prose, and the choices.
struct ChapterView: View {
    let chapter: Chapter
    let image: UIImage?
    /// Types the text out when the chapter first appears.
    var animateText = false
    /// `nil` for chapters that can no longer be changed.
    var onChoose: ((Int) -> Void)?

    @State private var revealed = 0
    @State private var showingTrace = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isFullyRevealed: Bool { revealed >= chapter.text.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let image {
                Color.clear
                    .frame(height: 210)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .overlay(alignment: .bottomLeading) {
                        Text("Chapter \(chapter.number)")
                            .font(Theme.caption)
                            .tracking(1)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.45), in: .capsule)
                            .padding(12)
                    }
            }

            VStack(alignment: .leading, spacing: 14) {
                Text(chapter.title)
                    .font(Theme.title(24))
                    .foregroundStyle(Theme.ink)

                Text(visibleText)
                    .font(Theme.prose)
                    .lineSpacing(5)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.identity)
                    .onTapGesture { revealed = chapter.text.count }

                if let trace = chapter.trace {
                    Button {
                        showingTrace = true
                    } label: {
                        Label(
                            "Written on-device by Apple Intelligence · \(String(format: "%.1f", trace.duration)) s",
                            systemImage: "apple.intelligence"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows the prompt and raw model output")
                    .sheet(isPresented: $showingTrace) {
                        TraceView(chapterNumber: chapter.number, trace: trace)
                    }
                }

                if !chapter.isEnding && isFullyRevealed {
                    choices
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(20)
        }
        .clipShape(.rect(cornerRadius: 20))
        .card()
        .animation(.smooth, value: isFullyRevealed)
        .task(id: chapter.id) { await typeOut() }
    }

    private var visibleText: String {
        isFullyRevealed ? chapter.text : String(chapter.text.prefix(revealed))
    }

    private var choices: some View {
        VStack(spacing: 10) {
            Rectangle().fill(Theme.rule).frame(height: 1).padding(.vertical, 4)
            SectionLabel(text: chapter.chosenIndex == nil ? "What happens next?" : "You chose")
            ForEach(Array(chapter.choices.enumerated()), id: \.offset) { index, choice in
                ChoiceButton(
                    text: choice,
                    state: choiceState(index),
                    action: { onChoose?(index) }
                )
                .disabled(onChoose == nil || chapter.chosenIndex != nil)
                .accessibilityIdentifier("choice\(index)")
            }
        }
    }

    private func choiceState(_ index: Int) -> ChoiceButton.State {
        guard let chosen = chapter.chosenIndex else { return .open }
        return chosen == index ? .chosen : .dimmed
    }

    private func typeOut() async {
        guard animateText, !reduceMotion, revealed == 0 else {
            revealed = chapter.text.count
            return
        }
        let total = chapter.text.count
        while revealed < total {
            try? await Task.sleep(for: .milliseconds(14))
            if Task.isCancelled { break }
            revealed = min(total, revealed + 3)
        }
        revealed = total
    }
}

private struct ChoiceButton: View {
    enum State { case open, chosen, dimmed }

    let text: String
    let state: State
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: state == .chosen ? "checkmark.circle.fill" : "arrow.turn.down.right")
                Text(text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .foregroundStyle(state == .chosen ? .white : Theme.ink)
            .background(state == .chosen ? Theme.accent : Theme.paper, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(state == .chosen ? .clear : Theme.rule))
            .opacity(state == .dimmed ? 0.45 : 1)
        }
        .buttonStyle(.plain)
    }
}
