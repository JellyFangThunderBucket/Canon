# Kanōn.

<p align="center"><img src="docs/kanon-emblem.png" alt="Kanōn emblem" width="180"></p>

**the rest of the world can take notes. This is Kanōn.**

Here, we are all authors holding a pen, whether we realize it or not. Every single day you wake up and you sign your name to every moment that you will live and breathe. That's extraordinary. What you write, deserves to be made important. No other life will ever be like yours. You are original. You are loved. We need you. I hope that when you use this, you are reminded of the things that I just said. Kanōn is not an app, you are Kanōn. 

## Kanōn 0.1.6

- Tap **Notes** to search the library, browse recently opened notes or folders, and open Trash. The All notes view puts pinned notes first.
- Tap the waves above the editor to open **Vats**. Pick Indigo, Weld, or Walnut, scroll into the color, and start writing at any depth. Choose **Still** to pause the current or **Plain paper** to return to the original page.
- Open **Note actions** to find text, edit the Markdown source, share, or export. **On this page** collects headings and code blocks for quick jumps and copying.
- Use the keyboard accessory to insert a code block, format prose, and undo or redo edits. **⌘** opens the same Note actions sheet. Long-press the code block header or use its actions button for Copy, Change language, Duplicate block, and Delete block. Backspace removes an empty code block.
- Choose text sizes, appearance, and writing behavior in Settings. Export all notes as a JSON backup. Restoring a validated backup adds notes and folders and imports conflicting notes as copies.
- On the first launch after upgrading, Kanōn imports the prototype’s local note with its exact Markdown content. The app retains its bundle identifier. Install the new IPA through the same SideStore setup used for the prototype.

[Changelog](CHANGELOG.md) · [Formatting audit](docs/formatting-audit-0.1.2.md)

## Build and install from Windows

1. Open **Actions → Kanon iOS** and select a successful build.
2. Download **Kanon-0.1.6-unsigned** and extract the ZIP.
3. Open `Kanon-0.1.6-unsigned.ipa` in SideStore on your iPhone for signing and installation.

The macOS workflow builds an unsigned arm64 app for iOS 17 and later. For local development on a Mac, open `Canon.xcodeproj` and select the **Kanon** scheme. Use `swift test` for model tests and `bash scripts/build-unsigned-ipa.sh` for an unsigned device build.

[JellyFangThunderBucket](https://github.com/JellyFangThunderBucket)
