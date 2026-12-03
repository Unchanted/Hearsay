import SwiftUI

/// Shown while Vision reads the photos, before the first chapter is written.
struct AnalyzingView: View {
    @Environment(StoryViewModel.self) private var viewModel
    @State private var scanning = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()
            HStack(spacing: -28) {
                ForEach(Array(viewModel.photos.enumerated()), id: \.element.id) { index, photo in
                    Image(uiImage: photo.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 124)
                        .clipShape(.rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.card, lineWidth: 3))
                        .rotationEffect(.degrees(Double(index - viewModel.photos.count / 2) * 7))
                        .offset(y: scanning ? -6 : 6)
                        .animation(.easeInOut(duration: 1).repeatForever().delay(Double(index) * 0.15), value: scanning)
                }
            }
            VStack(spacing: 8) {
                Text("Reading your photos…")
                    .font(Theme.title(24))
                    .foregroundStyle(Theme.ink)
                Text("Finding places, people and light, on device.")
                    .font(Theme.prose.italic())
                    .foregroundStyle(Theme.mutedInk)
            }
            ProgressView()
            Spacer()
        }
        .padding()
        .onAppear { scanning = true }
    }
}
