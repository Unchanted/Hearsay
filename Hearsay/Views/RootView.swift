import SwiftUI

struct RootView: View {
    @Environment(StoryViewModel.self) private var viewModel
    @State private var showingLibrary = false
    @State private var showingActivity = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch viewModel.stage {
                case .setup: SetupView()
                case .analyzing: AnalyzingView()
                case .story: StoryReaderView()
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.smooth, value: viewModel.stage)
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $showingLibrary) {
            LibraryView()
        }
        .sheet(isPresented: $showingActivity) {
            ActivityLogView()
        }
    }

    /// Drawn in the content rather than as a navigation bar, so it looks the
    /// same on iPhone and inside the scaled Mac window.
    private var topBar: some View {
        HStack {
            if viewModel.stage == .story {
                Button(action: viewModel.reset) {
                    Label("New story", systemImage: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(viewModel.isWriting)
            }
            Spacer()
            circleButton("apple.intelligence", label: "Apple Intelligence log") { showingActivity = true }
                .symbolEffect(.pulse, options: .repeating, isActive: viewModel.activity.isGenerating)
            circleButton("books.vertical", label: "Library") { showingLibrary = true }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 16)
        .frame(height: 48)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 38, height: 38)
                .background(Theme.card, in: .circle)
                .overlay(Circle().strokeBorder(Theme.rule))
        }
        .accessibilityLabel(label)
    }
}
