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
import Testing
import class SwiftUI.NSHostingController
import Carbon
@testable import NeoNoto

@Suite(.serialized)
enum SerializedAppKitTests {}

extension SerializedAppKitTests
{
@Suite(.serialized)
@MainActor
struct EditorScrollerTests
{
	@Test func horizontalScrollerStaysAtPanelBottomBelowFloatingHUD() throws
	{
		let previousMode = Preferences.instance.infoBarMode
		let previousWrap = Preferences.instance.wrapsLines
		defer {
			Preferences.instance.infoBarMode = previousMode
			Preferences.instance.wrapsLines = previousWrap
		}
		Preferences.instance.wrapsLines = false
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
		window.setFrame(NSRect(x: 100, y: 100, width: 1100, height: 680), display: true)
		session.showWindow()
		let controller = document.prepareEditor()
		let editor = try #require(controller.textView)
		editor.string = String(repeating: String(repeating: "Wide text ", count: 80) + "\n", count: 80)
		editor.sizeToFit()
		let scroll = try #require(editor.enclosingScrollView)
		for style in [NSScroller.Style.overlay, .legacy] {
			scroll.scrollerStyle = style
			scroll.autohidesScrollers = false
			for mode in [Preferences.InfoBarMode.hud, .none, .status, .hud] {
				Preferences.instance.infoBarMode = mode
				window.contentView?.superview?.layoutSubtreeIfNeeded()
				scroll.tile()
				let horizontal = try #require(scroll.horizontalScroller)
				let frame = horizontal.convert(horizontal.bounds, to: controller.view)
				let status = controller.currentInfoBarController as? StatusInfoBarController
				let expectedBottom = status?.view.frame.maxY ?? controller.view.bounds.minY
				#expect(abs(frame.minY - expectedBottom) <= 1, "style=\(style.rawValue), mode=\(mode.rawValue): scroller must sit at panel bottom")
				if let hud = controller.currentInfoBarController as? HUDInfoBarController {
					#expect(frame.maxY <= hud.view.frame.minY + 1)
				}
			}
		}
		if let root = window.contentView?.superview, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
			root.cacheDisplay(in: root.bounds, to: bitmap)
			try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/NeoNoto-horizontal-scrollbar.png"))
		}
	}
}

@Suite(.serialized)
@MainActor
struct WorkspaceFileDropTests
{
	@Test func filePasteboardFiltersFoldersAndDeduplicatesURLs() throws
	{
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: directory) }
		let file = directory.appendingPathComponent("Dropped.txt")
		try "Dropped contents".write(to: file, atomically: true, encoding: .utf8)
		let pasteboard = NSPasteboard.withUniqueName()
		defer { pasteboard.releaseGlobally() }
		pasteboard.writeObjects([file as NSURL, directory as NSURL, file as NSURL])
		#expect(WorkspaceFileDrop.containsFileURLs(pasteboard))
		#expect(WorkspaceFileDrop.supportedURLs(pasteboard) == [file])
		pasteboard.clearContents()
		pasteboard.setString("Ordinary dragged text", forType: .string)
		#expect(!WorkspaceFileDrop.containsFileURLs(pasteboard))
		#expect(WorkspaceFileDrop.supportedURLs(pasteboard).isEmpty)
	}

	@Test func droppedFilesOpenInOneSessionAndReuseExistingDocuments() async throws
	{
		let controller = try #require(NSDocumentController.shared as? SessionDocumentController)
		let recordsHistory = controller.recordsRecentDocuments
		controller.recordsRecentDocuments = false
		let session = DocumentSession.shared
		let previousActive = session.activeDocument
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		let first = directory.appendingPathComponent("First.txt")
		let second = directory.appendingPathComponent("Second.swift")
		try "First dropped document".write(to: first, atomically: true, encoding: .utf8)
		try "let value = 42".write(to: second, atomically: true, encoding: .utf8)
		let draft = Document()
		draft.fileType = "public.plain-text"
		session.activate(draft, show: false)
		draft.prepareEditor().textView.string = "Preserve my unsaved draft"
		draft.prepareEditor().textView.setSelectedRange(NSRange(location: 3, length: 4))
		let pasteboard = NSPasteboard.withUniqueName()
		defer {
			for document in session.documents where document === draft || document.fileURL?.deletingLastPathComponent() == directory {
				document.updateChangeCount(.changeCleared)
				document.close()
			}
			if let previousActive = previousActive { session.activate(previousActive, show: false) }
			session.windowController.window?.orderOut(nil)
			controller.recordsRecentDocuments = recordsHistory
			pasteboard.releaseGlobally()
			try? FileManager.default.removeItem(at: directory)
		}
		pasteboard.writeObjects([first as NSURL, second as NSURL])
		#expect(session.windowController.openDroppedFiles(from: pasteboard))
		let deadline = Date().addingTimeInterval(3)
		while session.activeDocument?.fileURL != second && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
		#expect(session.activeDocument?.fileURL == second)
		let opened = try #require(session.documents.first { $0.fileURL == first })
		#expect(opened.prepareEditor().textView.string == "First dropped document")
		#expect(session.activeDocument?.prepareEditor().textView.string == "let value = 42")
		#expect(opened.documentSession === session)
		#expect(session.activeDocument?.window === session.windowController.window)
		#expect(draft.prepareEditor().textView.string == "Preserve my unsaved draft")
		#expect(draft.prepareEditor().textView.selectedRange() == NSRange(location: 3, length: 4))
		pasteboard.clearContents()
		pasteboard.writeObjects([first as NSURL])
		#expect(session.windowController.openDroppedFiles(from: pasteboard))
		let reopenDeadline = Date().addingTimeInterval(3)
		while session.activeDocument !== opened && Date() < reopenDeadline { try await Task.sleep(nanoseconds: 20_000_000) }
		#expect(session.activeDocument === opened)
		#expect(session.documents.filter { $0.fileURL == first }.count == 1)
	}
}

@Suite(.serialized)
@MainActor
struct EditorTopBarScrollingTests
{
	@Test func textScrollsBehindGlassWhileFirstLineStartsBelowIt() async throws
	{
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try #require(workspace.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}
		window.setFrame(NSRect(x: 100, y: 100, width: 1100, height: 680), display: true)
		session.showWindow()
		let editor = document.prepareEditor().textView!
		editor.string = (1...200).map { "Line \($0): text scrolling beneath the glass toolbar." }.joined(separator: "\n")
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		let scroll = try #require(editor.enclosingScrollView)
		let panel = workspace.editorPanelController
		let card = panel.cardView
		let glass = try #require(panel.topBarBackgroundView)
		let glassFrame = glass.convert(glass.bounds, to: card)
		let viewport = scroll.contentView.convert(scroll.contentView.bounds, to: card)
		#expect(viewport.maxY >= glassFrame.maxY - 1)
		#expect(try #require(card.subviews.firstIndex(of: document.prepareEditor().view)) < #require(card.subviews.firstIndex(of: glass)))
		editor.scrollRangeToVisible(NSRange(location: 0, length: 0))
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		let first = editor.firstRect(forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)
		let firstInCard = card.convert(window.convertFromScreen(first), from: nil)
		#expect(firstInCard.maxY <= glassFrame.minY + 1)
		scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: 180))
		scroll.reflectScrolledClipView(scroll.contentView)
		try await Task.sleep(nanoseconds: 50_000_000)
		let currentGlassFrame = glass.convert(glass.bounds, to: card)
		let index = editor.characterIndexForInsertion(at: NSPoint(x: editor.textContainerOrigin.x + 10, y: scroll.contentView.bounds.minY + 20))
		let glyph = editor.firstRect(forCharacterRange: NSRange(location: index, length: 1), actualRange: nil)
		let glyphInCard = card.convert(window.convertFromScreen(glyph), from: nil)
		#expect(currentGlassFrame.intersects(glyphInCard))
		if let root = window.contentView?.superview, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
			root.cacheDisplay(in: root.bounds, to: bitmap)
			try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/NeoNoto-text-behind-toolbar.png"))
		}
	}
}

@Suite(.serialized)
@MainActor
struct FindReplaceTests
{
	@Test func searchRespectsUnicodeCaseWordsAndInvalidPatterns() throws
	{
		let text = "🙂 cat CAT scatter café"
		let range = NSRange(location: 0, length: text.utf16.count)
		var search = DocumentSearch(query: "cat", wholeWord: true)
		#expect(try search.matches(in: text, range: range).map { $0.range } == [NSRange(location: 3, length: 3), NSRange(location: 7, length: 3)])
		search.matchCase = true
		#expect(try search.matches(in: text, range: range).count == 1)
		search.query = "["
		search.regularExpression = true
		#expect(throws: (any Error).self) { try search.expression() }
	}

	@Test func regexReplaceAllIsOneUndoAndPreservesOtherDraft() async throws
	{
		let session = DocumentSession()
		let first = Document()
		let second = Document()
		first.fileType = "public.plain-text"
		second.fileType = "public.plain-text"
		session.activate(first, show: false)
		defer {
			for document in [first, second] { document.updateChangeCount(.changeCleared); document.close() }
			session.windowController.window?.orderOut(nil)
		}
		let editor = first.prepareEditor().textView!
		editor.string = "🙂 cat12 cat34"
		editor.undoManager?.removeAllActions()
		first.undoManager?.groupsByEvent = false
		let panel = session.windowController.findSidebarController
		_ = panel.view
		panel.findField.stringValue = "cat([0-9]+)"
		panel.regex.state = .on
		panel.replaceField.stringValue = "dog$1"
		panel.replaceAll(nil)
		#expect(editor.string == "🙂 dog12 dog34")
		try await Task.sleep(nanoseconds: 20_000_000)
		#expect(first.isDocumentEdited)
		editor.undoManager?.undo()
		#expect(editor.string == "🙂 cat12 cat34")
		session.activate(second, show: false)
		let secondEditor = second.prepareEditor().textView!
		secondEditor.string = "cat99"
		panel.replaceAll(nil)
		#expect(secondEditor.string == "dog99")
		#expect(editor.string == "🙂 cat12 cat34")
	}

