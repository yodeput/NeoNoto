import AppKit

/// Owns independent NSDocuments while presenting their persistent editors in one window.
@MainActor
final class DocumentSession: NSObject
{
	static let shared = DocumentSession()
	static let stateDidChange = Notification.Name("DocumentSessionStateDidChange")
	private(set) var documents: [Document] = []
	private(set) var activeDocument: Document?
	lazy var windowController = WelcomeWindowController(session: self)
	private var nextDraftNumber = 1

	func activate(_ document: Document, show: Bool = true)
	{
		guard !document.isSessionClosed else { return }
		if !documents.contains(where: { $0 === document }) {
			if document.fileURL != nil { documents.insert(document, at: 0) }
			else { documents.append(document) }
			if document.fileURL == nil {
				document.setDraftPlaceholderTitle(nextDraftNumber == 1 ? "Untitled" : "Untitled \(nextDraftNumber)")
				nextDraftNumber += 1
			}
			if !NSDocumentController.shared.documents.contains(where: { $0 === document }) {
				NSDocumentController.shared.addDocument(document)
			}
		}
		if activeDocument !== document {
			activeDocument?.editorController?.preserveViewState()
			activeDocument = document
			document.addWindowController(windowController)
			windowController.showEditor(document.prepareEditor())
		}
		windowController.recentFilesController.refresh()
		if show { showWindow() }
	}

	func showWindow()
	{
		windowController.showWindow(nil)
		windowController.window?.deminiaturize(nil)
		windowController.window?.makeKeyAndOrderFront(nil)
		if let editor = activeDocument?.editorController { windowController.window?.makeFirstResponder(editor.textView) }
	}

	func remove(_ document: Document)
	{
		guard documents.contains(where: { $0 === document }) else { return }
		let wasActive = activeDocument === document
		if let url = document.fileURL { NSDocumentController.shared.noteNewRecentDocumentURL(url) }
		if document.windowControllers.contains(where: { $0 === windowController }) { document.removeWindowController(windowController) }
		documents.removeAll { $0 === document }
		if wasActive {
			activeDocument = nil
			if let next = documents.last { activate(next, show: false) }
			else { windowController.showWelcome() }
		}
		windowController.recentFilesController.refresh()
	}

	func requestClose(_ document: Document)
	{
		activate(document)
		document.canClose(withDelegate: self, shouldClose: #selector(DocumentSession.document(_:shouldClose:contextInfo:)), contextInfo: nil)
	}

	@objc private func document(_ document: NSDocument, shouldClose: Bool, contextInfo: UnsafeMutableRawPointer?)
	{
		if shouldClose { document.close() }
	}
}


/// Keeps normal document-controller behavior; tests can suppress persistent recent history.
final class SessionDocumentController: NSDocumentController
{
	// A normal launch starts at the welcome screen; explicit Open still uses openDocument.
	override class func restoreWindow(withIdentifier identifier: NSUserInterfaceItemIdentifier, state: NSCoder,
		completionHandler: @escaping (NSWindow?, Error?) -> Void)
	{
		completionHandler(nil, nil)
	}

	var recordsRecentDocuments = true
	override func noteNewRecentDocument(_ document: NSDocument)
	{
		if recordsRecentDocuments { super.noteNewRecentDocument(document) }
	}
	override func noteNewRecentDocumentURL(_ url: URL)
	{
		if recordsRecentDocuments { super.noteNewRecentDocumentURL(url) }
	}
}
