import Foundation
import FoundationModels
import OSLog

private let log = Logger(subsystem: "com.omdwivedi.Hearsay", category: "narrator")

/// Narrator backed by Apple's on-device Foundation Models framework.
///
/// Each chapter uses a fresh `LanguageModelSession` seeded with a compact recap
/// of the story so far. The on-device context window is small, so carrying one
/// long transcript across every chapter would eventually overflow it.
///
/// Every call is recorded in a `GenerationTrace` (shown in the app) and logged
/// to the unified log under the `com.omdwivedi.Hearsay` subsystem, so anyone
/// can see exactly what the model received and produced.
struct FoundationModelNarrator: Sendable {
    let name = "Apple Intelligence (on-device)"

    /// A chapter together with the evidence of how it was generated.
    struct Result: Sendable {
        var draft: ChapterDraft
        var trace: GenerationTrace
    }

    enum Availability: Equatable {
        case available
        case unavailable(String)
    }

    static var contextSize: Int { SystemLanguageModel.default.contextSize }

    static var availability: Availability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable("This device does not support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Apple Intelligence is turned off. Turn it on in Settings › Apple Intelligence & Siri.")
        case .unavailable(.modelNotReady):
            return .unavailable("The on-device model is still downloading. Try again in a few minutes.")
        case .unavailable:
            return .unavailable("The on-device model is unavailable right now.")
        }
    }

    func writeChapter(_ request: ChapterRequest, activity: ModelActivity? = nil) async throws -> Result {
        // The on-device model occasionally refuses or fails a chapter (for
        // example a guardrail false positive, or output that does not fit the
        // schema). Each retry uses a fresh session with a shorter, gentler
        // prompt before the error reaches the reader.
        let attempts: [(compact: Bool, gentle: Bool, temperature: Double)] = [
            (false, false, 0.9),
            (true, false, 0.7),
            (true, true, 0.5),
        ]
        let started = Date.now
        var failures: [String] = []
        var lastError: Error?
        for attempt in attempts {
            do {
                var result = try await generate(request, compact: attempt.compact, gentle: attempt.gentle, temperature: attempt.temperature, activity: activity)
                result.trace.startedAt = started
                result.trace.duration = Date.now.timeIntervalSince(started)
                result.trace.failedAttempts = failures
                log.info("Chapter \(request.chapterNumber, privacy: .public) written by the on-device model in \(result.trace.duration, format: .fixed(precision: 1), privacy: .public)s after \(failures.count + 1, privacy: .public) attempt(s)")
                await activity?.record(.status, "Chapter \(request.chapterNumber) done in \(String(format: "%.1f", result.trace.duration)) s",
                                       "Attempts: \(failures.count + 1) · prompt tokens: \(result.trace.promptTokens.map(String.init) ?? "n/a") · output tokens: \(result.trace.outputTokens.map(String.init) ?? "n/a")")
                return result
            } catch {
                log.error("Chapter \(request.chapterNumber, privacy: .public) attempt failed: \(String(describing: error), privacy: .public)")
                failures.append(String(describing: error))
                await activity?.endStreaming()
                await activity?.record(.error, "Chapter \(request.chapterNumber) attempt \(failures.count) failed, retrying", String(describing: error))
                lastError = error
                if !Self.isRetryable(error) { break }
            }
        }
        throw NarratorError(underlying: lastError)
    }

    private func generate(_ request: ChapterRequest, compact: Bool, gentle: Bool, temperature: Double, activity: ModelActivity?) async throws -> Result {
        let model = SystemLanguageModel.default
        let instructions = Self.instructions(for: request)
        let session = LanguageModelSession(model: model, instructions: instructions)
        let options = GenerationOptions(temperature: temperature, maximumResponseTokens: 900)
        var prompt = Self.prompt(for: request, compact: compact)
        if gentle {
            prompt += "\n\nKeep this chapter calm, kind and suitable for all ages."
        }

        log.info("PROMPT to on-device model, chapter \(request.chapterNumber, privacy: .public):\n\(prompt, privacy: .public)")
        await activity?.record(.prompt, "Prompt sent to on-device model · chapter \(request.chapterNumber)", prompt)
        let clock = ContinuousClock.now

        // Stream the answer so the app can show the model writing live.
        await activity?.beginStreaming()
        let stream = session.streamResponse(to: prompt, generating: ChapterDraft.self, options: options)
        for try await snapshot in stream {
            let partial = snapshot.content
            let live = [partial.title, partial.text].compactMap { $0 }.joined(separator: "\n\n")
            await activity?.stream(live)
        }
        let response = try await stream.collect()
        await activity?.endStreaming()

        let elapsed = ContinuousClock.now - clock
        let rawOutput = response.rawContent.jsonString
        log.info("RESPONSE from on-device model, chapter \(request.chapterNumber, privacy: .public) (\(elapsed, privacy: .public)):\n\(rawOutput, privacy: .public)")
        await activity?.record(.output, "Output from on-device model · chapter \(request.chapterNumber)", rawOutput)

        var draft = response.content
        draft.text = Self.cleanedProse(draft.text)
        if request.isEnding { draft.choices = [] }

        var trace = GenerationTrace(
            model: "Apple Foundation Models · SystemLanguageModel.default",
            startedAt: .now,
            duration: 0,
            temperature: temperature,
            instructions: instructions,
            prompt: prompt,
            rawOutput: rawOutput,
            transcriptEntries: session.transcript.count
        )
        trace.contextSize = model.contextSize
        if #available(iOS 26.4, macCatalyst 26.4, *) {
            trace.promptTokens = try? await model.tokenCount(for: prompt)
            trace.outputTokens = try? await model.tokenCount(for: rawOutput)
        }
        return Result(draft: draft, trace: trace)
    }

    /// The model sometimes repeats the choices or adds markdown inside the
    /// prose. Choices are shown as buttons, so cut them from the text.
    static func cleanedProse(_ text: String) -> String {
        var text = text
        if let range = text.range(of: #"(?im)^\s*[*#]*\s*(choices|options|what (happens|will .+ do) next)\b"#, options: .regularExpression) {
            text = String(text[..<range.lowerBound])
        }
        return text
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Errors that a fresh attempt cannot fix.
    private static func isRetryable(_ error: Error) -> Bool {
        if let error = error as? LanguageModelSession.GenerationError {
            switch error {
            case .assetsUnavailable, .unsupportedLanguageOrLocale: return false
            default: return true
            }
        }
        return !(error is CancellationError)
    }

    /// Reader-facing error that explains what went wrong in plain words.
    struct NarratorError: LocalizedError {
        let underlying: Error?

        var errorDescription: String? {
            let reason: String
            switch underlying as? LanguageModelSession.GenerationError {
            case .guardrailViolation?, .refusal?:
                reason = "The on-device model's safety filter declined this chapter."
            case .exceededContextWindowSize?:
                reason = "The story got too long for the on-device model's memory."
            case .assetsUnavailable?:
                reason = "The on-device model is not ready on this device yet."
            case .rateLimited?, .concurrentRequests?:
                reason = "The on-device model is busy."
            case .decodingFailure?:
                reason = "The on-device model wrote something that did not fit the chapter format."
            default:
                reason = "The on-device model could not finish this chapter."
            }
            return reason + " Nothing was sent online. Try again: each try starts a fresh on-device session."
        }
    }

    static func instructions(for request: ChapterRequest) -> String {
        """
        You are Hearsay, an interactive storyteller. You turn a small set of the reader's photos \
        into a branching story, one chapter at a time.
        Style: \(request.tone.styleGuide).
        Write in the third person, past tense.
        Each chapter is 110 to 150 words in two or three short paragraphs, vivid but plain, with no headings or lists inside the text.
        Ground every chapter in the photo it is given: use its scene, light and people as the setting.
        When a scene lists people by name, those named people appear in that chapter.
        Never mention photos, pictures, images or cameras. Treat the scenes as real places.
        Never list the choices inside the chapter text; they belong only in the choices field.
        Keep the story family friendly.
        """
    }

    static func prompt(for request: ChapterRequest, compact: Bool) -> String {
        var lines: [String] = []
        lines.append("Chapter \(request.chapterNumber) of \(request.totalChapters).")
        lines.append("Main character: \(request.spark.protagonist), who \(request.spark.motive).")
        lines.append("Hidden thread to reveal gradually: \(request.spark.twist).")
        let others = request.spark.cast.dropFirst()
        if !others.isEmpty {
            lines.append("Other characters, who are real people the reader knows: \(others.joined(separator: ", ")). Use their names exactly and give them a role in the story.")
        }

        let places = request.allPhotos.enumerated()
            .map { "Scene \($0.offset + 1): \($0.element.promptDescription)" }
            .joined(separator: "\n")
        lines.append("All scenes in this story:\n\(places)")
        lines.append("This chapter takes place in: \(request.photo.promptDescription)")

        if !request.recap.isEmpty {
            let recap = request.recap
                .map { r in
                    let pick = r.choiceTaken.map { " Reader chose: \($0)." } ?? ""
                    return "- \(r.title): \(r.summary)\(pick)"
                }
                .joined(separator: "\n")
            lines.append("Story so far:\n\(recap)")
        }
        if !compact, let previous = request.previousText {
            lines.append("Previous chapter text:\n\(previous)")
        }
        if let choice = request.choice {
            lines.append("The reader decided: \(choice). Begin by showing the result of that decision.")
        }

        if request.isOpening {
            lines.append("Open the story: introduce the main character and the place, and end on a moment of decision.")
        } else if request.isEnding {
            lines.append("This is the final chapter. Reveal the hidden thread plainly, resolve the main character's goal, and end with a clear closing sentence. Choices are ignored for this chapter.")
        } else {
            lines.append("Raise the stakes and end on a moment of decision.")
        }
        if !request.isEnding {
            lines.append("Offer 2 or 3 short choices (under 10 words each) that lead the story in clearly different directions.")
        }
        return lines.joined(separator: "\n\n")
    }
}

