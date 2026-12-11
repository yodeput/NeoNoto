//
//  Unit_Tests.swift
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


@MainActor
final class NativeDocumentLayoutTests: XCTestCase
{
	func testSidebarCollapsePreservesEditorAndHUDLayout() throws
	{
		let previousMode = Preferences.instance.infoBarMode
		Preferences.instance.infoBarMode = .hud
		defer { Preferences.instance.infoBarMode = previousMode }
		let document = Document()
		document.makeWindowControllers()
		defer { document.close() }
		let window = try XCTUnwrap(document.window)
		let editor = try XCTUnwrap(window.textView)
		let split = try XCTUnwrap(window.documentSplitViewController)
		let pane = try XCTUnwrap(window.editorPane)
		let sidebar = try XCTUnwrap(split.splitViewItems.first)
		window.setContentSize(NSSize(width: 760, height: 413))
		sidebar.isCollapsed = false
		window.contentView?.layoutSubtreeIfNeeded()
		XCTAssertFalse(sidebar.isCollapsed)
		XCTAssertTrue(window.toolbar?.items.contains { $0.itemIdentifier.rawValue == "Window.ToggleSidebar" } == true)

		XCTAssertEqual(window.toolbar?.items.first?.itemIdentifier.rawValue, "Window.ToggleSidebar")
		XCTAssertEqual(split.splitViewItems.count, 2)
		XCTAssertTrue(split.parent === window.contentViewController)
		let text = "First line\n" + String(repeating: "Wrapped content with a long paragraph. ", count: 40) + "\nLast line\n"
		editor.string = text
		window.makeKeyAndOrderFront(nil)
		for collapsed in [true, false, true, false] {
			sidebar.isCollapsed = collapsed
			window.contentView?.layoutSubtreeIfNeeded()
			XCTAssertEqual(editor.string, text)
			let card = try XCTUnwrap(pane.superview as? BackgroundView)
			let panel = try XCTUnwrap(card.superview)
			XCTAssertEqual(card.frame.minX, 4, accuracy: 0.5)
			XCTAssertEqual(panel.bounds.maxX - card.frame.maxX, 4, accuracy: 0.5)
			XCTAssertEqual(card.frame.minY, 4, accuracy: 0.5)
			XCTAssertEqual(panel.bounds.maxY - card.frame.maxY, 4, accuracy: 0.5)
			XCTAssertEqual(card.layer?.cornerRadius, 10)
			XCTAssertTrue(editor.enclosingScrollView?.isDescendant(of: pane) == true)
			let hud = try XCTUnwrap(window.currentInfoBarController as? HUDInfoBarController)
			XCTAssertTrue(hud.view.superview === pane)
			let encoding = try XCTUnwrap(hud.contentContainerView?.subviews.compactMap { $0 as? NSTextField }.first { $0.toolTip == "Unicode (UTF-8)" })
			XCTAssertGreaterThanOrEqual(encoding.frame.width, encoding.intrinsicContentSize.width - 1, "A wide editor must show the complete encoding before the HUD starts truncating it.")
			XCTAssertGreaterThan(hud.view.frame.height, 20)
			XCTAssertGreaterThan(hud.view.frame.width, 100)
			XCTAssertEqual(hud.view.frame.midX, pane.bounds.midX, accuracy: 0.5, "The HUD must be centered on the editor, independently of the sidebar.")
			let visibleHUD = try XCTUnwrap(hud.contentContainerView)
			let visibleFrame = visibleHUD.convert(visibleHUD.bounds, to: window.contentView)
			let editorFrame = pane.convert(pane.bounds, to: window.contentView)
			XCTAssertEqual(visibleFrame.midX, editorFrame.midX, accuracy: 0.5, "The visible HUD content must be centered in window coordinates too.")
			XCTAssertGreaterThanOrEqual(hud.view.frame.minX, 15)
			XCTAssertLessThanOrEqual(hud.view.frame.maxX, pane.bounds.width - 15)
		}
		sidebar.isCollapsed = true
		window.setContentSize(NSSize(width: 340, height: 300))
		window.contentView?.layoutSubtreeIfNeeded()
		XCTAssertEqual(window.contentView?.bounds.width ?? 0, window.frame.width, accuracy: 0.5, "The translucent shell must fit the actual window width.")
		XCTAssertGreaterThanOrEqual(pane.bounds.width, 280)
		XCTAssertEqual(editor.string, text)
		let scroll = try XCTUnwrap(editor.enclosingScrollView)
		XCTAssertTrue(scroll.automaticallyAdjustsContentInsets)
		XCTAssertLessThanOrEqual(editor.frame.width, scroll.contentView.bounds.width, "The editor must wrap to the narrow pane.")
		// AppKit can report a visible rect beyond the view's bounds when rulers overlay the clip view.
		XCTAssertEqual(editor.visibleRect.intersection(editor.bounds).width, editor.bounds.width, accuracy: 1, "The complete wrapped line width must remain visible beside the ruler.")
		for location in [0, (text as NSString).length] {
			editor.scrollRangeToVisible(NSRange(location: location, length: 0))
			window.contentView?.layoutSubtreeIfNeeded()
			let caret = editor.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
			let viewport = window.convertToScreen(scroll.convert(scroll.bounds, to: nil))
			XCTAssertTrue(viewport.intersects(caret), "First and last lines must remain reachable.")
			if location == 0 {
				XCTAssertLessThanOrEqual(caret.maxY, window.convertToScreen(window.contentLayoutRect).maxY + 1, "The first line must clear the toolbar.")
			} else {
				let hud = try XCTUnwrap(window.currentInfoBarController as? HUDInfoBarController)
				let hudFrame = window.convertToScreen(pane.convert(hud.view.frame, to: nil))
				XCTAssertGreaterThanOrEqual(caret.minY, hudFrame.maxY, "The last line must clear the floating HUD.")
			}
		}
	}