	@Test func selectionScopeAndLiteralReplacementStayInsideSelection() throws
	{
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		defer {
			document.updateChangeCount(.changeCleared); document.close()
			session.windowController.window?.orderOut(nil)
		}
		let editor = document.prepareEditor().textView!
		editor.string = "cat cat cat"
		editor.setSelectedRange(NSRange(location: 4, length: 3))
		let panel = session.windowController.findSidebarController
		_ = panel.view
		panel.findField.stringValue = "cat"
		panel.replaceField.stringValue = "$1"
		panel.replaceAllInSelection()
		#expect(editor.string == "cat $1 cat")
		editor.undoManager?.undo()
		#expect(editor.string == "cat cat cat")
	}

	@Test func zeroLengthRegexAdvancesAndNoWrapStops() throws
	{
		let editor = EditorView()
		editor.string = "abc"
		editor.setSelectedRange(NSRange(location: 0, length: 0))
		let panel = FindReplaceSidebarController()
		panel.editorProvider = { editor }
		_ = panel.view
		panel.findField.stringValue = "(?=.)"
		panel.regex.state = .on
		panel.wrap.state = .off
		panel.findNext(nil)
		#expect(editor.selectedRange().location == 0)
		panel.findNext(nil)
		#expect(editor.selectedRange().location == 1)
		panel.findNext(nil)
		#expect(editor.selectedRange().location == 2)
		panel.findNext(nil)
		#expect(editor.selectedRange().location == 2)
	}
}

@Suite(.serialized)
@MainActor
struct SettingsBehaviorTests
{
	@Test func groupedFormBindingsPreserveTypedPreferences() throws
	{
		let suite = "NeoNoto.GroupedSettings." + UUID().uuidString
		let preferences = try #require(Preferences(suiteName: suite))
		defer { preferences.removePersistentDomain(forName: suite) }
		var changes = 0
		let bindings = SettingsBindings(preferences: preferences, changed: { changes += 1 })
		bindings.bool(\.wrapsLines).wrappedValue = false
		bindings.integer(\.tabSize).wrappedValue = 3
		bindings.string(\.lightThemeName).wrappedValue = "native:One Light"
		#expect(!preferences.wrapsLines)
		#expect(preferences.tabSize == 3)
		#expect(preferences.lightThemeName == "native:One Light")
		#expect(changes == 3)
		preferences.wrapsLines = true
		#expect(bindings.bool(\.wrapsLines).wrappedValue)
	}

	@Test func settingsHistorySupportsBackForwardAndBranching()
	{
		var history = SettingsNavigationHistory()
		#expect(!history.canGoBack && !history.canGoForward)
		history.visit(1)
		history.visit(2)
		#expect(history.back() == 1)
		#expect(history.forward() == 2)
		#expect(history.back() == 1)
		history.visit(3)
		#expect(!history.canGoForward)
		#expect(history.back() == 1)
		#expect(history.back() == 0)
		#expect(history.back() == nil)
		#expect(history.forward() == 1)
	}

	@Test func checkboxesUseCurrentDefaultsAndPersistThroughRecreation() throws
	{
		let suite = "NeoNoto.SettingsBindings." + UUID().uuidString
		let preferences = try #require(Preferences(suiteName: suite))
		defer { preferences.removePersistentDomain(forName: suite) }
		let keys: [ReferenceWritableKeyPath<Preferences, Bool>] = [
			\.showsEditorAtLogin, \.restoresDrafts, \.remembersWindowFrame, \.showsMenuBarIcon,
			\.doubleEscToLeaveFullScreen, \.wrapsLines, \.useSpacesForTabs, \.keepIndentationOnNewLines,
			\.autoshowLineNumbers, \.showsInvisibles, \.highlightsCurrentLine, \.spellingCheckerOn,
			\.smartSubstitutionsOn, \.countWhitespacesInTotalCharacters, \.followsSystemAppearance
		]
		for key in keys {
			let original = preferences[keyPath: key]
			let control = SettingsForm.checkbox("Setting", key: key, preferences: preferences)
			#expect(control.toggle.state == (original ? .on : .off))
			control.toggle.state = original ? .off : .on
			control.toggle.sendAction(control.toggle.action, to: control.toggle.target)
			#expect(preferences[keyPath: key] == !original)
			let reloaded = try #require(Preferences(suiteName: suite))
			#expect(reloaded[keyPath: key] == !original)
			let reopened = SettingsForm.checkbox("Setting", key: key, preferences: reloaded)
			#expect(reopened.toggle.state == (!original ? .on : .off))
			// Menu actions and other configuration changes must also update an open Settings page.
			preferences[keyPath: key] = original
			#expect(control.toggle.state == (original ? .on : .off))
		}
		#expect(preferences.object(forKey: "showsMenuBarIcon") == nil)
		#expect(preferences.object(forKey: "useSpacesForTabs") == nil)
	}

	@Test func popupChoicesPersistAndKeepExistingNonPresetValues() throws
	{
		let suite = "NeoNoto.SettingsBindings." + UUID().uuidString
		let preferences = try #require(Preferences(suiteName: suite))
		defer { preferences.removePersistentDomain(forName: suite) }
		let keys: [ReferenceWritableKeyPath<Preferences, Int>] = [\.editorLineSpacing, \.editorMargin, \.pageGuideColumn]
		for key in keys {
			preferences[keyPath: key] = 5
			let row = SettingsForm.choice("Layout", key: key, values: [("Default", 0), ("8", 8)], preferences: preferences)
			let popup = try #require(row.subviews.compactMap { $0 as? NSPopUpButton }.first)
			#expect(popup.selectedTag() == 5)
			#expect(preferences[keyPath: key] == 5)
			popup.menu?.performActionForItem(at: 1)
			#expect(preferences[keyPath: key] == 8)
			let reloaded = try #require(Preferences(suiteName: suite))
			#expect(reloaded[keyPath: key] == 8)
			preferences[keyPath: key] = 0
			#expect(popup.selectedTag() == 0)
		}
		preferences.tabSize = 3
		let tabs = SettingsForm.choice("Tabs", key: \.tabSize, values: [("2", 2), ("4", 4), ("8", 8)], preferences: preferences)
		let tabPopup = try #require(tabs.subviews.compactMap { $0 as? NSPopUpButton }.first)
		#expect(tabPopup.selectedTag() == 3)
		tabPopup.menu?.performActionForItem(at: 2)
		#expect(preferences.tabSize == 8)
		let info = SettingsForm.choice("Info", key: \.infoBarMode,
			values: [("Hidden", 0), ("Floating", 1), ("Status", 2)], preferences: preferences)
		let infoPopup = try #require(info.subviews.compactMap { $0 as? NSPopUpButton }.first)
		#expect(infoPopup.selectedTag() == preferences.infoBarMode.rawValue)
		infoPopup.menu?.performActionForItem(at: 2)
		let reloaded = try #require(Preferences(suiteName: suite))
		#expect(reloaded.infoBarMode == .status)
		#expect(reloaded.tabSize == 8)
		#expect(preferences.object(forKey: "infoBarMode") == nil)
	}

