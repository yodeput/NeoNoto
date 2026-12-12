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
			#expect(host.rootView.panes.count == 3)
			for pane in SettingsPane.allCases {
				host.rootView.navigation.select(pane)
				window.contentView?.layoutSubtreeIfNeeded()
				#expect(host.rootView.navigation.currentPane == pane)
				#expect(host.rootView.panes[pane.rawValue].view.window === window)
			}
			host.rootView.navigation.goBack()
			#expect(host.rootView.navigation.currentPane == .appearance)
			host.rootView.navigation.goForward()
			#expect(host.rootView.navigation.currentPane == .about)
			#expect(window.toolbarStyle == .unified)
			return
		}
		let split = try #require(window.contentViewController as? NSSplitViewController)
		let scroll = try #require(split.splitViewItems.first?.viewController.view as? NSScrollView)
		let list = try #require(scroll.documentView as? NSTableView)
		#expect(list.numberOfRows == 3)
		for row in 0..<3 {
			list.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
			window.contentView?.layoutSubtreeIfNeeded()
			#expect(window.title == ["General", "Appearance", "About"][row])
			#expect(split.splitViewItems.last?.viewController.view.subviews.count == 1)
		}
	}

	@Test func appearancePreviewResizesAndTabsExposeTheirControls() throws
	{
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
		let page = try #require(ThemePreferencesController.make(preferencesWindow: window) as? ThemePreferencesController)
		window.contentViewController = page
		defer { window.orderOut(nil) }
		page.viewWillAppear()
		if #available(macOS 13.0, *) {
			#expect(page.children.contains { $0 is NSHostingController<AppearanceSettingsView> })
			for width in [600.0, 800.0] {
				window.setContentSize(NSSize(width: width, height: 700))
				page.view.layoutSubtreeIfNeeded()
				let preview = try #require(page.editorPreviewTextView.enclosingScrollView)
				#expect(preview.frame.width > 400)
				#expect(preview.frame.height >= 200)
				#expect(page.editorPreviewTextView.invisiblesLayoutManager != nil)
			}
			return
		}
		func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
		let tabs = try #require(descendants(page.view).compactMap { $0 as? NSSegmentedControl }.first { $0.identifier?.rawValue == "appearanceTabs" })
		for width in [600.0, 800.0] {
			window.setContentSize(NSSize(width: width, height: 700))
			page.view.layoutSubtreeIfNeeded()
			let preview = try #require(page.editorPreviewTextView.enclosingScrollView)
			#expect(preview.frame.width > width - 60)
			#expect(preview.frame.height > 250)
		}
		for index in 0...2 {
			tabs.selectedSegment = index
			#expect(tabs.sendAction(tabs.action, to: tabs.target))
			page.view.layoutSubtreeIfNeeded()
			#expect(page.editorPreviewTextView.enclosingScrollView?.frame.width ?? 0 > 700)
		}
	}

	@Test func aboutIsCenteredAndShowsCurrentAuthorAndRepository() throws
	{
		let controller = AboutSettingsController()
		let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
		window.contentViewController = controller
		defer { window.orderOut(nil) }
		window.contentView?.layoutSubtreeIfNeeded()
		func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
		let content = try #require(window.contentView)
		let labels = descendants(content).compactMap { $0 as? NSTextField }
		#expect(labels.contains { $0.stringValue == "Yogi Dewansyah" })
		#expect(labels.contains { $0.stringValue.contains("Based on Noto.") })
		#expect(!labels.contains { $0.stringValue.contains("Bruno") })
		let title = try #require(labels.first { $0.stringValue == "NeoNoto" })
		#expect(title.alignment == .center)
		#expect(abs(title.convert(title.bounds, to: content).midX - content.bounds.midX) < 1)
		#expect(AboutSettingsController.repositoryURL?.absoluteString == "https://github.com/yodeput/NeoNoto")
		#expect(descendants(content).compactMap { $0 as? NSButton }.contains { $0.title == "GitHub Repository" && $0.action != nil })
	}
}

@MainActor
final class WorkspaceLayoutTests: XCTestCase
{
	func testEditorToolbarTracksPanelDuringResizeAndSidebarToggles() throws
	{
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

	func testToolbarSimpleSearchIsIndependentOfRightSidebar() throws
	{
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
			.init("Editor.Invisibles"), .init("Editor.GoToLine"), .space, .init("Editor.Search"),
			.space, .init("Window.EditorTrailingSpace"), .init("Window.ToggleFindSidebar")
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
}

@Suite(.serialized)
@MainActor
struct FileIconTests
{
	@Test func resolvesRequestedExtensionsAndCaseInsensitiveNames()
	{
		let expected = ["txt": "text", "json": "json", "tsx": "reactts", "ts": "typescript",
			"js": "js", "jsx": "reactjs", "md": "markdown", "html": "html", "css": "css", "py": "python", "go": "go", "clj": "clojure", "cxx": "cpp"]
		for (ext, icon) in expected {
			let url = URL(fileURLWithPath: "/tmp/Example." + ext.uppercased())
			#expect(FileIconProvider.iconName(for: url, isLight: false) == "file_type_" + icon)
		}
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/PACKAGE.JSON"), isLight: false) == "file_type_npm")
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/Dockerfile"), isLight: false) == "file_type_docker")
		#expect(FileIconProvider.iconName(for: URL(fileURLWithPath: "/tmp/module.d.ts"), isLight: false) == "file_type_typescriptdef")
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

	@Test func bundlesEveryMappedIconAndFinderExtension()
	{
		let mappings = FileIconProvider.mappings
		#expect(mappings.extensions.count > 1100)
		#expect(mappings.filenames.count > 1500)
		let bundle = Bundle(for: FileRowView.self)
		let names = Set(mappings.extensions.values).union(mappings.filenames.values).union(mappings.light.values)
		for name in names {
			#expect(bundle.url(forResource: name, withExtension: "icns") != nil, "Missing artwork: \(name)")
		}
		let declarations = bundle.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
		var finderIcons: [String: String] = [:]
		for declaration in declarations {
			guard let icon = declaration["CFBundleTypeIconFile"] as? String,
				  let extensions = declaration["CFBundleTypeExtensions"] as? [String] else { continue }
			for ext in extensions { finderIcons[ext] = icon }
		}
		for (ext, icon) in mappings.extensions {
			#expect(finderIcons[ext] == icon + ".icns", "Missing Finder association: \(ext)")
		}
	}
}
