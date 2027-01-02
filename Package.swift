// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CanonCore",
    products: [.library(name: "CanonCore", targets: ["CanonCore"])],
    targets: [
        .target(name: "CanonCore", path: "Canon",
                exclude: ["CanonApp.swift", "NotebookViews.swift", "NotebookSettings.swift", "Ink.swift", "PaperMenu.swift", "NotebookController.swift", "VatViews.swift", "Assets.xcassets", "Info.plist"],
                sources: ["MarkdownNote.swift", "NotebookData.swift", "NoteFormatting.swift", "ProseMarkup.swift", "WritingVat.swift"]),
        .testTarget(name: "CanonCoreTests", dependencies: ["CanonCore"], path: "CanonCoreTests")
    ]
)
