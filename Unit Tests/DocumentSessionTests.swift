//
//  DocumentSessionTests.swift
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
		let sidebar = DocumentSession.shared.windowController.filesSidebarController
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
		XCTAssertEqual(NSApp.windows.filter { $0 is WorkspaceWindow }.count, 1)
		let sidebar = session.windowController.filesSidebarController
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
		let sidebar = DocumentSession.shared.windowController.filesSidebarController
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
		let sidebar = FilesSidebarController()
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
		let sidebar = FilesSidebarController()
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
		let followedSystem = preferences.followsSystemAppearance
		preferences.followsSystemAppearance = false
		defer {
			preferences.followsSystemAppearance = followedSystem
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
		let sidebar = DocumentSession.shared.windowController.filesSidebarController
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
		if let layout = editor.layoutManager, let container = editor.textContainer {
			layout.ensureLayout(for: container)
		}
		editor.setSelectedRange(NSRange(location: position, length: 0))
		editor.scrollRangeToVisible(NSRange(location: position, length: 0))
		// The shared workspace window grows to fit short documents; let that resize land before sampling.
		RunLoop.main.run(until: Date().addingTimeInterval(0.4))
		window.contentView?.layoutSubtreeIfNeeded()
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
		let sidebar = DocumentSession.shared.windowController.filesSidebarController
		sidebar.refresh()
		XCTAssertNotNil(sidebar.row(for: document))
	}
}