	@Test func loginLaunchDetectionUsesTheAppleEvent()
	{
		#expect(!AppDelegate.isLoginLaunch(event: nil))
		let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
			eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
			returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
		#expect(!AppDelegate.isLoginLaunch(event: event))
		event.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)), forKeyword: AEKeyword(keyAEPropData))
		#expect(AppDelegate.isLoginLaunch(event: event))
	}

	@Test func editorLayoutSettingsPreserveTextSelectionAndUndo() throws
	{
		let preferences = Preferences.instance
		let keys = ["wrapsLines", "editorLineSpacing", "editorMargin", "highlightsCurrentLine", "pageGuideColumn"]
		let saved = keys.map { preferences.object(forKey: $0) }
		defer {
			for (key, value) in zip(keys, saved) {
				preferences.willChangeValue(forKey: key)
				if let value = value { preferences.set(value, forKey: key) }
				else { preferences.removeObject(forKey: key) }
				preferences.didChangeValue(forKey: key)
			}
		}
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let editor = document.prepareEditor().textView!
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			session.windowController.window?.orderOut(nil)
		}
		editor.insertText("A line of text\nAnother line", replacementRange: NSRange(location: 0, length: 0))
		editor.setSelectedRange(NSRange(location: 3, length: 0))
		let text = editor.string
		let hadUndo = document.undoManager?.canUndo
		document.updateChangeCount(.changeCleared)
		let wasEdited = document.isDocumentEdited
		let wrapControl = SettingsForm.checkbox("Wrap", key: \.wrapsLines)
		if wrapControl.toggle.state == .on {
			wrapControl.toggle.state = .off
			wrapControl.toggle.sendAction(wrapControl.toggle.action, to: wrapControl.toggle.target)
		}
		let highlightControl = SettingsForm.checkbox("Highlight", key: \.highlightsCurrentLine)
		if highlightControl.toggle.state == .off {
			highlightControl.toggle.state = .on
			highlightControl.toggle.sendAction(highlightControl.toggle.action, to: highlightControl.toggle.target)
		}
		for (key, value) in [(\Preferences.editorLineSpacing, 8), (\Preferences.editorMargin, 24), (\Preferences.pageGuideColumn, 80)] {
			let row = SettingsForm.choice("Layout", key: key, values: [("Default", 0), ("Selected", value)])
			let popup = try #require(row.subviews.compactMap { $0 as? NSPopUpButton }.first)
			popup.menu?.performActionForItem(at: 1)
		}
		#expect(editor.string == text)
		#expect(editor.selectedRange() == NSRange(location: 3, length: 0))
		#expect(document.undoManager?.canUndo == hadUndo)
		#expect(document.isDocumentEdited == wasEdited)
		#expect(editor.isHorizontallyResizable)
		#expect(editor.textContainer?.widthTracksTextView == false)
		#expect(editor.textContainerInset.width == 24)
		#expect(editor.defaultParagraphStyle?.lineSpacing == 8)
		preferences.wrapsLines = true
		#expect(editor.textContainer?.widthTracksTextView == true)
		document.undoManager?.undo()
		#expect(editor.string.isEmpty)
	}

	@Test func automaticThemesFollowAppearanceWithoutReplacingManualTheme() throws
	{
		let suite = "NeoNoto.SettingsBehaviorTests." + UUID().uuidString
		let preferences = try #require(Preferences(suiteName: suite))
		let originalAppearance = NSApp.appearance
		defer {
			NSApp.appearance = originalAppearance
			preferences.removePersistentDomain(forName: suite)
		}
		preferences.editorThemeName = DarkEditorTheme().preferenceName!
		preferences.followsSystemAppearance = true
		NSApp.appearance = NSAppearance(named: .aqua)
		preferences.refreshAutomaticTheme()
		#expect(preferences.editorThemeName == LightEditorTheme().preferenceName)
		NSApp.appearance = NSAppearance(named: .darkAqua)
		preferences.refreshAutomaticTheme()
		#expect(preferences.editorThemeName == DarkEditorTheme().preferenceName)
		preferences.followsSystemAppearance = false
		#expect(preferences.editorThemeName == DarkEditorTheme().preferenceName)
	}

	@Test func tintBrightnessPreservesHueAndClampsRange() throws
	{
		let original = NSColor(srgbRed: 0.6, green: 0.2, blue: 0.4, alpha: 0.8)
		let adjusted = try #require(ThemeTintColor.settingBrightness(0.9, of: original).usingColorSpace(.sRGB))
		#expect(abs(adjusted.hueComponent - original.hueComponent) < 0.01)
		#expect(abs(adjusted.saturationComponent - original.saturationComponent) < 0.01)
		#expect(abs(adjusted.alphaComponent - 0.8) < 0.01)
		#expect(abs(ThemeTintColor.brightness(of: adjusted) - 0.9) < 0.01)
		#expect(ThemeTintColor.brightness(of: ThemeTintColor.settingBrightness(-1, of: original)) < 0.01)
		#expect(ThemeTintColor.brightness(of: ThemeTintColor.settingBrightness(2, of: original)) > 0.99)
	}

	@Test func settingsPagesLoadAndExposeOnlyRequestedSections() throws
	{
		let controller = SettingsWindowController()
		let window = try #require(controller.window)
		defer { window.orderOut(nil) }
		if #available(macOS 14.0, *) {
			let host = try #require(window.contentViewController as? NSHostingController<SettingsRootView>)
			#expect(host.rootView.panes.count == 5)
			for pane in SettingsPane.allCases {
				host.rootView.navigation.select(pane)
				window.contentView?.layoutSubtreeIfNeeded()
				#expect(host.rootView.navigation.currentPane == pane)
				#expect(host.rootView.panes[pane.rawValue].view.window === window)
			}
			host.rootView.navigation.goBack()
			#expect(host.rootView.navigation.currentPane == .shortcuts)
			host.rootView.navigation.goForward()
			#expect(host.rootView.navigation.currentPane == .about)
			#expect(window.toolbarStyle == .unified)
			return
		}
		let split = try #require(window.contentViewController as? NSSplitViewController)
		let scroll = try #require(split.splitViewItems.first?.viewController.view as? NSScrollView)
		let list = try #require(scroll.documentView as? NSTableView)
		#expect(list.numberOfRows == 5)
		for row in 0..<5 {
			list.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
			window.contentView?.layoutSubtreeIfNeeded()
			#expect(window.title == ["General", "Editor", "Appearance", "Shortcuts", "About"][row])
			#expect(split.splitViewItems.last?.viewController.view.subviews.count == 1)
		}
	}

	@Test func shortcutsSettingsExposesCategorizedShortcutsAndSearch() throws
	{
		let controller = ShortcutsSettingsController()
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
		window.contentViewController = controller
		defer { window.orderOut(nil) }
		window.contentView?.layoutSubtreeIfNeeded()
		#expect(KeyboardShortcutCategory.all.count == 5)
		#expect(KeyboardShortcutCategory.filtered(by: "Minimap").flatMap(\.items).contains { $0.title == "Toggle Minimap" })
		#expect(KeyboardShortcutCategory.filtered(by: "zzznomatch").isEmpty)
		#expect(SettingsSearchIndex.search("minimap").contains { $0.pane == .editor })
		#expect(SettingsSearchIndex.search("solarized").contains { $0.pane == .appearance })
		#expect(SettingsSearchIndex.search("login").contains { $0.pane == .general })
		if #available(macOS 13.0, *) {
			#expect(controller.children.contains { $0 is NSHostingController<ShortcutsSettingsView> })
		}
	}

	@Test func appearanceSettingsHostsGroupedThemeCards() throws
	{
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
		let page = try #require(ThemePreferencesController.make(preferencesWindow: window) as? ThemePreferencesController)
		window.contentViewController = page
		defer { window.orderOut(nil) }
		page.viewWillAppear()
		if #available(macOS 13.0, *) {
			#expect(page.children.contains { $0 is NSHostingController<AppearanceSettingsView> })
			let installed = ConcreteEditorTheme.installedThemes()
			let items = (installed.native + installed.user).compactMap(CodeThemeThumbnailItem.init)
			#expect(items.contains { $0.isLight && $0.shortTitle == "Default" })
			#expect(items.contains { !$0.isLight && $0.shortTitle == "Default" })
			return
		}
		func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
		let tabs = try #require(descendants(page.view).compactMap { $0 as? NSSegmentedControl }.first { $0.identifier?.rawValue == "appearanceTabs" })
		for index in 0...2 {
			tabs.selectedSegment = index
			#expect(tabs.sendAction(tabs.action, to: tabs.target))
		}
	}

	@Test func aboutShowsModernViewAndCurrentRepository() throws
	{
		let controller = AboutSettingsController()
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
		window.contentViewController = controller
		defer { window.orderOut(nil) }
		window.contentView?.layoutSubtreeIfNeeded()
		#expect(AboutSettingsController.repositoryURL?.absoluteString == "https://github.com/yodeput/NeoNoto")
		if #available(macOS 13.0, *) {
			#expect(controller.children.contains { $0 is NSHostingController<AboutSettingsView> })
			return
		}
		func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
		let content = try #require(window.contentView)
		let labels = descendants(content).compactMap { $0 as? NSTextField }
		#expect(labels.contains { $0.stringValue == "Yogi Dewansyah" })
		#expect(labels.contains { $0.stringValue.contains("Based on Noto.") })
		#expect(!labels.contains { $0.stringValue.contains("Bruno") })
		#expect(descendants(content).compactMap { $0 as? NSButton }.contains { $0.title == "GitHub Repository" && $0.action != nil })
	}
}
}

