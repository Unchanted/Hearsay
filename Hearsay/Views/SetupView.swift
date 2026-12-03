import OSLog
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private let log = Logger(subsystem: "com.omdwivedi.Hearsay", category: "photos")

/// First screen: pick photos, a tone and a length, then start.
struct SetupView: View {
    @Environment(StoryViewModel.self) private var viewModel
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingFileImporter = false
    @State private var photoError: String?

    var body: some View {
        @Bindable var viewModel = viewModel

        ScrollView {
            VStack(spacing: 28) {
                header
                photoSection
                if !viewModel.photos.isEmpty { peopleSection }
                toneSection

                VStack(spacing: 12) {
                    SectionLabel(text: "Length")
                    Picker("Length", selection: $viewModel.length) {
                        ForEach(StoryLength.allCases) { length in
                            Text("\(length.title) · \(length.rawValue) ch.").tag(length)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                narratorSection

                Button {
                    viewModel.start()
                } label: {
                    Label("Begin the story", systemImage: "book.pages")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!viewModel.canStart)
                .accessibilityIdentifier("beginStory")

                Label("Photos never leave this device. No internet needed.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedInk)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: pickerItems) { _, items in
            Task { await load(items) }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result { loadFiles(urls) }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("Hearsay")
                .font(Theme.title(44))
                .foregroundStyle(Theme.ink)
            Text("Your photos, retold as a story you play through.")
                .font(Theme.prose.italic())
                .foregroundStyle(Theme.mutedInk)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var photoSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Photos · up to \(StoryViewModel.maxPhotos)")

            if viewModel.photos.isEmpty {
                let isLoading = viewModel.isLoadingPhotos
                PhotosPicker(selection: $pickerItems, maxSelectionCount: StoryViewModel.maxPhotos, matching: .images) {
                    EmptyPhotosTile(isLoading: isLoading)
                }
                .accessibilityIdentifier("choosePhotos")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.photos) { photo in
                            PhotoThumbnail(image: photo.image) {
                                withAnimation { viewModel.removePhoto(photo.id) }
                                pickerItems = []
                            }
                        }
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: StoryViewModel.maxPhotos, matching: .images) {
                            ChangePhotosTile()
                        }
                        .accessibilityLabel("Change photos")
                    }
                    .padding(.vertical, 4)
                }
            }

            Button {
                showingFileImporter = true
            } label: {
                Label("Choose from Files instead", systemImage: "folder")
                    .font(.subheadline.weight(.medium))
            }
            .disabled(viewModel.isLoadingPhotos)
            .accessibilityIdentifier("chooseFiles")

            if let photoError {
                Label(photoError, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var peopleSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Who's in your photos?")
            VStack(spacing: 0) {
                ForEach(viewModel.photos) { photo in
                    PersonRow(photo: photo) { viewModel.setNames($0, for: photo.id) }
                    if photo.id != viewModel.photos.last?.id {
                        Rectangle().fill(Theme.rule).frame(height: 1).padding(.leading, 76)
                    }
                }
            }
            .card()
            Text("Named people become characters. The first name is the main character.")
                .font(.footnote)
                .foregroundStyle(Theme.mutedInk)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var toneSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Tone")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(StoryTone.allCases) { tone in
                    let selected = viewModel.tone == tone
                    Button {
                        viewModel.tone = tone
                    } label: {
                        Label(tone.title, systemImage: tone.symbol)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(selected ? .white : Theme.ink)
                            .background(selected ? Theme.accent : Theme.card, in: .capsule)
                            .overlay(Capsule().strokeBorder(selected ? .clear : Theme.rule))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    /// Shows whether the on-device model is ready. Hearsay needs it to run.
    private var narratorSection: some View {
        VStack(spacing: 12) {
            SectionLabel(text: "Narrator")
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: viewModel.isModelAvailable ? "apple.intelligence" : "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Apple Intelligence · on-device")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    switch viewModel.modelAvailability {
                    case .available:
                        Text("Ready. Foundation Models runs on this device with no internet. Each chapter shows its trace.")
                    case .unavailable(let reason):
                        Text(reason)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.mutedInk)
                Spacer(minLength: 0)
            }
            .padding(14)
            .card()
        }
    }

    private func load(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        photoError = nil
        var data: [Data] = []
        for item in items {
            do {
                // Plain Data works on iPhone; on a Mac the picker may only
                // hand over a file, which PickedImage accepts as well.
                if let bytes = try await item.loadTransferable(type: Data.self) {
                    data.append(bytes)
                } else if let picked = try await item.loadTransferable(type: PickedImage.self) {
                    data.append(picked.data)
                }
            } catch {
                log.error("Could not load picked photo: \(error.localizedDescription, privacy: .public)")
                if let picked = try? await item.loadTransferable(type: PickedImage.self) {
                    data.append(picked.data)
                }
            }
        }
        log.info("Loaded \(data.count, privacy: .public) of \(items.count, privacy: .public) picked photos")
        guard !data.isEmpty else {
            photoError = "Those photos could not be opened. If they are stored in iCloud, wait for them to download, or use Choose from Files."
            return
        }
        viewModel.setPhotos(from: data)
    }

    /// Reads image files picked from Files (or Finder on a Mac).
    private func loadFiles(_ urls: [URL]) {
        let data = urls.prefix(StoryViewModel.maxPhotos).compactMap { url -> Data? in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }
        guard !data.isEmpty else {
            photoError = "Those files could not be opened as images."
            return
        }
        photoError = nil
        pickerItems = []
        viewModel.setPhotos(from: data)
    }
}

/// One photo with a field for the names of the people in it.
private struct PersonRow: View {
    let photo: StoryPhoto
    let onChange: (String) -> Void
    @State private var text = ""

    private var status: String {
        guard let insight = photo.insight else { return "Looking for people…" }
        switch insight.faceCount {
        case 0: return "No faces found · add names if anyone is here"
        case 1: return "1 person found"
        default: return "\(insight.faceCount) people found"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(uiImage: photo.image)
                .resizable()
                .scaledToFill()
                .frame(width: 52, height: 52)
                .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                TextField("Names, e.g. Riya, Om", text: $text)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .foregroundStyle(Theme.ink)
                    .onChange(of: text) { _, value in onChange(value) }
                Text(status)
                    .font(.caption)
                    .foregroundStyle((photo.insight?.faceCount ?? 0) > 0 ? Theme.accent : Theme.mutedInk)
            }
        }
        .padding(12)
        .onAppear { text = photo.namesText }
    }
}

/// Accepts an image either as raw data or as a file the system hands over.
private struct PickedImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { PickedImage(data: $0) }
        FileRepresentation(importedContentType: .image) { received in
            PickedImage(data: try Data(contentsOf: received.file))
        }
    }
}

private struct EmptyPhotosTile: View {
    let isLoading: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: isLoading ? "hourglass" : "photo.stack")
                .font(.system(size: 34))
            Text(isLoading ? "Loading…" : "Choose photos")
                .font(.headline)
        }
        .foregroundStyle(Theme.accent)
        .frame(maxWidth: .infinity, minHeight: 150)
        .card()
    }
}

private struct ChangePhotosTile: View {
    var body: some View {
        Image(systemName: "arrow.triangle.2.circlepath")
            .font(.title2)
            .foregroundStyle(Theme.accent)
            .frame(width: 96, height: 128)
            .card()
    }
}

private struct PhotoThumbnail: View {
    let image: UIImage
    let onRemove: () -> Void

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: 96, height: 128)
            .clipShape(.rect(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.55))
                }
                .padding(6)
                .accessibilityLabel("Remove photo")
            }
    }
}
