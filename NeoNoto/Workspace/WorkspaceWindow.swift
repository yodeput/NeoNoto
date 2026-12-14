//
//  WorkspaceWindow.swift
//  Noto
//
//  Created by Bruno Philipe on 21/2/17.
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

import Cocoa

/// The single native window forwards editor commands to its active document's editor.
final class WorkspaceWindow: NSWindow
{
	var session: DocumentSession? { (windowController as? WorkspaceWindowController)?.session }
	var editorController: EditorViewController? { session?.activeDocument?.editorController }
	var textView: EditorView! { editorController?.textView }
	var editorPane: NSView? { editorController?.view }
	var currentInfoBarController: InfoBar? { editorController?.currentInfoBarController }
	var documentSplitViewController: NSSplitViewController? { (windowController as? WorkspaceWindowController)?.splitViewController }
	var filesSidebarController: FilesSidebarController? { (windowController as? WorkspaceWindowController)?.filesSidebarController }
	var text: String {
		get { textView?.string ?? "" }
		set { textView?.string = newValue }
	}

	override func validateMenuItem(_ item: NSMenuItem) -> Bool
	{
		if item.action == #selector(workspaceFindAction(_:)) { return editorController != nil }
		if item.action == #selector(findInOpenFiles(_:)) { return !(session?.documents.filter { !$0.isSessionClosed }.isEmpty ?? true) }
		if item.action == #selector(toggleSidebar(_:)) {
			item.title = documentSplitViewController?.splitViewItems.first?.isCollapsed == true ? "Show Left Sidebar" : "Hide Left Sidebar"
			return true
		}
		if item.action == #selector(toggleFindSidebar(_:)) {
			let collapsed = (windowController as? WorkspaceWindowController)?.findSidebarItem?.isCollapsed ?? true
			item.title = collapsed ? "Show Right Sidebar" : "Hide Right Sidebar"
			return true
		}
		if item.action == #selector(showQuickOpen(_:)) || item.action == #selector(showCommandPalette(_:)) {
			return true
		}
		if item.action == #selector(toggleWordWrap(_:)) {
			item.state = Preferences.instance.wrapsLines ? .on : .off
			return true
		}
		if item.action == #selector(toggleLineNumbers(_:)) { item.title = textView?.lineNumbersVisible == true ? "Hide Line Numbers" : "Show Line Numbers" }
		if item.action == #selector(toggleShowInvisibles(_:)) { item.title = textView?.showsInvisibleCharacters == true ? "Hide Invisible Characters" : "Show Invisible Characters" }
		if item.action == #selector(toggleMinimap(_:)) { item.title = Preferences.instance.showsMinimap ? "Hide Minimap" : "Show Minimap" }
		if [#selector(toggleMarkdownPreview(_:)), #selector(toggleMarkdownToolbar(_:)), #selector(setMarkdownEditorMode(_:)), #selector(setMarkdownSplitMode(_:)), #selector(setMarkdownPreviewOnlyMode(_:)), #selector(exportMarkdownAsHTML(_:)), #selector(exportMarkdownAsPDF(_:))].contains(where: { $0 == item.action }) {
			guard let editor = editorController else { return false }
			return editor.validateMenuItem(item)
		}
		if [#selector(toggleLineNumbers(_:)), #selector(toggleShowInvisibles(_:)), #selector(toggleMinimap(_:)), #selector(jumpToALine(_:)), #selector(copyDocumentStatToPasteboard(_:))].contains(where: { $0 == item.action }) { return editorController != nil }
		return super.validateMenuItem(item)
	}

	@IBAction func toggleSidebar(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.toggleSidebar(sender) }
	@IBAction func toggleFindSidebar(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.toggleFindSidebar(sender) }
	@IBAction func showQuickOpen(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.showQuickOpen(sender) }
	@IBAction func showCommandPalette(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.showCommandPalette(sender) }
	@IBAction func findInOpenFiles(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.findInOpenFiles(sender) }
	@IBAction func toggleWordWrap(_ sender: Any?) { Preferences.instance.wrapsLines.toggle() }
	@IBAction func workspaceFindAction(_ sender: Any?) { (windowController as? WorkspaceWindowController)?.performWorkspaceFindAction(sender) }
	@IBAction func toggleLineNumbers(_ sender: Any?) { editorController?.toggleLineNumbers(sender) }
	@IBAction func toggleShowInvisibles(_ sender: Any?) { editorController?.toggleShowInvisibles(sender) }
	@IBAction func toggleMinimap(_ sender: Any?) { editorController?.toggleMinimap(sender) }
	@IBAction func jumpToALine(_ sender: Any?) { editorController?.jumpToALine(sender) }
	@IBAction func copyDocumentStatToPasteboard(_ sender: Any?) { editorController?.copyDocumentStatToPasteboard(sender) }
	@IBAction func toggleMarkdownPreview(_ sender: Any?) { editorController?.toggleMarkdownPreview(sender) }
	@IBAction func toggleMarkdownToolbar(_ sender: Any?) { editorController?.toggleMarkdownToolbar(sender) }
	@IBAction func setMarkdownEditorMode(_ sender: Any?) { editorController?.setMarkdownEditorMode(sender) }
	@IBAction func setMarkdownSplitMode(_ sender: Any?) { editorController?.setMarkdownSplitMode(sender) }
	@IBAction func setMarkdownPreviewOnlyMode(_ sender: Any?) { editorController?.setMarkdownPreviewOnlyMode(sender) }
	@IBAction func exportMarkdownAsHTML(_ sender: Any?) { editorController?.exportMarkdownAsHTML(sender) }
	@IBAction func exportMarkdownAsPDF(_ sender: Any?) { editorController?.exportMarkdownAsPDF(sender) }
	func encodingDidChange(document: Document, newEncoding: String.Encoding) { editorController?.encodingDidChange(document: document, newEncoding: newEncoding) }
}

enum WorkspaceFileDrop
{
	static func containsFileURLs(_ pasteboard: NSPasteboard) -> Bool
	{
		pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
	}

	static func supportedURLs(_ pasteboard: NSPasteboard, controller: NSDocumentController = .shared) -> [URL]
	{
		let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
		var seen = Set<URL>()
		return urls.filter { url in
			guard url.isFileURL, seen.insert(url.standardizedFileURL).inserted,
				let values = try? url.resourceValues(forKeys: [.isRegularFileKey]), values.isRegularFile == true,
				let type = try? controller.typeForContents(of: url), controller.documentClass(forType: type) != nil else { return false }
			return true
		}
	}
}
