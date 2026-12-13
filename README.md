
<p align="center">
  <img src="docs/banner.png" alt="NeoNoto app icon and banner">
</p>
<h1 align="center">NeoNoto</h1>
<p align="center">The new version of the OG Noto text editor.</p>
<p align="center">A beautiful and simple plain text editor for macOS, written in Swift.</p>

---

NeoNoto is a rebranded fork of [Noto](https://www.brunophilipe.com/software/noto) by [Bruno Philipe](https://www.brunophilipe.com), modernized to Swift 5, Swift Package Manager, and Sparkle 2. It is licensed under the GNU GPL v3 — see `LICENSE`.

## Installation

### Homebrew

```sh
brew install --cask yodeput/tap/neonoto
```

The cask installs the universal build (Apple silicon and Intel) and `brew upgrade` picks up new releases.

### Download

Grab the DMG for your Mac from the [latest release](https://github.com/yodeput/NeoNoto/releases/latest): `-arm64` for Apple silicon, `-intel` for Intel Macs, or `-universal` for both. Drag `NeoNoto.app` into `Applications`.

> Builds are ad-hoc signed and not notarized. On first launch on macOS 15+, click **Done** on the Gatekeeper alert, then open **System Settings → Privacy & Security → Open Anyway**, or run `xattr -dr com.apple.quarantine /Applications/NeoNoto.app` once in Terminal.

## Features

Some of the features in NeoNoto include:

* Customizable color themes.
* Adjustable tab width.
* Characters, words, and lines counter.
* Various encodings supported.
* Advanced indentation (multiple selection support).
* Configurable printing settings print with/without theme colors, rewrap contents to fit page at 100% zoom, show line numbers, etc...).

## Releases

Releases are built by GitHub Actions whenever a `v*` tag is pushed:

```sh
git tag v1.2.3
git push origin v1.2.3
```

The workflow builds three DMGs, **Apple silicon** (`-arm64`), **Intel** (`-intel`) and **universal**, signs each with the Sparkle EdDSA key, and publishes:

* a GitHub Release with all three `NeoNoto-<version>-{arm64,intel,universal}.dmg` downloads, and
* the appcast + release notes to GitHub Pages (`https://yodeput.github.io/NeoNoto/appcast.xml`), which the built-in Sparkle 2 updater checks automatically.

> No Apple Developer Program membership is required: builds are ad-hoc signed. A DMG downloaded through a browser is quarantined by Gatekeeper, so on first launch on macOS 15+ click **Done** → *System Settings → Privacy & Security → Open Anyway* (or run `xattr -dr com.apple.quarantine /Applications/NeoNoto.app`). The Sparkle EdDSA signature still guarantees the integrity of app updates.

The `SPARKLE_PRIVATE_KEY` repository secret holds the EdDSA private key (a backup copy is at `~/.NeoNoto-sparkle-private-key.txt`). If it is ever lost, generate a new key pair with Sparkle's `generate_keys`, update `SUPublicEDKey` in `Info.plist`, and ship it with the next release.

The appcast lists each architecture as a separate enclosure (`sparkle:os`), so the in-app updater downloads the right build for the Mac it runs on, with the universal DMG as the fallback.

Manual runs (via *workflow_dispatch*) only build and upload the three DMGs as workflow artifacts.

Custom themes are stored in `~/Library/Application Support/NeoNoto/Themes/`. If you used the original Noto, copy that folder over from `~/Library/Application Support/Noto/Themes/`.

## Under Development

This fork is maintained separately from the original Noto project.
