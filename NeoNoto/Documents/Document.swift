//
//  Document.swift
//  Noto
//
//  Created by Bruno Philipe on 14/1/17.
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

class Document: NSDocument
{
	private var loadedString: String? = nil
	private var usedEncoding: String.Encoding = .utf8

	private var pendingOperations = [PendingOperation]()

	override init()
	{
	    super.init()
		hasUndoManager = true

		// Add your subclass-specific initialization here.
	}

	private var draftPlaceholderTitle = "Untitled"
	private(set) var recoveryID = UUID()
	private(set) var wasRecovered = false
	weak var documentSession: DocumentSession?
	private var pendingRecoveryState: DraftRecord?
	private var session: DocumentSession { documentSession ?? .shared }
	private(set) var editorController: EditorViewController?
	private(set) var isSessionClosed = false

	func prepareEditor() -> EditorViewController
	{
		if let editor = editorController { return editor }
		let editor = EditorViewController(nibName: "Editor", bundle: Bundle.main)
		editorController = editor
		editor.setup(self)
		sendDataToWindow()
		if let state = pendingRecoveryState {
			editor.restoreRecoveryViewState(state)
			pendingRecoveryState = nil
		}
		return editor
	}


	func recoveryRecord() -> DraftRecord
	{
		let selection = editorController?.textView.selectedRange() ?? NSRange(location: pendingRecoveryState?.selectionLocation ?? 0, length: pendingRecoveryState?.selectionLength ?? 0)
		let origin = editorController?.textView.enclosingScrollView?.contentView.bounds.origin
		return DraftRecord(version: 1, id: recoveryID, text: editorController?.text ?? loadedString ?? "",
			placeholderTitle: draftPlaceholderTitle, encoding: usedEncoding.rawValue, fileURL: fileURL,
			isEdited: isDocumentEdited, selectionLocation: selection.location, selectionLength: selection.length,
			scrollX: Double(origin?.x ?? CGFloat(pendingRecoveryState?.scrollX ?? 0)),
			scrollY: Double(origin?.y ?? CGFloat(pendingRecoveryState?.scrollY ?? 0)), updatedAt: Date())
	}

	static func recover(_ record: DraftRecord, in session: DocumentSession) -> Document
	{
		let document = Document()
		document.documentSession = session
		document.recoveryID = record.id
		document.wasRecovered = true
		document.loadedString = record.text
		document.usedEncoding = String.Encoding(rawValue: record.encoding)
		document.draftPlaceholderTitle = record.placeholderTitle
		document.pendingRecoveryState = record
		document.fileType = "public.plain-text"
		document.fileURL = record.fileURL
		document.updateDraftDisplayName()
		if record.isEdited { document.updateChangeCount(.changeDone) }
		return document
	}

	func setDraftPlaceholderTitle(_ title: String)
	{
		draftPlaceholderTitle = title
		updateDraftDisplayName()
	}

	func updateDraftDisplayName()
	{
		guard fileURL == nil, !isSessionClosed else { return }
		let prefix = (editorController?.text ?? loadedString ?? "").prefix(15).map { $0.isNewline ? " " : String($0) }.joined()
		let title = prefix.isEmpty ? draftPlaceholderTitle : prefix
		guard displayName != title else { return }
		displayName = title
		for controller in windowControllers { controller.synchronizeWindowTitleWithDocumentName() }
		NotificationCenter.default.post(name: DocumentSession.stateDidChange, object: self)
	}

	override func makeWindowControllers()
	{
		session.activate(self, show: false)
	}

	override func showWindows() { session.activate(self) }

	override var windowForSheet: NSWindow?
	{
		guard !isSessionClosed else { return nil }
		session.activate(self, show: false)
		return session.windowController.window
	}

	override func canClose(withDelegate delegate: Any, shouldClose: Selector?, contextInfo: UnsafeMutableRawPointer?)
	{
		guard session.isRecoveryEnabled else {
			session.activate(self)
			super.canClose(withDelegate: delegate, shouldClose: shouldClose, contextInfo: contextInfo)
			return
		}
		var mayClose = true
		do { try session.persistForClose(self) }
		catch { NSApp.presentError(error); mayClose = false }
		// AppKit's close-all flow uses this typed Objective-C delegate callback.
		if let selector = shouldClose, let receiver = delegate as? NSObject, receiver.responds(to: selector) {
			typealias CloseCallback = @convention(c) (AnyObject, Selector, NSDocument, Bool, UnsafeMutableRawPointer?) -> Void
			let callback = unsafeBitCast(receiver.method(for: selector), to: CloseCallback.self)
			callback(receiver, selector, self, mayClose, contextInfo)
		}
	}