@MainActor
final class WorkspaceLayoutTests: XCTestCase
{
	private func withCleanToolbarConfiguration(_ body: () throws -> Void) rethrows
	{
		let identifier = "Window.NativeEditorToolbar.EditorTrailingControls.v10"
		let key = "NSToolbar Configuration \(identifier)"
		let defaults = UserDefaults.standard
		let previous = defaults.object(forKey: key)
		for window in NSApp.windows {
			guard let toolbar = window.toolbar, toolbar.identifier == identifier else { continue }
			for id in ["Editor.Minimap", "Editor.LineNumbers"] {
				while let idx = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == id }) {
					toolbar.removeItem(at: idx)
				}
			}
		}
		defaults.removeObject(forKey: key)
		defer {
			for window in NSApp.windows {
				guard let toolbar = window.toolbar, toolbar.identifier == identifier else { continue }
				for id in ["Editor.Minimap", "Editor.LineNumbers"] {
					while let idx = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == id }) {
						toolbar.removeItem(at: idx)
					}
				}
			}
			if let previous { defaults.set(previous, forKey: key) }
			else { defaults.removeObject(forKey: key) }
		}
		try body()
	}

	func testEditorToolbarTracksPanelDuringResizeAndSidebarToggles() throws
	{
		try withCleanToolbarConfiguration {
		let session = DocumentSession()
		let workspace = session.windowController
		let window = try XCTUnwrap(workspace.window)
		window.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 680), display: true)
		session.showWindow()
		defer { window.orderOut(nil) }
		let toolbar = try XCTUnwrap(window.toolbar)
		let search = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Editor.Search" }?.view)
		for width in [1200.0, 900.0, 700.0, 1200.0] {
			window.setContentSize(NSSize(width: width, height: 600))
			for rightOpen in [true, false] {
				if workspace.findSidebarItem.isCollapsed == rightOpen { workspace.toggleFindSidebar(nil) }
				window.contentView?.superview?.layoutSubtreeIfNeeded()
				let editor = workspace.editorPanelController.cardView
				let editorRight = editor.convert(editor.bounds, to: nil).maxX
				let searchRight = search.convert(search.bounds, to: nil).maxX
				XCTAssertTrue(toolbar.items.first { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" }?.isVisible == true, "Toggle hidden at width \(width)")
				let topMargin = editor.convert(editor.bounds, to: nil).maxY - search.convert(search.bounds, to: nil).maxY
				let expectedRight = rightOpen ? editorRight - topMargin : window.frame.width - 52
				XCTAssertEqual(searchRight, expectedRight, accuracy: rightOpen ? 0.5 : 16, "width=\(width), rightOpen=\(rightOpen)")
				if width == 1200 && rightOpen {
					for inspectorWidth in [400.0, 280.0] {
						workspace.splitViewController.splitView.setPosition(width - inspectorWidth, ofDividerAt: 1)
						window.contentView?.superview?.layoutSubtreeIfNeeded()
						let edge = editor.convert(editor.bounds, to: nil).maxX
						let inset = editor.convert(editor.bounds, to: nil).maxY - search.convert(search.bounds, to: nil).maxY
						XCTAssertEqual(search.convert(search.bounds, to: nil).maxX, edge - inset, accuracy: 0.5, "Inspector drag must preserve equal top and right margins")
					}
				}
				if width == 1200, let root = window.contentView?.superview, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
					root.cacheDisplay(in: root.bounds, to: bitmap)
					let state = rightOpen ? "open" : "closed"
					try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/NeoNoto-toolbar-\(state).png"))
				}
			}
		}
		}
	}

	func testToolbarCustomizationPreservesPanelTrackingWhenAddingButtons() throws
	{
		try withCleanToolbarConfiguration {
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try XCTUnwrap(workspace.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}
		window.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 680), display: true)
		session.showWindow()
		let toolbar = try XCTUnwrap(window.toolbar)

		// Simulate opening the Customize Toolbar palette, which asks the delegate for preview items with flag=false.
		for identifier in workspace.toolbarController.toolbarAllowedItemIdentifiers(toolbar) {
			_ = workspace.toolbarController.toolbar(toolbar, itemForItemIdentifier: identifier, willBeInsertedIntoToolbar: false)
		}

		// Simulate dragging a new editor button (Minimap) into the toolbar right before the right sidebar toggle.
		if let existing = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == "Editor.Minimap" }) {
			toolbar.removeItem(at: existing)
		}
		defer {
			if let added = toolbar.items.firstIndex(where: { $0.itemIdentifier.rawValue == "Editor.Minimap" }) {
				toolbar.removeItem(at: added)
			}
			RunLoop.main.run(until: Date().addingTimeInterval(0.05))
		}
		let rightIndex = try XCTUnwrap(toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" })
		toolbar.insertItem(withItemIdentifier: .init("Editor.Minimap"), at: rightIndex)
		let normalizeDeadline = Date().addingTimeInterval(1.0)
		while Date() < normalizeDeadline {
			let currentRight = toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" }
			let currentSpacer = toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Window.EditorTrailingSpace" }
			if let currentRight, let currentSpacer, currentSpacer == currentRight - 1 { break }
			RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
		}
		window.contentView?.superview?.layoutSubtreeIfNeeded()

		let updatedRightIndex = try XCTUnwrap(toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Window.ToggleFindSidebar" })
		let spacerIndex = try XCTUnwrap(toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Window.EditorTrailingSpace" })
		let minimapIndex = try XCTUnwrap(toolbar.items.firstIndex { $0.itemIdentifier.rawValue == "Editor.Minimap" })
		XCTAssertEqual(spacerIndex, updatedRightIndex - 1, "Alignment spacer must remain immediately before the right sidebar toggle.")
		XCTAssertLessThan(minimapIndex, spacerIndex, "Added editor buttons must stay inside the editor toolbar group.")

		// Expand right sidebar and confirm the editor group still shifts to track the editor panel.
		workspace.toggleFindSidebar(nil)
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		let editor = workspace.editorPanelController.cardView
		let editorRight = editor.convert(editor.bounds, to: nil).maxX
		let search = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Editor.Search" }?.view)
		let searchRight = search.convert(search.bounds, to: nil).maxX
		XCTAssertLessThan(searchRight, editorRight, "Editor toolbar controls must shift left inside the editor panel after toolbar customization.")

		// Collapse right sidebar and confirm controls return cleanly.
		workspace.toggleFindSidebar(nil)
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		XCTAssertGreaterThan(search.convert(search.bounds, to: nil).maxX, searchRight, "Editor toolbar controls must shift back right when the right sidebar collapses.")
		}
	}

	func testMinimumPanelWidthsAndResponsiveToolbarAutoCollapse() throws
	{
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try XCTUnwrap(workspace.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}

		XCTAssertEqual(workspace.filesSidebarItem.minimumThickness, 200)
		XCTAssertEqual(workspace.editorSplitItem.minimumThickness, 400)
		XCTAssertEqual(workspace.findSidebarItem.minimumThickness, 260)

		window.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 680), display: true)
		session.showWindow()
		let toolbar = try XCTUnwrap(window.toolbar)

		// Verify windowWillResize clamps to the 400pt editor floor.
		let clamped = workspace.windowWillResize(window, to: NSSize(width: 200, height: 200))
		XCTAssertGreaterThanOrEqual(clamped.width, 400)
		XCTAssertGreaterThanOrEqual(clamped.height, 300)

		// Open both sidebars at wide width, then shrink to verify right then left auto-collapse.
		workspace.filesSidebarItem.isCollapsed = false
		workspace.findSidebarItem.isCollapsed = false
		window.setContentSize(NSSize(width: 720, height: 600))
		workspace.autoCollapseSidebarsIfNeeded(animated: false)
		XCTAssertTrue(workspace.findSidebarItem.isCollapsed, "Right sidebar should auto-collapse first when window cannot fit all 3 panels.")
		XCTAssertFalse(workspace.filesSidebarItem.isCollapsed)

		window.setContentSize(NSSize(width: 500, height: 600))
		workspace.autoCollapseSidebarsIfNeeded(animated: false)
		XCTAssertTrue(workspace.filesSidebarItem.isCollapsed, "Left sidebar should auto-collapse when window cannot fit left + 400pt editor.")

		if #available(macOS 15.0, *) {
			let overflow = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Window.EditorOverflow" } as? NSMenuToolbarItem)
			let goToLine = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Editor.GoToLine" })

			// Wide window: all editor buttons visible, overflow hidden.
			window.setContentSize(NSSize(width: 1100, height: 600))
			window.contentView?.superview?.layoutSubtreeIfNeeded()
			XCTAssertTrue(overflow.isHidden)
			XCTAssertFalse(goToLine.isHidden)

			// Narrow window: lower-priority editor buttons auto-collapse into overflow menu.
			window.setContentSize(NSSize(width: 400, height: 500))
			window.contentView?.superview?.layoutSubtreeIfNeeded()
			XCTAssertFalse(overflow.isHidden)
			XCTAssertTrue(goToLine.isHidden)
			XCTAssertFalse(overflow.menu.items.isEmpty)

			// Widening restores collapsed buttons and hides overflow again.
			window.setContentSize(NSSize(width: 1100, height: 600))
			window.contentView?.superview?.layoutSubtreeIfNeeded()
			XCTAssertTrue(overflow.isHidden)
			XCTAssertFalse(goToLine.isHidden)
		}
	}

	func testToolbarSimpleSearchIsIndependentOfRightSidebar() throws
	{
		try withCleanToolbarConfiguration {
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			session.windowController.window?.orderOut(nil)
		}
		let editor = document.prepareEditor().textView!
		editor.string = "First needle and second NEEDLE"
		let workspace = session.windowController
		let toolbar = try XCTUnwrap(workspace.window?.toolbar)
		XCTAssertEqual(workspace.toolbarController.toolbarDefaultItemIdentifiers(toolbar), [
			.init("Window.ToggleSidebar"), .flexibleSpace, .init("Editor.Indentation"), .space,
			.init("Editor.Invisibles"), .init("Editor.GoToLine"), .space, .init("Window.EditorOverflow"),
			.init("Editor.Search"), .space, .init("Window.EditorTrailingSpace"), .init("Window.ToggleFindSidebar")
		])
		XCTAssertTrue(workspace.findSidebarItem.isCollapsed)
		let item = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Editor.Search" })
		workspace.window?.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 680), display: true)
		session.showWindow()
		workspace.window?.contentView?.layoutSubtreeIfNeeded()
		let button = try XCTUnwrap(item.view as? NSButton)
		button.performClick(nil)
		XCTAssertTrue(workspace.toolbarController.searchPopover.isShown)
		XCTAssertTrue(workspace.findSidebarItem.isCollapsed)
		let field = workspace.toolbarController.searchField
		field.stringValue = "needle"
		workspace.toolbarController.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
		XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 6))
		XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(field.action), to: field.target, from: field))
		XCTAssertEqual(editor.selectedRange(), NSRange(location: 24, length: 6))
		XCTAssertTrue(workspace.toolbarController.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))))
		let leftCollapsed = workspace.splitViewController.splitViewItems[0].isCollapsed
		let frame = try XCTUnwrap(workspace.window?.frame)
		workspace.toggleFindSidebar(nil)
		XCTAssertFalse(workspace.findSidebarItem.isCollapsed)
		XCTAssertEqual(workspace.splitViewController.splitViewItems[0].isCollapsed, leftCollapsed)
		XCTAssertEqual(workspace.window?.frame, frame)
		let panel = workspace.findSidebarController
		panel.findField.stringValue = "needle"
		panel.findNext(nil)
		XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 6))
		XCTAssertFalse(toolbar.items.contains { $0 is NSTrackingSeparatorToolbarItem })
		workspace.window?.contentView?.superview?.layoutSubtreeIfNeeded()
		let indentation = try XCTUnwrap(toolbar.items.first { $0.itemIdentifier.rawValue == "Editor.Indentation" }?.view)
		let searchRight = button.convert(button.bounds, to: nil).maxX
		XCTAssertLessThan(indentation.convert(indentation.bounds, to: nil).maxX, searchRight)
		let editorRight = workspace.editorPanelController.cardView.convert(workspace.editorPanelController.cardView.bounds, to: nil).maxX
		let cardFrame = workspace.editorPanelController.cardView.convert(workspace.editorPanelController.cardView.bounds, to: nil)
		let buttonFrame = button.convert(button.bounds, to: nil)
		let topMargin = cardFrame.maxY - buttonFrame.maxY
		XCTAssertEqual(editorRight - searchRight, topMargin, accuracy: 0.5, "Expanded toolbar top and right margins must match.")
		if let root = workspace.window?.contentView?.superview, let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
			root.cacheDisplay(in: root.bounds, to: bitmap)
			let image = NSImage(size: root.bounds.size)
			image.addRepresentation(bitmap)
			add(XCTAttachment(image: image))
			try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "/tmp/NeoNoto-toolbar-trailing-check.png"))
		}
		workspace.toggleFindSidebar(nil)
		XCTAssertTrue(workspace.findSidebarItem.isCollapsed)
		XCTAssertEqual(editor.string, "First needle and second NEEDLE")
		}
	}

	func testClosingWorkspaceKeepsDocumentsAndCanReopen() throws
	{
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let editor = document.prepareEditor()
		let window = try XCTUnwrap(session.windowController.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}
		session.showWindow()
		window.performClose(nil)
		XCTAssertFalse(window.isVisible)
		XCTAssertFalse(document.isSessionClosed)
		XCTAssertTrue(session.activeDocument === document)
		session.showWindow()
		XCTAssertTrue(window.isVisible)
		XCTAssertTrue(document.prepareEditor() === editor)
	}

	func testStatusMenuTracksDraftsAndExcludesOpenFilesFromRecent() throws
	{
		let session = DocumentSession()
		let draft = Document()
		draft.fileType = "public.plain-text"
		session.activate(draft, show: false)
		defer {
			draft.fileURL = nil
			draft.updateChangeCount(.changeCleared)
			draft.close()
			session.windowController.window?.orderOut(nil)
		}
		let controller = StatusBarController(session: session, installsStatusItem: false)
		let openURL = URL(fileURLWithPath: "/tmp/NeoNoto-menu-open.txt")
		let closedURL = URL(fileURLWithPath: "/tmp/NeoNoto-menu-closed.txt")
		controller.recentURLs = { [openURL, closedURL, closedURL] }
		controller.menuNeedsUpdate(controller.menu)
		let drafts = try XCTUnwrap(controller.menu.item(withTitle: "Drafts")?.submenu)
		XCTAssertTrue(drafts.items.first?.representedObject as? Document === draft)
		XCTAssertEqual(drafts.items.first?.state, .on)
		XCTAssertEqual(controller.menu.item(withTitle: "New Document")?.keyEquivalent, "n")
		XCTAssertNotNil(controller.menu.item(withTitle: "Show NeoNoto")?.action)
		XCTAssertEqual(controller.menu.item(withTitle: "Settings…")?.keyEquivalent, ",")
		XCTAssertEqual(controller.menu.item(withTitle: "Quit NeoNoto")?.keyEquivalent, "q")
		draft.fileURL = openURL
		controller.menuNeedsUpdate(controller.menu)
		let recent = try XCTUnwrap(controller.menu.item(withTitle: "Recent Files")?.submenu)
		XCTAssertEqual(recent.items.map(\.title), [closedURL.lastPathComponent])
		let emptyDrafts = try XCTUnwrap(controller.menu.item(withTitle: "Drafts")?.submenu)
		XCTAssertEqual(emptyDrafts.items.first?.title, "No Drafts")
		XCTAssertFalse(emptyDrafts.items.first?.isEnabled ?? true)
		XCTAssertEqual(controller.menu.items.filter { !$0.isSeparatorItem }.count, 7)
	}

	func testSidebarCollapsePreservesEditorAndHUDLayout() throws
	{
		let previousMode = Preferences.instance.infoBarMode
		let previousWrap = Preferences.instance.wrapsLines
		Preferences.instance.infoBarMode = .hud
		Preferences.instance.wrapsLines = true
		defer {
			Preferences.instance.infoBarMode = previousMode
			Preferences.instance.wrapsLines = previousWrap
		}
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
		XCTAssertEqual(split.splitViewItems.count, 3)
		XCTAssertTrue(split.parent === window.contentViewController)
		let text = "First line\n" + String(repeating: "Wrapped content with a long paragraph. ", count: 40) + "\nLast line\n"
		editor.string = text
		window.makeKeyAndOrderFront(nil)
		for collapsed in [true, false, true, false] {
			sidebar.isCollapsed = collapsed
			window.contentView?.layoutSubtreeIfNeeded()
			XCTAssertEqual(editor.string, text)
			let card = try XCTUnwrap(pane.superview as? BackgroundView)
			let shadow = try XCTUnwrap(card.superview as? FloatingCardShadowView)
			let panel = try XCTUnwrap(shadow.superview)
			let inset = EditorPanelController.cardInset
			XCTAssertEqual(shadow.frame.minX, inset, accuracy: 0.5)
			XCTAssertEqual(panel.bounds.maxX - shadow.frame.maxX, inset, accuracy: 0.5)
			XCTAssertEqual(shadow.frame.minY, inset, accuracy: 0.5)
			XCTAssertEqual(panel.bounds.maxY - shadow.frame.maxY, inset, accuracy: 0.5)
			XCTAssertTrue(card.matchesContainerCornerRadius)
			XCTAssertTrue(card.showsFloatingBorder)
			XCTAssertGreaterThan(card.layer?.borderWidth ?? 0, 0)
			XCTAssertEqual(shadow.layer?.masksToBounds, false)
			XCTAssertGreaterThan(shadow.layer?.shadowOpacity ?? 0, 0)
			XCTAssertGreaterThanOrEqual(card.layer?.cornerRadius ?? 0, 10)
			XCTAssertEqual(card.layer?.cornerCurve, .continuous)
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
				let shadow = session.windowController.editorPanelController.cardShadowView
				let panel = try XCTUnwrap(shadow.superview)
				let inset = EditorPanelController.cardInset
				XCTAssertEqual(shadow.frame.minX, inset, accuracy: 0.5)
				XCTAssertEqual(panel.bounds.maxX - shadow.frame.maxX, inset, accuracy: 0.5)
				let inner = session.windowController.editorPanelController
				XCTAssertTrue(inner.headerView.isDescendant(of: card))
				XCTAssertEqual(inner.headerView.convert(inner.headerView.bounds, to: card).maxY, card.bounds.maxY, accuracy: 0.5, "The inner header must start at the top of the card at these widths.")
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
		let history = (0..<100).map { URL(fileURLWithPath: "/tmp/NeoNoto-item\($0).swift") }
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
		XCTAssertNotNil(cell.imageView?.image)
		XCTAssertNil(cell.imageView?.contentTintColor, "File artwork must preserve its own colors.")
		cell.backgroundStyle = .emphasized
		XCTAssertNil(cell.imageView?.contentTintColor, "Selection must not recolor file artwork.")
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
		XCTAssertEqual(welcome.splitViewController.splitViewItems.count, 3)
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

	func testLeftSidebarCollapseEnablesTabbedEditorForOpenFilesAndDraftsOnly() throws
	{
		let session = DocumentSession()
		let openFile = Document()
		openFile.fileType = "public.plain-text"
		openFile.fileURL = URL(fileURLWithPath: "/tmp/NeoNoto-open-tab.swift")
		let draft = Document()
		draft.fileType = "public.plain-text"
		let closedRecentURL = URL(fileURLWithPath: "/tmp/NeoNoto-closed-recent.txt")

		let workspace = session.windowController
		workspace.filesSidebarController.recentURLs = { [closedRecentURL] }
		session.activate(openFile, show: false)
		session.activate(draft, show: false)
		let window = try XCTUnwrap(workspace.window)
		defer {
			for document in [openFile, draft] {
				document.fileURL = nil
				document.updateChangeCount(.changeCleared)
				document.close()
			}
			window.orderOut(nil)
		}

		window.setFrame(NSRect(x: 100, y: 100, width: 1000, height: 640), display: true)
		session.showWindow()

		// Expanded left sidebar: tab bar stays hidden.
		workspace.filesSidebarItem.isCollapsed = false
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		XCTAssertFalse(workspace.editorPanelController.isTabBarVisible)
		XCTAssertTrue(workspace.editorPanelController.tabItemViews.isEmpty)

		// Collapsed left sidebar: tab bar appears with opened file + draft only (never closed Recent URL).
		workspace.filesSidebarItem.isCollapsed = true
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		XCTAssertTrue(workspace.editorPanelController.isTabBarVisible)
		let tabs = workspace.editorPanelController.tabItemViews
		XCTAssertEqual(tabs.count, 2)
		XCTAssertTrue(tabs.contains { $0.document === openFile })
		XCTAssertTrue(tabs.contains { $0.document === draft })
		XCTAssertFalse(tabs.contains { $0.titleLabel.stringValue == closedRecentURL.lastPathComponent })

		// Selecting an inactive tab switches the active document.
		let openFileTab = try XCTUnwrap(tabs.first { $0.document === openFile })
		openFileTab.onSelect?()
		XCTAssertTrue(session.activeDocument === openFile)

		// Closing a tab removes it from open tabs.
		let draftTab = try XCTUnwrap(workspace.editorPanelController.tabItemViews.first { $0.document === draft })
		draftTab.onClose?()
		XCTAssertEqual(workspace.editorPanelController.tabItemViews.count, 1)
		XCTAssertTrue(workspace.editorPanelController.tabItemViews.first?.document === openFile)

		// Re-expanding left sidebar hides the tab bar again.
		workspace.filesSidebarItem.isCollapsed = false
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		XCTAssertFalse(workspace.editorPanelController.isTabBarVisible)
	}

	func testSidebarRowHoverCloseButtonClosesDocumentsAndRemovesRecentFiles() throws
	{
		let sidebar = FilesSidebarController()
		let draft = Document()
		draft.fileType = "public.plain-text"
		draft.updateChangeCount(.changeDone)
		let recentURL = URL(fileURLWithPath: "/tmp/NeoNoto-hover-recent.txt")
		var closedDoc: Document?
		var removedURL: URL?
		var history = [recentURL]

		sidebar.openDocuments = { [draft] }
		sidebar.draftDocuments = { [draft] }
		sidebar.inactiveDocuments = { [] }
		sidebar.activeDocument = { draft }
		sidebar.recentURLs = { history }
		sidebar.closeDocument = { closedDoc = $0 }
		sidebar.removeRecentURL = { url in
			removedURL = url
			history.removeAll { $0 == url }
			sidebar.refresh()
		}

		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		window.contentViewController = sidebar
		defer {
			draft.updateChangeCount(.changeCleared)
			window.close()
		}
		sidebar.view.layoutSubtreeIfNeeded()

		let draftRow = try XCTUnwrap(sidebar.row(for: draft))
		let draftCell = try XCTUnwrap(sidebar.tableView.view(atColumn: 0, row: draftRow, makeIfNecessary: true) as? FileRowView)
		XCTAssertTrue(draftCell.closeButton?.isHidden == true)
		XCTAssertTrue(draftCell.dirtyIndicator?.isHidden == false)

		// Hover reveals "x" button and hides unsaved dot in the same trailing slot.
		draftCell.setHovered(true)
		XCTAssertTrue(draftCell.closeButton?.isHidden == false)
		XCTAssertTrue(draftCell.dirtyIndicator?.isHidden == true)

		// Clicking "x" on open document row invokes closeDocument.
		draftCell.closeButton?.performClick(nil)
		XCTAssertTrue(closedDoc === draft)

		// Unhover restores unsaved dot and hides "x".
		draftCell.setHovered(false)
		XCTAssertTrue(draftCell.closeButton?.isHidden == true)
		XCTAssertTrue(draftCell.dirtyIndicator?.isHidden == false)

		// Clicking "x" on a Recent file row removes it from the app's list.
		let recentRow = try XCTUnwrap(sidebar.row(for: recentURL))
		let recentCell = try XCTUnwrap(sidebar.tableView.view(atColumn: 0, row: recentRow, makeIfNecessary: true) as? FileRowView)
		recentCell.setHovered(true)
		recentCell.closeButton?.performClick(nil)
		XCTAssertEqual(removedURL, recentURL)
		XCTAssertNil(sidebar.row(for: recentURL))
	}
}

extension SerializedAppKitTests
{
@Suite(.serialized)
@MainActor
struct FileIconTests
{
	@Test func resolvesRequestedExtensionsAndCaseInsensitiveNames()
	{
		let expected = ["json": "json", "tsx": "reactts", "ts": "typescript",
			"js": "js", "jsx": "reactjs", "md": "markdown", "html": "html", "css": "css", "py": "python", "go": "go", "cxx": "cpp", "swift": "swift", "rs": "rust"]
		for (ext, icon) in expected {
			let url = URL(fileURLWithPath: "/tmp/Example." + ext.uppercased())
			#expect(FileIconProvider.iconName(for: url, isLight: false) == "file_type_" + icon)
		}
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/PACKAGE.JSON"), isLight: false) == "file_type_json")
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/Dockerfile"), isLight: false) == "file_type_docker")
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/module.d.ts"), isLight: false) == "file_type_typescript")
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/.zshenv"), isLight: false) == "file_type_shell")
		for unsupported in ["notes.txt", "core.clj", "archive.zip", "mockup.psd"] {
			#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/" + unsupported), isLight: false) == nil)
		}
	}

	@Test func keepsFallbackAndUsesLightArtwork()
	{
		#expect(FileIconProvider.iconName(for: nil, isLight: false) == nil)
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/file.neonoto-unknown-extension"), isLight: true) == nil)
		let url = URL(fileURLWithPath: "/tmp/example.json")
		#expect(FileIconProvider.iconName(for: url, isLight: true) == "file_type_light_json")
		let cell = FileRowView()
		let imageView = NSImageView()
		cell.addSubview(imageView)
		cell.imageView = imageView
		cell.fileIconURL = url
		cell.backgroundStyle = .emphasized
		#expect(cell.imageView?.image != nil)
		#expect(cell.imageView?.contentTintColor == nil)
		cell.fileIconURL = nil
		#expect(cell.imageView?.image != nil)
		#expect(cell.imageView?.contentTintColor == .alternateSelectedControlTextColor)
	}

	@Test func iconRowsFollowAppThemeEvenWhenNativeAppearanceDiffers() throws
	{
		let sidebar = FilesSidebarController()
		let url = URL(fileURLWithPath: "/tmp/NeoNoto-icon-appearance.json")
		sidebar.recentURLs = { [url] }
		sidebar.draftDocuments = { [] }
		sidebar.openDocuments = { [] }
		sidebar.inactiveDocuments = { [] }
		sidebar.activeDocument = { nil }
		sidebar.fileIconIsLight = false
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
		window.isReleasedWhenClosed = false
		window.appearance = NSAppearance(named: .aqua)
		window.contentViewController = sidebar
		window.setContentSize(NSSize(width: 280, height: 300))
		window.orderFront(nil)
		defer { window.close() }
		window.layoutIfNeeded()
		sidebar.view.layoutSubtreeIfNeeded()
		let row = try #require(sidebar.row(for: url))
		let cell = try #require(sidebar.tableView.view(atColumn: 0, row: row, makeIfNecessary: true) as? FileRowView)
		for isLight in [false, true, false] {
			sidebar.fileIconIsLight = isLight
			let expected = try #require(FileIconProvider.image(for: url, isLight: isLight))
			#expect(cell.imageView?.image === expected)
			let newCell = try #require(sidebar.tableView(sidebar.tableView, viewFor: sidebar.tableView.tableColumns.first, row: row) as? FileRowView)
			#expect(newCell.imageView?.image === expected)
		}
	}

	@Test func workspaceSuppliesItsSelectedThemeToFileIcons()
	{
		let workspace = WorkspaceWindowController(session: DocumentSession())
		defer { workspace.window?.close() }
		#expect(workspace.filesSidebarController.fileIconIsLight == !Preferences.instance.editorTheme.editorBackground.isDarkColor)
	}

	@Test func darkModeBrightensUnpairedMonochromeArtwork() throws
	{
		for name in ["guide.md", "README.md", "component.tsx"] {
			let url = URL(fileURLWithPath: "/tmp/" + name)
			let darkTint = try #require(FileIconProvider.tintColor(for: url, isLight: false))
			#expect(darkTint.luminance > 0.6)
			#expect(FileIconProvider.tintColor(for: url, isLight: true) == nil)
			let darkImage = try #require(FileIconProvider.image(for: url, isLight: false))
			let lightImage = try #require(FileIconProvider.image(for: url, isLight: true))
			#expect(darkImage.isTemplate)
			#expect(!lightImage.isTemplate)
			#expect(darkImage !== lightImage)
			let cell = FileRowView()
			let imageView = NSImageView()
			cell.addSubview(imageView)
			cell.imageView = imageView
			cell.fileIconURL = url
			cell.fileIconIsLight = false
			#expect(imageView.contentTintColor == darkTint)
			cell.fileIconIsLight = true
			#expect(imageView.contentTintColor == nil)
		}
	}

	@Test func bundlesEveryMappedIconAndFinderExtension()
	{
		let mappings = FileIconProvider.mappings
		#expect(!mappings.extensions.isEmpty)
		#expect(!mappings.filenames.isEmpty)
		for ext in mappings.extensions.keys {
			#expect(EditorLanguage.detect(url: URL(fileURLWithPath: "/tmp/example." + ext)) != .plainText, "Unsupported extension mapped: \(ext)")
		}
		for filename in mappings.filenames.keys {
			#expect(EditorLanguage.detect(url: URL(fileURLWithPath: "/tmp/" + filename)) != .plainText, "Unsupported filename mapped: \(filename)")
		}
		let bundle = Bundle(for: FileRowView.self)
		let baseNames = Set(mappings.extensions.values).union(mappings.filenames.values)
		let names = baseNames.union(mappings.light.values)
		for name in names {
			#expect(bundle.url(forResource: name, withExtension: "icns") != nil, "Missing artwork: \(name)")
		}
		for tintName in mappings.darkTints?.keys ?? [:].keys {
			#expect(baseNames.contains(tintName), "Unreferenced dark tint: \(tintName)")
		}
		let bundledFileIcons = Set((bundle.urls(forResourcesWithExtension: "icns", subdirectory: nil) ?? [])
			.map { $0.deletingPathExtension().lastPathComponent }
			.filter { $0.hasPrefix("file_type_") || $0 == "default_file" })
		#expect(bundledFileIcons == names)
		let declarations = bundle.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
		var finderIcons: [String: String] = [:]
		for declaration in declarations {
			guard let icon = declaration["CFBundleTypeIconFile"] as? String,
				  let extensions = declaration["CFBundleTypeExtensions"] as? [String] else { continue }
			for ext in extensions { finderIcons[ext] = icon }
		}
		#expect(finderIcons.count == mappings.extensions.count)
		for (ext, icon) in mappings.extensions {
			#expect(finderIcons[ext] == icon + ".icns", "Missing Finder association: \(ext)")
		}
	}
}

@Suite("Editor minimap layout", .serialized)
@MainActor
struct EditorMinimapLayoutTests
{
	@Test func dockedMinimapReserves96PointsAutoCollapsesBelow420AndToggles() throws
	{
		let previousShowsMinimap = Preferences.instance.showsMinimap
		let previousWrap = Preferences.instance.wrapsLines
		Preferences.instance.showsMinimap = true
		Preferences.instance.wrapsLines = true
		defer {
			Preferences.instance.showsMinimap = previousShowsMinimap
			Preferences.instance.wrapsLines = previousWrap
		}

		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try #require(workspace.window as? WorkspaceWindow)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}

		window.setFrame(NSRect(x: 100, y: 100, width: 960, height: 560), display: true)
		session.showWindow()
		let controller = document.prepareEditor()
		let pane = controller.view
		let editor = try #require(controller.textView)
		let scroll = try #require(editor.enclosingScrollView)
		let minimap = try #require(controller.minimapView)

		editor.string = String(repeating: "Wrapped paragraph line in editor with docked minimap. ", count: 30)
		window.contentView?.superview?.layoutSubtreeIfNeeded()

		#expect(pane.bounds.width >= EditorMinimapView.autoCollapseThreshold)
		#expect(!minimap.isHidden)
		#expect(abs(minimap.frame.width - EditorMinimapView.preferredWidth) < 0.5)
		#expect(abs(scroll.frame.maxX - minimap.frame.minX) < 0.5)
		#expect(abs(minimap.frame.maxX - pane.bounds.maxX) < 0.5)
		#expect(editor.frame.width <= scroll.contentSize.width + 0.5)

		// Collapse left sidebar and shrink below 420 pt pane width to verify automatic collapse.
		workspace.splitViewController.splitViewItems.first?.isCollapsed = true
		window.setContentSize(NSSize(width: 360, height: 400))
		window.contentView?.superview?.layoutSubtreeIfNeeded()

		#expect(pane.bounds.width < EditorMinimapView.autoCollapseThreshold)
		#expect(minimap.isHidden)
		#expect(abs(scroll.frame.width - pane.bounds.width) < 0.5)

		// Widen window again and verify minimap automatically reappears.
		window.setContentSize(NSSize(width: 900, height: 520))
		window.contentView?.superview?.layoutSubtreeIfNeeded()

		#expect(pane.bounds.width >= EditorMinimapView.autoCollapseThreshold)
		#expect(!minimap.isHidden)
		#expect(abs(scroll.frame.maxX - minimap.frame.minX) < 0.5)

		// Verify View menu item validation and toggleMinimap action.
		let menuItem = NSMenuItem(title: "Hide Minimap", action: #selector(WorkspaceWindow.toggleMinimap(_:)), keyEquivalent: "m")
		#expect(window.validateMenuItem(menuItem))
		#expect(menuItem.title == "Hide Minimap")

		window.toggleMinimap(menuItem)
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		#expect(!Preferences.instance.showsMinimap)
		#expect(minimap.isHidden)
		#expect(abs(scroll.frame.width - pane.bounds.width) < 0.5)
		#expect(window.validateMenuItem(menuItem))
		#expect(menuItem.title == "Show Minimap")

		window.toggleMinimap(menuItem)
		window.contentView?.superview?.layoutSubtreeIfNeeded()
		#expect(Preferences.instance.showsMinimap)
		#expect(!minimap.isHidden)
	}

	@Test func toolbarAllowsOptionalMinimapAndSearchFeedsMinimapTicks() throws
	{
		let previousShowsMinimap = Preferences.instance.showsMinimap
		Preferences.instance.showsMinimap = true
		defer { Preferences.instance.showsMinimap = previousShowsMinimap }

		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try #require(workspace.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}

		window.setFrame(NSRect(x: 100, y: 100, width: 1000, height: 600), display: true)
		session.showWindow()

		let toolbar = try #require(window.toolbar)
		let allowed = workspace.toolbarController.toolbarAllowedItemIdentifiers(toolbar)
		let defaults = workspace.toolbarController.toolbarDefaultItemIdentifiers(toolbar)
		#expect(allowed.contains(.init("Editor.Minimap")))
		#expect(!defaults.contains(.init("Editor.Minimap")))

		let minimapToolbarItem = try #require(
			workspace.toolbarController.toolbar(toolbar, itemForItemIdentifier: .init("Editor.Minimap"), willBeInsertedIntoToolbar: true)
		)
		#expect(minimapToolbarItem.image != nil)
		#expect(minimapToolbarItem.action != nil)

		let controller = document.prepareEditor()
		let editor = try #require(controller.textView)
		let minimap = try #require(controller.minimapView)
		editor.string = "alpha\nneedle one\nbeta\nNEEDLE two\ngamma"
		editor.rebuildMinimapSnapshotNow()

		// Right Find & Replace sidebar feeds live match lines to the minimap.
		let findPanel = workspace.findSidebarController
		_ = findPanel.view
		findPanel.findField.stringValue = "needle"
		findPanel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: findPanel.findField))
		#expect(minimap.findMatchLines == [1, 3])

		findPanel.findField.stringValue = ""
		findPanel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: findPanel.findField))
		#expect(minimap.findMatchLines.isEmpty)

		// Toolbar quick-search popover also feeds and clears match lines.
		workspace.toolbarController.searchField.stringValue = "needle"
		workspace.toolbarController.controlTextDidChange(
			Notification(name: NSControl.textDidChangeNotification, object: workspace.toolbarController.searchField)
		)
		#expect(minimap.findMatchLines == [1, 3])

		_ = workspace.toolbarController.control(
			workspace.toolbarController.searchField,
			textView: NSTextView(),
			doCommandBy: #selector(NSResponder.cancelOperation(_:))
		)
		#expect(minimap.findMatchLines.isEmpty)
	}

	@Test func showsMinimapPreferenceDefaultsToTruePersistsAndResets() throws
	{
		let suite = "NeoNoto.MinimapSettings." + UUID().uuidString
		let preferences = try #require(Preferences(suiteName: suite))
		defer { preferences.removePersistentDomain(forName: suite) }

		#expect(preferences.showsMinimap)
		var changeCount = 0
		let bindings = SettingsBindings(preferences: preferences, changed: { changeCount += 1 })
		bindings.bool(\.showsMinimap).wrappedValue = false
		#expect(!preferences.showsMinimap)
		#expect(changeCount == 1)

		let reloaded = try #require(Preferences(suiteName: suite))
		#expect(!reloaded.showsMinimap)

		preferences.resetToDefault()
		#expect(preferences.showsMinimap)
	}
}

