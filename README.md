# Hearsay

Hearsay turns a small set of photos into a story you play through. You pick up to five images from your library. The app interprets them on device and writes a narrative one chapter at a time. At the end of each chapter you make a choice that decides where the story goes next. The same photos can produce a different story on every run. Everything runs locally: no internet connection, no external API, and no user data leaves the phone.

Honors mini project by Om Dwivedi (16010123213).

## How it works

```
PhotosPicker ──► PhotoAnalyzer (Vision) ──► PhotoInsight (text)
                                              │
            StorySpark (random per run) ──────┤
                                              ▼
              ChapterRequest ──► FoundationModelNarrator ──► ChapterDraft + GenerationTrace ──► ChapterView
                    ▲             (on-device LLM)                                         │
                    └──── reader's choice ◄────────────────────────────────────────────────┘
```

1. **Photo interpretation.** `PhotoAnalyzer` uses the Vision framework to describe each photo: scene classification (`ClassifyImageRequest`), visible text (`RecognizeTextRequest`), face count (`DetectFaceRectanglesRequest`), and brightness and warmth (`CIAreaAverage`). The on-device Foundation Models model accepts only text, so this description is what it receives.
2. **Variation.** `StorySpark` picks a random protagonist, motive and hidden twist for each playthrough. This is why replaying the same photos gives a new story.
3. **Generation.** `FoundationModelNarrator` uses `LanguageModelSession` with guided generation. `ChapterDraft` conforms to `Generable` and has a schema for title, text, summary and 2–3 choices, so the choice buttons never depend on parsing free text.
4. **Context management.** The on-device context window is small. Each chapter starts a fresh session with a compact recap (chapter summaries and the choices taken). If the context is still exceeded, the narrator retries without the previous chapter's full text.
5. **Names.** The setup screen asks who is in each photo. Named people become characters, and the first name is the main character.
6. **Retries.** If the model refuses or fails a chapter, the narrator retries up to twice with a fresh session and a shorter, gentler prompt.
7. **Proof it is Apple Intelligence.** Every chapter carries a `GenerationTrace`: the instructions and prompt sent to `SystemLanguageModel.default`, the raw guided-generation JSON it returned, generation time, prompt and output token counts, and the context window size. Tap "Written on-device by Apple Intelligence" under a chapter to see it. The same prompts and responses are written to the unified log: open Console.app and filter on subsystem `com.omdwivedi.Hearsay`. Airplane Mode does not stop it.
8. **Library.** Every story is saved after each chapter and each choice, as JSON with file protection in the app's Application Support folder (`StoryStore`). Unfinished stories can be continued from the Library.

Apple Intelligence is required. If it is unavailable (device not eligible, turned off, or model still downloading), the setup screen says why and the story cannot start.

## Project layout

```
Hearsay/
  App/HearsayApp.swift              App entry, shared state
  Models/StoryModels.swift          PhotoInsight, StoryTone, Chapter, SavedStory
  Services/PhotoAnalyzer.swift      Vision-based photo interpretation
  App/PhoneShapedWindow.swift       Mac only: phone-shaped, scalable window
  Services/StoryNarrator.swift      ChapterRequest, StorySpark, ChapterDraft
  Services/FoundationModelNarrator.swift  On-device LLM narrator, Generable schema, tracing
  Services/StoryStore.swift         Local persistence
  ViewModels/StoryViewModel.swift   Playthrough state machine
  Views/                            SwiftUI screens (setup, analyzing, reader, trace, library)
project.yml                         XcodeGen spec (generates Hearsay.xcodeproj)
scripts/run-simulator.sh            Build + launch in the iOS Simulator
```

## Requirements

- Xcode 26 or later (iOS 26 SDK, which includes Foundation Models)
- iOS 26.0+ device or simulator
- For the real on-device model: Apple silicon and Apple Intelligence turned on. On the simulator, the model works only when the host Mac has Apple Intelligence turned on.

## Run on a Mac without Xcode

The same code builds as a Mac Catalyst app. The window keeps an iPhone's shape at full screen height, and the whole interface scales with it. This needs only the Xcode Command Line Tools:

```bash
scripts/run-mac.sh
```

## Run in the iOS Simulator

Open `Hearsay.xcodeproj` in Xcode, choose an iPhone simulator, and press Run.

Or from the terminal:

```bash
scripts/run-simulator.sh
```

To add your own photos to the simulator library:

```bash
xcrun simctl addmedia booted ~/Pictures/photo1.jpg ~/Pictures/photo2.jpg
```

If you edit `project.yml`, regenerate the project with `xcodegen generate`.
