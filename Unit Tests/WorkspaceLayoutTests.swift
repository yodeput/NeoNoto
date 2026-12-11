//
//  WorkspaceLayoutTests.swift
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
final class WorkspaceLayoutTests: XCTestCase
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
		XCTAssertTrue(session.windowController.toolbarController.toolbarAllowedItemIdentifiers(try XCTUnwrap(window.toolbar)).contains(.init("Editor.LineNumbers")))
		XCTAssertTrue(session.windowController.toolbarController.toolbarDefaultItemIdentifiers(try XCTUnwrap(window.toolbar)).contains(.init("Editor.Indentation")))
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
				let card = session.windowController.editorPanelController.cardView
				let panel = try XCTUnwrap(card.superview)
				XCTAssertEqual(card.frame.minX, 4, accuracy: 0.5)
				XCTAssertEqual(panel.bounds.maxX - card.frame.maxX, 4, accuracy: 0.5)
				let inner = session.windowController.editorPanelController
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
		let sidebar = FilesSidebarController()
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
		let sidebar = FilesSidebarController()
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
		let welcome = try XCTUnwrap(delegate.workspaceWindowController)
		let window = try XCTUnwrap(welcome.window)
		defer { if activeBefore == nil { window.orderOut(nil) } }
		if let activeBefore = activeBefore {
			XCTAssertTrue(welcome.document as? Document === activeBefore, "An explicit open or restored document must be preserved at launch.")
			XCTAssertEqual(NSDocumentController.shared.documents.count, documentsBefore)
			XCTAssertEqual(NSDocumentController.shared.recentDocumentURLs, historyBefore)
			return
		}
		let originalProvider = welcome.filesSidebarController.recentURLs
		defer { welcome.filesSidebarController.recentURLs = originalProvider }
		for history in [[], [URL(fileURLWithPath: "/tmp/NeoNoto-startup-recent.txt")]] {
			welcome.filesSidebarController.recentURLs = { history }
			welcome.filesSidebarController.refresh()
			XCTAssertFalse(delegate.applicationShouldOpenUntitledFile(NSApp))
			XCTAssertTrue(window.isVisible)
			XCTAssertNil(welcome.document, "The launch host must not create a hidden unsaved document.")
			XCTAssertEqual(welcome.filesSidebarController.urls, history)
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
