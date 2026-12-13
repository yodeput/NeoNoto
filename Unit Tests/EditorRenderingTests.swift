//
//  EditorRenderingTests.swift
//  Unit Tests
//
//  Created by Bruno Philipe on 26/3/17.
//  Copyright © 2017 Bruno Philipe. All rights reserved.
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

import XCTest
import Testing
@testable import NeoNoto

extension SerializedAppKitTests
{
@Suite("Syntax colors", .serialized)
struct SyntaxColorTests
{
	@Test(arguments: EditorLanguage.allCases.filter { $0 != .plainText })
	func languageSamplesProduceValidTokens(_ language: EditorLanguage)
	{
		let sample = language.sample
		let tokens = SyntaxHighlighter.tokens(in: sample, language: language)
		#expect(!tokens.isEmpty)
		for token in tokens {
			#expect(token.range.location != NSNotFound)
			#expect(NSMaxRange(token.range) <= sample.utf16.count)
		}
	}

	@Test func commentsAndStringsProtectTheirContents()
	{
		let source = "// let fake = 42\nlet value = \"return 123\"\n"
		let tokens = SyntaxHighlighter.tokens(in: source, language: .swift)
		#expect(tokens.filter { $0.kind == .comment }.count == 1)
		#expect(tokens.filter { $0.kind == .string }.count == 1)
		#expect(tokens.filter { $0.kind == .keyword }.count == 1)
		#expect(tokens.filter { $0.kind == .number }.isEmpty)
		#expect(SyntaxHighlighter.tokens(in: source, language: .plainText).isEmpty)
	}

	@Test func detectionAndUnicodeRanges()
	{
		#expect(EditorLanguage.detect(url: URL(fileURLWithPath: "/tmp/NOTE.TSX")) == .typescript)
		#expect(EditorLanguage.detect(url: URL(fileURLWithPath: "/tmp/notes.txt")) == .plainText)
		#expect(EditorLanguage.detect(url: nil) == .plainText)
		let source = "😀 let greeting = \"こんにちは\""
		let tokens = SyntaxHighlighter.tokens(in: source, language: .swift)
		#expect(tokens.first?.range.location == 3)
		#expect(tokens.last.map { (source as NSString).substring(with: $0.range) } == "\"こんにちは\"")
	}

	@Test func commonExtensionsAndSpecialFilenames()
	{
		let examples: [(String, EditorLanguage)] = [
			("main.go", .go), ("go.mod", .go), ("workflow.YML", .yaml), ("config.yaml", .yaml),
			("lib.rs", .rust), ("Cargo.toml", .toml), ("query.sql", .sql), ("icon.svg", .xml),
			("App.java", .java), ("main.c", .c), ("main.hpp", .cpp), ("App.cs", .csharp),
			("App.mm", .objectiveC), ("index.php", .php), ("main.rb", .ruby), ("build.gradle.kts", .kotlin),
			("app.dart", .dart), ("init.lua", .lua), ("script.pl", .perl), ("analysis.R", .r),
			("main.scala", .scala), ("script.ps1", .powershell), ("Dockerfile", .dockerfile),
			("Dockerfile.dev", .dockerfile), ("Makefile", .makefile), ("Gemfile", .ruby),
			(".env.local", .ini), (".editorconfig", .ini), (".zshrc", .shell),
			("change.patch", .diff), ("data.tsv", .csv), ("schema.gql", .graphql),
			("service.proto", .protobuf), ("main.tf", .terraform), ("main.asm", .assembly),
			("paper.tex", .latex), ("App.vue", .html), ("App.svelte", .html),
			("style.scss", .css), ("settings.jsonc", .json), ("notes.txt", .plainText)
		]
		for (filename, language) in examples {
			#expect(EditorLanguage.detect(url: URL(fileURLWithPath: "/tmp/" + filename)) == language)
		}
	}

