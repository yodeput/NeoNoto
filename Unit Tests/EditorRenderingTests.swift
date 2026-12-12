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

@Suite("Syntax colors")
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
		#expect(ThemeCatalog.themes.count == 22)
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
		try await Task.sleep(nanoseconds: 400_000_000)
		let layout = try #require(editor.layoutManager)
		#expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) != nil)
		let original = try #require(before)
		#expect(editor.textStorage?.isEqual(to: original) == true)
		editor.syntaxLanguage = .plainText
		#expect(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) == nil)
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
				let ruler = try XCTUnwrap(editor.lineNumbersView)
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