	func testFloatingShellFollowsWindowWidthWithoutARequiredWidthLock() throws
	{
		let session = DocumentSession()
		let window = try XCTUnwrap(session.windowController.window)
		defer { window.orderOut(nil) }
		window.makeKeyAndOrderFront(nil)
		let content = try XCTUnwrap(window.contentView)
		XCTAssertFalse(content.constraintsAffectingLayout(for: .horizontal).contains { $0.identifier == "ShellWindowWidth" })
		XCTAssertEqual(content.fittingSize.width, 0, accuracy: 0.5, "Content must not impose a preferred width on the native window.")
		XCTAssertTrue(window.styleMask.contains(.resizable))
		XCTAssertEqual(window.toolbarStyle, .unified)
		XCTAssertEqual(window.titleVisibility, .hidden)
		XCTAssertTrue(window.toolbar?.allowsUserCustomization == true)
		XCTAssertTrue(window.toolbar?.autosavesConfiguration == true)
		XCTAssertEqual(window.toolbar?.displayMode, .iconOnly)
		XCTAssertTrue(session.windowController.toolbarAllowedItemIdentifiers(try XCTUnwrap(window.toolbar)).contains(.init("Editor.LineNumbers")))
		XCTAssertTrue(session.windowController.toolbarDefaultItemIdentifiers(try XCTUnwrap(window.toolbar)).contains(.init("Editor.Indentation")))
		XCTAssertGreaterThan(window.maxSize.width, 1100)
		let toggle = try XCTUnwrap(window.toolbar?.items.first { $0.itemIdentifier.rawValue == "Window.ToggleSidebar" })
		XCTAssertTrue(toggle.isEnabled)
		let sidebar = try XCTUnwrap(session.windowController.splitViewController.splitViewItems.first)
		let initial = sidebar.isCollapsed
		XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(toggle.action), to: toggle.target, from: toggle))
		XCTAssertNotEqual(sidebar.isCollapsed, initial)
		XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(toggle.action), to: toggle.target, from: toggle))
		XCTAssertEqual(sidebar.isCollapsed, initial)
		for collapsed in [false, true] {
			session.windowController.splitViewController.splitViewItems.first?.isCollapsed = collapsed
			for width in [900.0, 620.0, 1100.0] {
				window.setContentSize(NSSize(width: width, height: 500))
				content.layoutSubtreeIfNeeded()
				XCTAssertEqual(window.frame.width, width, accuracy: 0.5)
				XCTAssertEqual(content.bounds.width, width, accuracy: 0.5)
				let card = session.windowController.floatingPanelController.cardView
				let panel = try XCTUnwrap(card.superview)
				XCTAssertEqual(card.frame.minX, 4, accuracy: 0.5)
				XCTAssertEqual(panel.bounds.maxX - card.frame.maxX, 4, accuracy: 0.5)
				let inner = session.windowController.floatingPanelController
				XCTAssertTrue(inner.headerView.isDescendant(of: card))
				XCTAssertEqual(inner.headerView.frame.maxY, card.bounds.maxY, accuracy: 0.5, "The inner header must start at the top of the card at these widths.")
				let titleFrame = inner.titleField.convert(inner.titleField.bounds, to: card)
				XCTAssertGreaterThanOrEqual(titleFrame.minX, 12)
				XCTAssertLessThanOrEqual(titleFrame.maxY, card.bounds.maxY - 12)
				XCTAssertNotEqual(session.windowController.splitViewController.splitViewItems.first?.behavior, .sidebar)
			}
		}
	}

	func testRecentFilesUseInjectedHistoryAndOpenHandler() throws
	{
		let historyBefore = NSDocumentController.shared.recentDocumentURLs
		let sidebar = RecentFilesSidebarController()
		sidebar.draftDocuments = { [] }
		sidebar.openDocuments = { [] }
		sidebar.activeDocument = { nil }
		let urls = [URL(fileURLWithPath: "/tmp/NeoNoto-recent-alpha.txt"), URL(fileURLWithPath: "/tmp/NeoNoto-recent-beta.txt")]
		var history = urls
		var opened: URL?
		sidebar.recentURLs = { history }
		sidebar.openURL = { opened = $0 }
		_ = sidebar.view
		XCTAssertEqual(sidebar.urls, urls)
		sidebar.tableView.selectRowIndexes(IndexSet(integer: try XCTUnwrap(sidebar.row(for: urls[1]))), byExtendingSelection: false)
		sidebar.openSelectedFile(nil)
		XCTAssertEqual(opened, urls[1])
		history.reverse()
		sidebar.refresh()
		XCTAssertEqual(sidebar.tableView.selectedRow, sidebar.row(for: urls[1]), "Refreshing preserves the selected file, even when history reorders.")
		history = [urls[0]]
		sidebar.refresh()
		XCTAssertEqual(sidebar.tableView.selectedRow, -1, "Removing a recent file must not select a different file at the same row.")
		history = []
		sidebar.refresh()
		XCTAssertEqual(sidebar.urls.count, 0)
		opened = nil
		sidebar.openSelectedFile(nil)
		XCTAssertNil(opened)
		XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
	}

	func testSidebarSearchFooterActionsAndKeyboardNavigation() throws
	{
		let historyBefore = NSDocumentController.shared.recentDocumentURLs
		let sidebar = RecentFilesSidebarController()
		sidebar.draftDocuments = { [] }
		sidebar.openDocuments = { [] }
		sidebar.activeDocument = { nil }
		let history = (0..<100).map { URL(fileURLWithPath: "/tmp/NeoNoto-item\($0).txt") }
		sidebar.recentURLs = { history }
		var newCount = 0
		var settingsCount = 0
		sidebar.newDocument = { newCount += 1 }
		sidebar.showSettings = { settingsCount += 1 }
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		window.contentViewController = sidebar
		defer { window.close() }
		sidebar.view.layoutSubtreeIfNeeded()
		XCTAssertEqual(sidebar.urls.count, 100)
		let footerFrame = sidebar.footerView.frame
		sidebar.tableView.scrollRowToVisible(try XCTUnwrap(sidebar.row(for: history[99])))
		sidebar.view.layoutSubtreeIfNeeded()
		XCTAssertEqual(sidebar.footerView.frame, footerFrame, "The footer must stay fixed while recent files scroll.")
		sidebar.searchField.stringValue = "ITEM99"
		XCTAssertTrue(sidebar.searchField.sendAction(sidebar.searchField.action, to: sidebar.searchField.target))
		XCTAssertEqual(sidebar.urls, [history[99]])
		sidebar.searchField.stringValue = ""
		XCTAssertTrue(sidebar.searchField.sendAction(sidebar.searchField.action, to: sidebar.searchField.target))
		XCTAssertEqual(sidebar.urls, history)
		XCTAssertTrue(sidebar.control(sidebar.searchField, textView: NSTextView(), doCommandBy: #selector(NSResponder.moveDown(_:))))
		XCTAssertEqual(sidebar.tableView.selectedRow, sidebar.row(for: history[0]))
		XCTAssertTrue(window.firstResponder === sidebar.tableView)
		sidebar.newDocumentButton.performClick(nil)
		sidebar.settingsButton.performClick(nil)
		XCTAssertEqual(newCount, 1)
		XCTAssertEqual(settingsCount, 1)
		let cell = try XCTUnwrap(sidebar.tableView(sidebar.tableView, viewFor: sidebar.tableView.tableColumns.first, row: try XCTUnwrap(sidebar.row(for: history[0]))) as? NSTableCellView)
		XCTAssertEqual(cell.imageView?.contentTintColor, .systemBlue)
		cell.backgroundStyle = .emphasized
		XCTAssertEqual(cell.imageView?.contentTintColor, .alternateSelectedControlTextColor)
		XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
	}

	func testStartupShowsDocumentlessWelcomeWithoutCreatingADocument() throws
	{
		let delegate = try XCTUnwrap(NSApp.delegate as? AppDelegate)
		let documentsBefore = NSDocumentController.shared.documents.count
		let activeBefore = DocumentSession.shared.activeDocument
		let historyBefore = NSDocumentController.shared.recentDocumentURLs
		XCTAssertFalse(delegate.applicationShouldOpenUntitledFile(NSApp))
		let welcome = try XCTUnwrap(delegate.welcomeWindowController)
		let window = try XCTUnwrap(welcome.window)
		defer { if activeBefore == nil { window.orderOut(nil) } }
		if let activeBefore = activeBefore {
			XCTAssertTrue(welcome.document as? Document === activeBefore, "An explicit open or restored document must be preserved at launch.")
			XCTAssertEqual(NSDocumentController.shared.documents.count, documentsBefore)
			XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
			return
		}
		let originalProvider = welcome.recentFilesController.recentURLs
		defer { welcome.recentFilesController.recentURLs = originalProvider }
		for history in [[], [URL(fileURLWithPath: "/tmp/NeoNoto-startup-recent.txt")]] {
			welcome.recentFilesController.recentURLs = { history }
			welcome.recentFilesController.refresh()
			XCTAssertFalse(delegate.applicationShouldOpenUntitledFile(NSApp))
			XCTAssertTrue(window.isVisible)
			XCTAssertNil(welcome.document, "The launch host must not create a hidden unsaved document.")
			XCTAssertEqual(welcome.recentFilesController.urls, history)
			XCTAssertEqual(NSDocumentController.shared.documents.count, documentsBefore)
			XCTAssertNil(window.attachedSheet)
		}
		XCTAssertTrue(welcome.splitViewController.parent === window.contentViewController)
		XCTAssertEqual(welcome.splitViewController.splitViewItems.count, 2)
		XCTAssertTrue(window.toolbar?.items.contains { $0.itemIdentifier.rawValue == "Window.ToggleSidebar" } == true)
		XCTAssertTrue(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true))
		if documentsBefore == 0 {
			XCTAssertFalse(delegate.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false))
		}
		XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
	}

	func testHUDUsesNativeMaterialAndTruncatesEncodingFirst() throws
	{
		let hud = HUDInfoBarController.make()
		let host = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 80))
		let view = hud.view
		host.addSubview(view)
		NSLayoutConstraint.activate([
			view.centerXAnchor.constraint(equalTo: host.centerXAnchor),
			view.centerYAnchor.constraint(equalTo: host.centerYAnchor),
			view.widthAnchor.constraint(equalToConstant: 260)
		])
		hud.setCharactersCount("100 Characters")
		hud.setWordsCount("20 Words")
		hud.setLinesCount("3 Lines")
		hud.setEncoding("Unicode (UTF-8), long encoding description")
		host.layoutSubtreeIfNeeded()
		if #available(macOS 26.0, *) {
			let glass = try XCTUnwrap(view.subviews.first { $0 is NSGlassEffectView } as? NSGlassEffectView)
			XCTAssertTrue(glass.contentView === hud.contentContainerView)
			XCTAssertEqual(glass.style, .regular)
		} else {
			XCTAssertTrue(view.subviews.contains { $0 is NSVisualEffectView })
		}
		let labels = try XCTUnwrap(hud.contentContainerView).subviews.compactMap { $0 as? NSTextField }
		let encoding = try XCTUnwrap(labels.first { $0.stringValue.contains("Unicode") })
		let counts = labels.filter { $0 !== encoding }
		XCTAssertEqual(counts.count, 3)
		XCTAssertTrue(counts.allSatisfy { $0.contentCompressionResistancePriority(for: .horizontal) > encoding.contentCompressionResistancePriority(for: .horizontal) })
		XCTAssertTrue(counts.allSatisfy { $0.menu?.items.first?.title == "Copy" })
		XCTAssertGreaterThan(view.bounds.height, 20)
		XCTAssertGreaterThanOrEqual(encoding.frame.width, 0)
	}

	func testInfoBarModesRemainWithinEditorPane() throws
	{
		let previousMode = Preferences.instance.infoBarMode
		defer { Preferences.instance.infoBarMode = previousMode }
		let document = Document()
		document.makeWindowControllers()
		defer { document.close() }
		let window = try XCTUnwrap(document.window)
		for mode in [Preferences.InfoBarMode.hud, .status, .none, .hud] {
			Preferences.instance.infoBarMode = mode
			window.contentView?.layoutSubtreeIfNeeded()
			if mode == .none { XCTAssertNil(window.currentInfoBarController) }
			else {
				let controller = try XCTUnwrap(window.currentInfoBarController as? NSViewController)
				XCTAssertTrue(controller.view.superview === window.editorPane)
			}
		}
	}
}