	@Test func configurationKeysCommentsAndCaseInsensitiveSQL()
	{
		let yaml = "# settings\nname: \"https://example.com\"\nenabled: true\nport: 8080"
		let tokens = SyntaxHighlighter.tokens(in: yaml, language: .yaml)
		#expect(tokens.filter { $0.kind == .comment }.count == 1)
		#expect(tokens.filter { $0.kind == .type }.count == 3)
		#expect(tokens.filter { $0.kind == .string }.count == 1)
		let sql = SyntaxHighlighter.tokens(in: "select title FROM notes where count > 42 -- comment", language: .sql)
		#expect(sql.filter { $0.kind == .keyword }.count == 3)
		#expect(sql.filter { $0.kind == .comment }.count == 1)
		let go = SyntaxHighlighter.tokens(in: "package main\nfunc main() { /* return false */ println(\"true\") }", language: .go)
		#expect(go.filter { $0.kind == .keyword }.count == 2)
		#expect(go.filter { $0.kind == .comment }.count == 1)
	}

	@Test @MainActor func presetsSurviveCustomizationAndExport() throws
	{
		#expect(ThemeCatalog.themes.count == 12)
		for theme in ThemeCatalog.themes {
			let name = try #require(theme.preferenceName)
			let restored = try #require(ConcreteEditorTheme.getWithPreferenceName(name))
			#expect(restored.syntaxPalette.serialized == theme.syntaxPalette.serialized)
			let custom = UserEditorTheme(customizingTheme: theme)
			let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("plist")
			defer { try? FileManager.default.removeItem(at: url) }
			custom.exportThemeTo(url: url)
			let imported = try #require(UserEditorTheme(fromFile: url))
			#expect(imported.syntaxPalette.serialized == theme.syntaxPalette.serialized)
		}
	}

	@Test @MainActor func coloringDoesNotEditStorageAndPlainTextClearsColors() async throws
	{
		let editor = EditorView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
		editor.string = "let count = 42"
		editor.syntaxLanguage = .swift
		editor.configureSyntax(theme: DarkEditorTheme())
		let before = try #require(editor.textStorage).copy() as? NSAttributedString
		let layout = try #require(editor.layoutManager)
		let deadline = Date().addingTimeInterval(5.0)
		while layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil && Date() < deadline {
			try await Task.sleep(nanoseconds: 25_000_000)
		}
		#expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
		let original = try #require(before)
		#expect(editor.textStorage?.isEqual(to: original) == true)
		editor.syntaxLanguage = .plainText
		#expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil)
	}
}
}