	override func close()
	{
		guard !isSessionClosed else { return }
		do { try session.persistForClose(self) }
		catch { NSApp.presentError(error); return }
		isSessionClosed = true
		session.remove(self)
		super.close()
		editorController?.textView.textStorageObserver = nil
		editorController?.textView.invisiblesLayoutManager?.editorLayoutManagerDataSource = nil
		undoManager?.removeAllActions()
		editorController = nil
	}

	override func updateChangeCount(_ change: NSDocument.ChangeType)
	{
		super.updateChangeCount(change)
		NotificationCenter.default.post(name: DocumentSession.stateDidChange, object: self)
	}

	override var fileURL: URL?
	{
		didSet
		{
			if let url = fileURL { displayName = url.lastPathComponent }
			editorController?.textView.documentURL = fileURL
			// AppKit records the recent URL after assigning it during open/save.
			DispatchQueue.main.async {
				NotificationCenter.default.post(name: FilesSidebarController.historyDidChange, object: nil)
			}
		}
	}

	var window: WorkspaceWindow? { session.activeDocument === self ? session.windowController.window as? WorkspaceWindow : nil }

	var encoding: String.Encoding
	{
		return usedEncoding
	}

	// Keep new documents URL-less until the user explicitly completes Save.
	override class var autosavesDrafts: Bool { false }

	override class var autosavesInPlace: Bool
	{
		return false
	}

	override var shouldRunSavePanelWithAccessoryView: Bool
	{
		return false
	}

	override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool
	{
		if let operation = popFirstPendingOperationOf(type: SavePanelMessageOperation.self)
		{
			let label = NSTextField(string: operation.message)
			label.allowsEditingTextAttributes = false
			label.isSelectable = false
			label.isBordered = false
			label.drawsBackground = false

			savePanel.accessoryView = label
		}

		savePanel.isExtensionHidden = false
		savePanel.allowsOtherFileTypes = true

		return super.prepareSavePanel(savePanel)
	}

	override func data(ofType typeName: String) throws -> Data
	{
		if let data = (editorController?.text ?? loadedString ?? "").data(using: usedEncoding)
		{
			return data
		}

		throw NSError(domain: NSOSStatusErrorDomain, code: unimpErr, userInfo: nil)
	}

	override func write(to url: URL, ofType typeName: String) throws
	{
		let oldEncoding = self.usedEncoding

		do
		{
			if let operation = popFirstPendingOperationOf(type: ChangeEncodingNotificationOperation.self)
			{
				self.usedEncoding = operation.encoding

				try data(ofType: typeName).write(to: url)

				self.editorController?.encodingDidChange(document: self, newEncoding: usedEncoding)
			}
			else
			{
				try data(ofType: typeName).write(to: url)
			}
		}
		catch let error
		{
			self.usedEncoding = oldEncoding
			throw error
		}
	}

	override func revert(toContentsOf url: URL, ofType typeName: String) throws
	{
		if url.isFileURL
		{
			try read(from: url, ofType: typeName)
			sendDataToWindow()
			updateChangeCount(.changeCleared)
		}
		else
		{
			throw NSError(domain: kNeoNotoErrorDomain, code: 1020, userInfo: [NSLocalizedDescriptionKey: "Could not restore file"])
		}
	}

	override func read(from url: URL, ofType typeName: String) throws
	{
		if let (loadedString, usedEncoding) = EncodingTool.loadStringFromURL(url)
		{
			self.loadedString = loadedString
			self.usedEncoding = usedEncoding
		}
		else
		{
			throw NSError(domain: kNeoNotoErrorDomain, code: 1010, userInfo: [NSLocalizedDescriptionKey: "Could not load file"])
		}
	}

	override func fileNameExtension(forType typeName: String, saveOperation: NSDocument.SaveOperationType) -> String?
	{
		return fileURL?.pathExtension ?? "txt"
	}

