<div align="center">

# canon.

**Knowledge worth keeping.**

![Platform](https://img.shields.io/badge/platform-iOS-702632)
![Language](https://img.shields.io/badge/language-Swift-F05138)
![Version](https://img.shields.io/badge/version-0.1.0-702632)
![Status](https://img.shields.io/badge/status-in_development-orange)

</div>

## About

Canon is a native iOS notebook for curious minds.

Write naturally. Capture knowledge. Insert code without interrupting your thoughts.

Three backticks. A code box appears.

## Features

Planned for the initial release:

- Live Markdown editing
- Inline, editable code blocks
- Syntax highlighting
- Individual code-copy buttons
- Local storage
- Automatic saving
- Markdown export
- Offline functionality

## Philosophy

No accounts. No advertisements. No unnecessary complexity.

Your notes. Your files. Your knowledge.

## Development

Built with Swift and SwiftUI.

## Author

[JellyFangThunderBucket](https://github.com/JellyFangThunderBucket)

## Canon 0.1.0

Canon opens to a single local note. Type three backticks at the start of a line
to open a code box. Enter a language or leave it blank, then press Return.
Three backticks alone on a code line send the cursor back to prose. Use the
keyboard’s code button to insert a box, or to leave one without typing a fence.
Tap any text to edit it. Tap a code box’s language to change its highlighting.

Use Markdown headings, lists, bold, italics, and inline backticks to structure
prose. Formatting is rendered next to the live code boxes. The prose section
under the caret exposes its Markdown markers so you can change them in place.
Use the share button to export the current source as `Canon.md`.

### Build from GitHub on Windows

1. Open **Actions → Canon iOS** and select a run. To start a new run, use
   **Run workflow** once the workflow is on the default branch.
2. Download **Canon-0.1.0-unsigned** from the run’s artifacts and extract the
   ZIP. The file inside is `Canon-0.1.0-unsigned.ipa`.
3. On the iPhone, open the IPA in a configured SideStore installation for signing
   and installation. If prompted, enable Developer Mode. Canon’s build uses
   neither an Apple signing certificate nor a paid developer membership.

Canon targets iPhone on iOS 17 and later. On a Mac with Xcode, open
`Canon.xcodeproj` and choose the shared **Canon** scheme to run in Simulator.
Run `swift test` for the Markdown model tests or
`bash scripts/build-unsigned-ipa.sh` to produce the unsigned device archive.
