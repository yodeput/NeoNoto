<p align="center">
  <img src="docs/icon.png" alt="NeoNoto app icon" width="128" height="128">
</p>

<h1 align="center">NeoNoto</h1>

<p align="center"><strong>The new version of the OG Noto text editor.</strong></p>

<p align="center">A beautiful and simple plain text editor for macOS, written in Swift.</p>

---

NeoNoto is a rebranded fork of [Noto](https://www.brunophilipe.com/software/noto) by [Bruno Philipe](https://www.brunophilipe.com), modernized to Swift 5, Swift Package Manager, and Sparkle 2. It is licensed under the GNU GPL v3 — see `LICENSE`.

## Features

Some of the features in NeoNoto include:

* Customizable color themes.
* Adjustable tab width.
* Characters, words, and lines counter.
* Various encodings supported.
* Advanced indentation (multiple selection support).
* Configurable printing settings print with/without theme colors, rewrap contents to fit page at 100% zoom, show line numbers, etc...).

## Compiling the Project

To compile NeoNoto you should use a recent Xcode (26 or newer). The project uses Swift Package Manager for its dependencies (Sparkle 2), which Xcode resolves automatically — no `pod install` needed.

1. Clone the project:<br>`git clone https://github.com/brunophilipe/Noto.git`
2. Switch to the directory:<br>`cd NeoNoto/`
3. Launch the project file in Xcode:<br>`open NeoNoto.xcodeproj/ -a Xcode`
4. Select the **NeoNoto** scheme and compile using <span title="Command + R">⌘R</span>

### Notes for forks and local builds

* The project builds with ad-hoc code signing, so it compiles without a developer team. The original author's iCloud entitlements were removed for this reason — set up your own signing/capabilities in Xcode if you want to distribute a build.
* The **NeoNoto (AppStore)** scheme builds the App Store variant (sandboxed, no Sparkle updater).
* Update feed: the app ships with `SUPublicEDKey` and `SUFeedURL` pointing at the GitHub Pages appcast — see [Releases](#releases) below.
* Custom themes are stored in `~/Library/Application Support/NeoNoto/Themes/` (previously `Noto/Themes/` — copy that folder over if you have themes from the old app).


## Releases

Releases are built by GitHub Actions whenever a `v*` tag is pushed:

```sh
git tag v1.2.3
git push origin v1.2.3
```

The workflow builds three DMGs, **Apple silicon** (`-arm64`), **Intel** (`-intel`) and **universal**, signs each with the Sparkle EdDSA key, and publishes:

* a GitHub Release with all three `NeoNoto-<version>-{arm64,intel,universal}.dmg` downloads, and
* the appcast + release notes to GitHub Pages (`https://yodeput.github.io/NeoNoto/appcast.xml`), which the built-in Sparkle 2 updater checks automatically.

> No Apple Developer Program membership is required: builds are ad-hoc signed. A DMG downloaded through a browser is quarantined by Gatekeeper, so on first launch right-click the app and choose **Open** (or use *System Settings → Privacy & Security → Open Anyway*). The Sparkle EdDSA signature still guarantees the integrity of app updates.

The `SPARKLE_PRIVATE_KEY` repository secret holds the EdDSA private key (a backup copy is at `~/.NeoNoto-sparkle-private-key.txt`). If it is ever lost, generate a new key pair with Sparkle's `generate_keys`, update `SUPublicEDKey` in `Info.plist`, and ship it with the next release.

The appcast lists each architecture as a separate enclosure (`sparkle:os`), so the in-app updater downloads the right build for the Mac it runs on, with the universal DMG as the fallback.

Manual runs (via *workflow_dispatch*) only build and upload the three DMGs as workflow artifacts.

## Under Development

This fork is maintained separately from the original Noto project.