@Suite("Right inspector", .serialized)
@MainActor
struct RightInspectorTests
{
	@Test func inspectorSwitchesTabsAndShowFindReturnsToFindTab() throws
	{
		let session = DocumentSession()
		let document = Document()
		document.fileType = "public.plain-text"
		session.activate(document, show: false)
		let workspace = session.windowController
		let window = try #require(workspace.window)
		defer {
			document.updateChangeCount(.changeCleared)
			document.close()
			window.orderOut(nil)
		}
		window.setFrame(NSRect(x: 100, y: 100, width: 1100, height: 640), display: true)
		session.showWindow()

		let inspector = workspace.rightInspectorController
		_ = inspector.view
		#expect(inspector.selectedTab == .info)
		#expect(RightInspectorController.Tab.info.rawValue == 0)
		#expect(RightInspectorController.Tab.outline.rawValue == 1)
		#expect(RightInspectorController.Tab.find.rawValue == 2)
		#expect(inspector.tabControl.selectedSegment == RightInspectorController.Tab.info.rawValue)

		inspector.selectTab(.outline)
		#expect(inspector.selectedTab == .outline)
		#expect(inspector.tabControl.selectedSegment == RightInspectorController.Tab.outline.rawValue)

		// Closing and reopening via toggleFindSidebar preserves the active tab.
		workspace.toggleFindSidebar(nil)
		#expect(!workspace.findSidebarItem.isCollapsed)
		#expect(inspector.selectedTab == .outline)
		workspace.toggleFindSidebar(nil)
		#expect(workspace.findSidebarItem.isCollapsed)
		workspace.toggleFindSidebar(nil)
		#expect(!workspace.findSidebarItem.isCollapsed)
		#expect(inspector.selectedTab == .outline)

		// Switching to Info and then invoking showFindSidebar switches to Find.
		inspector.selectTab(.info)
		#expect(inspector.selectedTab == .info)
		workspace.showFindSidebar(replace: false)
		#expect(!workspace.findSidebarItem.isCollapsed)
		#expect(inspector.selectedTab == .find)
	}