@MainActor
class EditorRenderingTests: XCTestCase
{
	func testDocumentTextRemainsVisibleWhenLineNumbersAreToggled() throws
	{
		let originalTheme = Preferences.instance.editorTheme
		Preferences.instance.editorTheme = LightEditorTheme()
		defer { Preferences.instance.editorTheme = originalTheme }
		let document = Document()
		document.makeWindowControllers()
		defer { document.close() }

		let window = try XCTUnwrap(document.window)
		let editor = try XCTUnwrap(window.textView)
		let content = try XCTUnwrap(window.contentView)
		let text = "Visible first line\nVisible second line\n"
		editor.string = text
		window.makeKeyAndOrderFront(nil)

		for showsLineNumbers in [false, true, false, true]
		{
			editor.lineNumbersVisible = showsLineNumbers
			content.layoutSubtreeIfNeeded()
			window.displayIfNeeded()
			XCTAssertEqual(editor.string, text)
			XCTAssertNotNil(editor.invisiblesLayoutManager, "The ruler needs the editor's custom layout manager.")
			XCTAssertTrue(editor.textStorage is MetricsTextStorage)

			let region = editor.convert(editor.visibleRect, to: content)
			let image = try XCTUnwrap(content.bitmapImageRepForCachingDisplay(in: region))
			content.cacheDisplay(in: region, to: image)
			let background = try XCTUnwrap(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
			let expected = try XCTUnwrap(editor.backgroundColor.usingColorSpace(.deviceRGB))
			XCTAssertEqual(background.redComponent, expected.redComponent, accuracy: 0.02, "The editor background must reach the window with line numbers \(showsLineNumbers).")
			XCTAssertEqual(background.greenComponent, expected.greenComponent, accuracy: 0.02)
			XCTAssertEqual(background.blueComponent, expected.blueComponent, accuracy: 0.02)
			if showsLineNumbers {
				let scroll = try XCTUnwrap(editor.enclosingScrollView)
				let ruler = try XCTUnwrap(editor.lineNumbersView)
				let editorInScroll = scroll.convert(editor.bounds, from: editor)
				XCTAssertGreaterThanOrEqual(editorInScroll.minX, ruler.frame.maxX - 0.5, "Line numbers gutter must shift the editor right instead of overlapping it.")
				let gutterImage = try XCTUnwrap(ruler.bitmapImageRepForCachingDisplay(in: ruler.bounds))
				ruler.cacheDisplay(in: ruler.bounds, to: gutterImage)
				for x in [gutterImage.pixelsWide / 2, gutterImage.pixelsWide - 1] {
					let gutter = try XCTUnwrap(gutterImage.colorAt(x: x, y: gutterImage.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
					XCTAssertEqual(gutter.redComponent, expected.redComponent, accuracy: 0.02)
					XCTAssertEqual(gutter.greenComponent, expected.greenComponent, accuracy: 0.02)
					XCTAssertEqual(gutter.blueComponent, expected.blueComponent, accuracy: 0.02)
				}
			}
		}
	}
}

extension SerializedAppKitTests
{
@Suite("Editor minimap", .serialized)
struct MinimapRenderingTests
{
	@Test func snapshotExtractsTokenRunsUnicodeColumnsAndLandmarks()
	{
		let source = [
			"// MARK: - Lifecycle",
			"\tlet 🚀 = \"launch\"",
			"func start() {",
			"    // TODO: Wire delegate",
			"    return",
			"}"
		].joined(separator: "\n")

		let tokens = SyntaxHighlighter.tokens(in: source, language: .swift)
		let snapshot = MinimapSnapshot.build(text: source, tokens: tokens, language: .swift, tabWidth: 4)

		#expect(snapshot.lines.count == 6)
		#expect(snapshot.landmarks.count == 2)
		#expect(snapshot.landmarks[0].lineIndex == 0)
		#expect(snapshot.landmarks[0].landmark == MinimapLandmark(title: "Lifecycle", kind: .mark(hasSeparator: true)))
		#expect(snapshot.landmarks[0].landmark.kind.hasTopSeparator)
		#expect(snapshot.landmarks[1].lineIndex == 3)
		#expect(snapshot.landmarks[1].landmark == MinimapLandmark(title: "TODO: Wire delegate", kind: .annotation))

		// Tab on line 1 advances starting run to visual column 4; emoji surrogate pair occupies 1 column.
		#expect(snapshot.lines[1].runs.first?.column == 4)
		#expect(snapshot.lines[1].runs.contains { $0.tokenKind == .keyword })
		#expect(snapshot.lines[1].runs.contains { $0.tokenKind == .string })

		let todoLocation = (source as NSString).range(of: "TODO").location
		#expect(snapshot.lineIndex(forCharacterIndex: todoLocation) == 3)
		#expect(snapshot.landmarkForHover(atLine: 4, includeEnclosingSection: false, tolerance: 0) == nil)
		#expect(snapshot.landmarkForHover(atLine: 4, includeEnclosingSection: true, tolerance: 0)?.landmark.title == "TODO: Wire delegate")
		#expect(snapshot.landmarkForHover(atLine: 2, includeEnclosingSection: true, tolerance: 0)?.landmark.title == "Lifecycle")
	}

	@Test func markdownHeadingsIgnoreCodeFencesAndObjectiveCSupportsPragmaMark()
	{
		let markdown = [
			"# Overview",
			"```swift",
			"# Not a heading inside fence",
			"```",
			"### Details ###"
		].joined(separator: "\n")
		let mdSnapshot = MinimapSnapshot.build(
			text: markdown,
			tokens: SyntaxHighlighter.tokens(in: markdown, language: .markdown),
			language: .markdown
		)
		#expect(mdSnapshot.landmarks.map { $0.landmark.title } == ["Overview", "Details"])
		#expect(mdSnapshot.landmarks.map { $0.landmark.kind } == [.heading(level: 1), .heading(level: 3)])

		let objc = "#pragma mark - Table Data Source\n- (void)reload {}\n"
		let objcSnapshot = MinimapSnapshot.build(
			text: objc,
			tokens: SyntaxHighlighter.tokens(in: objc, language: .objectiveC),
			language: .objectiveC
		)
		#expect(objcSnapshot.landmarks.count == 1)
		#expect(objcSnapshot.landmarks.first?.landmark == MinimapLandmark(title: "Table Data Source", kind: .mark(hasSeparator: true)))
	}

	@Test @MainActor func minimapClipsDirtyRectScrubsViewportAndShowsLandmarkCallout() throws
	{
		let previousShowsMinimap = Preferences.instance.showsMinimap
		Preferences.instance.showsMinimap = true
		defer { Preferences.instance.showsMinimap = previousShowsMinimap }

		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let window = try #require(session.windowController.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}

		window.setFrame(NSRect(x: 80, y: 80, width: 960, height: 540), display: true)
		session.showWindow()

		let controller = document.prepareEditor()
		let editor = try #require(controller.textView)
		let minimap = try #require(controller.minimapView)
		let callout = try #require(controller.minimapCalloutView)
		let scroll = try #require(editor.enclosingScrollView)

		var lines = (0..<240).map { "let item\($0) = \($0) * 2" }
		lines[120] = "// MARK: - Middle Section"
		editor.syntaxLanguage = .swift
		editor.string = lines.joined(separator: "\n")
		editor.rebuildMinimapSnapshotNow()
		window.contentView?.superview?.layoutSubtreeIfNeeded()

		#expect(minimap.snapshot.lines.count == 240)
		#expect(!minimap.isHidden)

		// Verify rendering into a cached bitmap and bounded clipping when given an oversized dirtyRect.
		let bitmap = try #require(minimap.bitmapImageRepForCachingDisplay(in: minimap.bounds))
		minimap.cacheDisplay(in: minimap.bounds, to: bitmap)
		#expect(bitmap.pixelsWide >= Int(EditorMinimapView.preferredWidth))

		let canvas = NSBitmapImageRep(
			bitmapDataPlanes: nil,
			pixelsWide: 300,
			pixelsHigh: 700,
			bitsPerSample: 8,
			samplesPerPixel: 4,
			hasAlpha: true,
			isPlanar: false,
			colorSpaceName: .deviceRGB,
			bytesPerRow: 0,
			bitsPerPixel: 0
		)
		let graphicsContext = try #require(canvas.flatMap { NSGraphicsContext(bitmapImageRep: $0) })
		NSGraphicsContext.saveGraphicsState()
		NSGraphicsContext.current = graphicsContext
		minimap.draw(NSRect(x: -200, y: -200, width: 1200, height: 2000))
		NSGraphicsContext.restoreGraphicsState()
		// Pixels outside minimap.bounds (x >= 96) in the raw context must remain untouched transparent zeroes.
		let outsideColor = try #require(canvas?.colorAt(x: 220, y: 200))
		#expect(outsideColor.alphaComponent == 0)

		// Click outside the lens on the MARK line to jump-scroll the editor.
		let initialOriginY = scroll.contentView.bounds.origin.y
		let markY = minimap.yPosition(forLine: 120) + 1.0
		minimap.handlePointerDown(at: NSPoint(x: 40, y: markY))
		minimap.handlePointerUp(at: NSPoint(x: 40, y: markY))
		#expect(scroll.contentView.bounds.origin.y > initialOriginY + 100)

		// Drag the viewport lens back toward the top.
		let lensBeforeDrag = minimap.viewportLensRect()
		let grabPoint = NSPoint(x: lensBeforeDrag.midX, y: lensBeforeDrag.midY)
		minimap.handlePointerDown(at: grabPoint)
		minimap.handlePointerDragged(at: NSPoint(x: grabPoint.x, y: minimap.trackRect.minY + 4))
		minimap.handlePointerUp(at: NSPoint(x: grabPoint.x, y: minimap.trackRect.minY + 4))
		#expect(scroll.contentView.bounds.origin.y < initialOriginY + 20)

		// Hover over the MARK line and verify the floating landmark callout appears to the left of the minimap.
		let updatedMarkY = minimap.yPosition(forLine: 120) + 1.0
		minimap.updateHoverState(at: NSPoint(x: 32, y: updatedMarkY), modifiers: [])
		#expect(!callout.isHidden)
		#expect(callout.title == "Middle Section")
		#expect(callout.frame.maxX <= minimap.frame.minX - 4)
		#expect(callout.hitTest(NSPoint(x: callout.bounds.midX, y: callout.bounds.midY)) == nil)
	}
}
}