@MainActor
final class DocumentSessionTests: XCTestCase
{
	private var createdDocuments: [Document] = []
	private var historyController: SessionDocumentController?
	private var historyBefore: [URL] = []
	private var temporaryDirectories: [URL] = []

	private func beginTest() throws
	{
		historyController = try XCTUnwrap(NSDocumentController.shared as? SessionDocumentController)
		historyBefore = NSDocumentController.shared.recentDocumentURLs
		historyController?.recordsRecentDocuments = false
	}

	private func endTest()
	{
		for document in createdDocuments { document.updateChangeCount(.changeCleared); document.close() }
		XCTAssertFalse(DocumentSession.shared.documents.contains { value in createdDocuments.contains { $0 === value } }, "Closed documents must not re-register during sheet/window cleanup.")
		createdDocuments = []
		for directory in temporaryDirectories { try? FileManager.default.removeItem(at: directory) }
		temporaryDirectories = []
		historyController?.recordsRecentDocuments = true
		XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
	}

	private func draft() throws -> Document
	{
		let document = try XCTUnwrap(try NSDocumentController.shared.openUntitledDocumentAndDisplay(true) as? Document)
		createdDocuments.append(document)
		return document
	}

	func testDraftTitleFollowsFirstFifteenCharactersAndUndoWithoutRenamingOtherDrafts() throws
	{
		try beginTest()
		defer { endTest() }
		let first = try draft()
		let placeholder = first.displayName
		let firstEditor = first.prepareEditor().textView!
		first.undoManager?.groupsByEvent = false
		func replaceText(_ text: String) {
			first.undoManager?.beginUndoGrouping()
			firstEditor.insertText(text, replacementRange: NSRange(location: 0, length: (firstEditor.string as NSString).length))
			firstEditor.breakUndoCoalescing()
			first.undoManager?.endUndoGrouping()
		}
		let prefix = "👩🏽‍💻🇮🇩e\u{301}abcdefghijkl"
		XCTAssertEqual(prefix.count, 15)
		replaceText(prefix + " more text")
		XCTAssertEqual(first.displayName, prefix)
		XCTAssertEqual(first.window?.title, prefix)
		let sidebar = DocumentSession.shared.windowController.recentFilesController
		sidebar.refresh()
		let row = try XCTUnwrap(sidebar.row(for: first))
		let cell = try XCTUnwrap(sidebar.tableView(sidebar.tableView, viewFor: sidebar.tableView.tableColumns.first, row: row) as? NSTableCellView)
		XCTAssertEqual(cell.textField?.stringValue, prefix)
		let second = try draft()
		second.prepareEditor().textView.insertText("Second draft", replacementRange: NSRange(location: 0, length: 0))
		XCTAssertEqual(second.displayName, "Second draft")
		XCTAssertEqual(first.displayName, prefix)
		DocumentSession.shared.activate(first)
		replaceText("Short")
		XCTAssertEqual(first.displayName, "Short")
		replaceText("")
		XCTAssertEqual(first.displayName, placeholder)
		first.undoManager?.undo()
		XCTAssertEqual(first.displayName, "Short")
		first.undoManager?.redo()
		XCTAssertEqual(first.displayName, placeholder)
		XCTAssertEqual(second.displayName, "Second draft")
		XCTAssertNil(first.fileURL)
	}