	@Test func findSidebarPopulatesClickableMatchListAndJumpsToRow() throws
	{
		let editor = EditorView()
		editor.string = "alpha line\nbeta needle here\ngamma line\ndelta NEEDLE end"
		let panel = FindReplaceSidebarController()
		panel.editorProvider = { editor }
		_ = panel.view

		panel.findField.stringValue = "needle"
		panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: panel.findField))
		#expect(panel.matchItems.count == 2)
		#expect(panel.matchItems[0].lineNumber == 2)
		#expect(panel.matchItems[0].preview == "beta needle here")
		#expect(panel.matchItems[1].lineNumber == 4)
		#expect(panel.matchItems[1].preview == "delta NEEDLE end")

		panel.resultsTableView.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
		panel.selectMatchRow(nil)
		#expect(editor.selectedRange() == panel.matchItems[1].range)
	}

	@Test func outlineScannerParsesMarkdownJsonSwiftAndMarkersAndFilters() throws
	{
		let markdown = """
		# Intro
		```markdown
		# Not a heading
		```
		## Details
		<!-- TODO: expand details -->
		"""
		let mdItems = DocumentOutlineScanner.scan(text: markdown, language: .markdown)
		#expect(mdItems.map(\.title) == ["Intro", "Details", "TODO: expand details -->"])
		#expect(mdItems.map(\.kind) == [.heading, .heading, .marker])
		#expect(mdItems[0].level == 0)
		#expect(mdItems[1].level == 1)

		let json = """
		{
		  "name": "NeoNoto",
		  "settings": {
		    "tabSize": 4
		  }
		}
		"""
		let jsonItems = DocumentOutlineScanner.scan(text: json, language: .json)
		#expect(jsonItems.map(\.title) == ["name", "settings", "tabSize"])

		let swift = """
		final class EditorController {
			// MARK: Lifecycle
			func loadView() {}
		}
		"""
		let swiftItems = DocumentOutlineScanner.scan(text: swift, language: .swift)
		#expect(swiftItems.map(\.title) == ["EditorController", "MARK: Lifecycle", "loadView()"])
		#expect(swiftItems.map(\.kind) == [.type, .marker, .function])

		// Verify OutlineSidebarController live filtering and click-to-jump.
		let document = Document()
		document.fileType = "public.plain-text"
		document.fileURL = URL(fileURLWithPath: "/tmp/NeoNoto-outline-test.swift")
		defer {
			document.fileURL = nil
			document.updateChangeCount(.changeCleared)
			document.close()
		}
		let editor = EditorView()
		editor.string = swift
		let outline = OutlineSidebarController()
		outline.documentProvider = { document }
		outline.editorProvider = { editor }
		_ = outline.view

		#expect(outline.filteredItems.count == 3)
		outline.filterField.stringValue = "loadView"
		outline.filterChanged(nil)
		#expect(outline.filteredItems.count == 1)
		outline.tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
		outline.jumpToSelectedItem(nil)
		#expect(editor.selectedRange() == outline.filteredItems[0].range)
	}

	@Test func documentInfoShowsLiveStatsAndTogglesPreferences() throws
	{
		let previousWrap = Preferences.instance.wrapsLines
		let previousMinimap = Preferences.instance.showsMinimap
		defer {
			Preferences.instance.wrapsLines = previousWrap
			Preferences.instance.showsMinimap = previousMinimap
		}

		let document = Document()
		document.fileType = "public.plain-text"
		document.fileURL = URL(fileURLWithPath: "/tmp/NeoNoto-info-test.swift")
		defer {
			document.fileURL = nil
			document.updateChangeCount(.changeCleared)
			document.close()
		}
		let editor = EditorView()
		editor.string = "hello world\nsecond line here"
		editor.setSelectedRange(NSRange(location: 0, length: 5))

		let info = DocumentInfoSidebarController()
		info.documentProvider = { document }
		info.editorProvider = { editor }
		_ = info.view

		#expect(info.linesValue.stringValue == "2")
		#expect(info.wordsValue.stringValue == "5")
		#expect(info.charsValue.stringValue == "28")
		#expect(info.selectionValue.stringValue == "5 chars")
		#expect(info.languageValue.stringValue == "Swift")

		let initialWrap = Preferences.instance.wrapsLines
		info.wrapCheckbox.state = initialWrap ? .off : .on
		info.wrapCheckbox.sendAction(info.wrapCheckbox.action, to: info.wrapCheckbox.target)
		#expect(Preferences.instance.wrapsLines == !initialWrap)

		let initialMinimap = Preferences.instance.showsMinimap
		info.minimapCheckbox.state = initialMinimap ? .off : .on
		info.minimapCheckbox.sendAction(info.minimapCheckbox.action, to: info.minimapCheckbox.target)
		#expect(Preferences.instance.showsMinimap == !initialMinimap)
	}
}

