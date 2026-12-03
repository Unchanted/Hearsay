# Hearsay

**Photo-based interactive storytelling for iOS, using Apple's on-device Foundation Models.**

Hearsay turns up to five photographs into a story that the reader plays through. The app describes the selected scenes, generates a chapter, and offers actions that influence the next chapter. A saved Library lets readers revisit completed stories or continue an unfinished playthrough.

Honors mini project by **Om Dwivedi · 16010123213**.

This README is a technical reference for a future project report. It describes the implementation as reviewed on **3 December 2026**. It is not a completed academic report, benchmark study, or claim that every platform has been tested.

## Contents

1. [Purpose and scope](#purpose-and-scope)
2. [Reader experience](#reader-experience)
3. [System architecture](#system-architecture)
4. [Photo analysis](#photo-analysis)
5. [Names and story variation](#names-and-story-variation)
6. [Chapter allocation and choice mechanics](#chapter-allocation-and-choice-mechanics)
7. [Prompts and structured generation](#prompts-and-structured-generation)
8. [Streaming and model activity](#streaming-and-model-activity)
9. [Retries and failure handling](#retries-and-failure-handling)
10. [Data model](#data-model)
11. [Saving, reopening, and resuming](#saving-reopening-and-resuming)
12. [State and concurrency](#state-and-concurrency)
13. [Privacy and offline behavior](#privacy-and-offline-behavior)
14. [Interface implementation](#interface-implementation)
15. [Build and run](#build-and-run)
16. [Validation and future evaluation](#validation-and-future-evaluation)
17. [Limitations and future work](#limitations-and-future-work)
18. [Using this reference for a report](#using-this-reference-for-a-report)

## Purpose and scope

A conventional gallery presents photographs as static memories. Hearsay uses their scenes as settings for an interactive narrative. The reader supplies photographs, optionally names people, selects a tone and length, and makes decisions between chapters.

The project's objectives are to:

- Extract useful visual observations with native Apple frameworks.
- Generate structured story content locally on a supported device.
- Carry reader choices and earlier events into subsequent chapters.
- Make generation inspectable through live output and saved traces.
- Preserve completed chapters and decisions for later reading or continuation.

Hearsay is an application built around existing Apple models. It does not train a custom language model or vision network. Its contribution is the integration of photo interpretation, prompt construction, guided generation, interactive state, and persistence.

### Implemented feature summary

| Capability | Current behavior |
| --- | --- |
| Inputs | One to five image files through Photos or Files |
| Visual observations | Scene categories, visible text, detected face count, average brightness and warmth |
| Characters | Optional names typed by the reader |
| Tones | Mystery, Adventure, Fantasy, Sci-Fi, Heartfelt, Comedy, Spooky |
| Length | Short: 3 chapters; Medium: 4; Long: 5 |
| Decisions | Normally 2–3 actions after each non-final chapter |
| Narrator | `SystemLanguageModel.default` through Foundation Models |
| Visibility | Live streamed words, activity log, per-chapter trace, trace export |
| Recovery | Up to three attempts for eligible generation failures; manual retry |
| Storage | Local JSON with JPEG image copies and chapter traces |
| Replay | A fresh story setup using the same selected photos |

There is no template storyteller in the current application. If Apple Intelligence is unavailable, the setup screen explains the reason and disables the start button.

## Reader experience

1. **Choose photographs.** Select from the Photos library or use the Files importer. The selection appears as a horizontal row of thumbnails. Individual images can be removed.
2. **Optionally name people.** Each image has a names field and a face-count status. Names can still be supplied when detection misses a face. Landscape images need no names.
3. **Choose tone and length.** These values control prompt style and the planned number of chapters.
4. **Begin.** The app finishes any outstanding visual analysis, prepares image copies for saving, and asks the narrator for chapter one.
5. **Read and choose.** A live card displays words during generation. The completed chapter displays its image, title, prose, trace link, and actions.
6. **Continue.** The selected action becomes part of the next generation request. Earlier decisions remain visible but cannot be changed within that playthrough.
7. **Finish or resume later.** The final chapter has no actions. The Library also includes unfinished stories with a Continue command.
8. **Replay.** Starting again rolls fresh story ingredients. Returning to setup allows the reader to replace photographs or change settings.

## System architecture

The code uses a small MVVM-style structure. SwiftUI views present observable state. `StoryViewModel` coordinates the workflow. Dedicated services interpret images, generate chapters, and save stories. Value types carry information between these parts.

```mermaid
flowchart TD
    P[Photos picker or Files importer] --> V[StoryViewModel]
    V --> A[PhotoAnalyzer]
    A --> I[PhotoInsight: text observations]
    I --> R[ChapterRequest]
    S[StorySpark: character, motive, twist] --> R
    C[Previous summaries and selected action] --> R
    R --> N[FoundationModelNarrator]
    N --> M[SystemLanguageModel.default]
    M --> D[ChapterDraft and GenerationTrace]
    M --> L[Live activity stream]
    D --> V
    V --> U[ChapterView]
    U --> C
    V --> T[StoryStore]
    T --> J[Application Support: stories.json]
    T --> B[LibraryView]
```

The arrow from Vision observations to the narrator is a **text boundary**. The narrator's request contains descriptions, not image bytes. Images remain available to the UI and local storage.

| Layer | Main files | Responsibility |
| --- | --- | --- |
| App entry | [`HearsayApp.swift`](Hearsay/App/HearsayApp.swift) | Creates and shares the store and view model |
| Presentation | [`Views`](Hearsay/Views) | Setup, analysis, reader, Library, activity, trace, common appearance |
| Coordination | [`StoryViewModel.swift`](Hearsay/ViewModels/StoryViewModel.swift) | Selection, cast, stages, requests, choices, saving, continuation |
| Vision service | [`PhotoAnalyzer.swift`](Hearsay/Services/PhotoAnalyzer.swift) | Converts image pixels into observations |
| Narrator | [`FoundationModelNarrator.swift`](Hearsay/Services/FoundationModelNarrator.swift) | Builds prompts, streams guided output, retries, captures traces |
| Persistence | [`StoryStore.swift`](Hearsay/Services/StoryStore.swift) | Loads and rewrites the local story collection |
| Activity | [`ModelActivity.swift`](Hearsay/Services/ModelActivity.swift) | Keeps a bounded in-memory event log and live output |
| Domain types | [`StoryModels.swift`](Hearsay/Models/StoryModels.swift), [`StoryNarrator.swift`](Hearsay/Services/StoryNarrator.swift) | Typed observations, requests, chapters, traces, saves, and random story ingredients |

The app uses native Apple frameworks. It has no third-party runtime SDK, web backend, external generation endpoint, SwiftData database, or SQLite database in its current implementation. XcodeGen is an optional development tool rather than an app runtime dependency.

## Photo analysis

### Import and preparation

`SetupView` supports `PhotosPickerItem` transfers and a Files importer restricted to image content types. Photos may be supplied as raw data or a file representation. File URLs use security-scoped access while reading.

The view model accepts the first five inputs, attempts to decode them as `UIImage`, and reduces the longest dimension to at most **1600 logical points**. The helper draws resized images with renderer scale 1. The limit is expressed in UIKit image size, not as a universal guarantee about the pixel dimensions of every original.

Orientation is baked into a `CGImage` when necessary so the analysis sees an upright image. The app starts analysis after import and checks again before story generation for images whose observations are still missing.

### Vision requests

For each image, the service starts three asynchronous Vision requests:

| Operation | API and processing | Result |
| --- | --- | --- |
| Scene classification | `ClassifyImageRequest`; confidence strictly greater than 0.2; descending confidence; discard generic and medium-related labels | Up to 6 labels, with underscores replaced by spaces |
| Text recognition | `RecognizeTextRequest` with `.fast`; first candidate per observation; trim whitespace; accept lengths 3–40 | Up to 4 strings |
| Face detection | `DetectFaceRectanglesRequest` | Count of detected face rectangles |

The ignored-label list removes terms such as `material`, `tool`, `painting`, and `screenshot`. This reduces irrelevant story cues. The filter is a heuristic and can discard useful information in some images.

Vision request errors degrade to empty labels, no recognized text, or zero faces. The app can therefore continue with incomplete evidence. A zero count means that no face was detected, not that the photograph certainly contains no people.

### Brightness and warmth

`CIAreaAverage` reduces the image to an average RGBA pixel. Each RGB channel is normalized to a value between 0 and 1. The implementation computes:

```text
brightness = 0.2126 × R + 0.7152 × G + 0.0722 × B
warmth     = R − B
```

These are simple image-wide estimates. They do not constitute calibrated exposure measurement or a learned emotion classifier.

| Brightness value | Phrase |
| --- | --- |
| Below 0.25 | dark and shadowy |
| 0.25 to below 0.45 | dim |
| 0.45 to below 0.70 | softly lit |
| 0.70 and above | bright |

Warmth below −0.12 adds “cool blue tones.” Warmth of 0.12 or above adds “warm golden tones.” Values between those thresholds add no colour phrase.

### Text supplied to the story model

`PhotoInsight.promptDescription` includes the first **5** retained labels, a people description, lighting, and the first **3** recognized strings. Collection limits and prompt limits intentionally differ.

An illustrative description is:

```text
shows outdoor, forest, vegetation; no people visible; dim
```

A landscape can influence setting and atmosphere through these observations. There is no separate implemented mood-analysis call, editable mood-chip interface, facial-expression classifier, or emotion detector. The language model may invent atmosphere from the observations, but the report must not describe that as measured emotion recognition.

## Names and story variation

`StoryPhoto.names` replaces the literal separator ` and ` with a comma, splits on commas, trims whitespace, and drops empty entries. The combined cast is deduplicated case-insensitively while preserving first occurrence.

`StorySpark.roll(cast:)` selects one protagonist description, motive, and hidden twist. Without names, the protagonist comes from a built-in list. With names, the first name replaces the randomly selected protagonist's name while retaining that protagonist's role. Other cast members are listed in the prompt.

These names are user-provided labels. Hearsay does not identify a person from their face, match a name to a face rectangle, or infer an identity.

The random ingredients are rolled once at the start of a playthrough and saved with the story. Resuming preserves them. Replaying rolls again and creates a new story identity. The model's sampling adds further variation. Neither random selection nor sampling guarantees a unique story on every replay.

## Chapter allocation and choice mechanics

For chapter number `c`, total chapters `C`, and photo count `P`, the selected photo index is:

```text
if P ≤ 1 or C ≤ 1:
    index = 0
otherwise:
    index = min(P − 1, round(((c − 1) / (C − 1)) × (P − 1)))
```

The first chapter uses the first photo and the last chapter uses the last photo. Intermediate chapters are spread across the ordered selection. With five photos and three chapters, indices are `0, 2, 4`. With three photos and five chapters, indices are `0, 1, 1, 2, 2`. Some photos may not be a chapter's main image, although all photo descriptions remain in the prompt.

After a chapter, `choose(_:)` verifies the selected index and prevents changing an already recorded choice. It saves that decision before requesting the next chapter.

This is **generation along one selected path**, not a stored tree of all possible branches. Choosing an action influences the next request; unselected futures are not generated. Replay starts a new playthrough rather than rewinding a node in a precomputed graph.

The final chapter receives a closing instruction and its choices are removed. `Chapter.isEnding` is derived from an empty choices array. For a non-final chapter with fewer than two nonempty choices, the view model supplies “Press on” and “Turn back” as defensive buttons. This is a UI recovery measure, not a second story-writing engine.

## Prompts and structured generation

### Instructions and per-chapter request

The narrator constructs two inputs:

- **Instructions:** tone guidance, third-person past tense, a target of 110–150 words, grounding in the current scene, family-friendly writing, and separation of prose from choices.
- **Prompt:** chapter position, protagonist, motive, hidden thread, named supporting cast, all scene descriptions, the current scene, summaries and decisions so far, the previous full chapter when not compact, and the latest selected action.

Opening prompts introduce the character and location. Intermediate prompts ask for rising stakes and a decision. Final prompts explicitly ask the model to reveal the hidden thread, resolve the goal, and close the story.

The word count, short choice wording, narrative quality, and clean ending are **requested behaviors**, not deterministic validators. A generated chapter can be longer, repetitive, or narratively incomplete.

### Why every chapter gets a fresh session

Each attempt creates a new `LanguageModelSession` using `SystemLanguageModel.default`. The app reconstructs continuity from saved state instead of retaining one growing session transcript.

The normal request includes earlier chapter summaries, selected decisions, and the full previous chapter. Compact retries omit that full previous chapter but retain the recap. This reduces context use while preserving the essential path. The actual context capacity comes from the runtime model, rather than a hard-coded universal token limit.

### Guided generation schema

`ChapterDraft` contains four required fields:

```json
{
  "title": "The Blue Line Begins",
  "text": "The chapter prose...",
  "summary": "One sentence about the chapter.",
  "choices": ["Search the shoreline", "Follow the path"]
}
```

The `Generable` conformance is handwritten. Its schema uses string fields and an array count guide of 2–3 for choices. `GeneratedContent` conversion connects the schema to the Swift value. Hearsay therefore does not depend on extracting choice buttons from prose with string splitting.

The schema still requests choices for final chapters; the narrator discards them before creating the finished chapter. This makes the current behavior precise even though it performs some unused generation at the ending.

### Output cleanup

`cleanedProse` cuts text at certain line-start headings such as “Choices” or “Options” and removes double-asterisk markers. It does not fully parse Markdown, enforce the word limit, or guarantee that all leaked formatting and metadata are removed. The raw model response remains available in the trace even when displayed prose is cleaned.

## Streaming and model activity

The narrator calls `streamResponse`, iterates partial snapshots, then collects the finished response. A partial `ChapterDraft` treats each field as optional because fields can arrive at different times.

For live presentation, the narrator joins the currently available title and text. This is a changing snapshot of accumulated content, not a literal count of tokens received. `ModelActivity` updates its live output, start time, and event list. It retains at most **200 events**, newest first.

There are two distinct presentations:

1. During the model call, `WritingIndicator` displays real streamed output and an elapsed timer.
2. After completion, `ChapterView` can reveal stored prose with a local typewriter animation. That second animation is presentation, not a new generation request. Tapping prose reveals the rest, and Reduce Motion bypasses the animation.

The activity log is in-memory and does not survive relaunch. A `GenerationTrace` belongs to a chapter and is persisted with that chapter.

### What a trace records

A successful chapter stores model identification, start time, total elapsed duration, temperature, instructions, prompt, raw JSON, transcript-entry count, context size, and errors from earlier failed attempts. On supported systems from iOS 26.4 and Mac Catalyst 26.4, the narrator also requests token counts.

The reported token fields are counts calculated for the prompt string and raw JSON string. They are not a complete bill of all internal model usage, schema tokens, and instruction tokens. Duration includes attempts and trace work, rather than being a pure hardware inference benchmark.

The trace describes the final successful attempt plus previous error descriptions. It does not save every failed attempt's full prompt as a separate persistent trace. Failed prompts may still appear in the current activity log.

The trace and activity log make behavior inspectable. Their labels alone are not independent security proof of network isolation. For formal verification, pair source inspection with a controlled offline test.

## Retries and failure handling

| Attempt | Prompt form | Temperature | Extra instruction |
| --- | --- | --- | --- |
| 1 | Normal, including previous full chapter when available | 0.9 | Standard instructions |
| 2 | Compact, without previous full chapter | 0.7 | Standard instructions |
| 3 | Compact | 0.5 | Keep the chapter calm, kind, and suitable for all ages |

Every attempt uses a fresh session and a **900 response-token maximum**. This is an upper bound, not a target output length.

Unavailable model assets and unsupported language or locale errors are not automatically retried. Cancellation also stops retries. Other errors can proceed through the remaining attempts. After failure, a reader-facing message explains the issue and offers manual retry without changing the saved last choice.

Availability is checked when `StoryViewModel` is constructed. It distinguishes unsupported devices, disabled Apple Intelligence, assets not ready, and other unavailability. The current view model keeps this initial value, so reopening the app may be needed after changing system settings.

## Data model

| Type | Important contents | Lifetime and purpose |
| --- | --- | --- |
| `StoryPhoto` | UUID, `UIImage`, optional observations, editable names | Selected image in the active session |
| `PhotoInsight` | Labels, recognized text, face count, brightness, warmth, names | Text evidence for prompts; saved with stories |
| `StorySpark` | Protagonist, motive, twist, cast | Stable random ingredients for one playthrough |
| `ChapterRequest` | Current scene, all scenes, recap, last text, choice, tone, chapter position | Transient input for one chapter |
| `ChapterDraft` | Title, text, summary, choices | Typed model response before chapter construction |
| `Chapter` | UUID, chapter number, photo index, prose, choices, selected index, optional trace | One stored result and decision |
| `GenerationTrace` | Prompt, instructions, JSON, time, temperature, counts, retry errors | Inspectable record attached to a chapter |
| `SavedStory` | UUID, timestamps, tone, target length, narrator, spark, insights, chapters, photo data | Complete snapshot used by the Library |
| `ModelActivity.Entry` | UUID, date, kind, title, detail | Bounded live event history; not Codable persistence |

```mermaid
classDiagram
    SavedStory *-- StorySpark
    SavedStory *-- PhotoInsight
    SavedStory *-- Chapter
    Chapter *-- GenerationTrace
    ChapterRequest --> PhotoInsight
    ChapterRequest --> StorySpark
    ChapterRequest --> ChapterDraft : generation produces
```

These are value objects and nested JSON records, not relational tables. `Chapter.photoIndex` refers to the saved image array by position. No foreign-key database or cascade-delete engine is present.

## Saving, reopening, and resuming

`StoryStore` reads and writes:

```text
<Application Support>/Hearsay/stories.json
```

The file contains a JSON array of `SavedStory` values. `Data` fields use Codable's base64 representation. Images are saved as JPEG copies with a longest-side target of 900 logical points and compression quality 0.75. They are encoded once per playthrough before the first chapter and reused on subsequent saves.

The active image representation uses a higher size limit than the saved image copy. Resuming reconstructs images from those saved JPEGs rather than depending on the original Photos items remaining accessible.

A save removes any previous record with the same UUID, inserts the updated snapshot at the beginning, and rewrites the entire collection. `.atomic` reduces the risk of a partially written replacement file. `.completeFileProtection` requests platform file protection. This is not a separate app-managed encryption system.

Saving occurs after every completed chapter and immediately after a choice. There is no persisted story before the first chapter succeeds. An app closure during first-chapter generation can therefore lose the new setup.

When continuing a saved story, the view model restores the photos, observations, names, tone, length, spark, ID, creation time, and chapters. If the last chapter already has a recorded choice but the next chapter never arrived, continuation requests that next chapter. Otherwise, the reader can select an action on the last available chapter.

Read failures leave an empty collection. Decode failures also become an empty collection. Write failures are printed rather than surfaced as a durable UI error. There is no schema migration, corruption recovery, incremental database update, or storage quota in this version.

For a collection of saved stories, each write serializes the whole collection. Storage grows with image copies, prose, prompts, and traces. Reusing photos in a new playthrough creates another saved story with another set of image copies.

## State and concurrency

`StoryViewModel`, `StoryStore`, and `ModelActivity` are `@MainActor` observable classes. SwiftUI consumes their changing state through environment injection. The view model exposes three presentation stages:

```mermaid
stateDiagram-v2
    [*] --> Setup
    Setup --> Analyzing: Begin
    Analyzing --> Story: Observations and saved image copies ready
    Story --> Story: Generate or choose next chapter
    Story --> Setup: New story
    Story --> Analyzing: Replay
    Setup --> Story: Continue saved story
```

`isWriting` and `errorMessage` distinguish waiting, completion, and failure within the story stage. Image decoding and JPEG preparation use detached tasks. Within one photo, the three Vision requests are launched concurrently. The normal analysis loop processes selected photos in sequence.

A numeric `playthrough` marker changes when starting, resuming, or resetting. Results from an older playthrough are checked before they are applied. This guards against stale output replacing a newer story, but does not cancel the underlying model task.

Concurrency controls are deliberately small. They are not a general request queue or cancellation framework. Analysis can be requested both after import and before starting, and rapid UI interactions have not been exhaustively stress-tested.

## Privacy and offline behavior

Story analysis and language generation use local Apple framework calls. Hearsay contains no external story API client, account system, analytics SDK, or cloud-sync implementation.

Distinguish this from a claim that every surrounding system activity is offline:

- Apple Intelligence assets must first be installed and ready on compatible hardware.
- Selecting an image stored only in iCloud can trigger a system download.
- Exporting a trace through the share interface lets the reader intentionally send it elsewhere.
- Operating-system backups and platform services are outside this app's storage implementation.

Saved stories include names, scene descriptions, image copies, and model traces. Prompt text and raw model responses are also written with `.public` privacy annotations to the unified OS log. “Local” therefore does not mean that content is absent from device storage or diagnostic logs. Use non-sensitive sample photographs for demonstrations.

Deleting a Library entry removes it from the app's collection and rewrites the file. The app does not promise secure erasure from backups or OS logs.

## Interface implementation

| Screen | Function |
| --- | --- |
| `SetupView` | Input sources, thumbnails, optional names, tone, length, availability |
| `AnalyzingView` | Progress presentation while preparing a playthrough |
| `StoryReaderView` | Chapter stack, live writing card, errors, ending and replay |
| `ChapterView` | Image, prose, choice state, optional typewriter reveal, trace link |
| `LibraryView` | Finished and unfinished entries, rereading, continuation, deletion |
| `ActivityLogView` | Current-session status, prompts, output, errors, streaming |
| `TraceView` | Detailed per-chapter generation evidence and export |
| `Theme` | Colours, typography, common buttons and cards |

On Mac Catalyst only, `PhoneShapedWindow` and `PhoneCanvas` provide a phone-proportioned demonstration window. The logical canvas is **402 × 874 points**. The whole canvas scales uniformly using the smaller available width or height scale factor. This is a Mac build of the app; it is not an iPhone Simulator.

The iOS build uses `RootView` directly. The Mac presentation wrapper is conditionally compiled and does not replace the iOS layout.

## Build and run

### Requirements

The Xcode project targets **iOS 26.0** with Swift 6. Use Xcode 26.4 or newer for iOS builds. The deployment target remains iOS 26.0; the newer build SDK supplies the model context and token-inspection APIs used by this project. Apple Intelligence must be supported, enabled, and ready for new story generation. Check runtime availability on the intended device or simulator; an installed simulator alone does not guarantee model availability.

The checked-in `Hearsay.xcodeproj` is ready to open. `project.yml` is the XcodeGen source if the project needs regeneration.

### iOS in Xcode

1. Open `Hearsay.xcodeproj`.
2. Select the Hearsay scheme and an available iPhone simulator or physical device.
3. Configure a signing team if running on a physical device.
4. Build and run.
5. Check the narrator status before starting a demonstration.

The helper script builds, boots an available simulator, installs the app, and launches it:

```bash
scripts/run-simulator.sh
```

Pass an installed simulator name to select a device explicitly:

```bash
scripts/run-simulator.sh "iPhone 17 Pro"
```

Import sample media into a booted simulator when needed:

```bash
xcrun simctl addmedia booted /absolute/path/to/photo.jpg
```

If XcodeGen is installed, regenerate after changing `project.yml`:

```bash
xcodegen generate
```

### Mac demonstration build

```bash
scripts/run-mac.sh
```

This helper uses a macOS 26.x Command Line Tools SDK with iOS support, builds a Catalyst executable, packages it, signs it locally, and opens it. It prefers that SDK because newer SwiftUI SDKs may require compiler macro plugins available only in full Xcode.

The helper depends on the installed compiler and SDK combination. It is a local development convenience, not a portable distribution package. It closes a currently running copy before relaunching, so save demonstration work before rebuilding.

## Validation and future evaluation

### What was exercised during development

Development sessions exercised real on-device generation with landscape images, visible-text extraction, named cast prompts, reader choices, streaming output, saved traces, JSON reload, and continuation after recording a choice. The walkthrough also opened the Library and reread a completed three-chapter story.

These are functional development observations, not a controlled experimental study. No committed automated test suite or reproducible benchmark harness is currently included. This documentation update did not rerun the application or establish iPhone hardware results.

### Repeatable acceptance checks for a future report

| Check | Procedure | Expected behavior to verify |
| --- | --- | --- |
| Import | Select 1, 3, and 5 valid photos through both sources | Thumbnails load; selection limit applies |
| Landscapes | Use a lake, forest, and sunrise | Inspect scene descriptions; do not require exact labels |
| Named cast | Enter names, including duplicates | Names reach prompts; cast deduplicates |
| Lengths | Complete one story of each length | 3, 4, or 5 chapters; final chapter has no choices |
| Decision continuity | Choose an action and inspect the next prompt | Selected action and prior recap are present |
| Live output | Open activity during generation | Partial prose changes before completion |
| Trace | Open a successful chapter's trace | Prompt, instructions, JSON, and timings are available |
| Resume | Quit after a choice; reopen the saved story | Continue from saved state without replacing earlier chapters |
| Replay | Replay the same image set | A new story ID and freshly selected ingredients |
| Offline generation | Prepare assets and local photos, then disconnect networking | Verify generation under the tested system configuration |
| Unavailability | Disable model availability in an appropriate test setup | Start is disabled and a reason is shown |
| Persistence errors | Test unreadable or incompatible data in a disposable environment | Record the current empty-collection behavior and save-error limitations |

### Measurements to collect, rather than invent

For each run, record device and OS, app revision, input set, model availability, tone, length, per-chapter attempts, wall-clock time, token fields, save-file size, and whether the ending resolves the goal. Report sample size, median and spread. Keep visual classification quality, narrative quality, and UI correctness as separate evaluation dimensions.

Do not include performance figures that have not been measured. Do not present one trace duration as a general latency guarantee. No measured classification accuracy, emotion accuracy, battery cost, or speed-up percentage is claimed here.

## Limitations and future work

| Current limitation | Possible future improvement; not implemented |
| --- | --- |
| Scene labels can be generic; individual people can be missed | Better scene evidence, bounding-box-aware labels, user corrections |
| No facial expression or explicit landscape mood analysis | Optional editable atmosphere suggestions, with uncertain inference clearly labelled |
| Narrator receives text observations rather than original images | Evaluate a supported image-capable local model if appropriate |
| Prose quality and instructions can drift | Output validation, better prompt evaluation, wider test corpus |
| Current ending can remain ambiguous despite a closing instruction | Explicit narrative completion checks and bounded regeneration |
| Name fields do not associate names with specific detected faces | An explicit user-driven face-label interface |
| Whole-collection JSON and repeated image copies | Deduplicated assets, scalable persistence, migration support |
| Save failures are printed; decode failures appear as an empty Library | Visible storage errors, versioning, recovery and backup strategy |
| Activity history is session-only and logs can contain names | Optional redaction and reader-controlled diagnostic retention |
| Limited cancellation and rapid-action coverage | Owned task cancellation and serialized generation operations |
| Availability is captured at view-model creation | Refresh status after settings changes or app activation |
| Local macro/SDK compatibility is environment-specific | Standardized Xcode build checks and CI where model access permits |

Replay uses the current in-memory settings. Returning to setup retains the selected photos until they are replaced or removed. These behaviors should be described accurately in user documentation rather than assuming that “New story” always empties the image selection.

## Using this reference for a report

When a formal report is requested later, use these mappings:

| Report chapter | Starting material from this README | Additional evidence needed |
| --- | --- | --- |
| Abstract and introduction | Purpose, scope, reader experience | Final abstract length and college format |
| Requirements | Feature table, platform requirements, privacy constraints | Explicit functional and nonfunctional requirements |
| System design | Architecture, state diagram, data model | Approved diagrams and dated screenshots |
| Implementation | Vision pipeline, mapping formula, prompt schema, retries, storage | Short source excerpts tied to the submitted revision |
| Testing and results | Acceptance table and measurement plan | Completed test records and measured results |
| Discussion | Limitations, trade-offs, privacy behavior | Comparison with literature and justified alternatives |
| Conclusion and future scope | Implemented scope and future-work table | Conclusions supported by collected results |
| References and appendices | Source files, API names, scripts | Verified official API references and institution-specific citations |

The future report should distinguish a tested result, a configured value, a design intention, and a proposed extension. The current project uses JSON persistence and on-device text generation; it should not be described as using a graph database, retrieval-augmented generation, a custom-trained model, or an emotion recognition model.

### Complete source map

```text
Hearsay/
  App/
    HearsayApp.swift
    PhoneShapedWindow.swift
  Models/
    StoryModels.swift
  Services/
    PhotoAnalyzer.swift
    StoryNarrator.swift
    FoundationModelNarrator.swift
    ModelActivity.swift
    StoryStore.swift
  ViewModels/
    StoryViewModel.swift
  Views/
    RootView.swift
    SetupView.swift
    AnalyzingView.swift
    StoryReaderView.swift
    ChapterView.swift
    LibraryView.swift
    ActivityLogView.swift
    TraceView.swift
    Theme.swift
  Assets.xcassets/
Hearsay.xcodeproj/
project.yml
scripts/
  run-mac.sh
  run-simulator.sh
```