	override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation
	{
		let window = prepareEditor()
		do
		{
			let jobTitle = fileURL?.lastPathComponent ?? window.textView.printJobTitle
			let printInfo = self.printInfo.copy() as! NSPrintInfo
			printInfo.isVerticallyCentered = false
			printInfo.dictionary().addEntries(from: printSettings)

			let printView = PrintingView(printInfo: printInfo, jobTitle: jobTitle)
			if let storage = window.textView.textStorage?.string
			{
				let textStorage = NSTextStorage(string: storage)
				printView.textView.layoutManager?.replaceTextStorage(textStorage)
			}

			printView.textView.textColor = NSColor.black
			printView.textView.font = Preferences.instance.editorFont
			printView.textView.lineNumbersView?.font = Preferences.instance.lineNumbersFont
			printView.textView.setLayoutOrientation(window.textView.layoutOrientation)
			
			if let lineNumbersView = printView.textView.lineNumbersView
			{
				lineNumbersView.backgroundColor = NSColor.white
				lineNumbersView.textColor = NSColor.black
			}

			let accessoryContoller = PrintAccessoryViewController.make()
			let printOperation = NSPrintOperation(view: printView, printInfo: printInfo)
			printOperation.showsPrintPanel = true
			printOperation.showsProgressPanel = true
			printOperation.jobTitle = jobTitle

			var originalSize = window.textView.frame.size

			if window.textView.lineNumbersVisible, let lineNumbersView = window.textView.lineNumbersView
			{
				originalSize.width += lineNumbersView.frame.width
			}

			printView.originalSize = originalSize
			printView.printPanelAccessoryController = accessoryContoller

			let printPanel = printOperation.printPanel
			printPanel.options = [
				printPanel.options,
				.showsPaperSize,
				.showsOrientation,
				.showsScaling
			]

			printPanel.addAccessoryController(accessoryContoller)

			return printOperation
		}
	}

	private func sendDataToWindow()
	{
		undoManager?.disableUndoRegistration()

		if let string = loadedString
		{
			editorController?.text = string
			loadedString = nil
			updateDraftDisplayName()
		}

		undoManager?.enableUndoRegistration()
	}

	fileprivate func reopenFileAskingForEncoding()
	{
		if let fileURL = self.fileURL
		{
			repeat
			{
				if let newEncoding = EncodingTool.showEncodingPicker(title: "Reopening file with specific encoding",
				                                                     message: "Please select an encoding to use while reopening the file:",
				                                                     currentEncoding: usedEncoding)
				{
					if let newString = try? String(contentsOf: fileURL, encoding: newEncoding)
					{
						self.loadedString = newString
						self.usedEncoding = newEncoding

						// Sends the re-encoded text
						sendDataToWindow()

						// Tells the window that the encoding changed
						editorController?.encodingDidChange(document: self, newEncoding: usedEncoding)

						// Resets the change status
						updateChangeCount(.changeCleared)
						return
					}
				}
				else
				{
					// User clicked cancel
					return
				}
			}
			while true
		}
	}

	fileprivate func saveFileAskingForEncoding(_ sender: Any?)
	{
		if let newEncoding = EncodingTool.showEncodingPicker(title: "Saving file with specific encoding",
		                                                     message: "Please select an encoding to use while saving the file:",
		                                                     currentEncoding: usedEncoding)
		{
			self.pendingOperations.append(SavePanelMessageOperation(message: "Saving file with new encoding: \(newEncoding.description)"))
			self.pendingOperations.append(ChangeEncodingNotificationOperation(encoding: newEncoding))

			saveAs(sender)
		}
	}

	private func popFirstPendingOperationOf<T: PendingOperation>(type: T.Type) -> T?
	{
		if let index = pendingOperations.firstIndex(where: { stored in stored is T })
		{
			let operation = pendingOperations[index]
			pendingOperations.remove(at: index)
			return operation as? T
		}

		return nil
	}
}

extension Document
{
	@IBAction func reopenWithEncoding(_ sender: Any?)
	{
		reopenFileAskingForEncoding()
	}

	@IBAction func saveAsWithEncoding(_ sender: Any?)
	{
		saveFileAskingForEncoding(sender)
	}

	@IBAction func increaseIndentation(_ sender: Any?)
	{
		editorController?.textView.increaseIndentation()
	}

	@IBAction func decreaseIndentation(_ sender: Any?)
	{
		editorController?.textView.decreaseIndentation()
	}

	@IBAction func changeIndentationWithSegmentedControl(_ sender: NSSegmentedControl?)
	{
		switch sender?.selectedSegment
		{
		case .some(0):
			editorController?.textView.decreaseIndentation()

		case .some(1):
			editorController?.textView.increaseIndentation()

		default:
			break
		}
	}
}

private protocol PendingOperation {}

private struct SavePanelMessageOperation: PendingOperation
{
	var message: String
}

private struct ChangeEncodingNotificationOperation: PendingOperation
{
	var encoding: String.Encoding
}