@Suite("Workspace auto-expand height", .serialized)
@MainActor
struct WorkspaceAutoExpandHeightTests
{
	@Test func longTextExpandsWindowHeightWithinScreenAndRespectsManualResize() throws
	{
		let session = DocumentSession()
		let shortDoc = Document()
		shortDoc.fileType = "public.plain-text"
		let longDoc = Document()
		longDoc.fileType = "public.plain-text"
		let workspace = session.windowController
		let window = try #require(workspace.window)
		defer {
			for document in [shortDoc, longDoc] {
				document.updateChangeCount(.changeCleared)
				document.close()
			}
			window.orderOut(nil)
		}

		let initialFrame = NSRect(x: 120, y: 200, width: 820, height: 700)
		window.setFrame(initialFrame, display: true)
		session.showWindow()
		let baselineHeight = window.frame.height

		// Short text should keep the window height unchanged.
		shortDoc.prepareEditor().textView.string = "Short note\nOnly two lines."
		session.activate(shortDoc, show: false)
		#expect(abs(window.frame.height - baselineHeight) < 1)

		// Long text should expand the window height downward while clamping to the visible screen.
		longDoc.prepareEditor().textView.string = (1...140).map { "Line \($0): auto-expand height verification." }.joined(separator: "\n")
		session.activate(longDoc, show: false)

		let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
		if let visibleFrame, visibleFrame.height - 24 > baselineHeight + 1 {
			#expect(window.frame.height > baselineHeight)
			#expect(window.frame.height <= visibleFrame.height - 24 + 1)
			#expect(window.frame.minY >= visibleFrame.minY + 11)
			#expect(window.frame.maxY <= visibleFrame.maxY - 11)
		}

		// Simulate a user manually resizing the window height shorter; further edits must not re-expand it.
		let manualHeight: CGFloat = 700
		workspace.windowWillStartLiveResize(Notification(name: NSWindow.willStartLiveResizeNotification, object: window))
		var resizedFrame = window.frame
		resizedFrame.size.height = manualHeight
		window.setFrame(resizedFrame, display: true)
		let settledManualHeight = window.frame.height
		workspace.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))

		let editor = longDoc.prepareEditor()
		editor.textView.string += "\n" + (141...220).map { "Extra line \($0)" }.joined(separator: "\n")
		editor.textDidChange(Notification(name: NSText.didChangeNotification, object: editor.textView))
		#expect(abs(window.frame.height - settledManualHeight) < 1)
	}
}

