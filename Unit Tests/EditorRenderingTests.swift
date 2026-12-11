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
@testable import NeoNoto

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
