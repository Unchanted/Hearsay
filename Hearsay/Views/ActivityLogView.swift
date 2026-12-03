import SwiftUI

/// Everything the on-device model was asked and answered in this session,
/// newest first. Opened from the top bar.
struct ActivityLogView: View {
    @Environment(StoryViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Model", value: "SystemLanguageModel.default")
                    LabeledContent("Status", value: viewModel.isModelAvailable ? "Available on this device" : "Unavailable")
                    if case .unavailable(let reason) = viewModel.modelAvailability {
                        Text(reason).font(.footnote)
                    }
                    LabeledContent("Network", value: "Not used")
                } header: {
                    Text("Apple Intelligence")
                }

                if viewModel.activity.isGenerating {
                    Section("Writing now") {
                        LiveOutputText(text: viewModel.activity.liveOutput, lines: 12)
                    }
                }

                Section("Activity") {
                    if viewModel.activity.entries.isEmpty {
                        Text("Nothing yet. Start a story and every prompt and response appears here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(viewModel.activity.entries) { entry in
                        EntryRow(entry: entry)
                    }
                }
            }
            .navigationTitle("Apple Intelligence log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct EntryRow: View {
    let entry: ModelActivity.Entry
    @State private var expanded = false

    private var symbol: String {
        switch entry.kind {
        case .status: "checkmark.circle"
        case .prompt: "arrow.up.circle"
        case .output: "arrow.down.circle"
        case .error: "exclamationmark.triangle"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: symbol)
                    .foregroundStyle(entry.kind == .error ? .orange : Theme.accent)
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(entry.date.formatted(date: .omitted, time: .standard))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !entry.detail.isEmpty {
                Text(entry.detail)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(expanded ? nil : 4)
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
                    .onTapGesture { withAnimation { expanded.toggle() } }
            }
        }
        .padding(.vertical, 2)
    }
}

/// The tail of the model's streaming output, in a terminal-like style.
struct LiveOutputText: View {
    let text: String
    var lines = 8

    var body: some View {
        Text(text.isEmpty ? "waiting for the first words…" : String(text.suffix(lines * 48)))
            .font(.system(.caption2, design: .monospaced))
            .foregroundStyle(Theme.mutedInk)
            .lineLimit(lines, reservesSpace: true)
            .frame(maxWidth: .infinity, alignment: .bottomLeading)
            .contentTransition(.identity)
    }
}