@Suite("Tier 1 & 2 features", .serialized)
@MainActor
struct TierOneAndTwoFeatureTests
{
	@Test func lineEndingDetectionAndConversion()
	{
		#expect(LineEnding.detect(in: "a\nb\nc") == (.lf, false))
		#expect(LineEnding.detect(in: "a\r\nb\r\nc") == (.crlf, false))
		#expect(LineEnding.detect(in: "a\rb\rc") == (.cr, false))
		#expect(LineEnding.detect(in: "a\r\nb\nc").isMixed == true)
		#expect(LineEnding.lf.converting("a\r\nb\rc") == "a\nb\nc")
		#expect(LineEnding.crlf.converting("a\nb\nc") == "a\r\nb\r\nc")
		#expect(LineEnding.cr.converting("a\r\nb\nc") == "a\rb\rc")
	}

	@Test func matchingBracketRangesFindsNestedPairs()
	{
		let text: NSString = "func foo(a: [Int]) { return (a[0]) }"
		let pair = EditorView.matchingBracketRanges(in: text, cursorLocation: 8)
		#expect(pair?.0 == NSRange(location: 8, length: 1))
		#expect(pair?.1 == NSRange(location: 17, length: 1))

		let closingPair = EditorView.matchingBracketRanges(in: text, cursorLocation: 18)
		#expect(closingPair?.0 == NSRange(location: 8, length: 1))
		#expect(closingPair?.1 == NSRange(location: 17, length: 1))

		#expect(EditorView.matchingBracketRanges(in: "unmatched (" as NSString, cursorLocation: 10) == nil)
	}

	@Test func lineEditingCommandsTransformTextWithUndo()
	{
		let editor = EditorView()
		editor.string = "alpha\nbeta\ngamma"
		editor.setSelectedRange(NSRange(location: 6, length: 0)) // on "beta"

		editor.moveLinesUp(nil)
		#expect(editor.string == "beta\nalpha\ngamma")

		editor.moveLinesDown(nil)
		#expect(editor.string == "alpha\nbeta\ngamma")

		editor.setSelectedRange(NSRange(location: 0, length: 0))
		editor.duplicateLines(nil)
		#expect(editor.string == "alpha\nalpha\nbeta\ngamma")

		editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
		editor.deduplicateSelectedLines(nil)
		#expect(editor.string == "alpha\nbeta\ngamma")

		editor.string = "zebra\nalpha\nmiddle"
		editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
		editor.sortSelectedLines(nil)
		#expect(editor.string == "alpha\nmiddle\nzebra")

		editor.string = "line one   \nline two\t\n"
		editor.trimTrailingWhitespace(nil)
		#expect(editor.string == "line one\nline two\n")

		editor.syntaxLanguage = .swift
		editor.string = "let x = 1\nlet y = 2"
		editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
		editor.toggleComment(nil)
		#expect(editor.string == "// let x = 1\n// let y = 2")
		editor.toggleComment(nil)
		#expect(editor.string == "let x = 1\nlet y = 2")
	}

	@Test func quickOpenFuzzyScoreRanksMatches() throws
	{
		let exact = try #require(QuickOpenItem.fuzzyScore(query: "Document.swift", target: "Document.swift"))
		let prefix = try #require(QuickOpenItem.fuzzyScore(query: "Doc", target: "Document.swift"))
		let subseq = try #require(QuickOpenItem.fuzzyScore(query: "ds", target: "Document.swift"))
		#expect(exact > prefix)
		#expect(prefix > subseq)
		#expect(QuickOpenItem.fuzzyScore(query: "xyz", target: "Document.swift") == nil)
	}

	@Test func findSidebarSearchesAcrossOpenFilesAndActivatesTarget() throws
	{
		let first = Document()
		first.fileType = "public.plain-text"
		first.fileURL = URL(fileURLWithPath: "/tmp/NeoNoto-open-find-1.txt")
		let second = Document()
		second.fileType = "public.plain-text"
		second.fileURL = URL(fileURLWithPath: "/tmp/NeoNoto-open-find-2.txt")
		defer {
			for doc in [first, second] {
				doc.fileURL = nil
				doc.updateChangeCount(.changeCleared)
				doc.close()
			}
		}
		first.prepareEditor().textView.string = "first file\nneedle one"
		second.prepareEditor().textView.string = "second file\nneedle two\nneedle three"

		var activated: Document?
		let panel = FindReplaceSidebarController()
		panel.editorProvider = { first.editorController?.textView }
		panel.documentsProvider = { [first, second] }
		panel.activateDocumentHandler = { activated = $0 }
		_ = panel.view

		panel.setSearchScope(.openFiles)
		panel.findField.stringValue = "needle"
		panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: panel.findField))

		// 2 file headers + 3 match rows = 5 total rows.
		#expect(panel.matchItems.count == 3)
		#expect(panel.resultRows.count == 5)

		// Row 3 is the first match inside `second` (0: header1, 1: match1, 2: header2, 3: match2).
		panel.resultsTableView.selectRowIndexes(IndexSet(integer: 3), byExtendingSelection: false)
		panel.selectMatchRow(nil)
		#expect(activated === second)
		#expect(second.editorController?.textView.selectedRange() == panel.matchItems[1].range)
	}

	@Test func sessionStateStoreRoundTripsWorkspaceState() throws
	{
		let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: directory) }

		let store = SessionStateStore(fileURL: directory.appendingPathComponent("session-state.json"))
		let sample = WorkspaceSessionState(
			version: 1,
			openFiles: [
				WorkspaceSessionState.OpenFileEntry(path: "/tmp/alpha.txt", selectionLocation: 0, selectionLength: 0, scrollX: 0, scrollY: 0),
				WorkspaceSessionState.OpenFileEntry(path: "/tmp/beta.swift", selectionLocation: 12, selectionLength: 4, scrollX: 0, scrollY: 48)
			],
			activeFilePath: "/tmp/beta.swift",
			activeDraftID: nil,
			leftSidebarCollapsed: true,
			rightInspectorCollapsed: false
		)
		try store.save(sample)
		let loaded = try #require(store.load())
		#expect(loaded == sample)
	}
}
}
