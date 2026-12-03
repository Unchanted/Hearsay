import SwiftUI

/// Proof that a chapter came from Apple Intelligence: the exact instructions
/// and prompt sent to the on-device model, its raw structured output, and
/// timing and token counts measured during the call.
struct TraceView: View {
    let chapterNumber: Int
    let trace: GenerationTrace
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Model") {
                    row("Framework", "Apple Foundation Models")
                    row("Model", "SystemLanguageModel.default")
                    row("Runs on", "This device, no network")
                    row("Session transcript", "\(trace.transcriptEntries) entries")
                }

                Section("This call") {
                    row("Started", trace.startedAt.formatted(date: .omitted, time: .standard))
                    row("Generation time", String(format: "%.1f s", trace.duration))
                    row("Temperature", String(format: "%.1f", trace.temperature))
                    row("Attempts", "\(trace.failedAttempts.count + 1)")
                    if let tokens = trace.promptTokens { row("Prompt tokens", "\(tokens)") }
                    if let tokens = trace.outputTokens { row("Output tokens", "\(tokens)") }
                    if let size = trace.contextSize { row("Context window", "\(size) tokens") }
                }

                if !trace.failedAttempts.isEmpty {
                    Section("Retried after") {
                        ForEach(trace.failedAttempts, id: \.self) { code($0) }
                    }
                }

                Section("Instructions sent to the model") { code(trace.instructions) }
                Section("Prompt sent to the model") { code(trace.prompt) }
                Section("Raw output from the model (guided generation JSON)") { code(trace.rawOutput) }

                Section("Check it yourself") {
                    Text("Turn on Airplane Mode and play a chapter: it still works, because nothing leaves the device.")
                    Text("Open Console.app, start streaming, and search for subsystem com.omdwivedi.Hearsay. Every prompt and response is logged there as it happens.")
                }
                .font(.footnote)
            }
            .navigationTitle("Chapter \(chapterNumber) trace")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: exportText) {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title, value: value)
    }

    private func code(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var exportText: String {
        """
        Hearsay · Chapter \(chapterNumber) · Apple Intelligence trace
        Model: \(trace.model)
        Started: \(trace.startedAt.formatted())
        Generation time: \(String(format: "%.1f", trace.duration)) s
        Prompt tokens: \(trace.promptTokens.map(String.init) ?? "n/a") · Output tokens: \(trace.outputTokens.map(String.init) ?? "n/a")

        INSTRUCTIONS
        \(trace.instructions)

        PROMPT
        \(trace.prompt)

        RAW OUTPUT
        \(trace.rawOutput)
        """
    }
}
