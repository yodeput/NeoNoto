# NeoNoto

A beautiful and simple plain text editor for macOS written in Swift.

NeoNoto is a rebranded fork of [Noto](https://www.brunophilipe.com/software/noto) by [Bruno Philipe](https://www.brunophilipe.com), modernized to Swift 5, Swift Package Manager, and Sparkle 2. It is licensed under the GNU GPL v3 — see `LICENSE`.

## Features

Some of the features in NeoNoto include:

* Customizable color themes.
* Adjustable tab width.
* Characters, words, and lines counter.
* Various encodings supported.
* Advanced indentation (multiple selection support).
* Configurable printing settings print with/without theme colors, rewrap contents to fit page at 100% zoom, show line numbers, etc...).

## To-Do

Features planned to be implemented:

* Touch bar support.
* Multi-caret editing.

## Compiling the Project

To compile NeoNoto you should use a recent Xcode (26 or newer). The project uses Swift Package Manager for its dependencies (Sparkle 2), which Xcode resolves automatically — no `pod install` needed.

1. Clone the project:<br>`git clone https://github.com/brunophilipe/Noto.git`
2. Switch to the directory:<br>`cd NeoNoto/`
3. Launch the project file in Xcode:<br>`open NeoNoto.xcodeproj/ -a Xcode`
4. Select the **NeoNoto** scheme and compile using <span title="Command + R">⌘R</span>

### Notes for forks and local builds

* The project builds with ad-hoc code signing, so it compiles without a developer team. The original author's iCloud entitlements were removed for this reason — set up your own signing/capabilities in Xcode if you want to distribute a build.
* The **NeoNoto (AppStore)** scheme builds the App Store variant (sandboxed, no Sparkle updater).
* The `SUFeedURL` key was removed as part of the rebrand: before distributing signed updates you need your own appcast plus an EdDSA public key (`SUPublicEDKey`), which Sparkle 2 requires.
* Custom themes are stored in `~/Library/Application Support/NeoNoto/Themes/` (previously `Noto/Themes/` — copy that folder over if you have themes from the old app).

## Under Development

This fork is maintained separately from the original Noto project.