	func testTwoDraftsRetainIndependentTextUndoSelectionAndOneWindow() async throws
	{
		try beginTest()
		defer { endTest() }
		let session = DocumentSession.shared
		let first = try draft()
		let firstEditor = first.prepareEditor().textView!
		first.undoManager?.groupsByEvent = false
		first.undoManager?.beginUndoGrouping()
		firstEditor.insertText("First draft\n", replacementRange: NSRange(location: 0, length: 0))
		firstEditor.breakUndoCoalescing()
		first.undoManager?.endUndoGrouping()
		firstEditor.setSelectedRange(NSRange(location: 4, length: 2))
		let firstSelection = firstEditor.selectedRange()
		let window = try XCTUnwrap(first.window)
		let second = try draft()
		let secondEditor = second.prepareEditor().textView!
		second.undoManager?.groupsByEvent = false
		second.undoManager?.beginUndoGrouping()
		secondEditor.insertText("Second draft", replacementRange: NSRange(location: 0, length: 0))
		secondEditor.breakUndoCoalescing()
		second.undoManager?.endUndoGrouping()
		XCTAssertNotEqual(first.displayName, second.displayName)
		XCTAssertTrue(first.undoManager !== second.undoManager)
		XCTAssertTrue(firstEditor.undoManager === first.undoManager)
		XCTAssertTrue(secondEditor.undoManager === second.undoManager)
		let dirty = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in first.isDocumentEdited && second.isDocumentEdited }, object: nil)
		await fulfillment(of: [dirty], timeout: 3)
		XCTAssertTrue(first.isDocumentEdited, "canUndo=\(first.undoManager?.canUndo ?? false), groups=\(first.undoManager?.groupingLevel ?? -1)")
		XCTAssertTrue(second.isDocumentEdited, "canUndo=\(second.undoManager?.canUndo ?? false), groups=\(second.undoManager?.groupingLevel ?? -1)")
		for _ in 0..<4 {
			session.activate(first)
			XCTAssertTrue(first.window === window)
			XCTAssertEqual(firstEditor.string, "First draft\n")
			XCTAssertEqual(firstEditor.selectedRange(), firstSelection)
			session.activate(second)
			XCTAssertTrue(second.window === window)
			XCTAssertEqual(secondEditor.string, "Second draft")
		}
		first.undoManager?.undo()
		XCTAssertEqual(firstEditor.string, "")
		XCTAssertEqual(secondEditor.string, "Second draft")
		first.undoManager?.redo()
		XCTAssertEqual(firstEditor.string, "First draft\n")
		XCTAssertEqual(NSApp.windows.filter { $0 is DocumentWindow }.count, 1)
		let sidebar = session.windowController.recentFilesController
		sidebar.refresh()
		XCTAssertLessThan(try XCTUnwrap(sidebar.row(for: first)), try XCTUnwrap(sidebar.row(for: second)))
		XCTAssertNil(first.fileURL)
		XCTAssertNil(second.fileURL)
	}

	func testSavedDocumentStaysOpenAndOpeningItReusesTheEditor() async throws
	{
		try beginTest()
		defer { endTest() }
		let document = try draft()
		let editor = document.prepareEditor().textView!
		editor.string = "Saved independently"
		document.updateChangeCount(.changeDone)
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		temporaryDirectories.append(directory)
		let url = directory.appendingPathComponent("saved-draft.txt")
		try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
			document.save(to: url, ofType: document.fileType!, for: .saveAsOperation) { error in
				if let error = error { continuation.resume(throwing: error) }
				else { continuation.resume() }
			}
		}
		XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Saved independently")
		XCTAssertEqual(document.fileURL, url)
		XCTAssertFalse(document.isDocumentEdited)
		let sidebar = DocumentSession.shared.windowController.recentFilesController
		sidebar.refresh()
		XCTAssertFalse(sidebar.urls.contains(url), "An open saved file must not appear in Recent.")
		XCTAssertEqual(sidebar.row(for: document), sidebar.row(for: url))
		let reopened = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<NSDocument, Error>) in
			NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { value, _, error in
				if let error = error { continuation.resume(throwing: error) }
				else if let value = value { continuation.resume(returning: value) }
				else { continuation.resume(throwing: CocoaError(.fileReadUnknown)) }
			}
		}
		XCTAssertTrue(reopened === document)
		XCTAssertTrue(document.prepareEditor().textView === editor)
		XCTAssertEqual(editor.string, "Saved independently")
		XCTAssertEqual(DocumentSession.shared.documents.filter { $0.fileURL == url }.count, 1)
		editor.insertText("A new beginning", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
		XCTAssertEqual(document.displayName, "saved-draft.txt", "Editing a saved file must keep its filename as the title.")
		sidebar.refresh()
		XCTAssertEqual(sidebar.row(for: document), sidebar.row(for: url), "Editing a saved file must not move it back to drafts.")
	}

	func testOpenSavedFilesAreSeparateFromRecentAndReturnAfterClose() throws
	{
		try beginTest()
		defer { endTest() }
		let first = try draft()
		let firstURL = URL(fileURLWithPath: "/tmp/NeoNoto-open-first.txt")
		let secondURL = URL(fileURLWithPath: "/tmp/NeoNoto-open-second.txt")
		first.fileURL = firstURL
		let second = Document()
		createdDocuments.append(second)
		second.fileURL = secondURL
		second.makeWindowControllers()
		let sidebar = RecentFilesSidebarController()
		sidebar.draftDocuments = { [] }
		sidebar.openDocuments = { DocumentSession.shared.documents }
		sidebar.recentURLs = { [firstURL, secondURL, firstURL] }
		_ = sidebar.view
		XCTAssertTrue(sidebar.urls.isEmpty)
		XCTAssertLessThan(try XCTUnwrap(sidebar.row(for: second)), try XCTUnwrap(sidebar.row(for: first)))
		XCTAssertEqual(sidebar.row(for: second), sidebar.row(for: secondURL))
		first.close()
		sidebar.refresh()
		XCTAssertEqual(sidebar.urls, [firstURL])
		XCTAssertNil(sidebar.row(for: first))
		XCTAssertNotNil(sidebar.row(for: firstURL))
		XCTAssertNotNil(sidebar.row(for: second))
		sidebar.searchField.stringValue = "second"
		sidebar.refresh()
		XCTAssertTrue(sidebar.urls.isEmpty)
		XCTAssertNotNil(sidebar.row(for: second))
	}

	func testRowMenusKeepTheirDocumentTargetAndRecentOpenAction() throws
	{
		try beginTest()
		defer { endTest() }
		let first = try draft()
		let second = try draft()
		let recentURL = URL(fileURLWithPath: "/tmp/NeoNoto-menu-recent.txt")
		let sidebar = RecentFilesSidebarController()
		sidebar.draftDocuments = { [] }
		sidebar.openDocuments = { [first, second].filter { !$0.isSessionClosed } }
		sidebar.recentURLs = { [recentURL] }
		var openedURL: URL?
		sidebar.openURL = { openedURL = $0 }
		_ = sidebar.view
		let draftMenu = try XCTUnwrap(sidebar.contextMenu(forRow: try XCTUnwrap(sidebar.row(for: first))))
		XCTAssertNotNil(draftMenu.items.first { $0.title == "Save" })
		XCTAssertNotNil(draftMenu.items.first { $0.title == "Save As…" })
		XCTAssertNil(draftMenu.items.first { $0.title == "Show in Finder" })
		XCTAssertTrue(draftMenu.items.filter { !$0.isSeparatorItem }.allSatisfy { $0.representedObject as? Document === first })
		let recentMenu = try XCTUnwrap(sidebar.contextMenu(forRow: try XCTUnwrap(sidebar.row(for: recentURL))))
		XCTAssertNotNil(recentMenu.items.first { $0.title == "Show in Finder" })
		XCTAssertNil(recentMenu.items.first { $0.title == "Save" })
		XCTAssertNil(recentMenu.items.first { $0.title == "Close" })
		recentMenu.performActionForItem(at: try XCTUnwrap(recentMenu.items.firstIndex { $0.title == "Open" }))
		XCTAssertEqual(openedURL, recentURL)
		sidebar.searchField.stringValue = "no matching row"
		sidebar.refresh()
		draftMenu.performActionForItem(at: try XCTUnwrap(draftMenu.items.firstIndex { $0.title == "Close" }))
		XCTAssertTrue(first.isSessionClosed, "A menu must keep its original target after rows change.")
		XCTAssertFalse(second.isSessionClosed)
		XCTAssertNil(sidebar.contextMenu(forRow: -1))
		XCTAssertNil(sidebar.contextMenu(forRow: 0), "The Recent heading has no file actions.")
	}

	func testAppearanceStaysWithSelectedThemeAcrossWelcomeAndDocuments() throws
	{
		try beginTest()
		defer { endTest() }
		let preferences = Preferences.instance
		let originalTheme = preferences.editorTheme
		let originalName = preferences.editorThemeName
		let originalAppearance = NSApp.appearance
		defer {
			preferences.editorTheme = originalTheme
			preferences.editorThemeName = originalName
			NSApp.appearance = originalAppearance
		}
		let controller = DocumentSession.shared.windowController
		let window = try XCTUnwrap(controller.window)
		for theme in [LightEditorTheme(), DarkEditorTheme()] as [EditorTheme] {
			preferences.editorTheme = theme
			preferences.editorThemeName = try XCTUnwrap(theme.preferenceName)
			let expected: NSAppearance.Name = theme.editorBackground.isDarkColor ? .darkAqua : .aqua
			let opposite: NSAppearance.Name = expected == .aqua ? .darkAqua : .aqua
			NSApp.appearance = NSAppearance(named: opposite)
			XCTAssertEqual(window.appearance?.name, expected, "System appearance must not override the selected editor theme.")
			let first = try draft()
			let second = try draft()
			XCTAssertEqual(window.appearance?.name, expected)
			DocumentSession.shared.activate(first)
			XCTAssertEqual(window.appearance?.name, expected)
			first.close()
			XCTAssertEqual(window.appearance?.name, expected)
			second.close()
			XCTAssertNil(DocumentSession.shared.activeDocument)
			XCTAssertEqual(window.appearance?.name, expected, "Returning to welcome must retain the selected theme.")
		}
	}

	func testLaunchRestorationDoesNotOpenADocument() throws
	{
		let before = NSDocumentController.shared.documents.count
		var completed = false
		SessionDocumentController.restoreWindow(withIdentifier: .init("previous-document"), state: NSKeyedArchiver(requiringSecureCoding: true)) { window, error in
			XCTAssertNil(window)
			XCTAssertNil(error)
			completed = true
		}
		XCTAssertTrue(completed)
		XCTAssertEqual(NSDocumentController.shared.documents.count, before)
	}

	func testFailedSaveKeepsDraftAndItsEditedContents() async throws
	{
		try beginTest()
		defer { endTest() }
		let document = try draft()
		document.prepareEditor().textView.string = "Do not lose failed save"
		document.updateChangeCount(.changeDone)
		let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("missing/failed.txt")
		let error = await withCheckedContinuation { (continuation: CheckedContinuation<Error?, Never>) in
			document.save(to: url, ofType: document.fileType!, for: .saveAsOperation) { continuation.resume(returning: $0) }
		}
		XCTAssertNotNil(error)
		XCTAssertNil(document.fileURL)
		XCTAssertTrue(document.isDocumentEdited)
		XCTAssertEqual(document.prepareEditor().textView.string, "Do not lose failed save")
		let sidebar = DocumentSession.shared.windowController.recentFilesController
		sidebar.refresh()
		XCTAssertNotNil(sidebar.row(for: document))
		XCTAssertFalse(sidebar.urls.contains(url))
	}

	func testSwitchingRetainsScrollPositionAndFileEncoding() throws
	{
		try beginTest()
		defer { endTest() }
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		temporaryDirectories.append(directory)
		func load(_ name: String, encoding: String.Encoding) throws -> Document {
			let url = directory.appendingPathComponent(name)
			let text = (0..<600).map { "Line \($0) — independent content" }.joined(separator: "\n")
			try text.write(to: url, atomically: true, encoding: encoding)
			let document = Document()
			try document.read(from: url, ofType: "public.plain-text")
			document.fileURL = url
			document.fileType = "public.plain-text"
			createdDocuments.append(document)
			document.makeWindowControllers()
			return document
		}
		let first = try load("utf16.txt", encoding: .utf16)
		let editor = first.prepareEditor().textView!
		let window = try XCTUnwrap(first.window)
		window.setContentSize(NSSize(width: 760, height: 400))
		window.contentView?.layoutSubtreeIfNeeded()
		let position = (editor.string as NSString).length - 10
		editor.setSelectedRange(NSRange(location: position, length: 0))
		editor.scrollRangeToVisible(NSRange(location: position, length: 0))
		let origin = try XCTUnwrap(editor.enclosingScrollView).contentView.bounds.origin
		let firstEncoding = first.encoding
		let second = try load("utf8.txt", encoding: .utf8)
		let secondEncoding = second.encoding
		XCTAssertNotEqual(firstEncoding, secondEncoding)
		for _ in 0..<3 {
			DocumentSession.shared.activate(first)
			XCTAssertEqual(editor.selectedRange().location, position)
			XCTAssertEqual(editor.enclosingScrollView!.contentView.bounds.origin.y, origin.y, accuracy: 1)
			XCTAssertEqual(first.encoding, firstEncoding)
			DocumentSession.shared.activate(second)
			XCTAssertEqual(second.encoding, secondEncoding)
		}
	}

	func testCancellingNativeSaveKeepsDraftAndContents() async throws
	{
		try beginTest()
		defer { endTest() }
		let document = try draft()
		document.prepareEditor().textView.string = "Keep this draft"
		document.updateChangeCount(.changeDone)
		let window = try XCTUnwrap(document.window)
		let presented = expectation(forNotification: NSWindow.willBeginSheetNotification, object: window)
		document.save(nil)
		await fulfillment(of: [presented], timeout: 15)
		let panel = try XCTUnwrap(window.attachedSheet as? NSSavePanel, "Save must present the native save panel on the shared window.")
		let dismissed = expectation(forNotification: NSWindow.didEndSheetNotification, object: window)
		panel.cancel(nil)
		await fulfillment(of: [dismissed], timeout: 15)

		XCTAssertNil(document.fileURL)
		XCTAssertTrue(document.isDocumentEdited)
		XCTAssertEqual(document.prepareEditor().textView.string, "Keep this draft")
		XCTAssertTrue(DocumentSession.shared.documents.contains { $0 === document })
		let sidebar = DocumentSession.shared.windowController.recentFilesController
		sidebar.refresh()
		XCTAssertNotNil(sidebar.row(for: document))
	}
}
