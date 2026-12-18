# SuperTranslator Body Language

iPhone app that takes a video clip of one person, learns how that person
normally looks within the clip, and shows the moments where their face or
head did something unusual, with a slow-motion replay and a hedged reading.

Everything is analysed on the phone. Nothing is uploaded.

## Status

First slice: pick a clip, analyse it, see up to five moments, replay each in
slow motion zoomed on the face. Not yet built: annotated-clip export and
sharing, paywall, usage analytics, feedback buttons.

## Layout

| Path | What it is |
|---|---|
| `BodyLanguage.xcodeproj` | Open this in Xcode 27 and run on an iPhone (iOS 27). |
| `BodyLanguage/` | The app. Every file here is compiled into it. |
| `BodyLanguage/Core/` | The analysis engine. Plain Foundation code, no Apple-only frameworks. |
| `Package.swift`, `Tests/` | Lets the engine be unit-tested with `swift test`, on a Mac or on Linux. |

## How the analysis works

1. `ClipAnalyzer` reads frames (up to 30 a second) and asks Apple Vision for
   the largest face's landmarks.
2. `FaceGeometry` turns landmarks into measurements that do not depend on
   how near or how tilted the face is (lip thickness, mouth-corner lift,
   brow height, eye opening, head angles).
3. `ClipAnalysisEngine` splits the clip at camera cuts, builds a baseline
   for each shot, and records each stretch where a measurement moves well
   outside that baseline. Blinks are counted separately.
4. Nearby observations become a moment. Moments are ranked by size and
   rarity, and the top five are kept.
5. `CueDictionary` maps the cues in a moment to a possible reading plus
   ordinary alternative explanations.

## Wording rules

The app states what was seen as a measurement and what it might mean as a
possibility with alternatives. It never claims to know a feeling or intent
and never claims to detect lying. A test enforces this for the dictionary.

## Reused from the Dog Translator app

`VideoPickerView` (unchanged), `DesignSystem` and `VideoPlayerManager`
(adapted), the Home → Analysing → Results flow, and the Xcode project
settings.