// Conformance written by hand (equivalent to what the `@Generable` macro
// expands to) so the schema and its guides are explicit.
extension ChapterDraft: Generable {
    /// While streaming, fields arrive one by one, so the partial form treats
    /// every field as optional.
    struct PartiallyGenerated: ConvertibleFromGeneratedContent, Sendable {
        var title: String?
        var text: String?
        var summary: String?
        var choices: [String]?

        init(_ content: GeneratedContent) throws {
            title = try? content.value(String.self, forProperty: "title")
            text = try? content.value(String.self, forProperty: "text")
            summary = try? content.value(String.self, forProperty: "summary")
            choices = try? content.value([String].self, forProperty: "choices")
        }
    }

    static var generationSchema: GenerationSchema {
        GenerationSchema(
            type: ChapterDraft.self,
            description: "One chapter of an interactive story",
            properties: [
                .init(name: "title", description: "A short evocative chapter title, 2 to 5 words", type: String.self),
                .init(name: "text", description: "The chapter prose, 110 to 150 words", type: String.self),
                .init(name: "summary", description: "One sentence summarising what happened in this chapter", type: String.self),
                .init(
                    name: "choices",
                    description: "What the main character could do next, each under 10 words",
                    type: [String].self,
                    guides: [.count(2...3)]
                ),
            ]
        )
    }

    init(_ content: GeneratedContent) throws {
        title = try content.value(String.self, forProperty: "title")
        text = try content.value(String.self, forProperty: "text")
        summary = try content.value(String.self, forProperty: "summary")
        choices = try content.value([String].self, forProperty: "choices")
    }

    var generatedContent: GeneratedContent {
        GeneratedContent(properties: [
            "title": title,
            "text": text,
            "summary": summary,
            "choices": choices,
        ])
    }
}
